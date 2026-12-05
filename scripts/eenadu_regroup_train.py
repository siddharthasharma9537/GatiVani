#!/usr/bin/env python3
"""Learn which headline a body block belongs to, from Gemini's regroupings (eenadu_regroup_label.py).

Softmax over the candidate headlines of each body block, numpy only. Prints a leave-one-page-out comparison against the
current rule (Store._articles) and writes the weights to ~/eenadu-review/regroup/model.json. Nothing in the repo changes.

  ~/eenadu-env/bin/python scripts/eenadu_regroup_train.py 27-11-2026 [more dates...]

Two opinions: Gemini's regrouping (labels) and, where fetched (eenadu_sarvam_fetch.py), Sarvam's layout (block boxes, tags and
reading order). A body block becomes a training label only where both name the same headline; the rest are counted and left out.
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import eenadu_grouping as G  # noqa: E402
import eenadu_import as I  # noqa: E402
import eenadu_review_server as S  # noqa: E402

OUT = os.environ.get("EENADU_REGROUP_DIR", os.path.expanduser("~/eenadu-review/regroup"))


def load_pages(dates):
    import pymupdf
    store = S.Store(I.DRIVE, os.path.expanduser("~/Workspace/sohum-veda-work/eenadu-font"),
                    os.path.expanduser("~/Workspace/sohum-veda-work/eenadu-glyph"), os.path.expanduser("~/eenadu-review"))
    pages = []
    for date in dates:
        n = len(pymupdf.open(os.path.join(I.DRIVE, "Eenadu_TELANGANA_%s.pdf" % date)))
        store.editions = lambda n=n, date=date: [{"edition": "TELANGANA", "date": date, "pages": n}]
        for p in range(1, n + 1):
            path = os.path.join(OUT, date, "p%d.json" % p)
            if not os.path.exists(path):
                continue
            pg = store.page("TELANGANA", date, p)
            with open(path) as f:
                lab = json.load(f)
            spath = os.path.join(SARVAM, date, "p%d.json" % p)
            sv = json.load(open(spath)) if os.path.exists(spath) else None
            pages.append(page_data("%s p%d" % (date, p), pg["blocks"], pg["articles"], lab, sv))
    return pages


SARVAM = os.environ.get("EENADU_SARVAM_DIR", os.path.expanduser("~/eenadu-review/sarvam"))


def sarvam_pick(blocks, sv):
    """Sarvam's own answer: each PDF body block goes to the PDF headline that comes last before it in Sarvam's reading order."""
    def where(b):                                      # Sarvam block holding most of this PDF block, as (reading_order)
        best, ba = None, 0.0
        x0, y0, x1, y1 = b["box"]
        for sb in sv["blocks"]:
            a0, b0, a1, b1 = sb["bbox_norm"]
            inter = max(0, min(x1, a1) - max(x0, a0)) * max(0, min(y1, b1) - max(y0, b0))
            if inter > ba:
                best, ba = sb["reading_order"], inter
        area = max((x1 - x0) * (y1 - y0), 1e-9)
        return best if ba >= 0.5 * area else None
    pos = {b["id"]: where(b) for b in blocks}
    heads = [(pos[b["id"]], b["id"]) for b in blocks if b["kind"] == "headline" and pos[b["id"]] is not None]
    pick = {}
    for b in blocks:
        if b["kind"] != "body" or pos[b["id"]] is None:
            continue
        before = [h for h in heads if h[0] <= pos[b["id"]]]
        if before:
            pick[b["id"]] = max(before)[1]
    return pick


def page_data(name, blocks, arts, lab, sv=None):
    """Per body block: the set of headline ids that are right (the headline blocks of its Gemini story), plus the rule's pick."""
    kind = {b["id"]: b["kind"] for b in blocks}
    truth = {}
    for s in lab["stories"]:
        heads = {i for i in [s["headline"]] + s["blocks"] if i and kind.get(i) == "headline"}
        if not heads:
            continue                                   # picture headline: no text block to point at
        for i in s["blocks"]:
            if kind.get(i) == "body":
                truth[i] = heads
    rule = {}
    for a in arts:
        h = next((i for i in a["blockIds"] if kind[i] == "headline"), None)
        for i in a["blockIds"]:
            if kind[i] == "body" and h:
                rule[i] = h
    stat = {"both": 0, "gemini_only": 0}
    if sv:
        sp = sarvam_pick(blocks, sv)
        agreed = {i: heads for i, heads in truth.items() if sp.get(i) in heads}
        stat = {"both": len(agreed), "gemini_only": len(truth) - len(agreed)}
        truth = agreed
    return {"name": name, "blocks": blocks, "truth": truth, "rule": rule, "pairs": G.pairs(blocks), "stat": stat}


def design(pages):
    """Rows grouped by (page, body block) for the softmax."""
    groups = []
    for pg in pages:
        by = {}
        for bid, hid, x in pg["pairs"]:
            if bid in pg["truth"]:
                by.setdefault(bid, []).append((hid in pg["truth"][bid], x))
        for rows in by.values():
            if any(r[0] for r in rows):
                groups.append((np.array([r[0] for r in rows]), np.stack([r[1] for r in rows])))
    return groups


def fit(groups, mu, sd, l2=0.05, steps=600, lr=0.3):
    w = np.zeros(len(G.NAMES))
    for _ in range(steps):
        g = np.zeros_like(w)
        for pos, X in groups:
            Z = (X - mu) / sd
            s = Z @ w
            s -= s.max()
            p = np.exp(s)
            p /= p.sum()
            q = p * pos
            q /= q.sum()
            g += Z.T @ (p - q)
        w -= lr * (g / max(len(groups), 1) + l2 * w)
    return w


def accuracy(pages, pick):
    ok = tot = 0
    for pg in pages:
        for bid, heads in pg["truth"].items():
            if bid in pick(pg):
                tot += 1
                ok += pick(pg)[bid] in heads
    return ok, tot


def main():
    dates = sys.argv[1:] or sys.exit(__doc__)
    pages = [p for p in load_pages(dates) if p["truth"]]
    if not pages:
        sys.exit("no labels under %s: run eenadu_regroup_label.py first" % OUT)
    both = sum(p["stat"]["both"] for p in pages)
    gonly = sum(p["stat"]["gemini_only"] for p in pages)
    if both or gonly:
        print("Gemini vs Sarvam: %d body blocks agree (used for training), %d disagree (left out, %.0f%% agreement)" % (
            both, gonly, 100 * both / (both + gonly)))
    allx = np.concatenate([np.stack([r[2] for r in pg["pairs"]]) for pg in pages if pg["pairs"]])
    mu, sd = allx.mean(0), allx.std(0)
    mu[0], sd[0] = 0.0, 1.0
    sd[sd < 1e-6] = 1.0

    def fold(w):                                         # standardisation folded into the weights, so assign() needs only w
        wf = w / sd
        wf[0] = w[0] - np.sum(w[1:] * mu[1:] / sd[1:])
        return wf

    # leave-one-page-out against the current rule
    rule_ok = rule_tot = m_ok = m_tot = 0
    print("%-14s %6s %8s %8s" % ("page", "blocks", "rule", "learned"))
    for i, held in enumerate(pages):
        w = fold(fit(design(pages[:i] + pages[i + 1:]), mu, sd))
        mp = G.assign(held["blocks"], w)
        a, n = accuracy([held], lambda pg: pg["rule"])
        b, n2 = accuracy([held], lambda pg, mp=mp: mp)
        rule_ok, rule_tot, m_ok, m_tot = rule_ok + a, rule_tot + n, m_ok + b, m_tot + n2
        if n:
            print("%-14s %6d %7.0f%% %7.0f%%" % (held["name"], n, 100 * a / n, 100 * b / max(n2, 1)))
    print("OVERALL held-out: rule %.1f%%  learned %.1f%%  (%d body blocks, %d pages)" % (
        100 * rule_ok / max(rule_tot, 1), 100 * m_ok / max(m_tot, 1), m_tot, len(pages)))

    w = fold(fit(design(pages), mu, sd))
    path = os.path.join(OUT, "model.json")
    with open(path, "w") as f:
        json.dump({"names": G.NAMES, "w": w.tolist(), "heldOut": {"rule": rule_ok / max(rule_tot, 1), "learned": m_ok / max(m_tot, 1)}}, f)
    print("wrote", path, "(use only if learned clearly beats rule)")


if __name__ == "__main__":
    main()
