# Troubleshooting

**AirOS sees my hand, but the cursor does not move.**
Check Accessibility in the Command Center. If it says "Not allowed" although the switch in System Settings is on, the entry belongs to an older build. In System Settings, Privacy & Security, Accessibility, select AirOS, remove it with the minus button, and add it again. This does the same in Terminal: `tccutil reset Accessibility com.airos.app`

**The camera does not start.**
Look at the message in the camera area. Check System Settings, Privacy & Security, Camera. Close other apps that use the camera. To make macOS ask again: `tccutil reset Camera com.airos.app`

**macOS says that AirOS cannot be opened or could not be verified.**
This happens with the downloaded app, because it is not signed by a registered developer. Open System Settings, Privacy & Security, scroll down and click Open Anyway. Installing with `install.sh` avoids it.

**The build stops with an error.**
Read `build/log.txt`. Xcode has to be version 16 or later. After installing Xcode, open it once so that it can finish its setup. With several versions installed, choose one with `sudo xcode-select -s /Applications/Xcode.app`.

**The cursor trembles.** Raise Stabilization in Air Mouse, add light, or move closer.

**The cursor lags.** Lower Stabilization and choose Performance under Settings. Low light makes the camera itself slower.

**I cannot reach the corners.** Calibrate the hand area in Air Mouse, with smaller circles.

**Pinches are missed, or fire too easily.** Change Gesture sensitivity in Settings. Turn your hand so the camera sees the gap between thumb and finger.

**Swipes are not recognised.** Move quickly and straight, with the whole hand open and in the picture. Pause briefly before the next swipe. The way back is ignored on purpose.

**Slides do not change.** The slide show must be in front and AirOS in Air Presentation. Click the slides once.

**Swiping between desktops does nothing.** Switch on "Move left a space" and "Move right a space" in System Settings, Keyboard, Keyboard Shortcuts, Mission Control.

**Skipping in Spotify does nothing.** Allow it in System Settings, Privacy & Security, Automation, AirOS.

**Control pauses for a moment.** Something touched the trackpad or mouse. Switch off "Give way to the trackpad" in Air Mouse if you do not want this.

**A shortcut does not work.** Settings shows which shortcuts are taken by another app. Record a different one.

**Start over.** Quit AirOS and run `defaults delete com.airos.app`. The introduction appears at the next launch.

**Remove AirOS.** Quit it, delete it from Applications, and run `defaults delete com.airos.app; rm -rf ~/Library/Application\ Support/AirOS; tccutil reset All com.airos.app`
