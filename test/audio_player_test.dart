import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurokone/synth/audio_player.dart';

/// audioplayers' iOS player (audioplayers_darwin 6.2.0) as far as TtsPlayer
/// can tell: a source becomes "prepared" a moment after it is set, a playing
/// clip reports completion when it ends, and then, in the default release
/// mode, the player seeks the finished item to 0 and resets itself when
/// that seek completes, which throws away a source set in the meantime.
///
/// Here the seek completes right after the next source is set (or on stop):
/// the interleaving that hung the reader after the first or second sentence.
class FakeDarwinPlayer {
  FakeDarwinPlayer(this.id);

  final String id;
  MockStreamHandlerEventSink? events;
  String releaseMode = 'ReleaseMode.release';
  final List<String> calls = [];

  /// Sources that were never prepared, so play() waits forever for them.
  final Set<String> neverReady = {};

  /// How long a clip plays, by the file it came from.
  Duration Function(String url) clipLength = (_) => Duration.zero;

  String? _url;
  int _item = 0;
  bool _ready = false;
  bool _playing = false;
  void Function()? _pendingSeek;
  Timer? _end;
  bool _closed = false;

  void _emit(String event, [Object? value]) {
    if (!_closed) events?.success({'event': event, 'value': value});
  }

  /// Ends the test's playback: nothing is reported after this.
  void close() {
    _closed = true;
    _end?.cancel();
  }

  Future<Object?> handle(MethodCall call) async {
    calls.add(call.method);
    final Map<Object?, Object?> args = call.arguments as Map<Object?, Object?>;
    switch (call.method) {
      case 'setReleaseMode':
        releaseMode = args['releaseMode']! as String;
      case 'setSourceUrl':
        _setSource(args['url']! as String);
        _runPendingSeek();
      case 'resume':
        final String? url = _url;
        if (url == null) break; // AVPlayer with no item: silence.
        _playing = true;
        final int item = _item;
        _end?.cancel();
        _end = Timer(clipLength(url), () {
          if (item == _item) _complete();
        });
      case 'stop':
        _playing = false;
        _end?.cancel();
        _runPendingSeek();
      case 'getCurrentPosition':
      case 'getDuration':
        return 0;
    }
    return 1;
  }

  void _setSource(String url) {
    if (_url == url && _ready) {
      _emit('audio.onPrepared', true);
      return;
    }
    _reset();
    _url = url;
    final int item = _item;
    if (neverReady.contains(url)) return;
    Timer(const Duration(milliseconds: 20), () {
      // A reset invalidates the item's status observer: no "prepared".
      if (item != _item) return;
      _ready = true;
      _emit('audio.onPrepared', true);
    });
  }

  void _complete() {
    if (!_playing) return;
    _pendingSeek = () {
      _emit('audio.onSeekComplete');
      if (releaseMode == 'ReleaseMode.release') {
        _playing = false;
        _reset();
      } else {
        _playing = false;
      }
    };
    _emit('audio.onComplete');
  }

  void _runPendingSeek() {
    final void Function()? seek = _pendingSeek;
    _pendingSeek = null;
    if (seek != null) Timer.run(seek);
  }

  void _reset() {
    _item++;
    _url = null;
    _ready = false;
    _end?.cancel();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temp;
  final Map<String, FakeDarwinPlayer> players = {};

  FakeDarwinPlayer onlyPlayer() => players.values.single;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('tts_player_test');
    players.clear();
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall call) async => temp.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global'),
      (MethodCall call) async => 1,
    );
    messenger.setMockStreamHandler(
      const EventChannel('xyz.luan/audioplayers.global/events'),
      MockStreamHandler.inline(
        onListen: (Object? _, MockStreamHandlerEventSink _) {},
      ),
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (MethodCall call) async {
        final String id =
            (call.arguments as Map<Object?, Object?>)['playerId']! as String;
        if (call.method == 'create') {
          final FakeDarwinPlayer player = players[id] = FakeDarwinPlayer(id);
          messenger.setMockStreamHandler(
            EventChannel('xyz.luan/audioplayers/events/$id'),
            MockStreamHandler.inline(
              onListen:
                  (_, MockStreamHandlerEventSink sink) => player.events = sink,
            ),
          );
          return 1;
        }
        return players[id]!.handle(call);
      },
    );
  });

  tearDown(() {
    for (final FakeDarwinPlayer player in players.values) {
      player.close();
    }
    debugDefaultTargetPlatformOverride = null;
    temp.deleteSync(recursive: true);
  });

  // [samples] of silence: 2205 samples are 100 ms.
  List<double> clip(int samples) => List<double>.filled(samples, 0);

  test(
    'reads every clip on iOS when a clip ends just as the next is set',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final TtsPlayer tts = TtsPlayer();
      tts.begin();
      await tts.player.creatingCompleter.future;
      onlyPlayer().clipLength =
          (String url) => Duration(
            milliseconds: (File(url).lengthSync() - 44) * 1000 ~/ (22050 * 2),
          );

      for (int i = 0; i < 6; i++) {
        final bool started = await tts
            .playAudio('', clip(2205), i % 3)
            .timeout(const Duration(seconds: 2));
        expect(started, isTrue, reason: 'clip $i');
      }
      await tts.waitUntilDone();
      expect(onlyPlayer().releaseMode, 'ReleaseMode.stop');
      expect(onlyPlayer().calls.where((String m) => m == 'resume').length, 6);
    },
  );

  test('keeps the default release mode on Android', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final TtsPlayer tts = TtsPlayer();
    tts.begin();
    await tts.player.creatingCompleter.future;
    expect(await tts.playAudio('', clip(220), 0), isTrue);
    expect(onlyPlayer().calls, isNot(contains('setReleaseMode')));
  });

  test('stopAudio ends a play that is waiting for its source', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final TtsPlayer tts = TtsPlayer();
    tts.begin();
    await tts.player.creatingCompleter.future;
    onlyPlayer().neverReady.add('${temp.path}/tempAudio0.wav');

    final Future<bool> playing = tts.playAudio('', clip(2205), 0);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await tts.stopAudio();
    expect(await playing.timeout(const Duration(milliseconds: 500)), isFalse);
  });
}
