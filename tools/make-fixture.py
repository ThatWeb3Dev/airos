#!/usr/bin/env python3
"""Turns the output of photo-landmarks.swift into AirOSTests/RealHands.swift."""
import json, sys
want = {"call": "call", "fist": "fist", "four": "four", "four-stop": "openPalm", "four-stop-back": "openPalm", "openPalm": "openPalm",
        "horns": "horns", "peace": "peace", "peace-back": "peace", "pinch": "pinch", "point": "point", "three": "three",
        "thumbsDown": "thumbsDown", "thumbsUp": "thumbsUp", "thumbsUp-photo": "thumbsUp", "tripod": "tripod", "lShape": "lShape",
        "twoFingers": "twoFingers", "twoFingers-back": "twoFingers"}
print("import CoreGraphics\n\n// Landmarks that Apple's Vision framework found in photos of real hands (HaGRID and MediaPipe samples).")
print("// Made by tools/make-fixture.py. Points are in AirOS's own space: mirrored, top-left origin, picture heights.")
print("enum RealHands {\n    static let all: [(name: String, pose: Pose, points: [CGPoint], confidence: Float)] = [")
for d in json.load(open(sys.argv[1])):
    n = d["label"].rsplit(".", 1)[0]
    if n not in want or "points" not in d: continue
    a = d["w"] / d["h"]
    pts = ", ".join(f"p({(1 - x) * a:.3f}, {1 - y:.3f})" for x, y, _ in d["points"])
    print(f'        ("{n}", .{want[n]}, [{pts}], {sum(c for *_, c in d["points"]) / 21:.2f}),')
print("    ]\n    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }\n}")
