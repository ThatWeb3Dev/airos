# AirOS

Your hands are the interface. AirOS is a native macOS app that lets you point, click, scroll, present, draw and manage windows by moving your hands in front of the MacBook's camera.

Swift, SwiftUI, Vision, AVFoundation, Core Animation, Core Graphics and the Accessibility API. No other libraries, no account, no networking code.

## Install

You need macOS 14 or later. An Apple Silicon Mac is recommended.

Open Terminal in this folder and run:

```
bash install.sh
```

The script builds AirOS on your Mac, puts it in Applications and opens it. It uses Xcode 16 or later if you have it, and Apple's free command line tools if you don't. If neither is installed, macOS offers to install the tools. Run the script again when that has finished.

The introduction then asks for two permissions:

1. **Camera**, to see your hands. Click Allow.
2. **Accessibility**, to move the cursor and press keys. Click Open System Settings and switch AirOS on in the list.

## Build and run in Xcode

1. Open `AirOS.xcodeproj` in Xcode 16 or later.
2. Select the AirOS scheme and "My Mac".
3. Press ⌘R to run, or ⌘U to run the tests.

The project signs the app to run locally, which needs no developer account. With that kind of signature macOS treats every new build as a new app, so Accessibility has to be allowed again after each rebuild. To avoid this, open the AirOS target, Signing & Capabilities, and choose your personal team. A free Apple ID is enough.

## Use

Start with the [gesture guide](GESTURES.md), which is also in the app. The three things to know:

- **Simple controls** are on at first: one finger moves, a pinch clicks, waving open fingers scrolls. Switch them off in the Command Center to use everything else, such as **holding a fist** to switch control on or off.
- Press **⌃⌥⌘X** at any time to stop everything, including the camera.
- Touching the **trackpad** always takes over from your hands.

If something does not work, see [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

## What each part does

| Section | What it does |
|---|---|
| Command Center | Live camera, hand skeleton, gesture, confidence, frame rate, latency, permissions, full-screen cinematic mode |
| Air Mouse | Cursor, click, double-click, right-click, drag, scroll, zoom, precision mode, calibration |
| Air Presentation | Slides, laser pointer, drawing on slides, timer |
| Air Draw | Drawing over the screen or on a board, shape correction, brush menu, handwriting, PNG and PDF export, annotated screenshots |
| Air Media | Volume, brightness, tracks, play and pause, skipping |
| Air Scroll | Reading: scrolling, pages, back and forward |
| Air Window | Move, snap, maximize, minimize, switch apps and desktops, Mission Control, app launcher |
| Gesture Studio | Your own signs, recording, recognition test |
| Application Profiles | Picks a mode for the app in front, with its own gestures if you like |
| Analytics | Local counts and times |

There is also a floating HUD, a menu bar icon and the command wheel, which opens when you hold up your index and little finger.

## Limits

These are limits of macOS or of a single webcam, not unfinished parts.

- **Zoom** presses ⌘+ and ⌘−. macOS has no supported way for an app to send a real pinch-zoom to another app.
- **Brightness** presses the brightness keys. The exact level can neither be read nor set with supported APIs, so AirOS shows the direction and not a percentage. Most external displays ignore these keys.
- **Volume** cannot be changed on outputs without software volume, such as many HDMI displays.
- **Skipping** is exact in Spotify and Music. Other players receive the arrow keys.
- **Desktops** are switched with ⌃← and ⌃→, which must be on in System Settings, Keyboard, Keyboard Shortcuts, Mission Control.
- **Slides** receive the arrow keys, so the slide show has to be the app in front.
- **60 frames per second** needs a camera that delivers them. Many built-in cameras stop at 30. AirOS shows the real rate.
- **Recorded gestures** are experimental. They cover still hand shapes, not movements, and depend on the angle you recorded at.
- **Handwriting recognition** works for clear words. It is weak at formulas and symbols.
- **Left and right** can be mixed up when only one hand is visible and its back faces the camera. This matters only when both hands are in view.
- **Password fields, the login window and some system dialogs** do not accept input from apps like AirOS. That is macOS security, and AirOS does not try to get around it.

## Privacy

Camera frames are analysed in memory by Apple's hand pose model on your Mac and then thrown away. Nothing is saved or sent. Settings are kept in the app's preferences, and statistics in `~/Library/Application Support/AirOS/analytics.json`. The camera stops when you stop tracking, lock the screen or put the Mac to sleep.

## How it works

```
Camera ─ HandTracker (Vision) ─ HandStabilizer ─ GestureEngine ─ intents ─ PointerDriver / WindowControl
                                                                      └── AppModel ─ actions, ink, wheel, HUD
```

| Folder | Contents |
|---|---|
| `AirOS/Core` | The gesture engine, poses, detectors, shape correction and settings. No dependency on the Mac's hardware, so it can be tested. |
| `AirOS/Tracking` | Camera, Vision, the frame pipeline |
| `AirOS/System` | Cursor, keys, windows, media, shortcuts, permissions |
| `AirOS/Stage` | Everything that floats above other apps |
| `AirOS/App`, `AirOS/UI` | App state, actions, pages |
| `AirOSTests` | Tests, including landmarks measured on photos of real hands |

The engine takes hand positions and returns intents. It has no side effects, and its clock comes from the camera frames. To add a pose, extend `Pose` and `PoseClassifier`. To add an action, extend `Action` and `ActionRunner`.

## Tests

⌘U in Xcode, or:

```
xcodebuild -project AirOS.xcodeproj -scheme AirOS -destination 'platform=macOS' test
```

A debug build can also check itself against the real cursor and windows: `AirOS.app/Contents/MacOS/AirOS --self-test`. This moves your cursor for about a minute.
