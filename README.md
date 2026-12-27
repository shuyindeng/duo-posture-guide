# Duo Posture Guide

iPhone Duo camera app for solo full-body travel shots. The photographer frames on the 7.6-inch inner display and pushes a pose. The 5.4-inch outer display shows a mirrored live preview plus an **edge-docked pose card** that expands for 2.5 seconds, then tucks into a corner thumbnail so the subject can still see themselves.

This project targets **iOS 27.1+** and uses `CameraCaptureAccessory` so the outer guide stays in sync with the inner controls through one shared `@Observable` session model.

## Requirements

- macOS with **Xcode 27.1 or later** (iOS 27.1 SDK or newer)
- iPhone Duo for the outer-display accessory, rear camera, and fold behavior
- Optional: [XcodeGen](https://github.com/yonaskolb/XcodeGen) if you want to regenerate `DuoPostureGuide.xcodeproj` from `project.yml`

The checked-in Xcode project opens directly. You do not need XcodeGen to build.

## Open, build, and run

1. Open `DuoPostureGuide.xcodeproj` in Xcode.
2. Select the **DuoPostureGuide** scheme.
3. Choose an **iPhone Duo** simulator or a physical iPhone Duo running iOS 27.1+.
4. Run (⌘R).

Command line:

```bash
xcodebuild -project DuoPostureGuide.xcodeproj \
  -scheme DuoPostureGuide \
  -destination 'platform=iOS Simulator,name=iPhone Duo' \
  build
```

If the Duo simulator is not installed yet:

```bash
xcrun simctl create "iPhone Duo" \
  com.apple.CoreSimulator.SimDeviceType.iPhone-Duo \
  com.apple.CoreSimulator.SimRuntime.iOS-27-2
```

Use the runtime that matches your installed SDK (`xcrun simctl list runtimes`).

## Project structure

```
DuoPostureGuide.xcodeproj     Native Xcode project
project.yml                   XcodeGen spec
DuoPostureGuide/
  App/DuoPostureGuideApp.swift
  Models/
    PoseGuideSessionModel.swift   Shared inner/outer state, 2.5s auto-tuck
    TravelPose.swift              Catalog types and image loading
    PoseCardState.swift
  Camera/
    CameraSessionManager.swift    Rear AVCaptureSession, rotation/direction, capture
    CameraPreviewView.swift       Live preview + simulator fallback
  Views/
    CameraRootView.swift          Inner UI + CameraCaptureAccessory
    InnerPhotographerView.swift   Viewfinder, pose strip, photographer controls
    OuterDuoPreviewAccessoryView.swift
    PoseCardView.swift
  Resources/
    poses.json
    assets/*.png                  Bundled 864×1152 pose photos
  Assets.xcassets                 Same pose photos as image sets
  Info.plist                      Camera and Photos add-only usage strings
DuoPostureGuideTests/             Model transitions and catalog/asset tests
```

## How the Edge-Docked Card works

1. The inner display shows a full-bleed rear camera viewfinder and a strip of the four poses from `poses.json`.
2. Tapping a pose selects it, expands the outer card, and starts a 2.5s auto-tuck timer. Tapping the already-selected pose, or **Re-show**, expands the card again for another 2.5s.
3. After 2.5s the card tucks to a 76×102 pt thumbnail in the bottom-leading corner, leaving the center of the outer preview clear.
4. **Expand** holds the card open. **Tuck** collapses it immediately.
5. **Outer Guide** is bound to `CameraCaptureAccessory(isEnabled:)`. The toggle is disabled when `.onAvailabilityChange` reports the accessory is unavailable (device closed, Split View, no active capture session).
6. **Mirror pose reference** defaults to on so the subject can match the pose left-for-left.

Persistent card state lives on `PoseGuideSessionModel`, not inside the accessory view. The system may dismiss and recreate `CameraCaptureAccessory` at any time.

On the outer display:

- The live preview is mirrored horizontally (`scaleX(-1)`).
- Titles, countdown, and chrome stay upright.
- The card keeps 16 pt safe inset and at least 28 pt horizontal clearance from the grip edges.
- Layout uses `GeometryReader`, safe areas, and `reservedRegions` — never `UIScreen.main.bounds`.
- A deliberate tap on the card toggles expanded/tucked. A swipe toward the nearest edge hides it.

## Test in Simulator and SwiftUI Previews

Simulator has no camera hardware. The app detects that and shows a **simulator preview** viewfinder so pose selection, auto-tuck, and capture feedback still work. Use **Preview outer display** on the inner screen to inspect the subject layout when `CameraCaptureAccessory` is unavailable.

`CameraCaptureAccessory` itself appears only on iPhone Duo hardware when:

- the device is open
- the app is full screen on the inner display
- a capture session is running

The inner screen shows a status badge for the outer display (`Outer display on`, `Outer display unavailable`, or `Outer display waiting for camera`). If camera permission is denied, the inner viewfinder shows **Camera access needed** and an **Open Settings** button instead of a silent black preview.

SwiftUI Previews:

- `CameraRootView` — inner photographer layout
- `OuterDuoPreviewAccessoryView` — outer mirrored preview and pose card

Run unit tests in Xcode (⌘U) or:

```bash
xcodebuild -project DuoPostureGuide.xcodeproj \
  -scheme DuoPostureGuide \
  -destination 'platform=iOS Simulator,name=iPhone Duo' \
  test
```

Tests cover `pushPose`, auto-tuck, timer reset on re-select, `toggleTuck`, `hideCard`, `mirrorPoseReference`, availability changes, `poses.json` decoding, and pose asset existence.

## Environment notes

This project was built and unit-tested with **Xcode 27.2** and the **iOS 27.2 SDK**, with a deployment target of **iOS 27.1**. The 27.2 SDK includes `CameraCaptureAccessory`, `AVCaptureDeviceDirectionCoordinator`, and `reservedRegions`.

On the Cloud Agent Mac used to verify this repo:

- The iOS 27.2 simulator runtime lists iPhone Duo (`iPhone19,4`) as an unsupported device type, so the app was run on the generic **iPhone 27.2** simulator.
- Simulator has no camera hardware, so the app uses the simulator preview fallback.
- `CameraCaptureAccessory` presentation still requires a physical iPhone Duo with the device open, the app full screen on the inner display, and an active capture session. Use **Preview outer display** in Simulator to inspect the subject card layout.
- Only the inner viewfinder may use an `AVCaptureVideoPreviewLayer`. A session can't split one camera across two preview layers, so the outer display draws frames from a video data output instead.
- On a physical iPhone Duo, keep the capture session running while the outer accessory is presented. The app leaves the camera running when the scene becomes inactive, because permission alerts and the accessory scene can trigger that state.

## Privacy

- `NSCameraUsageDescription` — live rear-camera viewfinder and Duo Preview
- `NSPhotoLibraryAddUsageDescription` — save captured photos

## Regenerating the Xcode project

```bash
xcodegen generate
```
