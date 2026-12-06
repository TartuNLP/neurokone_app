# CLAUDE.md — Neurokone app context

> **Rule: keep this file truthful.** Any commit that changes architecture, model formats,
> dependencies, build steps, or invariants described here must update this file in the
> same commit.

Estonian neural text-to-speech (neurokõne) by TartuNLP. One Flutter app + native
**system TTS engines** so the voices work OS-wide (screen readers, WhatsApp voiceover,
read-aloud): Android `TextToSpeechService` (Java), iOS/macOS
`AVSpeechSynthesisProviderAudioUnit` app extensions (Swift).

## Layout

| Path | What it is |
|---|---|
| `lib/` | Flutter app. `lib/synth/` = Dart synthesis pipeline (in-app playback path): `processors.dart` (Estonian text normalization), `text_encoder.dart` (chars→IDs), `native_models/` (FastSpeech2 + vocoder via tflite), `audio_player.dart`, `tts.dart` (entry; routes in-app vs system TTS), `system_channel.dart` (talks to native engine settings). `lib/ui/` = pages, `lib/variables.dart` = voices/strings. |
| `android/app/src/main/java/ee/ut/cs/nlp/neurokone/` | Android system TTS engine. `Konesuntees.java` = the service; `Processor.java`/`Encoder.java`/`FastSpeechModel.java`/`VocoderModel.java` mirror the Dart pipeline. |
| `ios/EestiTtsiOS/` | iOS speech provider extension (being moved to `apple/Shared/`, see Migration). `EestiTtsUnit.swift` = AU, `Synthesizer.swift` = orchestration, `Processor.swift`/`Encoder.swift` mirror the pipeline. |
| `apple/Shared/`, `apple/Models/` | (Migration target) Swift sources shared by iOS+macOS extensions; ONNX model artifacts for Apple targets only — **deliberately not in `assets/`** (pubspec ships all of `assets/` to every platform). |
| `assets/` | `fastspeech2-est.tflite` (**int8 dynamic-range**, 16.5 MB = `tools/models/out/fastspeech2-est.int8.tflite` under the old name), `hifigan-est.v2.tflite` (fp32 — never int8 the vocoder) (shipped to Flutter/Android), tutorial GIFs, icons. |
| `tools/models/` | Offline model conversion/validation pipeline (Python). See its README. |
| `tflite_flutter/` | Vendored fork of the tflite_flutter plugin (flex-delegate era; slated for removal once flex-free models land). |

## Models (cross-platform contract)

- **FastSpeech2** `input_ids[1,N] i32`, `speaker_ids[1] i32`, `speed_ratios[1] f32`,
  `f0_ratios[1] f32`, `energy_ratios[1] f32` → `mel[1,T,80] f32`.
- **HiFi-GAN** `mel[1,T,80] f32` → `audio[1,S,1] f32` @ **22.05 kHz**.
- 10 speakers, index order fixed: Mari, Tambet, Liivika, Kalev, Külli, Meelis, Albert,
  Indrek, Vesta, Peeter. Voice index is part of the model contract.
- 44-symbol character table (pad, punctuation, a–z + šžõäöü, eos) — duplicated in
  `text_encoder.dart`, `Encoder.java`, `Encoder.swift` (+ Python in `tools/models/`).
  **All copies must stay identical.**
- **TFLite input ORDER is part of the contract** (`input_ids, speaker_ids,
  speed_ratios, f0_ratios, energy_ratios`). The Dart (`native_models/`) and
  Java (`FastSpeechModel.java`) paths address inputs **positionally**, and the
  TFLite converter does NOT preserve signature order — `tools/models/02_export.py`
  restores it via `reorder_tflite_inputs` and asserts it. The ONNX (Apple)
  path feeds **by name**, so it is order-independent.
- **Per-platform artifacts.** Android/Flutter: int8 dynamic-range TFLite in
  `assets/` (next bullet).
  Apple extensions (since 2026-12): `apple/Models/fastspeech2-est.int8.onnx`
  (dynamic int8, per-channel, MatMul+Conv only; 18.4 MB) +
  `apple/Models/hifigan-est.v2.onnx` (fp32, 4.8 MB). Both come out of
  `tools/models/` (`04_quantize_onnx.py`, gated by `05_parity.py`). fp16 ONNX
  is NOT a memory saving: ONNX Runtime's CPU EP upcasts fp16 weights to fp32
  at load (and loads ~2x slower). Never int8 the GAN vocoder. The int8 model
  keeps the stochastic dropout (asserted by `04_quantize_onnx.py`).
- **Android/Flutter FastSpeech2 is int8 dynamic-range** (since 2026-12):
  `02_export.py` → `out/fastspeech2-est.int8.tflite`, copied to
  `assets/fastspeech2-est.tflite`. Hybrid builtin kernels (int8 weights,
  per-call activation quantization), float32 I/O, builtin RANDOM_UNIFORM dropout
  kept, input order kept. Gated in `05_parity.py` (DTW mel error vs the
  stochastic floor + length shift). **Never int8 the vocoder.**
  Emulator `Medium_Phone_API_35` (profile build, in-app path, warm): FS2 RTF
  0.119 → 0.018, total RTF 0.244 → 0.150 (the fp32 vocoder now dominates);
  process PSS after load 201 → 165 MB, after 3 presses 445 → 352 MB. System
  TTS service (LiteRT 1.4, XNNPACK off): FS2 RTF 0.307 → 0.046, first call
  921 → 99 ms, service-only PSS ~300 → ~186 MB.
  Full table: `tools/models/README.md` ▸ TFLite int8.
- Original training checkpoints (not in repo): `~/Downloads/Original_models/`
  (TensorFlowTTS `.h5` + yml + `estonian_mapper.json`); training fork:
  `~/Desktop/projects/tts/TensorFlowTTS` (TensorFlowTTS 1.6.1, modified). Never edit the
  fork from this repo's tooling; import via `PYTHONPATH`.

### The Flex-op story (root cause of the macOS saga)

The shipped `fastspeech2-est.tflite` contains the Flex op `FlexRandomUniform`
(2 nodes, `dropout_54/55` — dropout left on at export, so output is stochastic).
TFLite gained builtin `RANDOM_UNIFORM` (op 148) ~TF 2.9, but the app pinned TFLite
**2.5.0**, forcing the giant select-tf-ops/Flex runtime everywhere — and TFLite has
**no official macOS binaries at all**, which sank two previous macOS attempts
(self-built arm64-only dylibs, staged-uncommitted in the main checkout; iOS memory
fixes + fp16 model in worktree `funny-mendeleev-80c401`).

## Runtime matrix (current state)

| Platform | In-app playback | System TTS engine | ML runtime |
|---|---|---|---|
| Android | Dart pipeline (stock `tflite_flutter` ^0.12) | `Konesuntees` Java service | **LiteRT 1.4** (`com.google.ai.edge.litert`, same `org.tensorflow.lite` API), flex-free **int8 dynamic-range FastSpeech2** + fp32 HiFi-GAN, XNNPACK disabled in Java (can't re-prepare after `resizeInput` on dynamic shapes) |
| iOS | Dart pipeline (stock `tflite_flutter`, TensorFlowLiteC 2.12, same int8 asset) | `EestiTtsiOS` appex | **ONNX Runtime** (`onnxruntime-objc` ~1.26), int8 FastSpeech2 + fp32 HiFi-GAN from `apple/Models/`, CPU memory arena + memory pattern off, 2 intra-op threads |
| macOS (14+) | **system TTS only** (no Dart ML runtime) | `EestiTtsMacOS` appex | **ONNX Runtime** (universal arm64+x86_64), same models and session options as iOS |

**Flutter SDK:** **3.44.9** (Dart 3.12), pinned as `FLUTTER_VERSION` in `ci.yml` and
`release.yml`; build locally with the same version. On iOS/macOS, plugins that ship a
Swift package (`path_provider_foundation`, `shared_preferences_foundation`,
`url_launcher_ios`/`_macos`) come in through **Swift Package Manager**; the rest
(`audioplayers_darwin`, `flutter_tts`, `fluttertoast`, `tflite_flutter`,
`window_manager`, `screen_retriever_macos`) and the appexes' `onnxruntime-objc` stay
CocoaPods. Flutter wires its generated package into the **Runner targets only**, so
each appex still links just its own pods.

**Android SDK levels / toolchain:** `compileSdk`/`targetSdk`/`minSdk` follow
`flutter.compileSdkVersion`/`targetSdkVersion`/`minSdkVersion`: **36/36/24** on
Flutter 3.44. **Google Play requires target API 36 for app updates from 2026-08-31**,
so `compileSdk`/`targetSdk` must never drop below 36. Flutter 3.44 refuses to build
with `minSdk` < 23 and warns below 24 (Android 7.0). AGP **8.9.1**, Gradle **8.13**,
Kotlin **2.1.0** still build, with "support will soon be dropped" warnings (3.44 wants AGP ≥ 8.11.1,
Gradle ≥ 8.14, Kotlin ≥ 2.2.20); Flutter 3.50 *requires* AGP ≥ 9.1.1, Gradle ≥ 9.3.1
and Kotlin ≥ 2.4.10. `ndkVersion` stays pinned to 27.0.12077973 (3.44's default is
28.2). Flutter 3.44's Gradle plugin applies `kotlin-android` to every plugin module
that doesn't, so `android/build.gradle.kts` compiles each module's Kotlin at its own
javac target; without that, `tflite_flutter` 0.12.1 (Java 11, a stray `.kt` file)
fails Kotlin's JVM-target check. `android.builtInKotlin=false`/`android.newDsl=false`
in `gradle.properties` were added by Flutter's migrator (AGP 9 opt-outs; AGP 8
ignores them, and the migrator re-adds them if removed). All bundled `.so` are
≥16 KB-page aligned (Play requirement from 2027-02-01), so no NDK work is pending.

Constraints: iOS speech-extension memory cap ≈ **120 MB** (models + activations must fit
⇒ int8 FastSpeech2 + fp32 vocoder with ONNX Runtime's CPU memory arena and
memory pattern **off**, clause splitting at **120 chars**, vocoder chunks
**160 frames / 16-frame overlap with crossfade**). Measured 2026-12, `phys_footprint`, M-series:
Python ORT 1.26 (models + activations only) ~48 MB after load / 57–60 MB
peak, vs 75–98 / 102–141 MB for the previous fp16 + default-options setup;
the real macOS extension (Release build, one voice, `AVSpeechSynthesizer.write`,
then `footprint`) ~82 MB after load and a ~110 MB plateau over long
paragraphs, vs ~168 / ~233 MB for the fp16 build. The objc
`ORTSessionOptions` has no arena/mem-pattern setters and no config key covers
them: `apple/Shared/OrtModel.swift` reaches the raw `OrtSessionOptions*` via
`registerCustomOps(functionPointer:)` and calls the C API's
`DisableCpuMemArena`/`DisableMemPattern` (C API exposed through
`apple/Shared/EestiTts-Bridging-Header.h`, set as `SWIFT_OBJC_BRIDGING_HEADER`
on both extension targets). Apple extension identity must never change:
bundle id `<app>.extension`, AudioComponent type `ausp`, subtype `etts`, manufacturer `TNLP`.

Apple extension lifecycle rules (`apple/Shared/EestiTtsUnit.swift`):
- The system keeps **one AU instance per voice used**, all in the same
  extension process, so the models are **per process, not per instance**
  (`SharedModels`): one `Synthesizer` (two ORT sessions) serves every voice,
  since the voice is only FastSpeech2's `speaker_ids` input. Per-request state
  (voice, rate, pitch, volume) travels with each call (`SpeechSettings`) and
  must never be stored on the shared objects; `Synthesizer.synthesizeSentence`
  serializes inference across instances. With a model set per instance,
  speaking with 4 voices in a row grew the macOS extension to ~610 MB (fp16
  models) / ~239 MB (int8) instead of staying at the one-voice plateau.
- The AU `init` must stay cheap. The system instantiates it for voice scans
  and, when we are not VoiceOver's current voice (Language Detection handing us
  one utterance), possibly cold per utterance. Models load once per process, on
  a background queue, from the first `allocateRenderResources()`;
  `synthesizeSpeechRequest` waits for them (`SharedModels.waitForSynthesizer()`),
  and a failed load completes that request with no audio (the next request
  retries the load).
- `AVSpeechSynthesisProviderVoice.updateSpeechVoices()` is called **only by the
  host apps** at launch (`ios/Runner/AppDelegate.swift`, `macos/Runner/AppDelegate.swift`).
  Never from the extension: every call makes the system rescan (= instantiate
  the AU again), so calling it from `init` re-triggered a rescan per
  instantiation.

Android engine (`Konesuntees.java`): clauses are synthesized on a 2-thread
executor and streamed in `Future` order. Do not reintroduce per-clause threads
with `wait()`/`notify()` ordering — `notify()` wakes an arbitrary waiter, which
deadlocked `onSynthesizeText` (and TalkBack with it) whenever clauses finished
out of order.

## Migration status (2026-06)

Active effort on branch `claude/brave-montalcini-40b041` (plan: ONNX for Apple
extensions, flex-free TFLite for Android/Flutter, CI/CD, audit fixes):

- [x] B0 `tools/models/` conversion pipeline + parity gate (auto-gates PASS). Key facts: shipped FS2 runs Dropout(0.5) at inference — that noise IS the prosody texture (deterministic export sounds monotone; confirmed by listening), so the stochastic behavior ships, now via builtin RANDOM_UNIFORM/RandomUniformLike (no Flex); deterministic alternates kept as `*.det.*`. All platforms used to vocode `mel_before` (postnet skipped) — new models output a single correct `mel`. ONNX I/O names: `input_ids, speaker_ids, speed_ratios, f0_ratios, energy_ratios → mel` and `mel → audio`.
- [x] B1 iOS extension → ONNX Runtime, sources to `apple/Shared/` (device build verified; on-device memory profile pending)
- [x] B2 macOS target + `EestiTtsMacOS` extension resurrected (macOS 14+ floor — set by the onnxruntime-objc pod; builds, PluginKit-registers, AudioComponent "TartuNLP Neurokone" listed; gotchas: (1) Flutter's template applies Pods-Runner at *project* level, so the appex pod xcconfig must strip `$(inherited)` from OTHER_LDFLAGS — handled in macos/Podfile post_install; (2) the AU MUST override `channelCapabilities` ([0,1]) or `auval -v ausp etts TNLP` fails and macOS quarantines the component — voices then never appear; (3) FlutterAppDelegate has no runtime `applicationDidFinishLaunching` — overriding it must NOT call super; (4) **ad-hoc-signed builds are invisible to the speech system** — the TextToSpeech daemon only enumerates provider extensions with a real code signature (Apple Development is enough; `flutter build macos` signs ad-hoc by default, re-sign with `codesign --force -s "Apple Development: …" --entitlements …` app+appex); (5) the render host pulls offline at ~75x realtime and ZERO-FILLS any pull the AU can't serve — synthesis must complete inside `synthesizeSpeechRequest` (XPC thread, blocking is fine at RTF≈0.02) before the host starts pulling, and the no-data render branch must return 0 bytes + `.offlineUnitRenderAction_Complete` when done; (6) the system caches a spawned extension process — `pkill -f EestiTtsMacOS` after reinstalling or old code keeps serving; (7) **macOS "Speak Selection" auto-routing is an open issue on sideloaded builds — voices otherwise work everywhere.** The `AXVisualSupportAgent` daemon picks Apple's multilingual `MauiAUSP` (English) for an Estonian utterance instead of our voice, and never even invokes our appex. Bisected exhaustively via console logs (filter `neurokone`/`AXVisualSupportAgent`/`runningboardd`), ruling out, one decisive test each: locale (`AppleLocale` must be `et_EE`, not `et_ES`; voices advertise the conventional `et-EE`, cf. Apple's `en-US`/`fi-FI` — broadening to bare `et`/`et-ES` does NOT help, only duplicates the Settings section), the per-language binding (`com.apple.Accessibility SpokenContentDefaultVoiceSelectionsByLanguage` — even a hand-written exact `et-EE → …neurokone…` entry is ignored; the UI itself always keys it bare `et` while the agent requests `et-EE`), caches (full reboot), and `get-task-allow` (re-signed non-debuggable). It is NOT a load failure (the Settings preview spawns the appex fine) and NOT language detection. Everything else works: in-app synthesis, `AVSpeechSynthesizer(voice:)`, the Settings preview, any app that names the voice, iOS, Android. The one untested variable is hardened-runtime + **notarization / App-Store provenance** (the real shipping signature), which is the standard reason a system daemon treats a sideloaded copy differently. **Validate Speak Selection from a notarized/Developer-ID or Mac App Store build**; if it still fails there, it's a macOS limitation for 3rd-party `et` voices → Apple Feedback. For LOCAL macOS testing: `flutter build macos` signs ad-hoc, so re-sign app+appex with a real "Apple Development" identity (see runbook) — that's enough for the voices to appear and for every path EXCEPT Speak Selection auto-routing. User runbook: install to /Applications, sign properly, launch once; verify `auval -v ausp etts TNLP` PASSes and `swift -e 'import AVFAudio; print(AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("et") }.count)'` prints 10; voices then appear in System Settings → Accessibility → Spoken Content.)
- [x] B3 Android/Flutter flex-free (LiteRT 1.4, select-tf-ops + jniLibs + vendored fork deleted; stock tflite_flutter ^0.12)
- [x] CI (`.github/workflows/ci.yml`) + release (`release.yml` → Play internal/TestFlight on `v*` tags; see `RELEASING.md`; secrets pending user setup)
- [x] Audit: P0/P1 fixed; full report with remaining proposals in `docs/AUDIT.md`
- Future: **Piper/VITS** retraining plan in `tools/piper/` (GPL stays server-side; char-input mode).
- Pending user verification: GATE 1 on-device iOS extension memory profile; macOS voices in System Settings after a signed run; listening sign-off on `tools/models/out/listen/`.

## Build & verify

```sh
flutter pub get
flutter analyze --no-fatal-infos     # CI gate; infos are tracked in docs/AUDIT.md
dart format --output=none --set-exit-if-changed .   # see note below
flutter test
flutter build apk --debug            # also compiles the Java TTS service
(cd ios && pod install) && flutter build ios --no-codesign
flutter build macos --release        # universal arm64+x86_64
# model pipeline: see tools/models/README.md
```

- `dart format` currently fails on 13 files in `lib/` and `test/`: they predate the
  tall style (Dart ≥ 3.7). Reformat them in one format-only commit once the open
  branches that touch `lib/` have landed. A plain `dart format .` keeps CRLF
  endings, but don't mix a reformat into a functional change.
- `flutter build ios` reports `build/ios/iphoneos/EestiTtsiOS.appex` as its product:
  it takes the build settings of the scheme's last target. The real app is
  `build/ios/Release-iphoneos/Runner.app`, with the appex in `PlugIns/`.

**Xcode 27.** CI is not affected (`macos-15`, Xcode 16).
- Plugin pods declare `MACOSX_DEPLOYMENT_TARGET` 10.14/10.15. Xcode 27 supports only
  12.0+, and a lower target is now a hard error. `macos/Podfile` `post_install` drops
  every pod target below 14.0, so those pods inherit `platform :osx, '14.0'`. This is
  the macOS counterpart of the iOS Podfile's `IPHONEOS_DEPLOYMENT_TARGET` strip. Keep it.
- Xcode 27's `lipo` accepts exactly one arch per `-verify_arch`. Flutter before 3.44.8
  passed `arm64 x86_64` there, so every universal macOS build failed with
  "FlutterMacOS does not contain arm64 x86_64" (flutter/flutter#188625). Don't go
  back below 3.44.8. When testing `lipo` by hand, use `xcrun lipo`: a conda `lipo`
  earlier in the shell PATH still accepts two archs.
- Xcode 27 also prints "error: the following command failed with exit code 0 but
  produced no further output" for plugin pods that emit warnings. That is noise from
  Flutter's `-quiet` build; the build still succeeds.

**Flutter upgrades.** The first build with a new SDK runs Flutter's project migrators.
They rewrite every file they touch with LF endings, so put the CRLF back on files
that had it (`git diff --ignore-cr-at-eol` shows the real change). Then rebuild once
and check that nothing changes again. After an upgrade, recheck the appex link sets:
`otool -L` on each appex binary must list only system libraries, and `xcrun lipo
-archs` on the macOS app and appex must say `x86_64 arm64`. Bump `FLUTTER_VERSION` in
`ci.yml` and `release.yml` in the same change.

Version source of truth: `pubspec.yaml` `version: x.y.z+code` → Android via
`flutter.versionName/Code`; iOS/macOS targets must read
`$(FLUTTER_BUILD_NAME)/$(FLUTTER_BUILD_NUMBER)` (extension Info.plist versions must
match the host app or App Store rejects the build).

## Gotchas

- `Processor.{dart,java,swift}` are 3 hand-kept copies of the same Estonian text
  normalization — a fix in one usually needs porting to all three.
- The TTS engines receive arbitrary user text from other apps — **never log synthesis
  text content** (privacy); log lengths/counts only.
- `aaptOptions { noCompress("tflite") }` is required on Android (mmap'd models).
- The iOS host app uses the **UIScene lifecycle**: `UIApplicationSceneManifest` in
  `ios/Runner/Info.plist` names `FlutterSceneDelegate`, and plugins register in
  `AppDelegate.didInitializeImplicitFlutterEngine`. In `didFinishLaunching` the
  engine, `window` and `rootViewController` don't exist yet, so only engine-free
  setup goes there (`updateSpeechVoices()` does). Flutter's automatic UIScene
  migration only rewrites a stock AppDelegate, so ours was migrated by hand.
- **Asset filenames must be ASCII.** `assets/tutorials/muuda_hääl.gif` was tracked
  under *both* its NFC and NFD spellings; macOS collapses them to one physical file,
  so a Mac-built bundle carried only the NFD key while `variables.dart` asked for the
  NFC one — the Estonian "change system voice" GIF failed to load in locally built
  releases (Linux CI checked out both and silently shipped 1.7 MB twice). Renamed to
  `muuda_haal.gif`. Never add a non-ASCII filename under `assets/`.
- Main checkout (`~/Desktop/projects/tts/neurokone_app`) carries staged-uncommitted
  legacy macOS attempt files — reference only, do not commit or clean without the
  maintainer's say-so.
