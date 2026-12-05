#!/usr/bin/env python3
"""Converter-first import of one Eenadu Telangana edition into the Paper tab (runs on the owner's Mac).

The PDF's own text is read by the legacy-font converter (via the review server's story builder), so no
OCR is paid for text. A story whose headline is a picture is sent as a JPEG crop; the pipeline-import
edge function reads it with Sarvam as the backup.

  ~/eenadu-env/bin/python scripts/eenadu_import.py 28-11-2026            # dry run: builds the stories, prints a summary
  ~/eenadu-env/bin/python scripts/eenadu_import.py 28-11-2026 --post     # sends them (needs IMPORT_SECRET in the environment)

Personal use only; see the handoff note about asking Ushodaya Enterprises before hosted use.
"""
import argparse
import base64
import json
import os
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import eenadu_review_server as S  # noqa: E402

DRIVE = os.path.expanduser("~/Library/CloudStorage/GoogleDrive-pothulapatisiddhartha@gmail.com/My Drive/sohum-gativani")
URL = "https://ziebgspujtdzkiwyybsa.supabase.co/functions/v1/pipeline-import"
# The public anon key, the same one the app ships with.
ANON = os.environ.get("SUPABASE_ANON_KEY", "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InppZWJnc3B1anRkemtpd3l5YnNhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTA0ODE5NjMsImV4cCI6MjEwNjA1Nzk2M30.wEqY7dttS1hitsZCZSC0GXFyqeiFUb8jdVlYG-toRmU")
# Eenadu page labels -> the app's own section names (design/section_colors.dart)
SECTION = {"Front page": "State", "Editorial": "Editorial", "Business": "Business", "Entertainment": "Entertainment",
           "Champion": "Sports", "Pratibha": "Education", "Chaduvu": "Education", "Regional": "District",
           "National": "National", "Vasundhara": "News", "Back page": "News", "News": "News"}
CHUNK = 10  # stories per request, keeps each Sarvam-backed call inside the edge time limit


def build(date, edition="TELANGANA"):
    import pymupdf
    pdf = os.path.join(DRIVE, "Eenadu_%s_%s.pdf" % (edition, date))
    if not os.path.exists(pdf):
        sys.exit("no PDF: " + pdf)
    n = len(pymupdf.open(pdf))
    store = S.Store(DRIVE, os.path.expanduser("~/Workspace/sohum-veda-work/eenadu-font"),
                    os.path.expanduser("~/Workspace/sohum-veda-work/eenadu-glyph"), os.path.expanduser("~/eenadu-review"))
    # the daily manifests for some days list the edition as missing even though the PDF is there: name it directly
    store.editions = lambda: [{"edition": edition, "date": date, "pages": n}]
    paper = store.paper(edition, date)
    out = []
    for st in paper["byId"].values():
        body = [it["text"].strip() for it in st["items"] if it["role"] in ("body", "subhead") and it["text"].strip()]
        if not body:
            continue
        head = " ".join(st["headline"].split())
        item = {"title": head, "content": "\n\n".join(body), "section": SECTION.get(st["section"], "News"), "page": st["page"]}
        if not head and st.get("graphic"):
            x0, y0, x1, y1 = st["graphic"]
            W, H = st["size"]
            box = [x0 / W, y0 / H, x1 / W, y1 / H] if max(x0, y0, x1, y1) > 1 else [x0, y0, x1, y1]
            jpg = store.crop(edition, date, st["page"], box)
            if jpg:
                item["graphicJpegB64"] = base64.b64encode(jpg).decode()
        out.append(item)
    out.sort(key=lambda s: s["page"])
    return out


def post(payload, secret):
    req = urllib.request.Request(URL, json.dumps(payload).encode(), {
        "Content-Type": "application/json", "apikey": ANON, "Authorization": "Bearer " + ANON, "x-import-secret": secret})
    with urllib.request.urlopen(req, timeout=170) as r:
        return json.load(r)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("date", help="dd-mm-yyyy")
    ap.add_argument("--post", action="store_true", help="really send (default is a dry run)")
    a = ap.parse_args()
    d, m, y = a.date.split("-")
    stories = build(a.date)
    graphics = sum(1 for s in stories if "graphicJpegB64" in s)
    print("%d stories, %d words, %d picture headlines (Sarvam backup), %d without a headline" % (
        len(stories), sum(len(s["content"].split()) for s in stories), graphics, sum(1 for s in stories if not s["title"])))
    if not a.post:
        print("dry run: nothing sent. First story:", json.dumps({k: v[:80] if isinstance(v, str) else v for k, v in stories[0].items() if k != "graphicJpegB64"}, ensure_ascii=False))
        return
    secret = os.environ.get("IMPORT_SECRET")
    if not secret:
        sys.exit("set IMPORT_SECRET in the environment (same value as the Supabase function secret)")
    title = "Eenadu TELANGANA %s %s %s" % (d, m, y)
    for i in range(0, len(stories), CHUNK):
        r = post({"title": title, "publicationDate": "%s-%s-%s" % (y, m, d), "replace": i == 0, "stories": stories[i:i + CHUNK]}, secret)
        print("chunk %d: %s" % (i // CHUNK + 1, r))


if __name__ == "__main__":
    main()
