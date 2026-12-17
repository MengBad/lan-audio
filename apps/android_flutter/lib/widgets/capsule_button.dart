import 'package:flutter/material.dart';

import '../ui/tokens/lan_themes.dart';

/// A pill-shaped toggle button used for multi-option selectors (mode, codec, language, etc.).
///
/// Renders in two visual states:
/// - **Selected**: solid teal background with dark (bg) text.
/// - **Unselected**: transparent background, text3 30% border, text-color text.
///
/// Built on [Material] + [InkWell] so it provides ink ripple feedback and a
/// [Semantics] node (`button: true`, `selected: ...`) for screen readers.
/// The minimum height is 48dp and the corner radius is
/// the active theme’s button radius. Pass `onTap: null` to disable taps while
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
        color: selected ? context.lan.primary : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(context.lanShape.buttonRadius),
          side: selected
              ? BorderSide.none
              : BorderSide(
                  color: context.lan.text3.withValues(alpha: 0.3),
                ),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.lanShape.buttonRadius),
          ),
          child: Container(
            constraints: BoxConstraints(minHeight: context.lanShape.buttonHeight),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              label,
              style: TextStyle(
                color: selected
                    ? context.lan.onPrimary
                    : context.lan.text,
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
