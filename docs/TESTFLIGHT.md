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
5. In that group's **Settings** tab, make sure **Test iPhone and iPad apps on
   Apple silicon Macs** is off. This is separate from step 3. With it on,
   TestFlight on a Mac installs the iPad app in `/Applications` under the same
   name as the real Mac app, and it opens with none of your worlds.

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

**Don't uninstall the app first: that deletes everything it stored.** TestFlight
installs over the development build, since both have the same bundle ID and
team. Copy the data off beforehand all the same, the app's own settings
(`Library/Preferences`: text size, control positions, notifications) included:

```sh
for folder in Documents Library/Preferences; do
  xcrun devicectl device copy from --device <device> \
    --domain-type appDataContainer --domain-identifier com.proteles.ProtelesApp \
    --source "$folder" --destination "<backup>/$folder"
done
```

To put it back, close the app fully (swipe it away; ⌘Q only sends it to the
background), then `device copy to` each folder inside `Documents`, one at a
time. This works on a TestFlight build too.
