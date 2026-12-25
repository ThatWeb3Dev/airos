#!/bin/bash
# Runs the debug app's self-test and takes a picture of every page. For the build machine.
APP="$1/Contents/MacOS/AirOS"; PHOTOS="$2"; OUT="$3"
mkdir -p "$OUT/shots"
( "$APP" --self-test "$PHOTOS" > "$OUT/selftest.txt" 2>&1 & P=$!; for i in $(seq 1 90); do sleep 1; kill -0 $P 2>/dev/null || break; done; kill -9 $P 2>/dev/null )
rm -f /tmp/tour; mkfifo /tmp/tour
"$APP" --tour > /tmp/tour 2> "$OUT/tour-errors.txt" & P=$!
( sleep 120; kill -9 $P 2>/dev/null ) &
while read -r w n; do [ "$w" = SHOT ] && screencapture -x -t jpg "$OUT/shots/$n.jpg"; [ "$w" = DONE ] && break; done < /tmp/tour
ls ~/Library/Logs/DiagnosticReports/AirOS* 2>/dev/null | head -1 | xargs -I{} cp {} "$OUT/crash.txt"
exit 0
