# TestFlight for the iOS app

How an iOS build gets onto a device through TestFlight (I10 stage B, D-150).
`scripts/release-ios.sh` does the building, checking and uploading. The rest
happens on Apple's site, by the account's owner.

## Once: the app's record

At [App Store Connect](https://appstoreconnect.apple.com), signed in as the
developer account's owner:

1. **Agreements.** If a banner asks you to review an updated agreement, accept
   it under **Business**. A free app needs no Paid Apps agreement.
2. **Apps › + › New App**, and fill in:

   | Field | Value |
   |---|---|
   | Platforms | iOS only |
   | Name | Proteles |
   | Primary Language | English (U.K.), to match the app's spelling |
   | Bundle ID | `com.proteles.ProtelesApp` |
   | SKU | `proteles-ios` (only you see it) |
   | User Access | Full Access |

   Then **Create**. If the name is taken, stop there: it needs a decision.
3. **Pricing and Availability**, in the sidebar: under **iPhone and iPad Apps
   on Apple Silicon Mac**, untick **Make this app available**, and **Save**.
   Otherwise Apple also offers the iPad app to Mac players, beside the real Mac
   app.
4. **TestFlight** tab › **+** next to **Internal Testing**. Name the group, keep
   **Enable automatic distribution** ticked, and **Create**. Then **Invite
   Testers**, tick yourself, and **Add**.

Apple's labels can change. These are from its help pages in December 2026.

## Each build

1. Raise `CFBundleVersion` and `CURRENT_PROJECT_VERSION` in
   `apps/ProtelesApp_iOS/project.yml`, and commit. (Not for the first upload.)
2. `scripts/release-ios.sh --dry-run`: archives, signs and checks, uploads
   nothing.
3. `scripts/release-ios.sh`: the same, then uploads. The build can only reach
   internal testers. For outside testers and the App Store, add `--external`.
4. Apple emails when the build has been processed. It then appears in the
   TestFlight app on the device.
5. Push the tag the script made.

A build can be tested for 90 days.

The upload uses the account signed in under Xcode › Settings › Accounts. There
is no API key. If it fails with a sign-in error, sign in again there.

## Moving a device from a development build

TestFlight installs over the development build, since both have the same bundle
ID and team, and should keep the app's data. Copy the data off first all the
same:

```sh
xcrun devicectl device copy from --device <device> \
  --domain-type appDataContainer --domain-identifier com.proteles.ProtelesApp \
  --source Documents --destination <folder>
```

Going back to a development build works the same way.
