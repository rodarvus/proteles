#!/usr/bin/env bash
# Re-run a CI run's failed jobs when the ONLY reason they failed is that GitHub
# never gave them a runner ("The job was not acquired by Runner of type hosted
# even after multiple attempts"). A real failure — a test, a build, a lint — is
# never re-run by this script. At most two extra attempts (runs 2 and 3).
#
# Called by .github/workflows/ci-requeue.yml; see
# docs/plans/CI_RELIABILITY_PROPOSAL.md. Needs `gh` with a token that can read
# check-run annotations and re-run Actions jobs (GH_TOKEN, GH_REPO).
#
#   scripts/ci-requeue.sh <run-id>            decide, and re-run if warranted
#   DRY_RUN=1 scripts/ci-requeue.sh <run-id>  decide only (prints the verdict)

set -euo pipefail

RUN_ID="${1:?usage: ci-requeue.sh <run-id>}"
REPO="${GH_REPO:?set GH_REPO to owner/repo}"
MAX_ATTEMPT=3
NOT_ACQUIRED="was not acquired by Runner"
# The Xcode 27 preview lane is allowed to fail (continue-on-error). A real
# failure there must not block re-queuing the jobs that never started.
ALLOWED_TO_FAIL="App Build (Xcode 27, preview lane)"

attempt=$(gh api "repos/$REPO/actions/runs/$RUN_ID" --jq '.run_attempt')
if (( attempt >= MAX_ATTEMPT )); then
    echo "run $RUN_ID is on attempt $attempt; not re-queuing past attempt $MAX_ATTEMPT"
    exit 0
fi

# Only the newest CI run on a branch may be re-queued. CI's concurrency group
# (cancel-in-progress, per ref) treats a re-run as the newest request, so
# re-running an older run would CANCEL a newer push's run (seen 2026-12-09:
# re-running bf0bc6d5's run cancelled 76ad8200's). A newer run supersedes it.
branch=$(gh api "repos/$REPO/actions/runs/$RUN_ID" --jq '.head_branch')
newest=$(gh api "repos/$REPO/actions/workflows/ci.yml/runs?branch=$branch&per_page=1" \
    --jq '.workflow_runs[0].id')
if [[ "$newest" != "$RUN_ID" ]]; then
    echo "run $RUN_ID is superseded on $branch by run $newest; not re-queuing"
    exit 0
fi

# Jobs of the latest attempt that did not succeed.
failed=$(gh api "repos/$REPO/actions/runs/$RUN_ID/jobs" \
    --jq '.jobs[] | select(.conclusion != "success" and .conclusion != "skipped" and .conclusion != "neutral") | "\(.id)\t\(.name)"')

if [[ -z "$failed" ]]; then
    echo "run $RUN_ID: no failed jobs; nothing to do"
    exit 0
fi

not_acquired=0
other=0
while IFS=$'\t' read -r job_id job_name; do
    message=$(gh api "repos/$REPO/check-runs/$job_id/annotations" --jq '[.[].message] | join(" | ")')
    if [[ "$message" == *"$NOT_ACQUIRED"* ]]; then
        echo "  never got a runner: $job_name"
        not_acquired=$((not_acquired + 1))
    elif [[ "$job_name" == "$ALLOWED_TO_FAIL" ]]; then
        echo "  failed, allowed to:  $job_name"
    else
        echo "  did not succeed:     $job_name"
        other=$((other + 1))
    fi
done <<< "$failed"

if (( not_acquired == 0 || other > 0 )); then
    echo "run $RUN_ID: not re-queuing ($not_acquired never got a runner, $other did not succeed for another reason)"
    exit 0
fi

echo "run $RUN_ID: re-queuing $not_acquired job(s) that never got a runner (attempt $attempt → $((attempt + 1)))"
if [[ "${DRY_RUN:-0}" == "1" ]]; then
    echo "DRY_RUN: would run: gh run rerun $RUN_ID --failed --repo $REPO"
    exit 0
fi
gh run rerun "$RUN_ID" --failed --repo "$REPO"
