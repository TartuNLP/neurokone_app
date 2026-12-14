# Neurokõne

Estonian neural text-to-speech for Android, iPhone, iPad and Mac, by
[TartuNLP](https://tartunlp.ai), the natural language processing research group of the
University of Tartu.

Neurokõne reads Estonian text, with ten voices to choose from. Everything runs on device
and no data leaves it. Neurokõne also adds its voices to the operating system, so screen
readers (TalkBack, VoiceOver), Select to Speak and other apps can speak Estonian
naturally.

You can also try our online voices at [neurokone.ee](https://neurokone.ee).

## Install

| Platform | Where to get it | Requires |
|---|---|---|
| Android | [Google Play](https://play.google.com/store/apps/details?id=ee.ut.cs.nlp.neurokone) | Android 7.0 or later |
| iPhone and iPad | [App Store](https://apps.apple.com/app/neurok%C3%B5ne/id6673896376) | iOS / iPadOS 16 or later |
| Mac | [build it from source](#building-from-source) | macOS 14 or later, Apple silicon or Intel |

## Features

- Ten voices: Mari, Tambet, Liivika, Kalev, Külli, Meelis, Albert, Indrek, Vesta and
  Peeter.
- Speed from 0.5× to 2.0×.
- Share the speech as a WAV file (in-app voices on Android and iOS).
- Numbers, units and abbreviations are read out in the right grammatical case
  ("5 sõbraga" → "viie sõbraga"), and sentences are split the same way as EstNLTK.
- A system speech engine on every platform, plus a setup guide in the app.
- Estonian and English user interface (follows the device's language), light and dark
  mode (follows the device's theme, or choose one under Theme in the menu).

## Use Neurokõne as the system voice

### Android

The app's **Guide** (menu → Guide) walks you through these steps and opens the right
settings pages:

1. Open the text-to-speech settings: *Settings → System → Languages → Text-to-speech
   output* (the path differs between manufacturers). The app's menu has a shortcut.
2. Set **Preferred engine** to **TartuNLP Neurokõne**.
3. Choose the default voice, either in the guide or with the gear icon next to the
   engine. TalkBack and apps that don't choose a voice themselves will use this voice.
4. Turn on TalkBack or Select to Speak.

Apps that list the device's voices see all ten Neurokõne voices
(`et-ee-x-mari-local`, …) and can pick one themselves.

### iPhone and iPad

1. Open the Neurokõne app once. The voices will be added to the system.
2. VoiceOver can read Estonian with a Neurokõne voice: choose it in VoiceOver's speech
   settings. Apps that let you choose a voice can use the Neurokõne voices too.

You can also set a Neurokõne voice as the Estonian voice in *Settings → Accessibility →
Spoken Content → Voices → Estonian*. **In the current iOS version this doesn't change
anything yet. Speak Selection and Speak Screen detect Estonian text as Finnish, so they
don't read it with a Neurokõne voice. Turning off Detect Languages in Spoken Content and
choosing an Estonian voice doesn't help either: they then read with a US English voice
or the voice of the system language, and iOS doesn't offer Estonian as a system
language.**

### Mac

1. Open the Neurokõne app once. The voices will be added to the system.
2. VoiceOver can read Estonian with a Neurokõne voice: choose it in VoiceOver's speech
   settings. Apps that let you choose a voice can use the Neurokõne voices too.

You can also choose a Neurokõne voice as the system voice in *System Settings →
Accessibility → Spoken Content → System voice*. **In the current macOS version this
doesn't change anything yet. Speak Selection detects Estonian text as Finnish, so it
doesn't read it with a Neurokõne voice. Turning off Detect languages in Spoken Content
doesn't help either: it then reads with a US English voice or the voice of the system
language, and macOS doesn't offer Estonian as a system language.**

## How it works

```
text → sentences → normalised text → character IDs → FastSpeech2 → mel spectrogram → HiFi-GAN → audio (22.05 kHz)
```

- **Models.** One multi-speaker [FastSpeech2](https://arxiv.org/abs/2006.04558) acoustic
  model with ten voices, and a [HiFi-GAN](https://arxiv.org/abs/2010.05646) vocoder.
  Both were trained with [TensorFlowTTS](https://github.com/TensorSpeech/TensorFlowTTS)
  and are converted for each platform by the scripts in `tools/models/`.
- **Text normalisation.** `native/` holds *nknorm*, a C++ library shared by every
  platform. It ports TartuNLP's
  [tts_preprocess_et](https://github.com/TartuNLP/tts_preprocess_et) and the parts of
  [EstNLTK](https://github.com/estnltk/estnltk) it uses, including EstNLTK's sentence
  tokenizer, and runs them on the [Vabamorf](https://github.com/Filosoft/vabamorf)
  morphological analyser.
- **Runtimes.**

  | Platform | In-app reading | System speech engine | Inference |
  |---|---|---|---|
  | Android | Flutter (Dart) | `TextToSpeechService` in Java | [LiteRT](https://ai.google.dev/edge/litert) (TensorFlow Lite): int8 FastSpeech2, fp32 HiFi-GAN |
  | iOS / iPadOS | Flutter (Dart), TensorFlow Lite | Speech synthesis provider extension (Swift) | Core ML |
  | macOS | Through the system voices | Speech synthesis provider extension (Swift) | Core ML |

## Repository layout

| Path | Contents |
|---|---|
| `lib/` | The Flutter app: `ui/` pages and widgets, `synth/` in-app synthesis, `l10n/` Estonian and English texts (ARB) |
| `android/app/src/main/java/ee/ut/cs/nlp/neurokone/` | Android system speech engine |
| `apple/Shared/`, `apple/Models/` | Swift sources and Core ML models of the iOS and macOS speech extensions |
| `ios/`, `macos/` | Xcode projects: the host apps and the `EestiTtsiOS` / `EestiTtsMacOS` extensions |
| `native/` | nknorm, with vendored Vabamorf and PCRE2 |
| `assets/` | TensorFlow Lite models for Android and the in-app voices, guide screenshots, fonts, icons |
| `tools/models/` | Python pipeline from the TensorFlowTTS checkpoints to TensorFlow Lite, ONNX and Core ML, with parity checks against the originals |
| `test/` | Dart unit tests |

## Building from source

You need:

- Flutter **3.44.9**, the version CI uses.
- For Android: the Android SDK (API 36), NDK 27.0.12077973 and CMake 3.22.1 from Android
  Studio's SDK Manager. Gradle builds nknorm for each ABI.
- For iOS and macOS: Xcode, and `cmake` on the Mac (`brew install cmake`). An Xcode
  build phase builds nknorm.

```sh
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release                # Android
flutter build ios --release --no-codesign  # or open ios/Runner.xcworkspace in Xcode
flutter build macos --release              # universal (Apple silicon + Intel)
```

macOS only lists speech extensions that have a real code signature, and
`flutter build macos` signs ad hoc. To see the voices in System Settings, run the app
from `macos/Runner.xcworkspace` with your development team, or re-sign the app and its
extension with an Apple Development identity.

## Privacy

The app and the speech engines synthesise on-device and send nothing over the network.
The engines receive text from other apps, so they never log text, only lengths and
counts. See TartuNLP's [privacy policy](https://tartunlp.ai/data-protection-policy).

## Feedback

Report bugs and suggest improvements in
[GitHub issues](https://github.com/TartuNLP/neurokone_app/issues).

## Licence

The code in this repository is released under the [MIT License](LICENSE). `native/`
includes third-party code under its own licences: Vabamorf (LGPL), PCRE2
(BSD-3-Clause), ports of EstNLTK and NLTK (Apache 2.0) and of tts_preprocess_et (MIT).
See [`native/NOTICE`](native/NOTICE). The bundled Roboto font is under the Apache
License 2.0.
