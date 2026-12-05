"""Learned story grouping for the Eenadu review server: which headline does a body block belong to?

Pure numpy, no other dependency. `features(block, headline, ctx)` describes one (body block, candidate headline) pair;
`assign(blocks, weights)` picks the best headline for every body block. Weights come from eenadu_regroup_train.py.
"""
import json
import math

import numpy as np

NAMES = ["bias", "gap", "gap_above", "gap_below", "overlap_frac", "dx_left", "dx_right", "x_inside", "same_col_left",
         "order_delta", "order_after", "is_prev_headline", "nearest_above", "nearest_above_overlap", "h_width", "b_width",
         "h_wider", "boxed_b", "boxed_h", "b_height", "headline_between"]


def _ov(a, b):
    return min(a[2], b[2]) - max(a[0], b[0])


def features(b, h, ctx):
    """b, h: block dicts (box in page fractions, id, boxed). ctx: order index, previous headline of b, nearest headline above."""
    bx, hx = b["box"], h["box"]
    gap = bx[1] - hx[3]                                    # >0: block starts below the headline
    ov = _ov(bx, hx)
    bw, hw = bx[2] - bx[0], hx[2] - hx[0]
    od = ctx["order"][b["id"]] - ctx["order"][h["id"]]     # >0: headline came earlier in the PDF's order
    between = any(hx[3] - 0.01 <= o["box"][1] <= bx[1] and _ov(o["box"], bx) > 0.5 * min(bw, o["box"][2] - o["box"][0])
                  for o in ctx["headlines"] if o is not h)
    return np.array([
        1.0,
        abs(gap),
        max(gap, 0.0),
        max(-gap, 0.0),
        ov / max(min(bw, hw), 1e-6),
        max(bx[0] - hx[0], 0.0),
        max(hx[2] - bx[2], 0.0),
        1.0 if bx[0] >= hx[0] - 0.01 and bx[2] <= hx[2] + 0.01 else 0.0,
        1.0 if abs(bx[0] - hx[0]) < 0.02 else 0.0,
        math.copysign(math.log1p(abs(od)), od),
        1.0 if od > 0 else 0.0,
        1.0 if ctx["prev"].get(b["id"]) == h["id"] else 0.0,
        1.0 if ctx["above"].get(b["id"]) == h["id"] else 0.0,
        1.0 if ctx["above"].get(b["id"]) == h["id"] and ov > 0.5 * min(bw, hw) else 0.0,
        hw,
        bw,
        1.0 if hw > bw else 0.0,
        1.0 if b.get("boxed") else 0.0,
        1.0 if h.get("boxed") else 0.0,
        bx[3] - bx[1],
        1.0 if between else 0.0,
    ])


def context(blocks):
    order = {b["id"]: i for i, b in enumerate(blocks)}
    heads = [b for b in blocks if b["kind"] == "headline"]
    prev, above, last = {}, {}, None
    for b in blocks:
        if b["kind"] == "headline":
            last = b["id"]
            continue
        prev[b["id"]] = last
        best, bg = None, 1e9
        for h in heads:
            g = b["box"][1] - h["box"][3]
            if g >= -0.02 and g < bg:
                best, bg = h["id"], g
        above[b["id"]] = best
    return {"order": order, "headlines": heads, "prev": prev, "above": above}


def pairs(blocks):
    """Every (body block, candidate headline) pair on a page, with its feature row."""
    ctx = context(blocks)
    out = []
    for b in blocks:
        if b["kind"] == "headline":
            continue
        for h in ctx["headlines"]:
            out.append((b["id"], h["id"], features(b, h, ctx)))
    return out


def load(path):
    with open(path) as f:
        d = json.load(f)
    assert d["names"] == NAMES, "model was trained with different features"
    return np.array(d["w"]), d.get("minScore", 0.0)


def assign(blocks, w):
    """{body block id: headline block id} by the highest score; a block with no candidate headline is left out."""
    best = {}
    for bid, hid, x in pairs(blocks):
        s = float(x @ w)
        if bid not in best or s > best[bid][0]:
            best[bid] = (s, hid)
    return {bid: hid for bid, (s, hid) in best.items()}
