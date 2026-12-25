#!/usr/bin/env python3
"""Draws the AirOS icon: the tracked hand skeleton on graphite. Needs cairocffi."""
import json, math, os, sys
import cairocffi as cairo
OUT = os.path.join(os.path.dirname(__file__), "../AirOS/Resources/Assets.xcassets/AppIcon.appiconset")
def hand():
    kn = [(-.30, -.95), (-.08, -1), (.13, -.94), (.32, -.83)]; ln = [(.42, .26, .20), (.47, .30, .21), (.43, .28, .20), (.33, .20, .18)]; lean = [-.17, .0, .15, .32]
    p = [(0, 0), (-.24, -.18), (-.46, -.42), (-.68, -.63), (-.88, -.80)]
    for k, l, a in zip(kn, ln, lean):
        q = k; p.append(q)
        for d in l: q = (q[0] + math.sin(a) * d, q[1] - math.cos(a) * d); p.append(q)
    return p
BONES = [(0,1),(1,2),(2,3),(3,4),(0,5),(5,6),(6,7),(7,8),(5,9),(9,10),(10,11),(11,12),(9,13),(13,14),(14,15),(15,16),(13,17),(17,18),(18,19),(19,20),(0,17)]
def draw(S):
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S); c = cairo.Context(s); c.scale(S / 1024, S / 1024)
    x, w, r = 100, 824, 186
    def box():
        c.new_path()
        for cx, cy, a in ((x+w-r, x+r, -90), (x+w-r, x+w-r, 0), (x+r, x+w-r, 90), (x+r, x+r, 180)): c.arc(cx, cy, r, math.radians(a), math.radians(a + 90))
        c.close_path()
    g = cairo.LinearGradient(0, x, 0, x + w); g.add_color_stop_rgb(0, .115, .135, .16); g.add_color_stop_rgb(1, .02, .027, .035)
    box(); c.set_source(g); c.fill()
    box(); c.save(); c.clip()
    h = cairo.RadialGradient(512, 560, 20, 512, 560, 430); h.add_color_stop_rgba(0, .1, .75, .9, .30); h.add_color_stop_rgba(1, .1, .75, .9, 0); c.set_source(h); c.paint(); c.restore()
    P = [(545 + a * 322, 822 + b * 322) for a, b in hand()]
    c.set_line_cap(cairo.LINE_CAP_ROUND); c.set_line_join(cairo.LINE_JOIN_ROUND)
    small = S <= 64
    for wd, al in ([(64, .10), (44, .16), (30 if small else 17, 1)]):
        for a, b in BONES: c.move_to(*P[a]); c.line_to(*P[b])
        c.set_source_rgba(.18, .9, 1, al); c.set_line_width(wd)
        if al < 1: c.push_group(); c.set_source_rgba(.18, .9, 1, 1); c.stroke(); c.pop_group_to_source(); c.paint_with_alpha(al)
        else: c.stroke()
    for i, (a, b) in enumerate(P):
        tip = i in (4, 8, 12, 16, 20)
        if small and not tip: continue
        c.arc(a, b, (34 if small else 27) if tip else 15, 0, 7); c.set_source_rgb(1, 1, 1) if tip else c.set_source_rgb(.75, .97, 1); c.fill()
    box(); e = cairo.LinearGradient(0, x, 0, x + w); e.add_color_stop_rgba(0, 1, 1, 1, .32); e.add_color_stop_rgba(.5, 1, 1, 1, .04); c.set_source(e); c.set_line_width(3); c.stroke()
    return s
os.makedirs(OUT, exist_ok=True); images = []
for pt in (16, 32, 128, 256, 512):
    for k in (1, 2):
        n = f"icon_{pt}x{pt}{'@2x' if k == 2 else ''}.png"; draw(pt * k).write_to_png(os.path.join(OUT, n))
        images.append({"idiom": "mac", "scale": f"{k}x", "size": f"{pt}x{pt}", "filename": n})
json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, open(os.path.join(OUT, "Contents.json"), "w"), indent=1)
json.dump({"info": {"author": "xcode", "version": 1}}, open(os.path.join(OUT, "../Contents.json"), "w"))
