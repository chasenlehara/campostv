# Releasing to TestFlight

This branch (`chasen-signing`) is the one that ships. It carries the signing team, the bundle identifier `dev.chasen.CamposTV` and the release script on top of `upstream/main`.

## Upload a new build

Each TestFlight build lasts 90 days, so a new one is needed before the last one expires.

1. Xcode > Settings > Accounts must have the Apple account signed in.
2. To pick up upstream changes first: `git fetch upstream`, then `git rebase upstream/main`.
3. `node scripts/testflight-upload.mjs` bumps the build number, archives a signed Release build and uploads it.
4. Commit the build-number change in `CamposTV.xcodeproj/project.pbxproj` and push.
5. On the app's TestFlight page in App Store Connect, wait for the build to finish processing. The internal group "CamposTV" picks up each new build on its own; its testers get it in the TestFlight app.

`Info.plist` sets `ITSAppUsesNonExemptEncryption` to false, matching the export-compliance answer given in App Store Connect for builds 1 and 2, so new builds skip that question. Change the key if that answer changes.

## Tests

`node --test scripts/testflight-upload.test.mjs` checks the build-number logic. It does not archive or upload.

## Notes

- Testing is internal only (testers are users on the App Store Connect team), so builds are not reviewed by Apple. An external group or an App Store release would be reviewed; read the README's "Before any public release" section first.
- The archive lands in `~/Library/Developer/Xcode/Archives/<date>/` and shows in Xcode's Organizer.
