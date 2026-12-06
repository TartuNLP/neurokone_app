# Application audit — Android, iOS, macOS (2026-06)

Full audit of the app and native code: correctness, privacy/security,
performance, UI. Items marked **FIXED** landed on this branch (commit subjects
in parentheses); the rest are proposals with rationale. Severity: C critical,
H high, M medium, L low.

## Fixed on this branch

| # | Sev | Finding | Resolution |
|---|---|---|---|
| 1 | C | Android did not compile: `if word.matches(…)` without parens (Processor.java:661) plus two illegal `\.` escapes in regex literals (lines 100, 698) — broken since commit `c0ce279` | FIXED ("Fix Android compile errors…"); CI debug-APK job now catches this class of break |
| 2 | C | **User text logged by the system TTS engines.** Requests arrive from any app (screen readers, WhatsApp voiceover); full text/SSML/sentences were written to logcat (`Konesuntees.java`, `Processor.java`) and the unified log (`EestiTtsUnit.swift`, `Processor.swift`, `Synthesizer.swift` — encoded ids are trivially decodable) | FIXED — logs carry lengths/counts only; rule recorded in CLAUDE.md |
| 3 | C | **The Flex dependency.** FastSpeech2 was exported with `training=True` on two `Dropout(0.5)` layers (the fork's `_inference`); those two `RandomUniform` nodes forced the giant Flex/select-tf-ops runtime on every platform. Listening tests showed the dropout noise actually serves as prosody texture (a deterministic export sounds flatter), so the stochastic behavior is kept *by choice* — re-exported via builtin `RANDOM_UNIFORM`/`RandomUniformLike`, no Flex anywhere; deterministic alternates retained as `*.det.*` | FIXED — re-export from the original checkpoint (tools/models/), parity within the original's own run-to-run noise floor |
| 4 | C | **Postnet silently skipped on every platform.** The old model exposed 5 outputs; Dart/Java/Swift all read output 0 = `mel_before` (pre-postnet). Confirmed by dtype layout; delta quantified in `tools/models/out/parity_report.json` (`postnet_skip_mae` ≈ the model's own noise floor) | FIXED — new model has a single `mel` (= mel_after) output, so "read output 0" became correct everywhere |
| 5 | H | `audio_player.dart` spun in await-less `while {continue;}` loops — blocked the UI isolate at 100% CPU for each clip's duration and force-wrote `player.state` | FIXED — event/Future-based waits with the same timing margins; WAV write made async; player disposed with the page |
| 6 | H | Whole-page `setState` on every keystroke (text-field listener) | FIXED — rebuild only when emptiness changes (the only UI dependency) |
| 7 | H | Stale model copies survive app updates: `_copyModel` skipped existing files forever, which would have shipped the old Flex model to a Flex-less runtime | FIXED — size-compare refresh |
| 8 | M | Missing `SafeArea` (notch devices), voice-name `TextOverflow.visible`, fixed 52px voice tiles ignoring text scale, speed slider at 45% of screen width on tablets/landscape | FIXED in `page_view.dart`/`main_page.dart` |
| 9 | M | Dart version codes never expanded ("1.7.0" → "üks koma seitse koma null"): partial-regex match let the decimals branch eat the token; Java split version codes on spaces instead of dots | FIXED — whole-token matching aligned with Swift; locked by `test/processor_test.dart` |
| 10 | M | `ukj`/`vkj` abbreviation data contained a stray `);` that was spoken aloud (Java only) | FIXED |
| 11 | M | iOS extension memory behavior: render-thread busy-wait, unbounded FastSpeech2 input length (quadratic attention memory), hard-spliced vocoder chunk overlaps, crash on unknown voice/symbols | FIXED — ported from the `ios-mem-fixes` worktree into `apple/Shared/` (clause cap 120 chars, crossfade, silence-until-ready render, fallbacks); `cancelSpeechRequest` now drops queued audio |
| 12 | M | Extension version drift risk: `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` were hardcoded per target (App Store rejects mismatches) | FIXED — all Apple targets read `FLUTTER_BUILD_NAME/NUMBER` from pubspec |
| 13 | M | No release signing on Android (debug keys TODO) | FIXED — `key.properties`-driven config + CI secrets (RELEASING.md) |
| 13b | H | Speech extension stuffed silence into the output timeline: the render host pulls offline at ~75x realtime and records whatever the AU returns, so the async synthesis pipeline turned its own latency into recorded silence (a 2.5s sentence rendered as a 47-91s clip with ~22s leading silence via `AVSpeechSynthesizer.write`) and the request never signalled completion | FIXED — synthesis completes synchronously inside `synthesizeSpeechRequest` (XPC thread, RTF≈0.02), no-data renders return 0 bytes, completion flag set when drained; verified 3.69s clip for a 3.7s sentence end-to-end through the system |
| 13c | — | **macOS "Speak Selection" auto-routing does not pick the voice on a locally sideloaded build** (open issue, not an app defect). Exhaustively bisected on the test Mac via `AXVisualSupportAgent`/`runningboardd` console logs: ruled out locale (`AppleLocale` was `et_ES`→corrected to `et_EE`), the per-language binding (hand-wrote an exact `et-EE → …neurokone…` entry), caches (full reboot), and the `get-task-allow`/debuggable flag (re-signed without it). In every case the agent still launched Apple's multilingual `MauiAUSP` (English) for an `et-EE` utterance and never selected our voice. It is NOT a load failure (the Settings preview spawns our appex fine) and NOT language detection — it's the agent's voice **selection** declining a sideloaded, Apple-Development-signed third-party provider even with a correct binding. | Voices work in every other path (in-app synthesis, `AVSpeechSynthesizer(voice:)`, the Settings preview, any app that selects the voice by name, iOS, Android). Remaining untested variable = hardened-runtime + **notarization / App-Store provenance**, i.e. the real shipping signature. **Validate the Speak Selection path from a notarized/Developer-ID or Mac App Store build**; if it still fails there, file Apple Feedback (3rd-party `et` Speak Selection) — the voices remain fully usable everywhere else. See CLAUDE.md macOS gotcha #7. |

### Found during testing

| # | Sev | Finding | Resolution |
|---|---|---|---|
| 13d | C | **In-app TFLite inference crashed on every platform** (`reshape.cc: num_input_elements != num_output_elements (N != 1)`, Android *and* iOS). The TFLite converter reordered the re-exported FastSpeech2 inputs (`energy_ratios` at index 0, `input_ids` at index 4), but the Dart/Java paths address inputs **positionally** — so the N token IDs were written into a scalar tensor. Missed earlier because the Python parity harness and the ONNX extension both feed **by name**; only the positional TFLite path broke. | FIXED — `tools/models/02_export.py` now restores the contract input order (`reorder_tflite_inputs`) and asserts it; the shipped `assets/fastspeech2-est.tflite` was reordered in place. Verified positional inference works with XNNPACK on (the Dart path) and off. No app-code change needed. |

### Android target API level (2026-08)

| # | Sev | Finding | Resolution |
|---|---|---|---|
| 25 | C | **Play would have blocked the release.** `targetSdk`/`compileSdk` followed `flutter.targetSdkVersion`, which is **35** on the pinned Flutter 3.29 — but Google Play requires **target API 36 (Android 16)** for all app updates submitted from **2026-08-31** (extension possible to 2026-11-01). Verified against the baseline AAB: `targetSdkVersion="35"`. | FIXED — `compileSdk`/`targetSdk` pinned to 36, AGP 8.7.0→**8.9.1** (first release supporting `compileSdk 36`), Gradle 8.10.2→**8.13**, Kotlin 1.8.22→**2.1.0**; stale `buildToolsVersion = "34.0.0"` pin dropped (AGP picks its own). Release AAB rebuilt: `targetSdkVersion="36"`, `minSdkVersion="21"`. **2026-12:** on Flutter 3.44.9 the pins are gone; the Flutter defaults are compileSdk/targetSdk 36 and minSdk **24** (debug APK verified: 24/36/36). |
| 26 | H | **Estonian tutorial GIF failed to load in Mac-built releases.** `assets/tutorials/muuda_hääl.gif` was tracked under **both** its NFC (`c3a4`) and NFD (`61 cc88`) spellings since commit `4fea6e0`. macOS collapses the two paths onto one physical file, so `flutter build` emitted only the **NFD** AssetManifest key while `lib/variables.dart:44` requested the **NFC** one → `Unable to load asset` for the Estonian "Neurokõne süsteemi hääle vahetamine" tutorial. Linux CI checked out both as separate files, masking the bug there while shipping 1.7 MB twice. Also made `git checkout` of the branch fail on APFS. | FIXED — renamed to ASCII `muuda_haal.gif` (matching sibling `muuda_mootor.gif`), both stale index entries removed, reference updated. Rule recorded in CLAUDE.md. |
| 27 | M | **In-app version string was stale.** `lib/variables.dart` hardcoded `appVersion = 'v1.9.1'` while `pubspec.yaml` said `1.9.2+23` — the instructions-page footer would have shipped showing the previous version. Missed by the `1.9.2+23` bump commit because the constant duplicates the pubspec value. | FIXED — bumped to `v1.9.2`; comment added tying it to pubspec. Proposal #28 below removes the duplication. |

Checked and clean for API 36 (no change needed): no `PendingIntent`, `BroadcastReceiver`,
foreground service or exact-alarm use in the Java engine; no `screenOrientation`/
`resizeableActivity` locks (Android 16 ignores those on large screens); predictive back
already opted in via `enableOnBackInvokedCallback`; edge-to-edge was already enforced at
targetSdk 35, so 36 changes nothing there. All bundled `.so` are ≥16 KB-page aligned
(`libapp`/`libflutter` 2\*\*16, LiteRT + datastore 2\*\*14), so the 2027-02-01 Play
16 KB requirement is already met.

### Found during on-device testing (2026-08)

Emulator (API 35, arm64) + macOS. Method: drive the real system paths, not the app's
own buttons — Android via Settings ▸ Text-to-speech output ▸ Play with Neurokõne as
the default engine; macOS via `AVSpeechSynthesizer.write` against the extension's
voice ids. **Note the harness trap:** `write()` delivers its callbacks on the main
queue, so a blocking semaphore wait yields zero frames for *every* voice, Apple's
included — always run an Apple-voice control before concluding anything about ours.

| # | Sev | Finding | Resolution |
|---|---|---|---|
| 29 | H | **A partial model load latched the engine into a permanent crash loop.** In `Konesuntees.onLoadLanguage` the vocoder's `try` set `isInit = true` on its own success even when `new FastSpeechModel(...)` had already thrown, and `mCurrentLanguage` was assigned unconditionally afterwards. So a failed synth load left `isInit=true` with `mModule == null`, and every later `onLoadLanguage` returned early at the "already loaded" check and never retried — every request then died with `NullPointerException: FastSpeechModel.setVoice(int) on a null object reference` (`Konesuntees.java:169`), killing the service. Reproduced by planting an invalid model. | FIXED — `synthLoaded`/`vocLoaded` tracked separately, `isInit = synthLoaded && vocLoaded`, failed models nulled, `mCurrentLanguage` left unset on failure so the next call retries, `LANG_NOT_SUPPORTED` returned, plus a null guard in `onSynthesizeText` that calls `callback.error()`. Verified on device: load failure now logs `Model loading incomplete (synth=false, vocoder=true)`, retries on the next request, and crashes 0 times; restoring a good model recovers with no reinstall. |

### Found during on-device benchmarking (2026-12)

Emulator (API 35, arm64), profile build, media volume muted. Method: type a 4-sentence
text in the app and press Räägi via `adb input`. audioplayers releases its `MediaPlayer`
after every clip, so each clip that plays shows up as one `new player … type:android.media.MediaPlayer`
entry in `dumpsys audio`'s "playback activity" event log, with its lifetime.

| # | Sev | Finding | Resolution |
|---|---|---|---|
| 32 | H | **In-app speech stopped after the first sentence or two (shipped in 1.9.2 and 1.9.3).** `TtsPlayer.playAudio` waited for the previous clip with `player.onPlayerComplete.first.timeout(grace, onTimeout: () {})`. `onPlayerComplete` is a `Stream<void>` statically but a `Stream<AudioEvent>` at runtime (audioplayers 6.4.0 returns `eventStream.where(…)`), so Dart's covariant parameter check rejected the `() => Null` callback the moment `timeout()` was *called*, not when it fired: `Unhandled Exception: type '() => Null' is not a subtype of type '(() => FutureOr<AudioEvent>)?' of 'onTimeout'`. That call happens whenever the next clip is ready while the previous one is still playing (the normal case), so the exception aborted `Tts._nativeSynthesis` and the rest of the text was never spoken. The analyzer cannot see this. Introduced by `9353d82`, the fix for #5. | FIXED — `try { await …first.timeout(grace); } on TimeoutException catch (_) {}`, grace logic unchanged; there are no other `onTimeout`/`orElse`/`catchError` callbacks in `lib/`. Verified on the emulator: the unfixed build threw in 3/3 runs and played only clip 1 of 4; the fixed build played all 4 clips back to back (lifetimes ~1.75/2.17/1.66/1.36 s, gaps ≤15 ms) with zero `E flutter` lines in 5/5 runs. |

## Report-only findings (proposed fixes)

| # | Sev | Finding | Proposal |
|---|---|---|---|
| 14 | M | **Tri-language text-processor duplication.** `processors.dart` / `Processor.java` / `Processor.swift` are hand-kept copies (~800 lines each); this audit alone found three divergences (#9, #10, Swift whole-match vs Dart partial). | Single source of truth. Pragmatic option: generate the data tables (abbreviations, alphabet, currencies, symbols) from one JSON into all three languages; ambitious option: move processing into one Rust/C++ core via FFI. The Piper plan (tools/piper/) reduces the surface too (no per-platform mel handling). |
| 15 | M | **Emails are not expanded** — `@` reaches the encoder and is silently dropped ("info@ut.ee" → "info ut.ee"). Documented by a KNOWN-GAP test. | Add an email rule to the preprocessors ("ät"-spelling or spell-out), in all three implementations (or after #14, once). |
| 16 | M | `FastSpeechModel.java` allocates a fixed `FloatBuffer.allocate(300000)` (~43 s of mel) — silent truncation for extremely long single sentences. | Size from the model's reported output shape after `allocateTensors`, or split sentences Android-side like the Apple extension does (clause cap). |
| 17 | M | `Synthesizer.swift` returns empty audio on synthesis failure (logged, not surfaced); the request just completes silently. | Acceptable UX for now; if desired, report via `AVSpeechSynthesisProviderAudioUnit`'s error path so the system can fall back to another voice. |
| 18 | M | iOS in-app synthesis still runs fp32 TFLite models from `assets/` while the extension uses its own ONNX models (int8 FastSpeech2 + fp32 vocoder, 23MB) — two model copies ship in the iOS IPA (~92MB combined). | Either route the in-app path through the system voice on iOS too (like macOS now does), or move the Flutter path to ONNX (onnxruntime has Dart bindings via `flutter_onnxruntime`); both would let `assets/*.tflite` ship only on Android. |
| 19 | L | `MaterialStateProperty` deprecations (header.dart, instructions_page.dart), non-lowerCamelCase identifiers — the 30 analyzer infos gating `--no-fatal-infos` in CI. | Mechanical `WidgetStateProperty` migration; rename or `// ignore:` the naming infos. |
| 20 | L | Dead `about` route + `AboutPage` (registered, never navigated). | Delete or wire into the menu. |
| 21 | L | `EestiTtsUnit.swift:200` uses a semaphore inside a `Task` (Swift 6 error-to-be); flutter_tts macOS has similar warnings. | Replace `outputMutex` with an actor or `OSAllocatedUnfairLock` when adopting Swift 6. |
| 22 | L | Tutorial GIFs are 29MB of the APK/IPA. | Re-encode as H.264/WebP (~5-8x smaller), or stream from the website. |
| 23 | L | `is_first_run`, `localization`, `dropdown_button2` pins are old; `flutter pub outdated` lists 59 constrained packages. | Routine dependency refresh after this branch lands. |
| 24 | L | Repo weight: `.git` ~674MB (binary model history); models/GIFs committed directly. | Consider `git lfs migrate` next time history is rewritten anyway; not urgent — CI uses shallow clones. |
| 30 | H | **`_copyModel`'s staleness check cannot see a same-size model change.** It refreshes the engine's copy only when `file.lengthSync() != asset.lengthInBytes`, but the input-order fix (#13d) changed tensor order *without* changing the file size — `ce5c24f` and `5701d76` are both exactly 64,630,540 bytes. Proven on device: planting the pre-fix model, relaunching the app (mtime unchanged — no refresh) and synthesizing reproduces `reshape.cc:94 num_input_elements != num_output_elements (5 != 1)` at `FastSpeechModel.getMelSpectrogram`. Production upgraders are safe *by luck* (1.9.1's model is 64,624,968 bytes, so sizes differ); any device that ran an intermediate branch build keeps the broken model forever. Note #7 claims this class of bug is already fixed — it is not. | Compare content, not length: store a sidecar stamp next to the copy holding a digest of the asset (the bytes are already in memory in `_copyModel`, so no extra read) or the build number, and re-copy on mismatch. Until then: **clear app data on any test device that ran a pre-fix build.** |
| 31 | M | **First-run trap on Android.** The engine is unusable until the app has been opened once *and* the ~64 MB model copy has finished, because `Konesuntees` loads from `getFilesDir()` while the copy is done by the Flutter app. Worse, Android caches the `CHECK_TTS_DATA` result, so Settings ▸ Text-to-speech leaves **Play greyed out** (`enabled=false`, confirmed in the UI tree) until Settings is reopened after the copy completes. A user who installs, selects the engine and taps Play sees a dead button with no explanation. | Surface copy progress in the app (it is currently a fire-and-forget async in `initSystemTts`), and/or have `CheckVoiceData` report the models as not-yet-installed so the framework prompts properly instead of silently disabling playback. |
| 28 | M | `vars.appVersion` duplicates `pubspec.yaml`'s `version:` as a hand-edited constant — it had already drifted a release behind (#27), and nothing catches that. | Read it at runtime via `package_info_plus` (`PackageInfo.fromPlatform().version`), so the pubspec stays the single source of truth as CLAUDE.md claims. Deferred out of the 1.9.2 release to avoid adding a dependency at ship time; alternatively assert it in a unit test. |
| 33 | M | **Peata lets one more sentence play.** `Tts.stopSynthesis()` stops the current clip and sets `stop`, but a `playAudio` call that is already waiting (the `readyAt` `Future.delayed`, or the completion wait from #32) still calls `player.play()` afterwards, so the next synthesized sentence plays in full after the user pressed stop. Seen 2/2 on the emulator after the #32 fix (pressed during clip 2: clip 2 cut short, clip 3 still played, clip 4 did not). Independent of #32; before that fix the exception ended playback anyway. | Have `playAudio` re-check a cancellation flag, or a generation counter that `stopAudio` bumps, after each await and before `play()`. |

## Considered and rejected

- **Model integrity hashes at load time** — the models ship inside store-signed
  bundles; an attacker who can swap them already owns the install. No gain.
- **Certificate pinning for the privacy-policy link** — it opens in the
  external browser; pinning doesn't apply.
- **Bundling Flex ops "just in case"** — defeats the entire point; the
  conversion pipeline (tools/models/README.md) regenerates models instead.

## Platform deltas from this branch (context for reviewers)

- Android release APK: 135.6MB (was ~250MB-class with select-tf-ops + custom
  jniLibs; exact prior size depends on ABI split settings).
- iOS extension: 35.5MB of models (was 68MB) and no SelectTfOps framework;
  ONNX Runtime benchmarked ~5x faster than TFLite fp32 for FastSpeech2 on
  M-series CPU (parity_report.json).
- macOS: app + extension exist again (macOS 14+), one shared Swift codebase
  with iOS under `apple/Shared/`.
