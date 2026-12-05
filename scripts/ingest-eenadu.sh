#!/usr/bin/env bash
# Feed Eenadu Telangana PDFs from the owner's Drive folder into the shared
# Paper tab, through the same pipeline-start function the app's Upload uses.
#
# The Paper tab shows the newest newspaper that has articles, so ingesting is
# all it takes; no app change. PDFs are processed oldest first so the newest
# edition ends up on top. Editions already ingested are skipped.
#
# Env:
#   RCLONE_CONFIG   rclone config with a remote that can read the Drive folder
#   DRIVE_DIR       folder name in My Drive (default sohum-gativani)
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

remote=""
for R in $(rclone listremotes); do
  if rclone lsf "${R}${DRIVE_DIR}" --files-only >/dev/null 2>&1; then remote=$R; break; fi
done
[ -n "$remote" ] || { echo "::error::no rclone remote can read $DRIVE_DIR"; exit 1; }

list() { rclone lsf "${remote}${DRIVE_DIR}" --files-only \
  | grep -E '^Eenadu_TELANGANA_[0-9]{2}-[0-9]{2}-[0-9]{4}\.pdf$' \
  | awk -F_ '{d=$3; sub(/\.pdf/,"",d); print substr(d,7,4) substr(d,4,2) substr(d,1,2) " " $0}' | sort | cut -d' ' -f2; }

done_n=0
while read -r f; do
  d=${f#Eenadu_TELANGANA_}; d=${d%.pdf}
  [ "$(iso "$d" | tr -d -)" -ge "$(iso "$SINCE" | tr -d -)" ] || continue
  title="Eenadu TELANGANA $(echo "$d" | tr - ' ')"   # what pipeline-start derives from the file name
  id=$(curl -fsS "${H[@]}" --get "$BASE/rest/v1/newspapers" \
        --data-urlencode "select=id" --data-urlencode "title=eq.$title" --data-urlencode "limit=1" | jq -r '.[0].id // empty')
  if [ -n "$id" ]; then
    n=$(curl -fsS "${H[@]}" --get "$BASE/rest/v1/articles" \
          --data-urlencode "select=id" --data-urlencode "newspaper_id=eq.$id" --data-urlencode "limit=1" | jq length)
    [ "$n" -eq 0 ] || { echo "skip $f (already in the Paper tab)"; continue; }
  fi
  if [ "${DRY_RUN:-}" = 1 ]; then echo "would ingest $f"; done_n=$((done_n+1)); [ "$done_n" -lt "$MAX" ] || break; continue; fi
  tmp=$(mktemp -d); rclone copyto "${remote}${DRIVE_DIR}/$f" "$tmp/$f"
  echo "ingesting $f ($(du -h "$tmp/$f" | cut -f1))"
  curl -fsS "${H[@]}" -X POST "$BASE/functions/v1/pipeline-start" -F "document=@$tmp/$f;type=application/pdf" | jq -c .
  rm -rf "$tmp"
  done_n=$((done_n+1)); [ "$done_n" -lt "$MAX" ] || break
done < <(list)
echo "done: $done_n edition(s) started"
