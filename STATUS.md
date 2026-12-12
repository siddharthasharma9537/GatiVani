# GatiVani (గతివాణి) status            updated 2026-11-13 by Desk · GatiVani

Telugu news you can listen to. Repo `siddharthasharma9537/GatiVani`, default branch `main` (last change 2026-09-27, #16). Operating model: sohum-contracts `docs/OPERATING_MODEL.md`.

## Now

- Setup only: this ledger. No build step is running.
- **On-device Telugu TTS (PR #28, branch `feat/on-device-tts`)**: built end to end (normaliser, ONNX runtime for Android/iOS/web, voice pack download with SHA-256, sentence playback with fallbacks, Voice settings). Ran the real voice pack in the browser: real-time factor 0.17-0.20 on a Mac. Not merged, not deployed. Open: native phone checks (RAM, speed, background playback), the model-Python reference comparison and listening by an owner (steps in the PR).

## Next

1. Owner decision on PR #17 (`gativani-actions`, the SoHum/Vāni manifest and four read actions): it is the only open item that unblocks another vertical (Vāni routing GatiVani). See "Waiting on the owner".
2. Decide the fate of PR #3 (45-second playback) and PR #2 (extraction fix). Both conflict with `main` and are 39 and 46 commits behind it; neither can merge as it stands. Likely outcome: re-do the still-wanted parts as fresh, small step sessions from a brief.
3. Tidy: the 11 Dependabot PRs, stale branches and a leftover worktree (proposals below).

## Blocked

- **OCR evaluation** (older session "GatiVani-local-Remote control", 2026-09-08): it needed the real `SARVAM_API_KEY` to capture OCR output and could not read the Supabase secret. Still blocked; no one has supplied a route.
- **OCR reprocess** (older session "OCR accuracy improvements", 2026-08-01): every page failed against Sarvam even though the owner's dashboard showed credits; that session suspected the key deployed in Supabase belongs to a different, exhausted account. Not known to be resolved.
- Telugu wording and TTS voice quality in GatiVani have not been checked by a native reader (per the suite document for the other verticals; not re-verified here for GatiVani).

## Waiting on the owner

Nothing below has been done. All are proposals.

1. **PR #17 (`feat/gativani-actions`)**: merge or not? CI was green on 2026-09-30 and it is mergeable. Merging to `main` runs `deploy-functions.yml`, which deploys **every** edge function to the `sohum` project. Note: `gativani-actions` already shows as ACTIVE (version 1) on the `sohum` Supabase project (read-only check, 2026-10-27), although the suite document says "Built, not deployed". Somebody deployed it by hand from the branch; the owner should confirm that was intended and update the master doc row.
2. **PR #3 and PR #2**: close, or ask for a fresh rebuild? Both are stale and conflicting. #3 removes chunked narration and was never deployed or compiled (its session had no Dart or Deno toolchain); its server migration and function deploy were deliberately left undone.
3. **Dependabot** (#5, #6, #9, #10, #11, #12, #14, #18, #19, #20): merge, batch, or close? Several are major-version jumps (Android Gradle plugin 8 to 9, Kotlin 2.2 to 2.4, `cached_network_image` 3 to 4, `archive` 3 to 4, `file_picker` 11 to 12, `permission_handler` 12 to 13, `go_router` 17 to 18). The three GitHub Actions bumps (#5, #6, #20) are lower risk. Merging a workflow change can affect deploys.
4. **Old Supabase project `gativani`** (ref `jjoxowdvzmlchtfarpbs`): the app moved to the `sohum` project in Phase 3 (#16). The old project is ACTIVE_HEALTHY, has an empty `storage.objects`, and holds two backup tables, `articles_review_backfill_bak` (about 101 rows) and `articles_title_backfill_bak`. Both have row-level security **on** (the earlier claim that it was off is not true today). Pause or delete the old project, or drop the two tables? Not touched.
5. **Orphaned-audio list**: `.cleanup/orphaned-audio.txt` (91 files, 427.6 MB) is not in the repository or in this checkout, and the old project's storage is now empty, so that list is obsolete. No deletion is needed from it. On `sohum`, storage holds 138 audio objects (188 MB) and 41 uploads (180 MB). The `storage-cleanup` function is deployed on `sohum`; the nightly workflow still needs a GitHub secret (per an earlier ledger note; not re-checked). Say if you want it armed.
6. **Sarvam key** for the OCR evaluation: supply it to a step session (or say to skip the evaluation).
7. **Housekeeping, local only**: delete local branches `chore/flutter-app-point-at-sohum` (remote gone, its content is in `main` via #16) and `claude/gativani-analysis-design-3ate8o` (remote gone, merged as #4/#15); `feature/live-discovery` (remote gone), `fix/chunk-gapless-playlist` (never pushed, a reverted rewrite) and the three git stashes are also candidates. Remove the prunable worktree `scratchpad/gativani-main`. Nothing deleted.

## Open pull requests

| # | What | State |
|---|------|-------|
| 17 | `gativani-actions`: SoHum/Vāni manifest and four read actions | Open since 2026-09-30, CI green, mergeable; function already live on `sohum` (see above) |
| 3 | Playback: stop articles dying at about 45 s (removes chunked narration) | Open since 2026-09-02, conflicts with `main`, uncompiled, never deployed |
| 2 | Extraction: stop losing, hiding and scrambling newspaper articles | Open since 2026-08-01, conflicts with `main` |
| 5, 6, 20 | Dependabot: GitHub Actions bumps (checkout 7, setup-cli 3, setup-node 6) | Open |
| 9, 10, 11, 12, 14 | Dependabot: Flutter packages (file_picker, archive, cached_network_image, go_router, permission_handler) | Open |
| 18, 19 | Dependabot: Android Gradle plugin 9.4.1, Kotlin 2.4.20 | Open |

## Live

- Web app `gativani.sohum.cc` (Flutter web on the Cloudflare Worker `gativani`; since 2026-10-17); `gativani.sohum.cloud` redirects to it (308). Source of truth: the GatiVani row in section 3.1 of sohum-contracts `docs/SOHUM_SUITE_AND_CLOUD_CONSOLE.md`.
- Backend: edge functions on the `sohum` Supabase project (`ziebgspujtdzkiwyybsa`), 22 active functions: 21 GatiVani's including `gativani-actions`, plus ChantTracker's `vani-actions`. The `deploy-functions.yml` workflow deploys every function when `main` changes.
- Not verified by this desk: the live site itself, and whether `gativani-actions` answers correctly (only its existence was read).

## Sub-session summaries (operating-model rule 9, added 2026-12-13)

One entry per sub-session that touched GatiVani. Written from each session's transcript and the PR list on 2026-12-13; the rest of this ledger (dated 2026-11-13) is older than these entries and has not been refreshed here.

- **"Load Eenadu Telangana epaper from Drive into Paper tab"** (`local_a131d7cd-d12a-4d16-bd5d-f23446f55c05`, started 2026-12-05 from the lyric/app session). Built: a daily Drive-to-Paper-tab ingest of Eenadu Telangana PDFs, then a converter-first path (Mac script `scripts/eenadu_import.py` plus the `pipeline-import` edge function). Merged: #47 (daily ingest), #48 (Drive diagnostics, read-only Drive secret), #50 (converter-first import). Deployed by hand to the `sohum` project: `pipeline-import` only, because the all-functions deploy fails on the `inbucket` setting in `supabase/config.toml` (rename to `[local_smtp]` suggested, not applied). The 27 Nov Telangana edition was posted (192 articles, per #51's description). Open: #49 (page workers ran out of memory, HTTP 546, which is why the 28 Nov job stayed at 0 of 22 pages; not the Sarvam key), #51 (gate `pipeline-import` with its own `IMPORT_SECRET`; already deployed by hand), #52 (learned story grouping with Gemini labels). Left: the Gemini labelling step returned 404 for `gemini-2.5-flash`, so a current model name is needed; the glyph converter at `~/Workspace/sohum-veda-work/eenadu-glyph` has no measured accuracy and is not used by the hosted pipeline (hosted `pipeline-page` still runs Sarvam OCR). Licence: the Eenadu handoff says to ask Ushodaya Enterprises before hosted use; the owner chose to proceed. Needs the owner: merge calls for #49, #51, #52; the Chrome "Allow JavaScript from Apple Events" setting so the 5 to 6 am Drive job works again.
- **"Paper tab audio with Cloudflare R2"** (`local_d65768cd-b876-4c44-8d47-e813894fb53a`). Built: owner-only prepared Telugu audio for the Paper tab, as code only, in draft PR #30 (migration, Cloudflare Worker, Flutter player, importer, runbook "Land it" steps 0 to 10). Tests it reported: Flutter 126 pass and analyze clean, Worker 9 pass; one test and a migration parse skipped for missing tools; audio never heard on a device or in a browser. Not merged and nothing deployed, applied or created in Cloudflare or Supabase. #30 is stacked on `codex/eenadu-listen-review` (commit `610ba98` is an unreviewed snapshot of Codex's work). The contract PR is sohum-contracts#116, whose section 7 still lists the owner's seven answers as open. Needs the owner: Cloudflare login, R2 token, database connection URL, access token, and the live steps themselves.
- **"Audio in the GatiVani Paper tab (owner-only)"** (`local_28997fd3-ba57-410b-8f68-e81d03310596`, marked failed; created 2026-11-25 in the sohum-contracts folder). The transcript is empty: no messages, no PR, nothing built, merged or deployed. The same work was done in the R2 session above. Safe to archive once HQ has the owner's yes.
