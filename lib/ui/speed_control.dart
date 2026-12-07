import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/variables.dart' as vars;

/// The speed slider with its value (proposal B4): 0.5–1.9 in steps of 0.1,
/// not drawn. Tapping the value returns to 1,0×.
class SpeedControl extends StatelessWidget {
  static const double min = 0.5, max = 1.9, normal = 1.0;

  final double value;
  final ValueChanged<double> onChanged;

  /// Decimal comma in Estonian, point in English.
  final String decimalSeparator;

  const SpeedControl({
    super.key,
    required this.value,
    required this.onChanged,
    required this.decimalSeparator,
  });

  String get _label =>
      '${value.toStringAsFixed(1).replaceAll('.', decimalSeparator)}×';

  @override
  Widget build(BuildContext context) {
    final NkTokens t = NkTokens.of(context);
    final AppLocalizations l = AppLocalizations.of(context);
    final bool atNormal = (value - normal).abs() < 0.05;
    Widget edge(String asset) => ExcludeSemantics(
      child: SvgPicture.asset(
        asset,
        height: 22,
        colorFilter: ColorFilter.mode(t.fill, BlendMode.srcIn),
      ),
    );
    return Row(
      children: [
        ExcludeSemantics(
          child: Text(l.tempo, style: TextStyle(color: t.muted)),
        ),
        const SizedBox(width: 8),
        edge(vars.slowTempoIconPath),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              tickMarkShape: SliderTickMarkShape.noTickMark,
              showValueIndicator: ShowValueIndicator.never,
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
            ),
            child: Slider(
              min: min,
              max: max,
              divisions: ((max - min) * 10).round(),
              value: value,
              onChanged: (v) => onChanged((v * 10).round() / 10),
              semanticFormatterCallback: (_) => '${l.tempo} $_label',
            ),
          ),
        ),
        edge(vars.fastTempoIconPath),
        const SizedBox(width: 6),
        Semantics(
          button: true,
          enabled: !atNormal,
          label: l.resetTempo,
          value: _label,
          excludeSemantics: true,
          child: Material(
            color: t.card,
            shape: StadiumBorder(
              side:
                  atNormal
                      ? BorderSide.none
                      : BorderSide(color: t.accent, width: 1.5),
            ),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: atNormal ? null : () => onChanged(normal),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 56, minHeight: 36),
                child: Center(
                  widthFactor: 1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      _label,
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        color: atNormal ? t.ink : t.accent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shown instead of the slider for the System voice: its speed is set in
/// the phone's own settings.
class SystemSpeedNote extends StatelessWidget {
  /// Opens the phone's speech settings; null where there's no such link.
  final VoidCallback? onOpen;

  const SystemSpeedNote({super.key, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final NkTokens t = NkTokens.of(context);
    final AppLocalizations l = AppLocalizations.of(context);
    return Container(
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(nkCardRadius),
      ),
      padding: EdgeInsets.fromLTRB(12, 4, onOpen == null ? 12 : 4, 4),
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: t.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              l.systemTempo,
              style: TextStyle(fontSize: 13.5, color: t.muted),
            ),
          ),
          if (onOpen != null)
            TextButton(onPressed: onOpen, child: Text(l.open)),
        ],
      ),
    );
  }
}
