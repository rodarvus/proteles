# CI reliability before the macOS release (proposal)

> **Status: approved 2026-12-09** (Q1–Q4 as recommended).

## 1. Scope

The user (2026-12-09): "We'll want to fix CI itself before release (for
macOS)". The iOS flakiness (#26's clock-dependent tests) is deferred until
after #87, as the iOS port gets under way.

### My reading

Make a push to `main` reliably end green or red for a reason in the code,
so the release commit can be gated on CI. That means fixing what turns runs
red when no test failed. Making the timer tests clock-independent (#26) is
out of scope.

## 2. What the record shows

The last 25 runs (`gh run list`, job annotations):

- **Since November, 11 runs finished:**
  - 4 green;
  - 5 red;
  - 2 cancelled, because a newer push superseded them.
- **Every red one is the same failure.** At least one job got the annotation
  *"The job was not acquired by Runner of type hosted even after multiple
  attempts"* and was cancelled after 15 minutes in the queue. GitHub also
  attaches *"Due to capacity constraints, jobs targeting macOS arm64 runners
  may experience longer queue times."* **No test failed in any of them.** The
  latest push, `bf0bc6d5`, is the same: its iOS job never got a runner.
- **Older red runs** (months back) were real `Build & Test` failures. Those
  are the wall-clock timer flakes #26 describes, now held back by serial
  runs and up to three retries.
- **Each push asks for four `macos-26` runners**: Build & Test (~9 min),
  iOS Tests (~10 min), App Build (~3.5 min) and Lint & Format (~0.5 min).
  It also asks for one `xcode-27` runner (the preview lane, ~3.5 min, allowed
  to fail) and one Linux runner (vendor check).
- **4 of the last 11 pushes were documentation only** (`bf367491`,
  `ffbad05f`, `a8feddca`, `7164c243`). They spent the same macOS capacity as
  a code push.
- **The local gate and CI disagree on SwiftFormat.**
  - CI pins SwiftFormat 0.63.0 and SwiftLint 0.65.1.
  - Locally, SwiftLint is 0.65.1 but SwiftFormat is 0.64.0, and
    `swiftformat --lint .` fails on 26 files that CI passes.
  - So CLAUDE.md's documented gate can't currently pass on this machine,
    whatever the change.

## 3. What changes

1. **Skip documentation-only pushes.** Add `paths-ignore` for `docs/**` and
   top-level `*.md` to the `push` and `pull_request` triggers. A push that
   touches only those files starts no run at all.
2. **Ask for two macOS runners per push instead of four.** Fold Lint &
   Format and App Build (macOS) into the Build & Test job as steps:
   1. lint first, since it's the cheapest to fail;
   2. then build and test;
   3. then the app build.

   iOS Tests stays its own job. Each step keeps its own name, so a red run
   still says which part failed.
3. **Re-queue runs that never got a runner.** A small second workflow,
   `ci-requeue.yml`, triggers on `workflow_run` when CI completes with
   `failure`. It acts only if **every** failed job carries the "not acquired
   by Runner" annotation, and if the run is on its first or second attempt.
   Then it calls `gh run rerun --failed`. Any other failure is left alone, so
   a real test failure is never retried by it. It needs `actions: write` on
   that workflow only.
4. **Local linter parity.** Add `scripts/install-linters.sh`. It fetches the
   pinned SwiftLint and SwiftFormat release binaries (the same URLs CI uses)
   into `~/.local/bin`, so the local gate runs the CI versions. CLAUDE.md's
   gate section points at it. On this machine `~/.local/bin` comes before
   `/opt/homebrew/bin` on the PATH, so the pinned binaries shadow Homebrew's
   (SwiftFormat 0.64.0, SwiftLint 0.65.1) without uninstalling anything.
   This needs your OK, because it changes the `swiftformat` you run (Q4).

## 4. What does not change

- The tests, the serial runs and the retries for the #26 timer flakes.
- The iOS job and the Xcode 27 preview lane (still allowed to fail).
- The vendor check.
- `concurrency: cancel-in-progress`. Superseded runs are still cancelled,
  which is correct.
- The pinned linter versions themselves (unless Q4 goes the other way).
- What the release scripts do.

## 5. Options considered

- **A self-hosted runner on your Mac.** *Rejected:* GitHub advises against
  self-hosted runners on public repositories. The `pull_request` trigger
  would let a fork's workflow run on your machine. It also only works while
  that Mac is on.
- **GitHub's larger (paid) macOS runners.** *Rejected for now:* they cost
  money per minute, and the three changes above may be enough. If they
  aren't, they're the fallback.
- **Lint on a Linux runner.** Both linters publish Linux builds. *Rejected
  for now:* SwiftLint on Linux depends on the toolchain's SourceKit, and
  whether it reports exactly what the macOS build reports is unverified.
  Folding lint into Build & Test removes the runner ask without that risk.
- **Re-running every failed run automatically.** *Rejected:* it would also
  retry real test failures and hide them.
- **Fixing #26 now.** Deferred by your call to after #87.

## 6. Impact

- **Runner asks per code push:** from four `macos-26` runners to two. Docs
  pushes ask for none.
- **Time to a full result:** the combined job runs its steps one after
  another (~0.5 + ~9 + ~3.5 min), so a green run takes about 13 minutes
  instead of about 10. iOS Tests runs alongside at ~10 minutes.
- **What could regress:**
  - A lint failure now stops the build-and-test steps in the same job.
    Lint runs first, so that's arguably better, but lint and tests no longer
    report side by side.
  - `paths-ignore` lets a docs-only push skip CI. That's fine for Markdown,
    but a file that matters to the build must not live under `docs/`. None
    does today.
  - The re-queue workflow has write access to Actions on this repository.
- **What I can't verify in advance:** whether GitHub's capacity problem
  clears. The re-queue can only try again. If runs still fail to get a
  runner after two extra attempts, the fallback is the larger runners.
- **Checking it works:**
  - the first code push after the change: a green run, with the combined
    job's steps in order;
  - a docs-only push: no run;
  - the re-queue workflow, by watching what it does on the next
    capacity failure. Its decision logic is a short script that can be
    tested against the job annotations of the past runs listed in §2.

## 7. Questions

- **Q1.** Fold Lint & Format and App Build (macOS) into Build & Test (two
  macOS runners per push)? Recommended: yes.
- **Q2.** Skip CI for docs-only pushes? Recommended: yes.
- **Q3.** Add the re-queue workflow, capped at two extra attempts, acting
  only on the "not acquired" failure? Recommended: yes.
- **Q4.** Local linter parity: install the pinned versions locally with the
  new script, replacing your SwiftFormat 0.64.0 on the PATH? Or bump CI's
  pin to 0.64.0 and reformat the 26 files it flags? Recommended: the script.
  A pin bump is a separate, reviewable change with formatting churn.

## 8. Results (2026-12-09)

- **Built as proposed:** `57c516f5` (D-132) and `76ad8200` (CI), pushed.
- **`gh run rerun --failed` does re-run jobs that were cancelled for want of
  a runner.** Re-running #108's run (`bf0bc6d5`) re-queued its iOS job as
  attempt 2.
- **A flaw the dry-run couldn't show.** CI's concurrency group
  (`cancel-in-progress`, per ref) treats a re-run as the newest request. So
  that re-run cancelled the newer run for `76ad8200`. A re-queue of an older
  run would do the same to a newer push. Fix: `ci-requeue.sh` re-queues only
  the newest CI run on its branch, and leaves superseded runs alone.
