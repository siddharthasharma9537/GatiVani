# On-device Telugu TTS: merge-and-test checklist

Status on 2026-12-05. Written by Desk · GatiVani for the owner. **Nothing here has been done**: no merge, no deploy, nothing released. The on-device voice (Indic Tiny TTS Telugu) is built and measured in a browser on one Mac; it has never run on a phone.

Where the work is:

| PR | Base | What it holds | State |
|---|---|---|---|
| #28 | `main` | The whole on-device voice: normaliser, ONNX runtime, voice-pack download, sentence reader, Voice settings, credits | open, **conflicts with `main` (README.md only)** |
| #33 | #28's branch | Web: run the model in a worker so playback does not freeze (gaps 0.9 s → ~85 ms, first sound 3.4 s → 1.3 s) + a measuring probe | draft |
| #34 | #33's branch | Pause length by kind of break (sentence 450 ms, paragraph 650, …) instead of one fixed gap | draft |
| #36 | #34's branch | Cloud voice by default, `ONDEVICE_TTS` build switch, saved voice choice loaded at start (the two fixes below) | draft |
| #32 | `main` | Cloud voice only: read "రూ. 15" as words (`documents-synthesize`) | open |
| #30 | `codex/eenadu-listen-review` | Owner-only prepared Paper audio (local review work) | draft, conflicts |

## 1. Merge order and what users get

1. **Merge #33 into #28's branch, then #34, then #36 into it** (so the three arrive in `main` as one reviewed unit, one deploy event). Alone, #28 on the web is audibly worse: about 0.9 s dead air between sentences and 3.4 s to first sound.
2. **Then #28 into `main`** after the fixes in section 2.
3. **#32 is independent code** (cloud path, a different file) and can go before or after. It does not touch the on-device voice. The two now use *different rupee wording*: #32 leaves amounts with a printed scale word ("రూ. 40 వేల కోట్లు") as they are; the on-device normaliser reads them out and says "కోట్లు రూపాయలు" where "కోట్ల రూపాయలు" is the natural form (known, small fix, not done). Decide one policy before both are live, and note that merging #32 runs `deploy-functions.yml`, which redeploys **every** edge function to `sohum`.
4. **#30 touches the same files as #28** (`playback_service.dart`, `settings_screen.dart`, `strings.dart`, `router.dart`, `pubspec.yaml`) and is already conflicting. Merge #28 first, then rebase #30. #30 and the "Listen" bar in the local review build only exist in the local review build (`EENADU_REVIEW=true`); normal users never see them.
5. What a user sees after #28–#34: a new **Voice** block in Settings (Automatic / On-device / Phone's voice / Online, Female or Male, a voice-pack Download button with progress, Delete, Voice credits). With the pack installed, a story is read sentence by sentence on the device, with the pause rules, with no data use. Playing a story still requires sign-in (unchanged).

## 2. Before merging #28

**Fixed in #36 (found while writing this list; merge #36 with the chain):**
- [x] **Default engine.** Before #36 the default was "Automatic": with no voice pack it used the **phone's own Telugu voice before the cloud voice**, so listeners with a Telugu voice on the device would have stopped getting the cloud voice, and on web a Chrome Telugu voice can be an online Google voice. With #36 the default is **Online (cloud)**; On-device and Phone's voice stay selectable. The cloud default never queries the device's voices.
- [x] **Saved choice is read at start-up.** Before #36 it was read only when Settings or the Listen bar opened. Now `main()` awaits `ensureLoaded()` and `readerFor()` waits for it.
- [ ] Resolve the README conflict of #28 with `main` (still open).

**Review points:** `playback_service.dart` hook (about 150 lines: local state, position, speed, sleep timer, resume); the voice-pack store (hash check, resume, versioned folder, delete); the web runner (worker + BigInt64 tensors); `pubspec.yaml` additions (`flutter_onnxruntime` MIT, `flutter_tts` MIT, `disk_space_plus` MIT-style, `crypto`); the web page loads ONNX Runtime Web from `cdn.jsdelivr.net` (pinned version) the first time someone uses the on-device voice.

**Tests to run:** CI already runs `flutter analyze` and `flutter test` on the PR; locally `cd packages/app && flutter test test/services/tts` (86 tests). Then a manual pass in the browser: Settings → Voice → Download (watch the progress), play a story, pause, resume, seek, Delete.

**Credit text (Indic Tiny is CC-BY 4.0, which requires credit):** shown in **Settings → Voice → Voice credits** (text in `pack_manifest.dart`, `voicePackCredits`): the model, the licence link, the Rasa dataset authors and citation, Vocos, the number tables, and what GatiVani changed. Check it reads well and add the licence link to the About screen if wanted.

**Voice pack hosting (today):**
- Downloaded from **Hugging Face**, `sulabhkatiyar/indic-tiny-tts-telugu`, pinned to commit `55cfc683…` (public, not gated). The model author owns that repo, **not SoHum**. The repo has had later commits (head is now `fa3137cc`), but the pinned commit still downloads (checked today).
- Size **91,021,057 bytes** (about 87 MB): three ONNX files, config, licence. Each file's SHA-256 is checked; a mismatch deletes the file and fails the install.
- If the URL ever disappears, new installs fail with "The download did not finish"; installed users are unaffected. **Recommendation:** copy the six files to a SoHum-owned bucket (R2) and point the manifest there; CC-BY allows it with the credit. That is a decision and some work, not done.
- **Offline or failed download:** the Download button shows an error with Try again (low storage has its own message); a partly downloaded file is kept and resumed on Android/iOS (not on web). Nothing is half-installed: the pack counts as installed only when every file verified. With no pack and no phone voice, playback falls back to the cloud voice (when the engine is Automatic).

## 3. Does merging #28 deploy the web app?

- Pushing to `main` with changes under `packages/app/**` triggers `deploy-web.yml`, which builds the Flutter web app and deploys it to **Vercel**. The repo's secrets (`VERCEL_TOKEN`, `SUPABASE_ACCESS_TOKEN`) are set, so this **will run**.
- The README says the live site is the **Cloudflare Worker `gativani`** and that the Vercel deploy "does not update it", and that how the Worker is updated is not documented in this repo. So: merging should not change what users see on the live site by itself, but it does produce a new Vercel production build, and **I could not confirm how the Worker gets its files**. Owner to confirm that before merging.
- Changes under `supabase/functions/**` (only #32) would redeploy all edge functions.
- When the Worker is eventually updated, users see the Voice block in Settings; stories keep the cloud voice unless the listener picks another (with #36), or the build uses `ONDEVICE_TTS=default`.

## 4. Real-phone measurement plan

**Devices:** one **budget Android** (4 GB RAM or less, Android 10–12, a Snapdragon 6-series class) and one mid-range Android. Same two for repeat runs. **iOS: see below.**

**Build and install without the Play Store:** a **release** (or `--profile`) arm64 build: `cd packages/app && flutter build apk --release --target-platform android-arm64`, then `adb install -r build/app/outputs/flutter-apk/app-release.apk` (USB debugging on). There are **no build flavours**; the app id is `com.example.gativani` and release builds are signed with the debug key, which is fine for this test and **not** for publishing (a real keystore from `key.properties.template` and a real app id are needed before any store release). The ONNX Runtime Android build needs the `proguard-rules.pro` line in the plugin's README (check it is present).

**What to time** (3 runs each; use a 30-sentence article, e.g. the one in `tool/tts_stream_probe/main.dart`, plus one real story):

| Measure | How | Proposed pass |
|---|---|---|
| First sound after tapping Listen, app already open and model loaded / cold start | stopwatch or screen recording | ≤ 2 s / ≤ 4 s |
| Gap per boundary type (silence beyond the pause table) | screen recording + audio waveform, or a timing log | p95 ≤ 250 ms over the table, none > 400 ms |
| Buffer running dry (clip waits for synthesis) | timing log | 0 events in 3 runs |
| Real-time factor per sentence | log (reader falls back to the phone voice if it exceeds 1.0) | ≤ 0.5 on the budget phone |
| Memory | `adb shell dumpsys meminfo com.example.gativani` at start, 5, 20 min | peak ≤ 450 MB budget phone (700 MB mid-range); growth ≤ 10% over 20 min |
| Battery | 10 min of reading, screen dim, battery stats before/after | ≤ 3% per 10 min (the other model's maker claims about 1%; unverified) |
| Thermal | 20 min continuous, `adb shell dumpsys thermalservice` | no throttling status above "light"; real-time factor drift ≤ 20% |
| Screen off / background | lock the screen mid-story | **Not supported today** (no foreground service, no `audio_service`): expect it to stop; record how fast. To pass after the work: keeps playing 10 min screen-off |
| Phone call | call the phone mid-story | pauses within 1 s, resumes after the call |
| Other audio / headphones | start music, unplug headphones, connect Bluetooth | pauses or ducks sensibly, never two voices at once |

The browser probe is web-only, so a small native timing log is needed to get the first three rows exactly (not built; about half a day). Frame drops: Flutter DevTools on the profile build (the signal processing runs on the UI thread).

**iOS (what is needed):** a **physical iPhone** (iOS 16 or later; the simulator does not give honest speed or battery). **Xcode is not installed on the owner's Mac and free disk is about 5 GB; Xcode alone needs 15 GB or more**, so either free disk space or use a cloud Mac build (a GitHub Actions macOS runner producing an ad-hoc build; `ios/ExportOptions.AdHoc.plist` already exists and needs `APPLE_TEAM_ID`). Also needed: an Apple developer account for device signing; the iOS project files are not in the repo (only a plugin registrant), so `flutter create --platforms=ios .` must regenerate them, then set the minimum to iOS 16, static linkage in the Podfile (ONNX Runtime), and `UIBackgroundModes: audio` for background playback. Same table and thresholds as above.

## 5. Native-speaker listening test

- **Files:** the 10 sentences in `~/Desktop/lyric-lite-vs-indic-tiny/`, named `NN_name_indic_tiny_female.wav` and `_male.wav` (and `_lyric_lite.wav` for the other model; ignore if not comparing). Sentences: short, number, rupees, percent, Indian grouping, date, dateline, quote, long, two sentences. Note: the numbers were read as words by the normaliser first.
- **Listener:** one or two native Telugu speakers, headphones, files in random order without the model name.
- **Ask, per sentence (1–5 unless stated):** understandable? natural? any word said wrongly (write it)? any word skipped, repeated or cut off (yes/no)? are numbers and rupee amounts read correctly (yes/no, and what they said)? pauses and pace right? Then: would you listen to this for 5 minutes (yes/no), female or male preferred, and an overall comment.
- **Record:** a table in `~/Desktop/lyric-lite-vs-indic-tiny/verdict.md` (sentence, scores, words wrong), then one summary line per voice in `STATUS.md`. No Eenadu or other newspaper text is in these files.
- **Proposed pass:** median understandable ≥ 4, natural ≥ 3, no wrongly read numbers in sentences 2–6, no skipped words in the 10.
- **Also review:** a 3-minute listen to a real story in the app (Listen bar or the Voice settings route), and the read-out of dates, rupees and percent (my own readings, not checked by a native reader).
- **The Telugu on-screen strings (`vs_*` in `strings.dart`) stay AI proposals** until a native reader approves them; the same for the normaliser's extra readings (rupee, percent, decimal, date, time, ordinal, units). The five intentional differences from the model's own normaliser are listed in `telugu_normalizer_test.dart`.

## 6. Rollback

- **Build switch (in #36):** `flutter build ... --dart-define=ONDEVICE_TTS=off` hides the Voice block, ignores any saved choice and sends every story to the cloud path. `optin` (the default when the flag is absent) keeps the cloud voice by default with the options visible; `default` makes Automatic the default. A later web or app build with `off` is the rollback, no data migration needed (a listener's saved choice is left untouched).
- **Per listener:** Settings → Voice → Online voice, and Delete voice pack.
- **Still missing:** a remote flag that works without shipping a new build (needs a decision on where it lives). Until then, rolling back means a new build or reverting the merge and redeploying (how the Worker is updated is still to be confirmed, section 3). The cloud path was not changed by #28 and keeps working.

## 7. Not yet known

- Anything on a real phone: speed, memory, battery, heat, background behaviour, audio focus; the Dart signal-processing cost on the phone's UI thread.
- iOS at all (never built).
- How the Cloudflare Worker is updated, and whether merging reaches live users.
- Whether the model author will keep the Hugging Face repo available; SoHum has no copy.
- A native speaker's verdict on naturalness, number reading, and the Telugu strings.
- The quote pauses (before/after a quote) in a real run; they are unit-tested only.
- Licence use for a paid app: Indic Tiny is CC-BY 4.0 (credit only). The other model evaluated, Lyric Lite, has a USD 1M revenue limit and is not part of this plan.
