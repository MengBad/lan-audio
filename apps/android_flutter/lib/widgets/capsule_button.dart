import 'package:flutter/material.dart';

import '../ui/audio_console_theme.dart';

/// A pill-shaped toggle button used for multi-option selectors (mode, codec, language, etc.).
///
/// Renders in two visual states:
/// - **Selected**: solid teal background with dark (bg) text.
/// - **Unselected**: transparent background, text3 30% border, text-color text.
///
/// Built on [Material] + [InkWell] so it provides ink ripple feedback and a
/// [Semantics] node (`button: true`, `selected: ...`) for screen readers.
/// The minimum height is 44dp (spec §6.2) and the corner radius is
/// [AudioConsoleRadius.pill] (20). Pass `onTap: null` to disable taps while
/// keeping the visual state (the widget renders at reduced emphasis only when
/// the parent applies it).
class CapsuleButton extends StatelessWidget {
  const CapsuleButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AudioConsoleColors.teal : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AudioConsoleRadius.pill,
          side: selected
              ? BorderSide.none
              : BorderSide(
                  color: AudioConsoleColors.text3.withValues(alpha: 0.3),
                ),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedRectangleBorder(
            borderRadius: AudioConsoleRadius.pill,
          ),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              label,
              style: TextStyle(
                color: selected
                    ? AudioConsoleColors.bg
                    : AudioConsoleColors.text,
                fontWeight: FontWeight.w500,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
