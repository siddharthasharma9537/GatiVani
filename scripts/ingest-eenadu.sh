#!/usr/bin/env bash
# Feed Eenadu Telangana PDFs from the owner's Drive folder into the shared
# Paper tab, through the same pipeline-start function the app's Upload uses.
#
# The Paper tab shows the newest newspaper that has articles, so ingesting is
# all it takes; no app change. PDFs are processed oldest first so the newest
# edition ends up on top. Editions already ingested are skipped.
#
# Looks in every folder of the Drive, not only DRIVE_DIR.
# Env:
#   RCLONE_CONFIG   rclone config with a remote that can read the Drive folder
#   DRIVE_DIR       preferred folder when a date exists in several (default sohum-gativani)
#   SINCE           first date to consider, dd-mm-yyyy (default 28-11-2026)
#   DRY_RUN=1       list what would be ingested, upload nothing
#   MAX             most editions per run (default 3, keeps cost and storage bounded)
set -euo pipefail

BASE=https://ziebgspujtdzkiwyybsa.supabase.co
# The public anon key, the same one the app ships with.
ANON=${SUPABASE_ANON_KEY:-eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InppZWJnc3B1anRkemtpd3l5YnNhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTA0ODE5NjMsImV4cCI6MjEwNjA1Nzk2M30.wEqY7dttS1hitsZCZSC0GXFyqeiFUb8jdVlYG-toRmU}
DRIVE_DIR=${DRIVE_DIR:-sohum-gativani}
SINCE=${SINCE:-28-11-2026}
MAX=${MAX:-3}
H=(-H "apikey: $ANON" -H "Authorization: Bearer $ANON")
iso() { echo "${1:6:4}-${1:3:2}-${1:0:2}"; }   # dd-mm-yyyy -> yyyy-mm-dd

# Search every remote's whole Drive (all folders) for the daily PDFs. If the
# same date exists in several places, prefer the one inside DRIVE_DIR, else the
# first found. Output lines: date<TAB>remote<TAB>path, oldest first.
list() {
  for R in $(rclone listremotes); do
    # Diagnostics on stderr: which remote, how many files it can see, how many match.
    all=$(rclone lsf "$R" -R --files-only 2>/tmp/rclone.err | tee /tmp/rclone.all | wc -l)
    hit=$(grep -cE '(^|/)Eenadu_TELANGANA_[0-9]{2}-[0-9]{2}-[0-9]{4}\.pdf$' /tmp/rclone.all || true)
    echo "remote ${R} ($(rclone config show "${R%:}" 2>/dev/null | grep -E '^(type|scope)' | tr '\n' ' ')): sees $all file(s), $hit Eenadu_TELANGANA PDF(s)" >&2
    [ ! -s /tmp/rclone.err ] || { echo "rclone errors for ${R}:" >&2; head -5 /tmp/rclone.err >&2; }
    awk -v R="$R" -v D="$DRIVE_DIR/" '{n=split($0,a,"/"); f=a[n]}
          f ~ /^Eenadu_TELANGANA_[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]\.pdf$/ {
            d=substr(f,18,10); print substr(d,7,4) substr(d,4,2) substr(d,1,2) "\t" (index($0,D)==1?0:1) "\t" d "\t" R "\t" $0 }' /tmp/rclone.all
  done | sort -t$'\t' -k1,1 -k2,2n | awk -F'\t' '!seen[$1]++' | cut -f3-
}

done_n=0
while IFS=$'\t' read -r d remote path; do
  f=Eenadu_TELANGANA_$d.pdf
  [ "$(iso "$d" | tr -d -)" -ge "$(iso "$SINCE" | tr -d -)" ] || continue
  title="Eenadu TELANGANA $(echo "$d" | tr - ' ')"   # what pipeline-start derives from the file name
  id=$(curl -fsS "${H[@]}" --get "$BASE/rest/v1/newspapers" \
        --data-urlencode "select=id" --data-urlencode "title=eq.$title" --data-urlencode "limit=1" | jq -r '.[0].id // empty')
  # Skip an edition that was ever started, with or without articles. Skipping only
  # when it had articles re-uploaded the same ~30 MB PDFs every day while the page
  # workers kept failing, and each retry downloaded the whole file again (egress).
  # To retry an edition on purpose, delete its newspapers row first.
  if [ -n "$id" ]; then echo "skip $f (already started or in the Paper tab)"; continue; fi
  if [ "${DRY_RUN:-}" = 1 ]; then echo "would ingest $f (from $path)"; done_n=$((done_n+1)); [ "$done_n" -lt "$MAX" ] || break; continue; fi
  tmp=$(mktemp -d); rclone copyto "${remote}${path}" "$tmp/$f"
  echo "ingesting $f ($(du -h "$tmp/$f" | cut -f1))"
  curl -fsS "${H[@]}" -X POST "$BASE/functions/v1/pipeline-start" -F "document=@$tmp/$f;type=application/pdf" | jq -c .
  rm -rf "$tmp"
  done_n=$((done_n+1)); [ "$done_n" -lt "$MAX" ] || break
done < <(list)
echo "done: $done_n edition(s) started"
