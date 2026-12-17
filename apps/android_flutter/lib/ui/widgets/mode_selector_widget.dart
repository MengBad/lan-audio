import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../widgets/capsule_button.dart';
import '../audio_console_theme.dart';
import '../tokens/lan_themes.dart';

class ModeSelectorItem {
  const ModeSelectorItem({
    required this.id,
    required this.name,
    required this.desc,
  });

  final String id;
  final String name;
  final String desc;
}

/// A single-line selector of [CapsuleButton] widgets for the audio mode.
///
/// Selected mode: teal background, dark text.
/// Unselected mode: transparent background, text3 30% border, white text.
///
/// Layout strategy (spec §6.2: no overflow on narrow screens, single line):
/// 1. When every capsule can share one equal width that still fits the widest
///    label, all four capsules fill the row at that equal width.
/// 2. When the natural total width fits but equal widths would squeeze the
///    widest label, the row is rendered at its natural width, centered.
/// 3. Otherwise the row scrolls horizontally inside a
///    [SingleChildScrollView] — never two lines, never a vertical overflow.
///
/// The mode selector remains enabled when disconnected to allow pre-selection;
/// when disabled it renders at 0.5 opacity and taps become no-ops.
class ModeSelectorWidget extends StatelessWidget {
  const ModeSelectorWidget({
    required this.items,
    required this.selectedId,
    required this.enabled,
    required this.onSelected,
    this.asDial = false,
    super.key,
  });

  final List<ModeSelectorItem> items;
  final String selectedId;
  final bool enabled;
  final ValueChanged<String> onSelected;
  final bool asDial;

  /// Approximate intrinsic width of one capsule: label text width plus
  /// horizontal padding (2 x 16) and border (2 x 1). Measured with a
  /// [TextPainter] so the fit decision does not need a real layout pass.
  double _capsuleWidth(String label, TextScaler textScaler) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    final width = painter.width + 34;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    if (asDial) {
      final palette = Theme.of(context).colorScheme;
      final marker = context.lanShape.modeStyle;
      return Row(
        children: [
          for (final item in items)
            Expanded(
              child: Semantics(
                button: true,
                selected: item.id == selectedId,
                enabled: enabled,
                child: InkWell(
                  key: Key('mode_button_${item.id}'),
                  onTap: enabled ? () => onSelected(item.id) : null,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Column(
                      children: [
                        SizedBox(
                          height: 15,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              width: marker == ModeStyle.bubbles ? 10 : 2,
                              height: item.id == selectedId
                                  ? (marker == ModeStyle.bubbles ? 10 : 15)
                                  : (marker == ModeStyle.bubbles ? 6 : 9),
                              decoration: BoxDecoration(
                                color: item.id == selectedId ? palette.primary : palette.outline,
                                borderRadius: marker == ModeStyle.bubbles
                                    ? BorderRadius.circular(10)
                                    : null,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          item.name,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.onSurface,
                            fontWeight: item.id == selectedId
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return Opacity(
      opacity: enabled ? 1.0 : 0.5,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hasBounded = constraints.hasBoundedWidth;
          final available = constraints.maxWidth;
          const gap = AudioConsoleSpacing.xs;
          final textScaler = MediaQuery.textScalerOf(context);

          final widths = <double>[
            for (final item in items) _capsuleWidth(item.name, textScaler),
          ];
          final gaps = items.length > 1 ? gap * (items.length - 1) : 0.0;
          final totalWidth = widths.fold<double>(0, (a, b) => a + b) + gaps;
          final widest = widths.fold<double>(0, math.max);
          final equalWidth = hasBounded && items.isNotEmpty
              ? (available - gaps) / items.length
              : 0.0;

          List<Widget> rowChildren(double? width) => <Widget>[
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: EdgeInsets.only(
                  right: i == items.length - 1 ? 0 : gap,
                ),
                child: _capsule(items[i], width),
              ),
          ];

          // 1. Equal-width fill: the shared width still fits the widest label.
          if (hasBounded && equalWidth >= widest) {
            return Row(children: rowChildren(equalWidth));
          }
          // 2. Natural width fits: single centered line, no scroll needed.
          if (hasBounded && totalWidth <= available) {
            return Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: rowChildren(null),
              ),
            );
          }
          // 3. Overflow: single-line horizontal scroll (spec §6.2).
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: rowChildren(null),
            ),
          );
        },
      ),
    );
  }

  Widget _capsule(ModeSelectorItem item, double? width) {
    Widget button = CapsuleButton(
      key: Key('mode_button_${item.id}'),
      label: item.name,
      selected: item.id == selectedId,
      onTap: enabled ? () => onSelected(item.id) : null,
    );
    if (width != null) {
      button = SizedBox(width: width, child: button);
    }
    return button;
  }
}
