# Quad-Y Swing Lab · v0.8.0 Beta

Quad-Y golf swing video analysis, **Flutter shared Android/iOS source**. This is an independent original application, not a reproduction of another golf app or its design.

## Current prototype scope
- Take/import a swing video via system camera/gallery; copy it into application-private local storage.
- Native video playback, playback rate and approximate FPS-based time stepping.
- Manual 2D guide lines and 3-point angle measurement, P1–P8 manual markers, backswing/down-swing timing ratio.
- Two local video players, position sliders and linked jumps. This is not a precisely synchronized motion engine.
- Single-frame pose estimation using the ML Kit Flutter bridge. The display shows detectable landmarks and 2D projected arm/leg angles and shoulder/hip line tilt. A provisional 0.50 in-frame threshold withholds points below threshold. It does not diagnose swing faults, calculate reliable 3D rotation/X-Factor, or infer ground forces.

- Experimental sequential pose sampling: select a 1.2–8 second interval, face-on/down-the-line and handedness; analyze at requested 80 ms intervals (at most 100 samples), show progress, stop between samples, review the wrist-height chart and pose overlays. Normalized landmarks and candidate timestamps are stored locally; images are extracted on demand and never uploaded.
- Face-on only: experimental P1/P4/P7 candidates from stable initial address, lead wrist rise/peak/return to near starting height. P7 is **not impact/contact detection**. Candidate review uses the video player; only manually selected candidates are applied, with chronological validation and explicit overwrite confirmation. Other phases remain manual.

- v0.5 report: use saved continuous pose samples and user-applied P1/P4/P7 markers. In face-on views only, show nose (head proxy) and bilateral hip midpoint horizontal displacement as a percentage of fixed projected torso length at P1; positive values are screen-right. Maximum absolute sampled movement is withheld unless P1/P7 and adequate coverage are present. Eight measurement channels include projected lead/trail elbow and knee angles plus shoulder/hip line tilt. No simulated values or diagnostic scoring.
- Report comparison: compatible camera-view and handedness settings plus user confirmation of comparable fixed camera placement/scale are required; align graphs with separate 0–100% P1–P4 and P4–P7 time sections. Show phase table and B−A differences, tempo, and on-demand text export. Comparison screen also has separate seek-to-P1/P4/P7 buttons for both videos; simultaneous playing is not frame-perfect synchronized. Metrics use nearby requested sample timestamps, not validated exact original frame times. No uploads.

- v0.6 Quad-Y Coach: user-selected focus (head/hip 2D displacement, tempo, lead elbow at P4, lead knee at P1), relevant verified lesson links from the owner's existing Quad-Y Golf Note content catalog, and a short practice checklist. AI is used for pose estimation; lesson matching and personal goal checks use deterministic local rules, not generative analysis or medical/swing diagnosis.
- Device-local personal goals: explicitly enter an upper movement limit or a target and tolerance for tempo/joint angle. Snapshot baseline measurement and independently selected follow-up recordings. Comparison requires the same view, handedness and user confirmation of camera position, scale, club and swing size; duplicates are rejected. The history shows user-reported practice completion, recorded values and distance from the user's own target. Goals can be deleted independently; deleting the source video does not remove stored metric snapshots. External lesson links open only on user action and do not attach swing data.

- v0.7 experimental club/ball tracer: open a saved swing and select a requested image time, then tap the visible club head or ball. Pinch-zoom for precise manual positions. Independent cyan club and yellow ball tracks, manual vs automatic-candidate markers, explicit missing points, nearby time-connected trails and review playback. No changes to source footage or existing analyses.
- Optional local forward RGB-template matching uses a manually confirmed seed, 33/50/100 ms requested sampling, 0.5–2 seconds (up to 60 candidates/run), adjustable 3–24 pixel template radius and bounded local search. It stops on ambiguous or poor matches, frame failures, search boundaries, existing future records or cancellation. Candidates are unverified and can be confirmed, corrected or excluded. Each target has a 600-point limit. No actual ball detection, exact frame timing or inferred flight beyond the visible region. Original frame extraction is limited to 1280 px and may repeat frames. Review in extracted-image editor; playback overlays are hidden for an aspect mismatch, but rotations/mirroring still require device validation. The 2D trail is not calibrated distance, club/ball speed, launch angle, spin or 3D trajectory. Synthetic pixel matching tests are not real-world validation.

- v0.8 experimental automatic swing capture: open an in-app rear-camera portrait preview, choose handedness and deliberately start an attempt. Start temporary video recording first and process a throttled local pose stream during recording (medium resolution, no audio). A stable low lead-wrist position, ascent and return near address height generate a swing candidate; recording stops after a further 1.2 seconds or at a hard 30-second limit. It is not a golf-specific classifier, contact detector, precise frame timing or automatic trimming. Review, explicitly save the entire clip for analysis, or discard it. Manual stop and ordinary in-app recording remain available. No background recording or upload; camera interruption cancels an unfinished attempt.
- Camera/ML Kit concurrent stream support varies by device; the screen reports absent or incompatible stream data and offers manual recording/stop. The automatic detector is constrained to a fixed upright face-on portrait view and can miss or falsely trigger, including on non-golf arm motions. Synthetic tests cover the state machine only, not on-device accuracy. Camera permissions, orientation, frame formats, interruption handling, preview/record alignment and temporary-file cleanup must be tested on real Android and iOS devices.

No login, server streaming, cloud video upload, advertising or payments are implemented. The ML Kit bridge executes native pose inference on the device; review all SDK data handling and store disclosure requirements before release.

## Build and verify

Minimum targets: Android 10 (API 29), iOS 15.5 (pinned ML Kit bridge). Native platform scaffolds are generated by the bootstrap script to avoid stale Flutter template files; Dart source is not overwritten. Flutter 3.50.4, Java 17, and the dependencies in `pubspec.yaml` are used. The bootstrap script installs the versioned native MethodChannel implementations; Android uses MediaMetadataRetriever and iOS uses AVAssetImageGenerator.

```sh
flutter --version
python3 tools/bootstrap_platforms.py
flutter pub get
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
flutter build apk --debug
```

APK: `build/app/outputs/flutter-apk/app-debug.apk`.

On a Mac with Xcode and CocoaPods:

```sh
flutter config --no-enable-swift-package-manager
python3 tools/bootstrap_platforms.py
flutter pub get
flutter build ios --debug --no-codesign
```

The unsigned iOS `Runner.app` proves compilation only. For actual iPhone install, use Xcode with a signed/provisioned device build or an appropriately signed distribution (TestFlight/App Store). No signing credentials are in this repository. Real device tests are required on both platforms before release.

### GitHub Actions
`Quad-Y mobile build` builds Android debug APK artifacts on changes to `main`. `Quad-Y iOS validation` is a separate workflow for unsigned iOS validation, so a new Android build does not cancel an active iOS runner. Download artifacts from successful runs. The workflow does not publish to Google Play or App Store.

### v0.8 physical-device test checklist

- Allow, deny, and later grant camera permission; retry without crashing.
- Use a rear portrait camera and face-on footage of right- and left-handed golfers. Start the attempt while at address; wait for the ready cue; swing and verify pre-roll and follow-through are present.
- Verify ordinary movements, waggle, occluded joints and no person do not falsely report an impact. Confirm a 30-second timeout and manual stop work even with no pose stream.
- Play, discard, retake and save each type of attempt; verify the saved video is accessible from Analysis and Library. Switch apps/lock the phone during recording; confirm capture stops.
- Verify real video quality and pose latency on representative Android 10+ and iOS 15.5+ devices. Unsigned iOS CI is not installation or physical-device validation.

### Current limits
- Native frame extraction selects a decodable frame near the timestamp; do not interpret a selected FPS step as exact original frame seeking.
- Pose detection uses a beta ML Kit bridge, which can fail due to occlusion, fast motion, camera framing, device configuration or codec. It is not golf-specific tracking, and no inference accuracy is asserted yet.
- P1/P4/P7 candidates require manual confirmation; tempo is computed only when applied marks are chronological. The tempo is not an independently validated measurement.
- Manual guides are saved by video, not tracked separately for every frame. v0.5 movement measures are image-plane proxies, not centimeters, 3D rotations, actual sway diagnosis, or mass/weight distribution. Camera motion and perspective can invalidate comparisons; missing points and low coverage are withheld. Applied phase marks remain user-reviewed estimates. Synthetic geometry and report UI tests are not actual swing accuracy validation.
- Default native launcher art is a temporary development placeholder; a brand icon, privacy policy, signing setup and app-store metadata remain release work.
- Automatic multi-swing recording, actual clip trimming, exact frame tracking, automatic detection of all eight events, 3D coaching, trained club/ball detection and contact-event tracking remain future development. The experimental sequence heuristics have synthetic tests only and require real-video and real-device evaluation; requested times are approximate decoder seeks, not validated frame timestamps. Processing time and portrait/landscape alignment need device testing.

Official links: Flutter deployment: https://docs.flutter.dev/deployment; package compatibility: https://pub.dev/packages/google_mlkit_pose_detection/versions/0.14.0.

See [ROADMAP.md](ROADMAP.md) for the proposed development stages and measurement limitations.
