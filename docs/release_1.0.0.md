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

## Android Internal testing — October 24, 2026

- Pulled `main` to `78ae514` before building. The release includes a local
  Android compile fix: require a non-null foreground confidence mask before
  reading it, preserving the existing fallback when segmentation is unavailable.
- Built the normal `lib/main.dart` entry point as `com.dalifin.camera`, version
  `1.0.0`, Android version code `2026102401`, min SDK 26, target SDK 36.
  The explicit Android code exceeds the previously uploaded `2026101301`;
  the shared pubspec/iOS build number remains unchanged.
- Verified release signing against the existing Camera upload certificate.
  Signing configuration location is documented in `AGENTS.md`; no credentials
  were copied into the repository.
- Validation: Flutter analysis passed, all 60 app tests and 37 core tests passed,
  the signed Android App Bundle built successfully, and `jarsigner` verified it.
  No physical Android device test was performed for this release.
- Bundle: `apps/dali_camera/build/app/outputs/bundle/release/app-release.aab`.
  SHA-256: `2544fafd94364b5dddaae47658970505fb0379a86f6e2bd500600729e8796fab`.
- Uploaded and committed Play edit `02146904159971418034` to `internal`.
  A fresh API read verified release `1.0.0 (2026102401)` with status `completed`
  and a matching bundle SHA-256. The production track remains empty.


## Android production preparation - November 11, 2026

- Prepared production release `1.0.0 (2026111102)` in Google Play Console.
  All setup blockers are resolved. Publishing overview reports that the 11
  pending changes can be sent for review. The release has not been submitted
  or published; managed publishing is currently off, so approval after a future
  submission can lead to automatic publication.
- Launch configuration: free, United States only; Photography category;
  ESRB Everyone content rating; target audience ages 13 and older.
- Referenced the published Apple listing for app `6822162016` and reused its
  description with Android device-compatibility notes. Uploaded the existing
  icon, a resized feature graphic, and two genuine Android screenshot layouts.
  The owner confirmed only the feature graphic contains AI-generated imagery;
  its Play asset label is set accordingly.
- Completed privacy policy, app access, ads, advertising ID, content rating,
  target audience, Data safety, government, financial, health, trader, and
  photo-permission declarations. READ_MEDIA_IMAGES is explained by the
  persistent in-app gallery, thumbnail, navigation, and editing workflow.
- Added a privacy-policy link in Settings > About and corrected the Android
  privacy wording. Google ML Kit diagnostics, app interactions, and device or
  installation identifiers are disclosed; photo, voice-command, and capture
  location processing stay on-device. Supporting SDK disclosure:
  https://developers.google.com/ml-kit/android-data-disclosure
- Published the corresponding policy correction at
  https://dalifin.com/privacy/dali-cam from website commit `1434d7e`, branch
  `codex/camera-android-privacy-20261111`. The website checkout is isolated at
  `B:/src/workspaces/dalifin_company_camera_android_20261111`; the us3 source
  checkout is on that branch. Existing changes in the original website checkout
  were preserved. All 40 website tests passed; the normal packaging driver was
  scoped to the website and followed by website/API smoke and public-policy
  checks. Public policy returns HTTP 200 with the Android disclosure.
- Validation: Flutter analysis passed; all 60 app tests passed; release bundle
  built and jarsigner verified it against Camera's upload certificate.
- Uploaded the replacement build to internal testing and updated the connected
  Galaxy S10+ through Google Play. Verified installed code `2026111102`, Play
  installer `com.android.vending`, and physically opened the updated policy
  from Settings > About. The phone retains the normal production app.
- Bundle: `apps/dali_camera/build/app/outputs/bundle/release/app-release.aab`.
  SHA-256: `c72515c9e9ccd5be6b9f790b12bcee7fcca264051777a82426d47af5b653d8ab`.
- Assets: `docs/play_store_assets/`; screenshots show an imported bundled
  landscape reference, rather than claiming it was captured with the phone.
- The high Android version-code acknowledgement is saved for this release.
  Future Android releases should use the next available integer instead of
  introducing another large jump. Existing Play history already requires the
  current high code.

### Google Play promo with fresh AudioLab narration

- Generated new English narration in Dali Audio Lab using Dali Female Narrator
  with Energetic delivery, job `6e7ef662-607b-4100-8ca4-dbdb004afb21`.
- Final video: `docs/play_store_assets/video/dali-cam-google-play-promo-audiolab-30s.mp4`.
  Verified 30-second H.264 video with AAC stereo audio and a successful full decode.
  Standalone narration is available as `dali-cam-audiolab-voiceover.mp3` beside it.
- Uploaded unlisted to the authorized Gang Li (@18miles) channel:
  https://www.youtube.com/watch?v=ziwLmYTzTAI. Embedding is enabled, AI use is
  disclosed, and YouTube checks completed with no issues found.
- Saved the URL in the default Play listing. Feature graphic and video carry
  AI asset labels; icon and actual app screenshots remain unlabeled.
- The production release remains ready to send for review, without submission.


## 1.0.1 (13) regression — November 29, 2026

- Bumped the patch version because Apple has closed the approved `1.0.0`
  pre-release train to new submissions. Bundle: `com.dalifin.camera`.
- Fixed retained-photo recovery after an iOS data-container move. New recovery
  records use filenames; legacy recovery and history paths resolve under the
  current private-photo directory. Cleanup is skipped when history restoration
  fails. Verified the original recovery record on the physical phone without
  deleting its 51 retained photo files; a local backup was taken first.
- Keep the display awake while the native camera is active, and restore normal
  idle behavior when it stops.
- Reconciled the catalog source hash and generated native models. The existing
  Flutter foreground-mask/depth-blur implementation is now also the native
  authoring source, preserving the shipped Flutter rendering behavior.
- Passed 82 Flutter tests, 40 shared-core tests, 54 native Swift tests, and
  analysis. Catalog export verifies all 106 assets; native-processing exports
  match. Swift/Dart comparisons pass for 9 baseline fixtures, 24 situation
  transitions, 150 rich-coaching fixtures, 16 pose fixtures, and 76 posture
  sequences.
- Physical iPhone 13 Pro, profile mode: all five regression groups pass
  (shooting modes, metadata, review return, native rendering/recovery, and
  camera controls/capture/export/burst). Review return preserves the native
  preview and attachment count through three cycles, returning in about 150 ms.
- Sustained preview passed 600 seconds with 595 fresh one-second analysis
  samples and the shutter ready throughout. The follow-up functional run
  passed capture, saving, review edits, and burst release. The fixture now
  enables Guides before expecting its carousel and counts burst capture events
  instead of the capped recent-photo history.
- Regression cleanup preserves user settings and pre-existing private photos.
  The simulator's seeded Photos permission setup blocked its library test;
  the native rendering and recovery checks passed on the physical iPhone.
  No physical Android regression was performed for this iOS release.
- App Store archive/export, signature/entitlements checks, and Apple's
  server-side package validation passed. Verified the release AOT binary
  excludes regression-test entry points.
- Archive: `/tmp/dali-camera-1.0.1-build13.xcarchive`.
- IPA: `/tmp/dali-camera-1.0.1-build13-export/dali_camera.ipa`.
- IPA SHA-256: `ca5d7e025feb98a36de40bb7cc0b3d40ce8f0befd03be9d2141a0fa6293f1007`.
- Uploaded successfully with no errors. Delivery/build ID:
  `a7b1017a-9c19-458a-8812-900fa246a658`.
- App Store Connect confirms `1.0.1 (13)` is `VALID` and internal TestFlight
  state is `IN_BETA_TESTING`. Export compliance is recorded as no non-exempt
  encryption. External beta review has not been submitted.
- Rebuilt `lib/main.dart` in profile mode after the integration tests, verified
  the dedicated Alayna development profile, installed the normal Dali Cam app
  on the iPhone 13 Pro, and confirmed version `1.0.1 (13)` launches successfully.
- Implementation/regression source commit: `76789ca` on `main`.

## Update check — device build 1.0.1 (14)

- Added `Check for updates` as the first item in Settings, displaying the
  installed version and build number.
- TestFlight and local builds open Dali Cam's TestFlight page. They do not
  compare beta builds against the older public App Store release. Apple's
  universal-link association covers the TestFlight `/v1/app/` destination.
- App Store builds query Apple's public lookup endpoint and compare numeric
  marketing versions. Errors never report the app as up to date. Android
  delegates update availability to Google Play. No developer credentials are
  included in the client.
- Passed 96 app tests and analysis, covering version comparisons, update
  availability, beta routing, offline/retry states, duplicate taps, launcher
  failures, and disposal during a pending check. A live smoke check verified
  the production Dart HTTP client against Apple's lookup endpoint.
- Physical iPhone check passed: the Settings button and TestFlight dialog are
  visible, and closing Settings retains shutter readiness, native preview
  readiness, and the same preview attachment count.
- Rebuilt the normal `lib/main.dart` profile entry point after testing, verified
  the Alayna profile, and installed/launched `1.0.1 (14)` as Dali Cam. The manual
  signing pass uses `IPHONEOS_DEPLOYMENT_TARGET=17.0` to align generated packages
  with the app's existing minimum.
- This is a local device build; the TestFlight release remains `1.0.1 (13)`.

## Beta update comparison — 1.0.1 (15)

- Replaces the unconditional TestFlight redirect with a network lookup of
  `releases/ios-beta.json` on the public repository's main branch. Compares both
  marketing version and build number, ignores expired builds, and reports an
  available update or no newer published beta. Production still checks Apple's
  App Store lookup API. Offline and malformed responses report a check failure.
- `python3 tools/publish_beta_updates.py` refreshes metadata from authenticated
  App Store Connect on the release machine. Only VALID builds actively in beta
  testing are published, with expiration and internal/external audience. No
  account credentials are shipped. Run and commit this after every availability
  change; it is a release step, not a scheduled synchronization service.
- A receipt does not reveal the tester's group membership. Prefer a newer
  external release when present; otherwise label internal-only updates and
  let TestFlight confirm access. Local development builds use the same check.
- Live ASC currently reports internal `1.0.1 (13)` and external `1.0.0 (11)`.
  A local build numbered 15 correctly reports no newer published beta.
- Validation: 101 Flutter tests passed; analyzer reports no issues. Live App
  Store lookup and the published beta metadata both respond successfully.
  Physical profile integration check passed against the real metadata endpoint;
  closing the result and Settings leaves shutter/preview ready with unchanged
  preview attachment count. Normal `lib/main.dart` build replaces the test app
  before device handoff. Build 15 is local; TestFlight remains build 13.

## Update channel follows the installed distribution — 1.0.1 (16)

- Beta checks now require the native distribution channel to report TestFlight.
  Removed Dart's non-release override and the development-to-beta mapping.
  Native debug builds and builds with an embedded provisioning profile report
  development; development and App Store installs use production lookup.
  Unknown distribution fails without assuming beta membership.
- This detects the installed app's distribution, not Apple Account enrollment.
  An enrolled tester running an App Store copy receives production update checks.
  TestFlight still confirms access to specific internal/external releases.
- 103 Flutter tests passed, including native-channel routing for TestFlight,
  production, development and unknown sources. Static analysis reports no issues.
- Physical regression initially caught a sandbox receipt path on a directly
  installed development build. Fixed native detection to check the embedded
  development/ad-hoc profile before the sandbox path. Retest passed: native
  distribution is development, Settings displays the live App Store version,
  and shutter/native preview remain ready after closing Settings.
- Rebuild normal `lib/main.dart` and install local build 16 after the test;
  TestFlight release remains 1.0.1 (13).

## Coach example gallery — 1.0.1 (17)

- Adds a direct Example photos button at the top of the guidance panel. It opens
  a large thumbnail gallery with Portrait, Landscape and Food categories;
  tapping a thumbnail opens the full example with angle/lighting details.
- Browsing no longer requires the separate Guides toggle or expanding the
  small Examples and details area. Browsing alone does not change the chosen
  live guide. Existing inline guides remain available. Help describes the path.
- 105 Flutter tests passed; analyzer reports no issues. Regression coverage opens
  all three categories with Guides off, views full examples and returns to a
  ready shutter, in portrait and landscape with doubled text size. The capture
  overlay test still verifies that tapping guidance does not change metering.
- Physical iPhone regression passed: all three galleries expose thumbnails with
  Guides off; each opens its full example. Returning leaves the shutter and
  native preview ready with unchanged attachment count. The test restores the
  user's Guides setting. Rebuilt normal `lib/main.dart` for device handoff as
  local build 17; TestFlight remains 1.0.1 (13).

## Lifetime visible watermark removal — 1.0.1 (18)

- The existing Lifetime watermark unlock now automatically removes the visible
  Dali Cam signature from new photos. Capture recipes and edit/filter rendering
  read the effective entitlement-aware setting, including existing owners,
  purchase completion and restored purchases. No second purchase is required.
- Settings > Photos shows visible watermark status and links locked users to
  the existing purchase dialog. The dialog lists visible removal alongside
  hidden pixel/metadata watermark creation and the offline photographer profile.
  About reflects effective removal. The earlier five-version-tap removal remains
  supported independently; paid access does not write a permanent bypass flag.
- 110 Flutter tests passed; analyzer reports no issues. New tests simulate
  purchase/restore entitlement updates, verify the captured recipe excludes the
  visible signature while retaining hidden watermark access, check existing
  owners on startup, incomplete purchase behavior and the Settings purchase flow.
  These checks do not execute a live store transaction. Previously saved images
  with a baked-in signature are not retroactively modified.
- Build 18 is a local device build. TestFlight remains 1.0.1 (13); coordinate
  store product benefit copy with the release of this updated app.

## Free watermark activation — 1.0.1 (19)

- Replaces the Lifetime purchase with Settings > Photos > Watermark features >
  Enable. Activation is free, offline and saved on this device. It removes the
  visible signature from new photos and enables hidden watermark creation and
  the offline watermark profile. Existing enabled/paid unlocks are retained by
  reusing their saved activation key. The five-version-tap visible removal is
  unchanged.
- Removes purchase/restore/payment controls, product pricing and the in-app
  purchase SDK dependency. No store connection or payment is used by this flow.
  This change does not modify live store product listings for older app builds.
- 110 Flutter tests passed; analyzer reports no issues. Tests cover persisted
  free activation, previous paid unlock migration, capture recipes, disabled
  state, Settings activation and existing version-tap removal.
- Build 19 is local to the connected phone; TestFlight remains 1.0.1 (13).
- Physical iPhone test passed using the real local activation service: Enable
  saves the setting and removes the visible signature, a fresh service instance
  reads it as enabled, and closing Settings leaves shutter/native preview ready
  with unchanged attachment count. The test restores the prior activation state.
  A fresh normal `lib/main.dart` build replaces the integration app for handoff.

## Double-tap photo full screen — 1.0.1 (20)

- Double-tapping the photo in review toggles a full-screen photo view and back.
  Full screen hides review controls, thumbnails and editing panels, uses the
  full viewport and requests immersive system UI. The same photo, comparison
  selection and pinch transform stay mounted. Pinch zoom and photo swipes remain
  supported; double-tap no longer triggers a three-times zoom or edit loading.
- Back exits full screen before leaving review. Leaving review and disposing the
  screen restore system UI; the next review starts with controls visible. Live
  preview stays mounted beneath review with its own safe-area layout. Adds an
  accessible Enter/Exit full screen action and updates Help's gesture wording.
- 112 Flutter tests passed; static analysis reports no issues. New portrait and
  landscape tests verify repeated toggles, full viewport sizing, restored
  controls, unchanged photo/zoom, Back behavior and return-to-camera reset. The
  zoomed-pan test now uses a real two-pointer pinch gesture.
- Flutter requests immersive mode where supported. Android targets 35/36 have
  system-bar restrictions; app controls still toggle. Build 20 is local to the
  connected phone; TestFlight remains 1.0.1 (13).
- Physical iPhone test passed: three review-return cycles, each with two
  full-screen enter/exit cycles. Review controls hide/restore and the photo
  viewport expands. The same UiKitView remains attached throughout; native
  attachment count stays at one, preview/session remain active, and returns
  take 173–187 ms. Rebuild the normal `lib/main.dart` entry point for handoff.

## Build 20 internal TestFlight readiness — November 30, 2026

- Release `lib/main.dart` build, Xcode archive and App Store Connect export all
  succeeded from source `8e117b6`. Apple server-side package validation reports
  VERIFY SUCCEEDED with no errors. The package is prepared; it is not uploaded.
- Verified Dali Cam, `com.dalifin.camera`, version `1.0.1 (20)`, production team,
  valid signature and no development/debug entitlement. Release AOT excludes
  integration-test markers; the removed purchase SDK is absent from the bundle.
- Regression evidence: 112 Flutter tests, clean analyzer, physical full-screen
  and three review-return cycles with one active native preview attachment.
  Earlier feature checks covered actual free activation/persistence, example
  galleries and live update checks on the connected iPhone.
- Archive: `/tmp/dali-camera-1.0.1-build20.xcarchive`.
- IPA: `/tmp/dali-camera-1.0.1-build20-export/dali_camera.ipa`.
- IPA SHA-256: `2cb3e12743049f8a8f9dd5006e9334debc6a804aa2dccc6b607708828e5ad9ba`.
- App Store Connect still lists internal `1.0.1 (13)`. The existing `cam testing`
  internal group has automatic distribution enabled. An upload will distribute
  the new build after processing/compliance; no new tester group is needed.
  After upload, record export compliance, add What to Test notes, verify VALID
  and IN_BETA_TESTING, then refresh/commit public beta update metadata using
  `python3 tools/publish_beta_updates.py`.
- Suggested What to Test: capture/save and review return; double-tap full screen
  and pinch zoom; Guide > Example photos in all categories; free watermark
  activation and relaunch persistence; TestFlight update-channel recognition.

## Build 20 upload — November 30, 2026

- Uploaded the validated `1.0.1 (20)` IPA successfully. Apple reports UPLOAD
  SUCCEEDED with no errors; delivery ID `e4b65a6a-6bc1-44f8-ac5b-25875cf86da2`.
  IPA SHA-256 matches the validated package above.
- Apple's upload-file records show COMPLETE for the IPA and supporting assets,
  with no errors or warnings. Upload processing is pending; internal availability
  has not yet been confirmed. Export compliance, test notes and public beta
  update metadata will be finalized once the processed build is accessible.

## Production App Review draft — 1.0.1 (20), November 30, 2026

- Apple completed processing build 20. Confirmed VALID, no non-exempt encryption,
  English What to Test saved, and IN_BETA_TESTING. Verified the existing automatic
  `cam testing` group includes build 20. Refreshed public beta update metadata to
  internal `1.0.1 (20)`; the external beta remains `1.0.0 (11)`.
- Created the iOS `1.0.1` production version and selected build 20. Release type
  is MANUAL, so an eventual approval will not automatically publish the update.
  Version ID: `26523d17-d9b5-40a8-8be9-766aaf5cc54a`.
- Saved the updated English description and What's New. Description covers the
  direct example gallery, double-tap full screen and free local watermark
  activation. Removed the older marketing claim of manual exposure control;
  the wording now describes focus/depth/exposure controls and exposure
  compensation. Keywords, support and marketing links remain established values.
- Preserved review contact information and no-demo-account requirement. Replaced
  review notes with exact steps for capture/save, full-screen review, examples
  with Guides off, free watermark activation, updates and editing. Notes explain
  on-device processing, optional microphone/location permissions, no login or
  payment, and physical-device capture requirements.
- All inherited media are COMPLETE with no errors: four iPhone screenshots,
  one iPad screenshot, and the 30-second iPhone app preview. Existing age rating
  is 4+, with no advertising, public UGC/chat or unrestricted web browsing.
  The public privacy-policy and support URLs return HTTP 200. The current store
  label states Data Not Collected; photo content and location stay on device,
  and production update checks use Apple's public listing. No live IAP records
  exist for this app. No store pricing or privacy declarations were changed.
- Created draft review submission `f839e6ba-3577-493a-bcbc-107c75da38c5` and added
  the production version successfully. Both version and submission item are
  READY_FOR_REVIEW. Final read-back confirms submittedDate is null: the
  submission has NOT been sent to Apple. The live production app remains 1.0.0.
- The final remaining action is Submit for Review on the prepared draft.

### What's New saved to the production draft

- Double-tap photos to enter full screen and double-tap again to restore the
  controls. Pinch-to-zoom remains available.
- Open Guide > Example photos for Portrait, Landscape, and Food thumbnails,
  even with Guides off.
- Enable watermark features for free: remove the visible signature from new
  photos, create hidden watermarks, and use an offline photographer profile.
- Check for updates from Settings.
- Improved capture recovery, shutter readiness, and returns from photo review
  to the camera.

## Build 21 portrait orientation fix — December 17, 2026

- Invisible pixel watermarking preserves the captured UIImage orientation instead
  of resetting sensor pixels to upright. Portrait photos and mirrored selfies
  retain their display orientation through JPEG encoding, review, save and share.
- Regression harness `tools/TestHiddenWatermarkOrientation.swift` passed for all
  eight UIImage/JPEG orientations, displayed dimensions and watermark detection.
  The corrected normal app was built, installed and launched on the connected
  iPhone 13 Pro; physical portrait capture confirmation remains user validation.
- Release `lib/main.dart` build, archive and App Store Connect export succeeded.
  Verified Dali Cam, `com.dalifin.camera`, `1.0.1 (21)`, valid distribution signing
  and no development/debug entitlement. Apple reports VERIFY SUCCEEDED and
  UPLOAD SUCCEEDED with no errors.
- Delivery ID: `296cbe15-0e7c-4eb5-9b6f-40905d24458b`.
- Archive: `/tmp/dali-camera-1.0.1-build21.xcarchive`.
- IPA: `/tmp/dali-camera-1.0.1-build21-export/dali_camera.ipa`.
- IPA SHA-256: `0ceb8bdce1169ab070b64bbe52a0b58b468a8ece1a28397ee38883c0a4ce6238`.
- Apple processing is VALID and internal TestFlight is IN_BETA_TESTING. Verified
  the existing automatic `cam testing` group includes build 21. Saved English
  What to Test notes and the no-non-exempt-encryption declaration. Refreshed
  public beta metadata to internal `1.0.1 (21)`; external remains `1.0.0 (11)`.

## Build 21 external TestFlight submission — December 17, 2026

- Submitted `1.0.1 (21)` for Apple beta review. Apple confirms
  `WAITING_FOR_REVIEW` / `WAITING_FOR_BETA_REVIEW`. Submission ID:
  `296cbe15-0e7c-4eb5-9b6f-40905d24458b`.
- Assigned build 21 to the existing `dali cam external` group with enrolled
  testers (group `b158f158-17a3-40b0-b29e-d74caf5283b9`). Automatic tester
  notification is enabled. Added reviewer instructions for free watermark
  activation and portrait/landscape/selfie capture; retained review contacts.
- External availability is awaiting Apple approval. Public beta metadata remains
  internal build 21 / external build 11 until Apple enables external testing.
  Refresh with `python3 tools/publish_beta_updates.py` after availability changes.

## Build 21 internal tester access correction — December 17, 2026

- Confirmed both requested Apple Accounts already have App Store Connect access
  to Dali Cam. Added the account previously enrolled only as an external tester
  to the existing internal `cam testing` group. Verified both requested accounts
  are members and that the group includes build 21. The earlier internal tester
  invitation remains unaccepted for the other account.
- Inspected TestFlight on the connected iPhone 13 Pro: before the membership
  correction it showed `1.0.0 (11)`; afterward it shows `1.0.1 (21)` with Update.
  Left the update available for the user to install through TestFlight.
- Refreshed beta metadata after the tester availability correction. Build 21
  remains internal; external beta review is still pending.

## Build 22 internal TestFlight release — December 20, 2026

- Source `0113ffd` contains the voice lifecycle and capture recovery changes,
  reversible photo output settings, and metadata preservation fixes.
- The iPhone 13 Pro hardware run passed four voice starts with rapid toggles
  and eight front/rear watermark mode capture cases. The user confirmed
  spoken voice control, upright photos in both landscape directions, and manual
  capture with microphone permission denied. Flutter reported 120 passing app
  tests and a clean analyzer. GitHub Actions shared and Android build jobs
  passed on the source commit (run 50643575858). Physical Android testing is
  pending.
- Built a fresh normal Release archive and verified App Store distribution
  signature, bundle identity, version 1.0.1 (22), and absence of test markers.
  Apple validated and accepted the upload with no errors.
- Archive `/tmp/dali-reliability-22-20261220.xcarchive`. IPA
  `/tmp/dali-reliability-22-20261220-export/dali_camera.ipa`.
- IPA SHA-256 `401b081fae8f07c028ef0a99efe9a57b5f593c555d32c079659173f8e7abe79a`.
  Delivery ID `29c6c315-12d0-4e95-9801-9b3dcdb473e7`.
- Build 22 is VALID and IN_BETA_TESTING in the existing internal
  `cam testing` group (three testers). Saved English What to Test and the
  export compliance declaration. External state is READY_FOR_BETA_SUBMISSION.
  Build 21 has cleared external review and is externally available.
- Refreshed the beta update manifest to internal 1.0.1 (22) and external
  1.0.1 (21).

## Build 27 internal TestFlight release — December 20, 2026

- Source `ad7a362` includes the unified compact camera layout, independent Coach toggle, Ideas, Style, guided shots and reference comparison.
- All 139 Flutter app tests passed, analysis was clean, and the physical iPhone guided-shot regression passed. GitHub Actions shared and Android build jobs passed (run 50651907344). The iOS simulator bridge still times out at the Photos library call; physical Android QA and the remaining iPhone photo recovery and orientation matrix are pending.
- Fresh Release archive `/tmp/dali27-readiness-release.xcarchive`, IPA `/tmp/dali27-readiness-export/dali_camera.ipa`. Apple validated and accepted the upload with no errors.
- IPA SHA-256 `4fd3bd9bb8d0ad624dd335aff27a047b578d51fe456b4e19789c0ec29c205974`. Delivery UUID `a4ab5c16-59bf-48d8-8dca-c044278c9eca`.
- Build 27 is VALID and IN_BETA_TESTING in the existing internal `cam testing` group. English What to Test and the existing export compliance declaration are saved. External state is READY_FOR_BETA_SUBMISSION. External testers continue to receive build 21.
- Public beta metadata refreshed to internal 1.0.1 (27) and external 1.0.1 (21).

## Production App Review submission — 1.0.1 (27), December 20, 2026

- Replaced build 20 in the existing iOS 1.0.1 version (`26523d17-d9b5-40a8-8be9-766aaf5cc54a`) with validated build 27.
- Updated the English listing, What's New and reviewer instructions for Coach, Ideas, Style, guided shots and the new Photos defaults.
- Submitted the existing review submission `f839e6ba-3577-493a-bcbc-107c75da38c5` at 2026-12-20 21:53:58 UTC. App Store Connect returned WAITING_FOR_REVIEW. Manual release remains selected.
- Internal TestFlight remains build 27. External TestFlight remains build 21. Production 1.0.0 is live until the new version is approved and released.
