#!/usr/bin/env python3
"""Ask Gemini to regroup one Eenadu edition's text blocks into stories, to use as training labels.

For every page: the page image plus a numbered list of the PDF's text blocks (id, kind, box, first words) go to Gemini,
which answers with the stories (each a headline block id and the body block ids). Labels are written OUTSIDE the repo
(~/eenadu-review/regroup/<date>/pN.json) because they carry newspaper text.

  python scripts/eenadu_regroup_label.py 27-11-2026 --dry-run        # no key, no call: shows the request for page 4
  GEMINI_API_KEY=... python scripts/eenadu_regroup_label.py 27-11-2026 [--pages 4,5] [--model gemini-2.5-flash]

The key is read from the environment only. Resumable: pages that already have a label file are skipped.
"""
import argparse
import base64
import json
import os
import sys
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import eenadu_import as I  # noqa: E402  (its Store setup + DRIVE)
import eenadu_review_server as S  # noqa: E402

OUT = os.environ.get("EENADU_REGROUP_DIR", os.path.expanduser("~/eenadu-review/regroup"))
MODEL = os.environ.get("GEMINI_MODEL", "gemini-2.5-flash")
API = "https://generativelanguage.googleapis.com/v1beta/models/%s:generateContent"

PROMPT = """You are looking at one page of the Telugu newspaper Eenadu (image) and a numbered list of the text blocks extracted from its PDF.
Group the blocks into STORIES the way a reader sees them on the page. Each story has one headline and the body blocks under it
(columns, sub-headings, bylines, captions and "continued" pointers belong to the story they sit with).

Rules:
- Use only the block ids given. Every block id must appear in exactly one story, or in "furniture" (page numbers, mastheads,
  ads, weather boxes, index strips that are not part of any story).
- "headline" is the id of the block that is the story's headline; null if the headline is a picture (no text block for it).
  A story may list extra blocks of kind "headline" in "blocks" (sub-heads); put them in "blocks", not in "headline".
- Look at the image: a story's text usually sits under its headline, but can wrap around pictures and other stories. Trust the
  layout you see over the order of the list.
Answer with JSON only:
{"stories":[{"headline":"4:12","blocks":["4:13","4:14"]}],"furniture":["4:1"]}

BLOCKS (id | kind | box x0,y0,x1,y1 as fractions of the page | first words):
"""


def block_list(blocks):
    rows = []
    for b in blocks:
        text = " ".join(l["converted"] for l in b["lines"])
        words = " ".join(text.split()[:9])
        x0, y0, x1, y1 = b["box"]
        rows.append("%s | %s | %.2f,%.2f,%.2f,%.2f | %s" % (b["id"], b["kind"], x0, y0, x1, y1, words))
    return "\n".join(rows)


def ask(key, model, image_jpeg, prompt):
    body = {"contents": [{"parts": [{"text": prompt},
                                    {"inline_data": {"mime_type": "image/jpeg", "data": base64.b64encode(image_jpeg).decode()}}]}],
            "generationConfig": {"responseMimeType": "application/json", "temperature": 0}}
    req = urllib.request.Request(API % model, json.dumps(body).encode(),
                                 {"Content-Type": "application/json", "x-goog-api-key": key})
    with urllib.request.urlopen(req, timeout=180) as r:
        resp = json.load(r)
    return json.loads(resp["candidates"][0]["content"]["parts"][0]["text"])


def check(labels, blocks):
    """Keep only ids that exist; report blocks Gemini left out."""
    ids = {b["id"] for b in blocks}
    seen = set()
    stories = []
    for s in labels.get("stories", []):
        bl = [i for i in s.get("blocks", []) if i in ids and i not in seen]
        h = s.get("headline") if s.get("headline") in ids and s.get("headline") not in seen else None
        seen.update(bl + ([h] if h else []))
        if h or bl:
            stories.append({"headline": h, "blocks": bl})
    furn = [i for i in labels.get("furniture", []) if i in ids and i not in seen]
    seen.update(furn)
    return {"stories": stories, "furniture": furn, "missing": sorted(ids - seen)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("date", help="dd-mm-yyyy")
    ap.add_argument("--pages", help="comma list, default all")
    ap.add_argument("--model", default=MODEL)
    ap.add_argument("--dry-run", action="store_true", help="no key, no call: print page 4's (or the first page's) request")
    a = ap.parse_args()

    import pymupdf
    n = len(pymupdf.open(os.path.join(I.DRIVE, "Eenadu_TELANGANA_%s.pdf" % a.date)))
    store = S.Store(I.DRIVE, os.path.expanduser("~/Workspace/sohum-veda-work/eenadu-font"),
                    os.path.expanduser("~/Workspace/sohum-veda-work/eenadu-glyph"), os.path.expanduser("~/eenadu-review"))
    store.editions = lambda: [{"edition": "TELANGANA", "date": a.date, "pages": n}]
    pages = [int(p) for p in a.pages.split(",")] if a.pages else list(range(1, n + 1))

    key = os.environ.get("GEMINI_API_KEY", "")
    if not a.dry_run and not key:
        sys.exit("set GEMINI_API_KEY in this terminal (export GEMINI_API_KEY=...) or use --dry-run")
    outdir = os.path.join(OUT, a.date)
    os.makedirs(outdir, exist_ok=True)

    for p in pages:
        pg = store.page("TELANGANA", a.date, p)
        blocks = pg["blocks"] if pg else []
        if len(blocks) < 2:
            continue
        path = os.path.join(outdir, "p%d.json" % p)
        if os.path.exists(path) and not a.dry_run:
            print("p%d: already labelled" % p)
            continue
        prompt = PROMPT + block_list(blocks)
        if a.dry_run:
            print("page %d: %d blocks, prompt %d chars, image %d bytes (not sent)" % (
                p, len(blocks), len(prompt), len(store.image("TELANGANA", a.date, p))))
            if p == pages[0]:
                print(prompt[:1500])
            continue
        for attempt in range(3):
            try:
                raw = ask(key, a.model, store.image("TELANGANA", a.date, p), prompt)
                break
            except Exception as e:  # noqa: BLE001
                print("p%d: attempt %d failed: %s" % (p, attempt + 1, str(e)[:120]))
                time.sleep(5 * (attempt + 1))
        else:
            continue
        lab = check(raw, blocks)
        lab["model"] = a.model
        with open(path, "w") as f:
            json.dump(lab, f, ensure_ascii=False)
        print("p%d: %d stories, %d furniture, %d unplaced" % (p, len(lab["stories"]), len(lab["furniture"]), len(lab["missing"])))


if __name__ == "__main__":
    main()
