import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:neurokone/ui/theme.dart';

/// The TartuNLP Neurokõne logo. Its dark letters and dots take the theme's ink
/// colour, so the logo stays readable in dark mode; the coloured dots keep
/// their colours.
class NkLogo extends StatelessWidget {
  final double? width;

  const NkLogo({super.key, this.width});

  static const String _asset = 'assets/icons_logos/neurokone-logo-clean.svg';
  static const String _ink = '#282828';
  static final Future<String> _svg = rootBundle.loadString(_asset);

  @override
  Widget build(BuildContext context) {
    final Color ink = NkTokens.of(context).ink;
    final String hex =
        '#${(ink.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    return FutureBuilder<String>(
      future: _svg,
      builder: (context, snapshot) {
        final String? svg = snapshot.data;
        if (svg == null) return SizedBox(width: width, height: 42);
        return SvgPicture.string(
          svg.replaceAll(_ink, hex),
          width: width,
          semanticsLabel: 'TartuNLP Neurokõne',
        );
      },
    );
  }
}
