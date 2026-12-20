# Dali Cam product implementation plan

December 20, 2026 · Proposed roadmap for the Flutter app on iOS and Android

**Product promise** — Help someone who is taking a photo of a friend see one useful adjustment, make it, and take a better picture. The shutter must work throughout. Start with portraits because a clear framing problem is easy to demonstrate and evaluate. Keep the other shooting situations available.

**First demonstration** — Open the camera with a friend too close to the edge. See “Move the camera slightly right” with a matching arrow. Reframe, see “Framing looks good,” and take the photo. Review it, then return directly to the camera. Repeat with Coach off. Neither path requires opening a menu to take the picture.

## Delivery sequence

Estimates are engineering days for one developer familiar with the code, including focused tests. They exclude tester recruitment, Apple review and new model development. Use the milestones to decide what ships together. The version labels are proposals, not reserved build numbers.

| Milestone | Work | Estimate | Depends on | Decision to advance |
|---|---|---:|---|---|
| 1.0.x · Reliable capture | A1–A3 | 5–8 days | Current app | Capture and recovery checks pass on both platforms |
| 1.1 · First useful cue | B1–B3 | 7–11 days | A1 baseline, A2 failure handling | New users can improve framing without slowing ordinary shots |
| 1.1 · Simpler controls | C1–C2 | 4–6 days | B prototype tested | Users can find examples, turn coaching off and recover their settings |
| 1.2 · Try this shot | D1–D2 | 8–12 days | B and C validated | People can use a reference to produce a photo they prefer |
| Later · Personalization | Discovery only | Re-estimate after pilot | Evidence of repeated use | Identify a recurring problem worth adapting to |

**First delivery boundary** — Ship A independently. Prototype B behind a local rollout setting. Test it before changing the rest of the controls. Defer new filters, more manual controls, cloud services, numeric photo scores and a full pose-matching model.

## Implementation progress

### December 20, 2026 · First reliability pass

Source for the device regression was the working tree based on commit 0e1a1fd, with the voice lifecycle fix and the first A1/A2 changes. The attached iPhone 13 Pro was running iOS 27.2.1 with TestFlight 1.0.1 (21) before the profile test. The candidate uses 1.0.1 (22).

- Camera readiness is independent of voice authorization. Audio teardown failure no longer prevents camera shutdown. Voice and live analysis notices cannot replace an unsaved photo warning. Voice errors offer Retry and Off in the viewfinder. The app hides stale coaching overlays while analysis is unavailable.
- Capture, save, camera startup and other controller errors use readable messages. Developer logs retain the underlying error. The existing recovery and retry flow remains available.
- The review return harness can run 20 cycles and reports elapsed time and native preview state. The phone regression also records capture-to-save time.

| Check | Result |
|---|---|
| Flutter app tests | 118 passed, including capture readiness during pending voice authorization, audio teardown failure, and isolation of unsaved photo warnings |
| Shared core tests | 40 passed |
| Native speech lifecycle harness | Passed permission callback, interruption, restart, stale callback and activation retry scenarios using simulated recognition |
| Native watermark orientation harness | Passed all eight image/JPEG orientations |
| iPhone profile preview readiness | 570 ms from widget startup, one sample |
| iPhone profile library review return | 20/20 passed, median 184 ms, slowest 191 ms. Native preview active throughout with one attachment |

After the device regression, rebuilt the normal Flutter entry point in profile mode with the dedicated iPhone development provisioning profile. Installed and launched 1.0.1 (22) under the existing Dali Cam Test profile display name. Final Flutter analysis passed. TestFlight availability is unchanged.

The timing sample measures initialization within the test rather than process cold launch time. The review loop uses existing library photos. The full physical capture, spoken-command, permission denial, orientation matrix, ten cold launches and Android runs remain open. The A3 settings migration and the coaching pilot are pending. These results are an initial candidate checkpoint and do not establish release readiness.

### December 20, 2026 · Photo output and physical voice validation

- New installations start with visible and hidden watermarks, capture debug metadata, and location off. Watermark tools remain free, and activation leaves the user's current mark choices unchanged. All four output options are in Photos settings, including a reversible visible signature switch. Upgraded installations retain their existing effective settings and receive a dismissible review prompt. Location authorization is requested when the user explicitly enables location.
- The physical JPEG test revealed that ImageIO drops a long Dali identity written to EXIF ImageUniqueID and pixel watermark encoding drops camera exposure metadata. iOS now stores the metadata identity in a versioned EXIF UserComment separate from optional diagnostic data, and retains the original camera properties when embedding pixels. Metadata removal explicitly clears the identity. Android reads this format and restores camera fields after pixel watermark encoding. The Android native changes still need to be compiled and tested.

| Check | Result |
|---|---|
| Flutter app tests | 120 passed, including new install, mode selection, legacy migration, reversible signature and settings review |
| Flutter analysis | Passed |
| [Native metadata harness](../tools/TestPhotoMetadataWatermark.swift) | Passed metadata identity and independent diagnostics through capture, processing and removal |
| Native watermark orientation harness | Passed all eight image orientations |
| [iPhone voice hardware test](../apps/dali_camera/integration_test/voice_shutter_device_test.dart) | Four successful on-device audio starts, overlapping enable/disable, camera restart, and manual capture passed |
| [iPhone JPEG output test](../apps/dali_camera/integration_test/photo_location_test.dart) | Eight cases passed across front/rear cameras and Off, Metadata, Pixels and Both. Originals and processed outputs retained portrait aspect ratio and ordinary camera EXIF, with no GPS or diagnostics. Metadata removal preserved the pixel setting. |

The physical captures were private test photos discarded after validation. The synthetic processing test also passed its metadata and GPS preservation checks. The normal profile app was rebuilt from the updated source, signed with the dedicated iPhone development profile, installed and launched as Dali Cam Test 1.0.1 (22). Physical spoken-command recognition, permission denial and both landscape directions remain open, along with the Android compile and device run. The pending checks prevent treating the reliability milestone as fully validated. TestFlight remains at build 21.

### December 20, 2026 · Internal reliability beta

The iPhone user confirmed spoken voice commands, upright landscape captures in both directions, and regular shutter use with Microphone permission denied. Source 0113ffd passed the shared and Android compilation jobs in GitHub Actions run 50643575858. A fresh distribution build passed Apple's validation and is now available as internal TestFlight 1.0.1 (22). External TestFlight is 1.0.1 (21). See the [release record](release_1.0.0.md).

The physical Android device run, ten cold launches per device, and physical Photos permission-denial recovery remain open. The initial compact Coach prototype can proceed as a separate change for a local pilot.

### December 20, 2026 · Compact Coach pilot

Development build 1.0.1 (23) adds an opt-in **Compact Coach preview** under Settings > Coach. The existing Guide view is the default during the pilot. Turn on the preview, select Portrait or Person + Scene, then frame a person. Coach displays a single stable cue with a matching direction when available. Tap the cue for details. Ideas remains accessible even with Coach off. Other shooting situations retain the existing guidance presentation.

The compact presentation uses the coaching engine's prioritized issues and a 400 ms stability interval for corrections, a 700 ms ready interval and a brief ready acknowledgment. Stale or lost subject evidence, orientation and configuration changes, review, capture and camera controls clear the cue. A mirrored front-camera edge correction uses neutral reframing language. The Coach on/off choice is retained separately from reference selection and the temporary details sheet. Optional capture diagnostics record the actual compact cue at the shutter.

| Check | Result |
|---|---|
| App tests | 126 passed, including six new compact Coach tests |
| Flutter analysis | Passed |
| iPhone 13 Pro [device check](../apps/dali_camera/integration_test/compact_coach_device_test.dart) | Passed enabling the pilot, disabling Coach, opening and closing Ideas, and returning to a usable shutter. Native preview remained active with one attachment |
| User experience pilot | Pending real portrait trials and photo preferences |

Build 23 is a development preview. Build 22 remains the internal reliability beta. The next product decision is based on whether the compact cue helps people frame and capture a preferred photo within the B3 thresholds.

### December 20, 2026 · Style pilot

The first user reported that the compact Coach instructions were clear. Comparative photo preference and candid capture timing remain unmeasured.

Development build 1.0.1 (24) adds a single Style entry when Compact Coach preview is enabled. It shows the current filter and beautifier, offers immediate Off and Auto choices for each, provides existing preset pickers and detailed adjustments, and can return both effects to Auto together without changing focus, shutter or other capture settings. Turning the compact preview off restores the individual quick buttons for comparison. Ideas and Coach remain independently accessible.

The app suite passed all 129 tests, including Style selection, custom preference persistence, portrait and landscape large-text layouts, and returning to the shutter. The iPhone device check passed with Style and Ideas open/close, unchanged effect preferences when browsing, and a continuously active native preview with one attachment. Build 24 is a separate development pilot and TestFlight remains at build 22.

### December 20, 2026 · Guided shot pilot and product review

Development build 1.0.1 (25) adds Try this shot to Relaxed standing, Weight-shift stance, Seated forward lean, and Foreground trail to peak. The gallery prioritizes these four supported references, and browsing individual photos never starts a new guide. The photographer can enlarge the pinned reference while the shutter remains usable, follow manual Next or Skip steps, and exit without changing the previous camera mode or Style choices. A guided single capture opens ordinary review with an optional reference comparison and Try again or Done.

The product review examined the four actual reference assets. All use vertical composition. The initial generic steps omitted the amount of space needed around the person, the path and peak placement in the landscape example, and the reference orientation. The reviewed steps now specify camera height and orientation, subject placement, crop, and foreground placement. The enlarged reference also offers a lighting tip in its detail view.

For the three portrait examples, live guidance checks the detected person's height and horizontal placement against broad reference-specific ranges when a reliable single-person detection and portrait orientation are available. It prioritizes urgent framing corrections and only shows reference-specific proportion adjustments at the framing step, so posing remains manual. Landscape guidance gives a horizon correction when reliable horizon evidence exists. Comparison feedback describes the measured observation at capture time and omits it when evidence is unavailable. The comparison is useful for deliberate practice, with actual photo preference still to be measured.

The studio portrait examples and sunset landscape make the composition easy to understand, but their lighting and surroundings may be difficult to reproduce in an everyday setting. For the pilot, ask the photographer to take a normal photo and a guided photo of the same person or scene, then compare them without knowing which was coached. Record whether the framing is preferred, whether the reference is visible enough while composing, and whether advancing instructions delays the shutter. Keep the B3 and D2 targets provisional until real participants have completed that exercise.

Verification: all 137 app tests and final analysis passed. Two physical iPhone guided-shot navigation checks passed, including switching between portrait and landscape references, manual progress and exit, and a continuously active native preview with one attachment. The final additional physical check for enlarging the reference lost the Flutter driver connection and was stopped after its expected timeout; the same enlargement and capture-availability behavior passed widget tests in both screen orientations. The normal development build 25 was rebuilt, installed and launched. The interrupted test left Compact Coach preview and Voice shutter off; the user was informed. The device test now clones preferences into an isolated in-memory store to prevent this issue on future runs. TestFlight remains at build 22.

### December 20, 2026 · Pre-evaluation candidate, development build 26

Fresh installs open the camera directly with the compact layout and Coach enabled. Existing installs keep their layout, including any explicit Coach Off choice. When the camera is ready, a dismissible tip opens Ideas or lets someone using the classic layout switch to compact controls. Live cues, recovery messages, guided steps and manual controls take priority. Dismissing the tip or opening Ideas retires it across launches. The optional tutorial remains under Help and describes both layouts.

| Engineering check | Build 26 evidence |
|---|---|
| First launch, upgrades and regression | 140 Flutter app tests and 40 shared-core tests passed. Both analyzers passed. |
| Guided-shot navigation on iPhone 13 Pro | Portrait and landscape references, enlarged preview, manual progression, exit, Style and Ideas all passed. The native preview remained active with one attachment. |
| iPhone process cold launch | 10 fresh profile processes with permissions previously granted. From the Mac launch command to retrieval of the phone's ready signal, median 760 ms and slowest 886 ms. This upper bound includes device communication and polling. From Dart startup to a rendered frame with a usable shutter and active native preview, median 185 ms and slowest 211 ms. |
| iPhone library review return | 20/20 passed. Median 12.5 ms, slowest 24 ms from tapping Back to observing an available shutter and the same active native preview. |
| Native regressions | Speech lifecycle, all eight watermark orientations and metadata preservation harnesses passed on the iOS simulator. |

The [iOS timing probe](../apps/dali_camera/integration_test/cold_launch_probe.dart) runs the ordinary app UI and writes its elapsed time to a temporary file named for the new process when both readiness conditions hold. The cold-launch sample used the existing phone's saved layout. Fresh-install defaults were checked separately in Flutter tests.

Remaining device QA includes Android startup, capture/save timing, review return and JPEG output on a physical midrange Android phone, plus the full iPhone Photos-denial recovery journey and end-to-end orientation/output matrix. User evaluation covers B3, C2 discoverability and D2 photo preference after technical verification. Catalog expansion and personalization depend on those results.

### December 20, 2026 · One camera layout, development build 27

Compact is the camera layout for every installation, including upgrades from the classic layout. Coach keeps its saved On/Off state. Ideas opens the reference gallery, Style contains filter and beautifier choices, and Guides opens the situation-specific reference controls. The layout switch has been removed from Settings. For the user evaluation, compare Coach on and off within this layout.

## A. Make capture dependable

### A1 · Establish a baseline and reproduce failures (1–2 days)

- Use TestFlight 1.0.1 (21) as the iPhone baseline and record the exact Android build. Record the candidate commit, installed build, device, OS and camera for each run. The previously exported build 22 predates the local voice fix. Generate a fresh candidate from the intended source.
- Time launch to **visible preview and usable shutter**, shutter press to confirmed save, and review exit to live preview. Use a physical iPhone 13 Pro and a midrange Android phone. Record 10 cold launches and 20 review returns per device. Report median and slowest run, separating first-time permissions.
- Extend the existing [phone regression](../apps/dali_camera/integration_test/phone_regression_test.dart) and [review return](../apps/dali_camera/integration_test/review_return_test.dart) checks. Preview readiness on iOS comes from the native preview state. A coaching event cannot establish readiness.

### A2 · Isolate optional failures from the camera (2–3 days)

- Finish physical validation of the local [voice shutter changes](../packages/dali_camera_platform/ios/dali_camera_platform/Sources/dali_camera_platform/SpeechShutterService.swift). Exercise permission denial, an interruption, lock/unlock, rapid toggles, review return and a spoken command. Check for duplicate shots, stale microphone activity and failed retries. Run the [native lifecycle harness](../tools/TestSpeechShutterLifecycle.swift) and [Flutter voice tests](../apps/dali_camera/test/voice_shutter_test.dart).
- In [CameraController](../apps/dali_camera/lib/camera_controller.dart) and [the camera screen](../apps/dali_camera/lib/main.dart), separate blocking camera errors, unsaved photo warnings and temporary feature messages. Give each a recovery action. Clear temporary messages on recovery. Keep raw errors in developer logs. A failed optional feature must leave the shutter and preview usable.
- Run [orientation checks](../tools/TestHiddenWatermarkOrientation.swift) and photograph an asymmetric target with text. Cover front and rear cameras, portrait and both landscapes, with pixel watermarking on and off. Compare preview, review, saved photo and shared copy for rotation and expected mirroring. Exercise a processed photo as well as an original.

**Pass** — No rotated output, lost originals, duplicate voice captures, stuck preview or stack trace on screen. With Photos permission denied, retain the original across relaunch and verify retry, share and explicit discard. Hold release on any failure.

### A3 · Make saved output predictable (2–3 days)

- Default new installations to no visible signature, no hidden watermark and no capture diagnostics. Keep watermark creation free. Separate activation of watermark tools from choosing a mark. Explain the effects of Pixels, Metadata and Both before enabling them. Ask for location when the user chooses geotagging.
- Replace the one-way removal flow with reversible choices in [photo settings](../apps/dali_camera/lib/app_settings.dart). Update controller initialization, preference loading, capture recipes, export and Help together. Preserve explicit prior choices, including removal. When an old default is indistinguishable from a choice, offer a one-time review of the existing settings. Never rewrite older photos or pending recovery recipes.
- Inspect new JPEGs on both platforms for signature, diagnostic comment, identifier and GPS. Check a fresh install, upgrade, relaunch, edit and share. Update [watermark](../apps/dali_camera/integration_test/free_watermark_test.dart) and [location](../apps/dali_camera/integration_test/photo_location_test.dart) coverage. Preserve ordinary camera EXIF when diagnostics are off.

## B. Put one useful cue in the viewfinder

### B1 · Define what the user sees (2–3 days)

Keep the existing [coaching engine](../packages/dali_camera_core/lib/src/coaching_engine.dart) and [situation logic](../packages/dali_camera_core/lib/src/situations.dart). Add a small presentation model that selects one instruction and its direction from the same advice object. Today coaching can run while the overlay is hidden, and the detailed visual and text can draw from different advice. Separate the saved Coach preference, the temporary details panel and the selected creative guide.

| Condition, highest priority first | Viewfinder behavior |
|---|---|
| Camera unavailable or unsaved photo needs action | Show the recovery action and suppress coaching |
| Review, controls sheet, countdown, burst, app inactive or Coach off | Hide cues and cancel pending announcements |
| New lens, changed orientation, stale frame or insufficient evidence | Clear previous cue immediately and wait for a valid frame |
| Actionable framing problem | Show one short instruction identifying who moves, plus a direction when known |
| Active reference with no urgent framing problem | Show the current creative step with Skip or Next |
| Stable framing with adequate evidence | Briefly acknowledge the correction, then fade |

Start by requiring a new correction to persist for 400 ms and a ready state for 700 ms. Tune with recorded frame sequences after accounting for existing engine smoothing. Bypass delays for invalid frames and camera changes. Never give a positive verdict from missing detections. Test alternating advice, a lost subject, front-camera mirroring and rotation during a correction.

### B2 · Build the compact Coach view (3–5 days)

- Open directly to the camera. Show compact coaching by default on a fresh install. Give returning users a dismissible introduction and remember an explicit Off choice across launches. Keep the [full tutorial](../apps/dali_camera/lib/camera_tutorial.dart) in Help.
- Reuse [directional visuals](../apps/dali_camera/lib/coaching_overlay.dart). Place a short cue above the shutter outside the main subject area. Keep tap-to-focus and shutter touches available. Tap the cue for the reason and examples. Closing details returns to compact coaching. Turning Coach off hides all advice.
- Use text and shape alongside color. Announce a changed action once with VoiceOver or TalkBack. Respect reduced motion and large text. Check small screens and both landscape directions. Keep the preview mounted while panels change.

### B3 · Test the first shot before expanding (2–3 days)

Recruit eight people who have not used Dali Cam. Give four the compact layout with Coach on first and four the same layout with Coach off first. Use comparable portrait scenes, alternate the scenes between conditions and give no coaching about the UI. Ask everyone to take one posed portrait and one quick candid, then disable coaching and take another shot.

| Question | Proposed pilot threshold |
|---|---|
| Does the cue make sense? | At least 6 of 8 correct the planted framing issue within 10 seconds of a usable preview without help |
| Is the photo better? | At least 6 of 8 prefer their coached portrait in a randomized, unlabeled side-by-side comparison with matching effects |
| Does coaching get in the way? | Median time to the candid shot grows by at most 0.5 seconds, with no missed shot caused by an overlay |
| Can users control it? | At least 7 of 8 disable Coach unaided and find it still off after relaunch |

Use the pilot to identify problems, not to claim population-wide improvement. If cues are misunderstood, revise wording and direction first. If people follow the cue but dislike the result, revisit the rule. If speed suffers, reduce visual interruption before adding more features. Keep observations local and use participant-approved photos only.

## C. Simplify controls without slowing capture

### C1 · Consolidate the live controls (3–4 days)

| Entry point | First tap | Preserve |
|---|---|---|
| Coach | Toggle live help | Tap the cue for details. Closing details keeps Coach on |
| Ideas | Browse example photos by situation | Browsing never starts a guide or changes the scene |
| Style | Show active filter and beautifier with explicit Off and Auto choices | Existing custom settings and an obvious way to restore defaults |

Keep the shutter, latest photo, lens switch and current situation directly accessible. Retain manual tools and Settings. Prototype the layout in [main.dart](../apps/dali_camera/lib/main.dart) and [camera header](../apps/dali_camera/lib/camera_header.dart). Test the extra tap for frequent style users against today's quick toggles before removing shortcuts.

### C2 · Replace upfront instruction with timely help (1–2 days)

Show one dismissible hint when a relevant control first becomes useful. Never stack hints over an active cue. Update Help, tutorial text and accessibility labels to match the final controls. Verify that at least 7 of 8 new users can open Ideas, return to capture and turn an effect off without help. Run existing shooting-mode, example-gallery and review tests.

## D. Pilot “Try this shot”

### D1 · Build one complete guided journey (5–7 days)

Start with three portrait examples and one landscape composition from the existing [gallery](../apps/dali_camera/lib/example_photos.dart). Add **Try this shot** to [reference details](../apps/dali_camera/lib/reference_details.dart). Pin the chosen reference, explain any situation change, then guide the camera position, subject placement and framing one step at a time. Use an outline only when geometry is reliable. Use manual Next for creative judgments the app cannot measure.

Keep the shutter available at every step. Allow Skip and Exit. Restore prior settings on exit. Never enable a watermark or change styling as a side effect. If tracking fails, show the reference and let the photographer proceed manually.

### D2 · Close the loop in review (3–5 days)

Offer an optional reference-versus-result view distinct from the existing edit comparison. Show one observation grounded in capture-time evidence and one suggestion for another attempt. Omit feedback when evidence is missing. Keep this context in the current session, independent of diagnostic EXIF. Provide **Try again** and **Done**. Preserve normal save, share, zoom and return behavior.

**Pass** — At least 6 of 8 pilot users complete a guided photo without help and prefer it to their first attempt. Check results separately for portraits and landscapes. Expand the catalog only where users benefit. If users repeatedly choose the same guides, test local favorites and recent guides before building a recommendation system.

## Release and measurement

- For each candidate, record source revision, build number, device matrix, observed failures and pilot results. Run Flutter analysis and tests in the app and shared core, then the affected native and physical checks. Follow [device and distribution instructions](../AGENTS.md).
- Compare against A1 on the same devices. Aim for median preview readiness under 1.5 seconds and median review return under 300 ms. Investigate a slowdown greater than 10% even when the target is met. Keep startup, recovery and shutter checks independent of coaching.
- Begin with internal testers. Keep Coach On and Off available throughout the pilot. If the new view blocks capture or repeatedly gives the wrong direction, revert the presentation while retaining reliability fixes. Refresh beta metadata only after the build is available to the relevant audience.
- Treat 99.9% successful saves and crash-free sessions as longer-term goals. Small pilots cannot establish these rates. Count confirmed saves separately from recovered photos, and document the denominator and coverage of any reliability report. No new remote analytics are required for the pilot.
