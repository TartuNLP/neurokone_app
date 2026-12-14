import 'package:flutter/material.dart';

/// A text controller that can mark the sentence being read aloud.
class HighlightController extends TextEditingController {
  TextRange? _highlight;
  Color highlightColor = Colors.transparent;

  TextRange? get highlight => _highlight;

  set highlight(TextRange? range) {
    if (range == _highlight) return;
    _highlight = range;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final TextRange? h = _highlight;
    if (h == null || !h.isValid || h.isCollapsed || h.end > text.length) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    return TextSpan(
      style: style,
      children: [
        TextSpan(text: h.textBefore(text)),
        TextSpan(
          text: h.textInside(text),
          style: TextStyle(backgroundColor: highlightColor),
        ),
        TextSpan(text: h.textAfter(text)),
      ],
    );
  }
}
