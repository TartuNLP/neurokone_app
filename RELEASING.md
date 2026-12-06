# Releasing

Releases are automated by [.github/workflows/release.yml](.github/workflows/release.yml):
pushing a tag `vX.Y.Z` builds, signs and uploads the app to the **Play internal
track** and to **TestFlight**. Promotion to production stays manual in the Play
Console / App Store Connect.

## Release runbook

1. Bump `version: X.Y.Z+CODE` in `pubspec.yaml` (the version code must be new).
   This is the single source of truth — Android and both iOS/macOS targets
   (including the speech extensions) read it at build time.
2. Merge to `master` via PR from `dev`.
3. Tag and push:

   ```sh
   git tag vX.Y.Z && git push origin vX.Y.Z
   ```

4. Watch the Release workflow; the build appears on the Play internal track and
   in TestFlight (after Apple's processing). Test, then promote manually.

A dry run (build + sign, no uploads) is available via the workflow's manual
trigger (`workflow_dispatch` → `dry_run: true`); artifacts are attached to the
run.

## One-time secrets setup (GitHub → Settings → Secrets and variables → Actions)

### Android

| Secret | How to get it |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Your Play **upload keystore**: `base64 -i upload-keystore.jks \| pbcopy`. If you don't have one: `keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload` (the app uses Play App Signing, so this is the upload key, not the app signing key). |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password. |
| `ANDROID_KEY_ALIAS` | Key alias (e.g. `upload`). |
| `ANDROID_KEY_PASSWORD` | Key password. |
| `PLAY_SERVICE_ACCOUNT_JSON` | Play Console → Setup → API access → create a Google Cloud service account with the **Release manager** role on the app, create a JSON key, paste the whole JSON. |

### iOS

| Secret | How to get it |
|---|---|
| `ASC_KEY_ID` | App Store Connect → Users and Access → Integrations → App Store Connect API → generate a **Team key** with **App Manager** role and *Access to Cloud Managed Distribution Certificate*. The Key ID shown there. |
| `ASC_ISSUER_ID` | Issuer ID on the same page. |
| `ASC_API_KEY_P8_BASE64` | The downloaded `AuthKey_XXXX.p8`, base64-encoded: `base64 -i AuthKey_XXXX.p8 \| pbcopy`. |

No distribution certificates or provisioning profiles need to be exported:
the workflow archives with `xcodebuild -allowProvisioningUpdates` + the API
key, which creates/fetches the cloud-managed distribution certificate and the
two profiles (app `ee.ut.cs.nlp.neurokone` + speech extension
`ee.ut.cs.nlp.neurokone.extension`) automatically.

## Notes

- CI gate (`ci.yml`) runs analyze/tests/debug builds on every PR.
- The macOS app builds in the release workflow as a verification only; store
  distribution for macOS is a follow-up (see CLAUDE.md).
- If TestFlight upload fails with an auth error, re-check the API key role —
  uploads need **App Manager**.
- Until these secrets exist, run the workflow with `dry_run: true` to validate
  builds; upload steps are skipped.
