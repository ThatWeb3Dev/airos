#!/bin/bash
# Gets labelled photos of real hands from public repositories (HaGRID and MediaPipe samples). They are not part of AirOS.
set -e; mkdir -p "$1"; D=$(cd "$1"; pwd); T=$(mktemp -d); cd "$T"
git clone -q --depth 1 --filter=blob:none --no-checkout https://github.com/hukenovs/hagrid; git -C hagrid checkout -q HEAD -- images/gestures.png
git clone -q --depth 1 --filter=blob:none --no-checkout https://github.com/google-ai-edge/mediapipe-samples m; git -C m checkout -q HEAD -- examples/gesture_recognizer/android/app/src/androidTest/assets/hand_thumb_up.jpg
cp m/examples/gesture_recognizer/android/app/src/androidTest/assets/hand_thumb_up.jpg "$D/thumbsUp-photo.jpg"
i=0
crop() { sips -c 296 292 --cropOffset $2 $(( 187 + $1 * 322 )) hagrid/images/gestures.png --out "$D/$3.png" >/dev/null; sips -z 720 710 "$D/$3.png" >/dev/null; }
n=0; for l in call thumbsDown fist four thumbsUp; do crop $n 103 $l; n=$((n+1)); done
crop 7 103 grip
n=0; for l in pinch point openPalm peace peace-back horns; do crop $n 495 $l; n=$((n+1)); done
crop 6 495 point-side; crop 7 495 pinkie
n=0; for l in four-stop four-stop-back three tripod twoFingers twoFingers-back; do crop $n 890 $l; n=$((n+1)); done
crop 7 890 three-other; sips -c 296 292 --cropOffset 1273 349 hagrid/images/gestures.png --out "$D/lShape.png" >/dev/null; sips -z 720 710 "$D/lShape.png" >/dev/null
