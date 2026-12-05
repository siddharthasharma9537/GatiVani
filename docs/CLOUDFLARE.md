# GatiVani web hosting on Cloudflare

Live site: https://gativani.sohum.cc (`gativani.sohum.cloud` redirects to it with a 308, by the separate `gativani-redirect` Worker).

- Worker `gativani`, Cloudflare account `3a0b9fc93ebc2b62e45a6ec9fd5a8d17`, custom domain `gativani.sohum.cc` (all in `wrangler.jsonc`).
- The Flutter web build (`packages/app/build/web`) is served as static assets with a single-page-app fallback. There is no Worker script and no backend secret; Supabase (data, functions, sign-in) is separate.
- `packages/app/web/_headers` adds `X-Content-Type-Options: nosniff`, `X-Frame-Options: SAMEORIGIN` and `Cache-Control: no-cache` for `flutter_service_worker.js`. `packages/app/web/.assetsignore` keeps `.last_build_id` out of the upload. There is no CSP and no COOP/COEP.
- Deploys so far, both by hand with wrangler: `a5d3bb9b-c0be-44a0-b058-ef723ed082aa` (2026-10-15, predates the upload fix and the on-device voice) and **`ed6a4502-9db6-4420-8279-272080217529` (2026-12-05, `main` at `c2bc0b8` plus the files in this PR)**. To go back to the October build: `npx wrangler@4.151.0 rollback a5d3bb9b-c0be-44a0-b058-ef723ed082aa`.
- `.github/workflows/deploy-web.yml` deploys to the Worker, **manually triggered only**, and needs the secret `CLOUDFLARE_API_TOKEN` (not set today). The old Vercel deploy is gone: the Vercel team is blocked, so the DNS "roll back to Vercel" path in earlier notes no longer works.

## On-device voice on this hosting

Checked by running the stream probe in a browser with these exact headers (nosniff, SAMEORIGIN, no CSP/COOP/COEP): the voice pack downloaded from Hugging Face and verified, the model loaded, and sentences played with different clips. ONNX Runtime Web runs without COOP/COEP (single-threaded, in its own worker). It loads `ort.min.js` and its WASM from `cdn.jsdelivr.net`, so that host must stay reachable. The voice pack comes from `huggingface.co` (public, CORS open). A default build keeps the cloud voice (`ONDEVICE_TTS=optin`); to take the on-device options out of a release build, build with `--dart-define=ONDEVICE_TTS=off`.

## Release runbook (owner, one step at a time)

Needs: this repo on `main` (with this file), Flutter 3.44.0 stable (`flutter --version`), **Node 22 or newer** (wrangler 4.151.0 refuses to run on Node 20: `source ~/.nvm/nvm.sh && nvm use 22`, then `node --version`), and a Cloudflare sign-in with access to the account above (`npx wrangler@4.151.0 login`, or an API token in `CLOUDFLARE_API_TOKEN`). The build needs no secrets.

1. `cd ~/Workspace/gativani && git checkout main && git pull` (the config files are only on `main` once this PR is merged; the 2026-12-05 release was built from this PR's branch, which is `main` plus them) and check `git log -1` is the commit you mean to release.
2. `cd packages/app && flutter clean && flutter pub get`
3. `flutter build web --release` (no `--dart-define`). Then `ls build/web/_headers` should list the file (`version.json` stays 2.0.0+2 until `pubspec.yaml`'s version changes, so do not use it to tell builds apart).
4. `cd ../..` (repo root, where `wrangler.jsonc` is) and note what is live now: `npx wrangler@4.151.0 deployments list`. Write down the current version id (rollback target).
5. Dry run: `npx wrangler@4.151.0 deploy --dry-run` (shows the asset count, uploads nothing).
6. Deploy: `npx wrangler@4.151.0 deploy`.
7. Verify: `curl -s https://gativani.sohum.cc/main.dart.js | grep -c indic-tiny-tts-telugu` prints 1 or more (it printed 0 before this release); `curl -sI https://gativani.sohum.cc/ | grep -i x-frame` shows SAMEORIGIN; then open the site in a private window, reload, check Menu → Settings shows a Voice block and the Online voice is selected, sign in with Google, play a story (cloud voice), and check the browser console for errors. Optional: choose On-device, Download, play.
8. Roll back if something is wrong: `npx wrangler@4.151.0 rollback <version-id from step 4>` (or Cloudflare dashboard → Workers → gativani → Deployments → pick the old version → Rollback). To release without the on-device options, rebuild with `--dart-define=ONDEVICE_TTS=off` and deploy again.

Visitors who already have the site open may keep the old build until they reload (Flutter's service worker).
