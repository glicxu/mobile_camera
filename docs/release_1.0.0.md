# Dali Cam 1.0.0 release

Date: October 13, 2026

Build: 5

Release source: `main`

## Release decision

The Flutter implementation is the production Dali Cam application beginning
with version 1.0.0. The native Swift implementation remains in the repository
as the rollback reference; this release does not delete it.

The iOS Release configuration uses the production name, icon, and bundle ID
`com.dalifin.camera`. Debug and Profile retain the separate `Dali Cam Test`
identity and icon so development builds can coexist with production installs.

## Highlights

- Guided Posture, Landscape, and Food packages with swipeable visual recipes.
- Stable visual coaching instruments for horizon, framing, depth, light, and
  camera steadiness.
- One-tap Filters and Beautifier controls, named presets, Auto/Custom/Off
  modes, and separate portrait and landscape treatment settings.
- Timer, voice shutter, configurable long-press burst, shutter-sound control,
  tap focus, exposure compensation, manual exposure, and zoom.
- Photo review, comparison, editing, gallery import/navigation, processed-copy
  export, and Dali Cam signature watermark.
- Immediate portrait/landscape preview rotation and capability-aware camera
  controls.

## Release validation

- Shared catalog and native-processing export checks pass.
- Dart analysis passes; all 37 shared-core tests pass.
- Flutter analysis passes; all 45 app tests pass.
- All 51 native iOS tests pass.
- The App Store archive reports `Dali Cam`, `com.dalifin.camera`, version
  `1.0.0`, build `5`.
- The Release target is also development-signed with the production bundle ID,
  installed on the attached iPhone 13 Pro, and launched successfully. The
  separate `Dali Cam Test` Profile app remains installed.
- The current App Store archive was exported and uploaded to App Store Connect
  on October 13, 2026. Apple finished ingesting build `5` with processing state
  `VALID` for App Store Connect app `6822162016`.
- The preceding Profile candidate passed the physical iPhone camera and native
  bridge suites recorded in
  [Flutter iPhone Port — Remaining Work Checklist](cross_platform_iphone_remaining_work.md).

## Packaging follow-ups

- Complete App Store listing metadata, select build `5`, and submit the release
  for App Review when the product listing is ready. Uploading the valid build
  does not submit or publish the app.
- Android Play bundles require the Dali Camera upload keystore. Set
  `DALI_ANDROID_UPLOAD_KEYSTORE`, `DALI_ANDROID_UPLOAD_STORE_PASSWORD`,
  `DALI_ANDROID_UPLOAD_KEY_ALIAS`, and `DALI_ANDROID_UPLOAD_KEY_PASSWORD` in the
  build environment, then run `flutter build appbundle --release` from
  `apps/dali_camera`. Release builds fail when these values are absent; the
  debug keystore must not be used for Play uploads. Keep the keystore and
  passwords outside Git. Release bundles use `com.dalifin.camera`; Android
  debug builds retain `com.dalicamera.dali_camera`. Confirm that the Play
  listing exists under the production package and choose an unused version
  code before uploading the bundle to the intended track.
- Keep the native source and rollback instructions until the production rollout
  and data-migration behavior are accepted.

## Build 6 follow-up — October 15, 2026

- Uploaded Dali Cam `1.0.0 (6)`, bundle `com.dalifin.camera`, to App Store
  Connect app `6822162016`. Xcode reported `Upload succeeded` and
  `EXPORT SUCCEEDED`; Apple finished processing with state `VALID`.
  Build ID: `02359242-8584-4720-910e-f80ab83f5d72`.
- Keeps the native camera preview mounted behind photo review, avoiding its
  recreation when returning to the camera. Three physical iPhone Profile test
  cycles completed in 5, 10, and 14 ms with the native preview displaying,
  unchanged preview attachment count, and capture enabled.
- Leaving review invalidates pending edits and releases derived photo copies.
- Replaces the tutorial's stray question marks with arrows and a timer icon.
- Release checks: clean Flutter analysis, 47 app tests, 37 shared-core tests,
  shared catalog checks, native-processing export checks, and signed iOS archive.
- Archive: `/private/tmp/dali-camera-build6.9DcAxo/DaliCam.xcarchive`.
- Upload does not submit the app for review or publish a release.

## Build 10 follow-up — October 22, 2026

- Uploaded Dali Cam `1.0.0 (10)`, bundle `com.dalifin.camera`, to App Store
  Connect from commit `13ecfa6`. Xcode reported `Upload succeeded` and
  `EXPORT SUCCEEDED`; Apple finished processing with state `VALID` and marked
  the build App Store eligible.
- Build ID and delivery UUID: `b28bcf64-fdb3-46d1-8a24-c58fb879934a`.
- Export compliance is set to no non-exempt encryption. TestFlight reports
  `READY_FOR_BETA_TESTING` for the internal `cam testing` group, which has
  access to all builds. External testing remains ready for beta submission.
- Includes the approved portrait beautifier recipes, landscape preset
  guidance, and long-press quick selectors for Beautifier and Filters.
- Archive: `/private/tmp/dali-camera-build10-20261022/DaliCam.xcarchive`.
- Upload does not submit the app for App Review or publish a release.

## Build 12 follow-up — November 1, 2026

- Uploaded Dali Cam `1.0.0 (12)`, bundle `com.dalifin.camera`, to App Store
  Connect app `6822162016`. Xcode reported `Upload succeeded` and
  `EXPORT SUCCEEDED`. Apple's upload API reports `PROCESSING` with no errors
  or warnings. Upload ID: `35e4ae39-72a8-4c76-bd3e-be84aa88fe30`.
  TestFlight installation availability is not yet confirmed.
- Cancels photo-review loads when Back is tapped during temporary-photo
  cleanup. A cancelled library load can no longer reopen review, overwrite
  the camera's selected photo, or clear a subsequently opened review.
- Built from an isolated copy of `78ae514478348c6363f42799951ae5cca34c2d29`
  with the review-return fix, three regression tests, and build number `12`.
  Unfinished shooting-mode changes in the working tree are excluded.
- Release checks: 63 app tests and 37 shared-core tests passed, app and core
  analysis passed, and the signed iOS archive passed bundle and signature
  verification. The physical iPhone was unavailable.
- Existing baseline export-check drift remains: catalog content and all 106
  assets match, but the recorded native-source hash is stale;
  `ReferenceBeautifyEngine.swift` also differs from the native reference.
  These files were preserved in this focused release.
- Archive and validation logs:
  `/var/folders/ds/5s2v6vn95ng33ckwn1x9f2880000gn/T/dali-camera-build12-20261101-7qo6qwfp/`.
- Upload does not submit the app for App Review or publish a release.
