#!/usr/bin/env python3
"""Sarvam document OCR for chosen pages of an edition, keeping its LAYOUT (a box, a tag and a reading order for every block).

  ~/eenadu-env/bin/python scripts/eenadu_sarvam_fetch.py 27-11-2026 4,5,6      # or: all
  (SARVAM_API_KEY in the environment.) One Sarvam page call per page; pages already fetched are skipped.

Saved OUTSIDE the repo: ~/eenadu-review/sarvam/<date>/p<N>.json. Used by eenadu_regroup_train.py as a second opinion on
Gemini's regrouping: only blocks where both agree become training labels.
"""
import concurrent.futures, io, json, os, sys, time, urllib.request, zipfile

BASE = "https://api.sarvam.ai"
DRIVE = os.path.expanduser("~/Library/CloudStorage/GoogleDrive-pothulapatisiddhartha@gmail.com/My Drive/sohum-gativani")


def call(key, path, body=None, raw=None, method="POST", headers=None):
    h = dict(headers or {"api-subscription-key": key, "Content-Type": "application/json"})
    h.setdefault("User-Agent", "curl/8.7.1")  # some CDNs 403 Python's default agent
    req = urllib.request.Request(path if path.startswith("http") else BASE + path,
                                 raw if raw is not None else (json.dumps(body or {}).encode() if method == "POST" else None), h, method=method)
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            d = r.read()
    except urllib.error.HTTPError as e:
        sys.exit("HTTP %s from %s: %s" % (e.code, path[:60], e.read()[:300].decode("utf-8", "replace")))
    return d


def one_page(key, src, date, page, out):
    import pymupdf
    path = os.path.join(out, "p%d.json" % page)
    if os.path.exists(path):
        return "p%d: already fetched" % page
    one = pymupdf.open(); one.insert_pdf(src, from_page=page - 1, to_page=page - 1)
    pdf = one.tobytes()
    job = json.loads(call(key, "/doc-digitization/job/v1", {"job_parameters": {"language": "te-IN", "output_format": "html"}}))
    up = json.loads(call(key, "/doc-digitization/job/v1/upload-files", {"job_id": job["job_id"], "files": ["page.pdf"]}))
    info = list(up["upload_urls"].values())[0]
    hdr = {"x-ms-blob-type": "BlockBlob", **{k: v for k, v in (info.get("file_metadata") or {}).items() if isinstance(v, str)}}
    call(None, info["file_url"], raw=pdf, method="PUT", headers=hdr)
    call(key, "/doc-digitization/job/v1/%s/start" % job["job_id"], {})
    st = ""
    for _ in range(40):
        time.sleep(5)
        st = json.loads(call(key, "/doc-digitization/job/v1/%s/status" % job["job_id"], method="GET")).get("job_state")
        if st in ("Completed", "Failed", "Cancelled"):
            break
    if st != "Completed":
        return "p%d: %s" % (page, st)
    dl = json.loads(call(key, "/doc-digitization/job/v1/%s/download-files" % job["job_id"], {}))
    for v in dl["download_urls"].values():
        data = urllib.request.urlopen(urllib.request.Request(v["file_url"] if isinstance(v, dict) else v, headers={"User-Agent": "curl/8.7.1"})).read()
        if data[:2] == b"PK":
            z = zipfile.ZipFile(io.BytesIO(data))
            meta = [n for n in z.namelist() if n.endswith(".json") and "metadata" in n]
            if meta:
                open(path, "wb").write(z.read(meta[0]))
                return "p%d: %d blocks" % (page, len(json.load(open(path))["blocks"]))
    return "p%d: no layout in result" % page


def main():
    import pymupdf
    date, which = sys.argv[1], sys.argv[2]
    key = os.environ.get("SARVAM_API_KEY") or sys.exit("set SARVAM_API_KEY in this terminal")
    key = "".join(c for c in key if 32 < ord(c) < 127)  # a pasted key can carry an invisible character (U+2028)
    src = pymupdf.open(os.path.join(DRIVE, "Eenadu_TELANGANA_%s.pdf" % date))
    pages = list(range(1, len(src) + 1)) if which == "all" else [int(p) for p in which.split(",")]
    out = os.path.expanduser("~/eenadu-review/sarvam/%s" % date); os.makedirs(out, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(3) as ex:   # pymupdf docs are not thread-safe: each worker reopens the PDF
        futs = [ex.submit(lambda p=p: one_page(key, pymupdf.open(os.path.join(DRIVE, "Eenadu_TELANGANA_%s.pdf" % date)), date, p, out)) for p in pages]
        for f in futs:
            try:
                print(f.result())
            except Exception as e:  # noqa: BLE001
                print("failed:", str(e)[:150])


if __name__ == "__main__":
    main()
