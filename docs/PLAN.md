# FaceUnlock prototype

## Goal
Build an experimental face-recognition demo for the iPhone 7 (iOS 15.8.8, Dopamine environment).

## Agreed interaction
1. Wake the display.
2. Run a front-camera face check in a companion app.
3. Show a clear “Face recognized” result when the enrolled face matches.
4. Let the user swipe up to continue.

## Important security boundary
This prototype does not replace Apple's passcode or Touch ID, does not unlock SpringBoard, and must never report that the device is securely authenticated. A camera-based face match is only a demo signal. The iPhone 7 does not have the TrueDepth hardware required for Face ID.

## Implementation stages
- [ ] Create a companion iOS app with front-camera permission and on-device enrollment.
- [ ] Compare a live face against the locally enrolled reference using Apple's Vision framework.
- [ ] Add clear match / no-match states and a manual swipe-up demo screen.
- [ ] Add a Theos package only for non-security UI integration that does not bypass the system lock.
- [ ] Build and test on the target device before distributing an IPA or Debian package.

## Privacy
Face reference data should remain on-device. Do not upload face images or templates to GitHub or any remote service.
