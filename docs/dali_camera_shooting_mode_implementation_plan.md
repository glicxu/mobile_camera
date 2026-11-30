# Dali Camera Dual-Purpose Shooting Mode Implementation Plan

Date: October 23, 2026

Status: Implementation in progress for the approved dual-purpose Situation design

Related decision: [Dali Camera Photographic Situations](dali_camera_photographic_situations.md#approved-dual-purpose-mode-behavior)

## Goal

Turn Situation into an understandable shooting recipe that coordinates:

- live coaching and creative guidance;
- automatic filter and beautifier recommendations;
- optional background blur and focus behavior; and
- safe, device-supported capture priorities such as motion priority for Action.

The mode must never hide or silently discard a deliberate user choice. The interface must say what the selected mode is doing, and unsupported native behavior must fall back safely.

## Implementation progress

Release A is implemented in the current working tree:

- one shared, tested recipe table now drives the existing Auto Filter mapping;
- the controller tracks mode-default and user-override sources;
- **Use mode defaults** applies the selected filter, beautifier, blur, focus reset, and EV reset recipe;
- later Filter, Beautifier, Blur, Focus, and EV choices remain authoritative until the user restores mode defaults;
- the Situation popup now shows names, recipe descriptions, effective settings, and an accessible reset action;
- captured debug metadata records the effective recipe and setting sources; and
- Tutorial and Help explain the dual-purpose model and the EV-only Exposure control.

Phases 5 and 6 are now implemented in the current working tree and await matched physical-device acceptance:

- Flutter sends a generation-tagged, structured focus/capture-priority request to both native platforms;
- Portrait, Group, Person + Scene, and Action use a detected face, group region, or subject point when one is available;
- Food and Close-up use one-shot autofocus at a detected salient object, person, face, or center fallback;
- Landscape requests infinity focus only when the native camera exposes a reliable manual-focus capability;
- tap-to-focus invalidates pending mode results and remains authoritative until **Use mode defaults**;
- both platforms return requested versus applied behavior plus a fallback reason; and
- the visible summary and capture debug metadata report the effective native focus and capture-priority result.

Action now uses bounded automatic exposure when the active camera supports at least 60 fps and the current metering is not low-light: iOS constrains the active automatic frame duration and requests speed-prioritized photo processing; Android selects a supported high-frame-rate AE range and fast processing. Automatic exposure remains enabled. Low light and unsupported cameras restore standard automatic exposure and report that fallback. Portrait and Detail select higher-quality native processing where supported. These policies must not be treated as release-approved until the Phase 7 physical matrix validates sharpness, noise, preview stability, and capture latency.

## Current implementation compared with the approved design

### Shared behavior and interface

| Area | Already implemented | Missing or incomplete |
| --- | --- | --- |
| Situation choices | Auto, Portrait, Group, Person + Scene, Landscape, Action, Close-up, and Food are present in the shared Flutter UI. | None for the approved list. |
| Selector | Compact header popup with an icon for each situation and accessible names/tooltips. | The popup is visually icon-only. It does not explain that a situation is a shooting recipe or summarize its active behavior. |
| Manual selection | A manual situation remains active until Auto is selected. Changing situations resets stale guidance and situation trackers. | The selection is session-only and has no explicit recipe-application state. |
| Auto detection | Stable multi-frame classification resolves Portrait, Group, Person + Scene, Landscape, Action, and Close-up. | Food is manual-only. This is acceptable initially but must be disclosed; food detection can be considered later. |
| Coaching | Situation-specific advice, people overlays, landscape instruments, and contextual Guide packages are implemented. | Mode-recipe disclosure must remain visible even if coaching is turned off. |
| Capture metadata | Selected and resolved situations, filter/beautifier selections, and the final capture recipe are recorded in optional on-device debug metadata. | Add the resolved shooting-recipe ID, effective defaults, overrides, fallbacks, and native capability result. |

### Effects and camera behavior

| Mode | Current behavior | Gap from approved recipe |
| --- | --- | --- |
| Auto | Stable detected situation drives coaching and any enabled Auto effects. | No single resolved recipe object or visible summary. Native capture behavior does not adapt by situation. |
| Portrait | Auto Filter resolves to Natural. Auto Beautifier resolves to the shared Portrait treatment, currently Polished by default. | No automatic face-focus strategy or Blur 2 recipe. Beautifier remains Off if disabled. |
| Group | Auto Filter resolves to Natural. Auto Beautifier uses the same Portrait treatment as Portrait. | No distinct gentle group treatment, all-face focus priority, or explicit no-blur rule. |
| Person + Scene | Auto Filter resolves to Natural. Auto Beautifier uses the same Portrait treatment as Portrait. | No distinct gentle treatment, background-aware exposure policy, or Blur 0–1 recipe. |
| Landscape | Auto Filter resolves to Natural. Auto Beautifier resolves to the shared Landscape treatment, currently Vivid by default. Landscape coaching and instruments are present. | No distant-scene focus policy or mode summary. |
| Action | Auto Filter resolves to Vivid. Beautifier resolves to Original. Motion analysis already informs classification and coaching. | No motion-priority automatic exposure, capture-speed priority, explicit subject tracking, or mode-driven burst behavior. |
| Close-up | Auto Filter resolves to Bright. Beautifier resolves to Original. Salient-object analysis supports coaching. | No near-subject focus policy. |
| Food | Manual selection resolves Auto Filter to Fresh and Beautifier to Original. Food coaching and Guide content are present. | No close-focus recipe, visible Fresh explanation, or automatic Food detection. |

### Existing control model

| Control | Already implemented | Missing for mode recipes |
| --- | --- | --- |
| Filter | Auto, named preset, Custom, and Off states are persisted. Auto already resolves by active situation: Natural for people/Landscape, Fresh for Food, Vivid for Action, and Bright for Close-up. | Expose the effective preset in the situation summary and record whether Auto or a user override supplied it. |
| Beautifier | Auto, Custom, and Off are persisted. Auto chooses Portrait treatment for Portrait, Group, and Person + Scene; Landscape treatment for Landscape; Original otherwise. | Per-situation recommendation strength is absent. Group and Person + Scene currently reuse the same Portrait preset as Portrait. |
| Blur | Level 0–5, subject selection, face/center default focus, live preview, and saved-photo processing exist. | Blur is effective only inside the Manual workspace. It has no Auto/mode state and cannot currently apply a Portrait recipe outside Manual. |
| Focus | Tap focus, focus-source tracking, automatic face/center focus for blur, and capability-reporting mode requests are implemented. Face, representative group-region, detected-subject, close-focus, and capability-gated infinity-focus strategies are implemented on both platforms. | Physical acceptance is still required across front/rear cameras and lens changes. |
| Exposure | EV compensation now always keeps shutter speed and ISO automatic. | No capture-priority API for Action. Mode changes must preserve an explicit EV adjustment. |
| Reset | Manual has Reset Auto for focus, depth, and exposure. | No **Use mode defaults** action for the complete situation recipe. |

## Native platform audit

### iOS

Already available:

- continuous autofocus and continuous auto exposure;
- tap focus and exposure metering;
- EV target bias;
- fixed manual exposure API retained internally, though it is no longer exposed by the EV UI;
- live and saved background-depth processing; and
- JPEG photo capture through `AVCapturePhotoOutput`.

Missing:

- a mode-priority command shared with Flutter;
- face, near-subject, and distant-scene focus strategies;
- an evaluated Action path that favors a short exposure while preserving automatic behavior;
- an explicit photo capture-speed/quality policy per recipe; and
- native capability reporting for each requested behavior.

### Android

Already available:

- continuous-picture autofocus and automatic exposure;
- CameraX focus and exposure metering;
- EV compensation;
- Camera2 interop for existing manual controls;
- live and saved background-depth processing; and
- low-latency JPEG capture.

Missing:

- the same shared mode-priority command and capability result as iOS;
- near/far and subject-tracking focus policy;
- a validated short-exposure Action strategy that does not leave automatic exposure locked or disabled; and
- matched capture-speed/quality behavior and fallback reporting.

Action exposure needs a technical spike on both platforms. Neither current backend exposes a portable “minimum automatic shutter speed” control. Do not emulate the feature by silently switching to a fixed exposure. Test platform-supported approaches against motion sharpness, low-light noise, preview stability, and capture latency before enabling them.

## Proposed architecture

### 1. Shared recipe definition

Add an immutable `ShootingModeRecipe` in `packages/dali_camera_core` with at least:

- situation ID and display summary;
- coaching category;
- recommended filter preset;
- recommended beautifier treatment and preset, or none;
- recommended blur level;
- focus strategy: standard, face, all faces, subject, near, or distant;
- capture priority: standard, portrait, detail, or motion;
- optional burst recommendation; and
- safe fallback summary.

Keep the recipe table in shared Dart code so iOS and Android receive identical intent. Native code should implement capabilities, not redefine product policy.

### 2. Effective settings and override sources

Track both the effective value and its source:

- `modeDefault`
- `userOverride`
- `unsupportedFallback`

Reuse the existing Filter and Beautifier Auto/Custom/Off states. Add equivalent source state for blur and focus. EV remains a user control and is never changed by ordinary situation selection.

An explicit Custom or Off choice is an override. A tap-to-focus point is an override. A manually selected blur level is an override. Selecting another situation updates only values still sourced from the mode.

`Use mode defaults` clears the situation-related overrides, reapplies the selected recipe, and resets EV to 0 only after the user explicitly requests the reset.

### 3. Recipe resolution

- A manual situation resolves directly to its recipe.
- Auto resolves only after the classifier's existing stability requirement is met.
- Apply a recipe once per resolved-situation transition, not on every analysis frame.
- Attach a generation token to asynchronous native updates so a stale mode request cannot modify a newer camera session or selection.
- Preserve safe operation when a native capability is absent and expose the fallback in the summary and debug metadata.

### 4. Native API boundary

Extend the platform contract with a structured command rather than adding unrelated booleans. A request should include the configuration ID, focus strategy, capture priority, and any supported recipe hints. The result should report what was applied and which requests fell back.

The contract must not transmit product preset names as native behavior. For example, native code receives `motionPriority`, not `Action`, and shared code remains responsible for Vivid, coaching, and the visible Action summary.

## Implementation phases

### Phase 1 — Shared recipe model and baseline tests

1. Add `ShootingModeRecipe`, focus strategy, capture priority, and setting-source types to `dali_camera_core`.
2. Encode the eight approved recipes in one shared table.
3. Move the existing Auto Filter mapping behind the recipe resolver without changing rendered output.
4. Resolve Beautifier recommendations through the same table while preserving current settings until override policy is enabled.
5. Add unit tests covering every recipe and every Auto classification transition.

Exit criteria:

- Existing captures render identically.
- Every situation has one tested recipe.
- Auto transitions resolve one stable recipe without repeated application.

### Phase 2 — Override-safe controller state

1. Add effective recipe state and per-control source tracking to `CameraController`.
2. Preserve Custom and Off filter/beautifier choices across situation changes.
3. Separate mode-recommended blur from manually overridden blur; remove the current dependency that makes depth effective only inside the Manual workspace.
4. Track automatic versus tapped focus independently from the temporary red focus indicator.
5. Implement `useModeDefaults()` and define exactly which overrides it clears.
6. Extend on-device debug metadata with requested recipe, effective recipe, overrides, and fallbacks.

Exit criteria:

- Changing situations never overwrites a tested user override.
- Mode blur can affect live preview and capture without opening Manual.
- Manual controls show the effective value and its source.
- Reset behavior is deterministic and covered by controller tests.

### Phase 3 — Visible and understandable mode selection

1. Replace the icon-only popup contents with named rows and concise recipe summaries while keeping the compact header button.
2. Show a short confirmation after selection, for example: `Portrait · Pose coaching · Face focus · Polished beauty · Blur 2`.
3. Reflect overrides in the text; never claim an effect is active when it is Off or unsupported.
4. Add **Use mode defaults** to the mode detail surface.
5. Keep Situation available when coaching is disabled.
6. Update Quick Camera Tutorial, Help, accessibility labels, and large-text layouts.

Exit criteria:

- A new user can identify both purposes of Situation without opening Settings.
- VoiceOver reads the mode, effective recipe, overrides, and reset action.
- The selector remains usable in portrait, landscape, and large text.

### Phase 4 — Effect recipes

1. Apply the agreed per-situation Beautifier recommendation instead of sharing one Portrait profile across Portrait, Group, and Person + Scene.
2. Keep Landscape Vivid and Food Fresh as explicit tested defaults.
3. Enable Portrait Blur 2 and Person + Scene Blur 0–1 only when blur is still mode-controlled.
4. Keep Group, Landscape, Action, Close-up, and Food blur off by default.
5. Validate each recipe with matched before/after photos on iPhone and Android.

Exit criteria:

- Effective recipes match the documented table.
- Off and Custom remain authoritative.
- No mode unexpectedly changes a saved photo after an override.
- Portrait and Person + Scene blur preserve subject boundaries on both platforms.

### Phase 5 — Native focus strategies

1. Add the structured platform request and capability result to the Pigeon API.
2. Implement standard and face/subject focus first.
3. Add all-face behavior for Group without pretending that one lens can focus at multiple distances; choose a group region or representative distance.
4. Evaluate near preference for Food/Close-up and distant preference for Landscape only on devices that support a reliable implementation.
5. Preserve tap focus as the highest-priority override until **Use mode defaults** is selected.

Exit criteria:

- Both platforms return an accurate applied/fallback result.
- A mode transition cannot override a later tap.
- Focus behavior does not oscillate during stable framing.

### Phase 6 — Action motion-priority implementation and experiment

1. Measure the current metered shutter time, ISO, capture latency, and subject sharpness in daylight and low light.
2. Prototype the safest native automatic or bounded-auto approach independently on iOS and Android.
3. Compare it with ordinary Auto and a paced burst using matched moving subjects.
4. Reject any approach that silently locks exposure, produces unacceptable noise, destabilizes preview, or causes cross-platform behavior the UI cannot explain.
5. Enable motion priority only for validated devices/capabilities; otherwise show `Standard auto exposure` in the effective recipe.

Exit criteria:

- Action improves motion sharpness in the agreed test scenes.
- Shutter time and ISO remain automatic from the user's perspective.
- Low-light fallback is predictable and disclosed.
- No regression in capture reliability or retained-original recovery.

### Phase 7 — Cross-platform acceptance and rollout

1. Add shared controller, widget, Pigeon bridge, iOS native, and Android native tests.
2. Run matched physical-device scenarios for all eight modes.
3. Verify capture metadata against the visible recipe summary.
4. Verify return-from-review, camera switching, background/foreground, burst, and failed-save recovery with a recipe active.
5. Update App Store screenshots/tutorial copy only after the physical behavior is approved.
6. Roll out the shared recipe/effect work before enabling experimental Action tuning.

## Required test matrix

For every mode, verify:

- manual selection and return to Auto;
- correct coaching and Guide category;
- effective Auto Filter and Beautifier;
- Custom and Off override preservation;
- blur and focus default plus user override;
- EV preservation across ordinary mode changes;
- **Use mode defaults** behavior;
- captured recipe metadata;
- saved-photo result on iOS and Android; and
- honest fallback text when a requested native behavior is unavailable.

Additional Action tests must cover daylight movement, indoor movement, low light, burst, subject tracking, noise, and capture latency. Portrait, Group, and Person + Scene tests must cover one face, multiple faces at different distances, hair boundaries, and background separation.

## Decisions required before Phase 2

1. **Beautifier activation:** Does selecting a manual Portrait or Landscape mode turn on its recommended Beautifier when Beautifier is currently Off, or does Off always remain an override? Recommendation: preserve Off; **Use mode defaults** explicitly enables the full recipe.
2. **Override lifetime:** Should filter, beautifier, blur, and focus overrides last for the camera session or persist across launches? Recommendation: persist filter/beautifier preferences as today, but keep focus and blur overrides session-only.
3. **Person + Scene blur:** Choose a fixed default of 0 or 1. Recommendation: 1, subject to physical edge-quality testing.
4. **Group beauty:** Define the gentle preset independently from Portrait Polished. Recommendation: Portrait Natural with conservative strength.
5. **Action burst:** Decide whether the mode merely recommends hold-for-burst or changes the shutter gesture. Recommendation: keep the existing gesture and show the recommendation; do not auto-fire a burst.

## Suggested delivery split

- **Release A:** Phases 1–3 — transparent recipes and override-safe state, with no new native camera claims.
- **Release B:** Phase 4 — tested effect and blur recipes.
- **Release C:** Phase 5 — capability-aware focus strategies.
- **Experimental rollout:** Phase 6 — Action motion priority only after physical acceptance.

This order makes the behavior understandable before it becomes more powerful and keeps the iOS and Android implementations aligned.
