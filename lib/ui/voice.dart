import 'package:flutter/material.dart';
import 'package:neurokone/ui/theme.dart';

/// The four icon styles of the voice avatars on neurokone.ee.
enum VoiceIcon { waves, rings, dots, bars }

/// One of the ten speakers, or the phone's own engine ([Voice.system]).
@immutable
class Voice {
  final String name;

  /// The model's `speaker_ids` input. Part of the model contract: the order of
  /// `vars.voices` follows it and must never change.
  final int speakerId;

  /// Colour and icon as on neurokone.ee.
  final Color color;
  final VoiceIcon? icon;

  const Voice(this.name, this.speakerId, this.color, this.icon);

  /// The phone's default speech engine.
  static const Voice system = Voice('system', -1, NkColors.systemVoice, null);

  bool get isSystem => speakerId < 0;

  String getName() => name;

  Color getColor() => color;

  @override
  bool operator ==(Object other) => other is Voice && other.name == name;

  @override
  int get hashCode => name.hashCode;
}
