import 'package:flutter/material.dart';

import '../tokens/lan_themes.dart';

class LanThemePicker extends StatelessWidget {
  const LanThemePicker({
    super.key,
    required this.isZh,
    required this.selected,
    required this.consoleBrightness,
    required this.onSelected,
    required this.onConsoleBrightnessChanged,
    this.followsSystem = false,
    this.onFollowSystem,
  });

  final bool isZh;
  final LanThemeId selected;
  final Brightness consoleBrightness;
  final ValueChanged<LanThemeId> onSelected;
  final ValueChanged<Brightness> onConsoleBrightnessChanged;
  final bool followsSystem;
  final VoidCallback? onFollowSystem;

  String _tr(String zh, String en) => isZh ? zh : en;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _tr('外观主题', 'Appearance'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxWidth < 280 ||
                MediaQuery.textScalerOf(context).scale(14) > 19;
            final width = compact
                ? constraints.maxWidth
                : (constraints.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: width,
                  child: _ThemePreview(
                    key: const Key('settings_theme_island'),
                    name: _tr('小岛主题', 'Island theme'),
                    isSelected: selected == LanThemeId.island,
                    colors: LanTokens.island,
                    shape: LanShape.island,
                    icon: Icons.speaker_rounded,
                    onTap: () => onSelected(LanThemeId.island),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _ThemePreview(
                    key: const Key('settings_theme_console'),
                    name: _tr('控制台主题', 'Console theme'),
                    isSelected: selected == LanThemeId.console,
                    colors: consoleBrightness == Brightness.dark
                        ? LanTokens.console
                        : LanTokens.light,
                    shape: LanShape.console,
                    icon: Icons.graphic_eq_rounded,
                    onTap: () => onSelected(LanThemeId.console),
                  ),
                ),
              ],
            );
          },
        ),
        if (selected == LanThemeId.console) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                key: const Key('settings_console_light'),
                label: Text(_tr('浅色', 'Light')),
                selected: !followsSystem && consoleBrightness == Brightness.light,
                onSelected: (_) => onConsoleBrightnessChanged(Brightness.light),
              ),
              ChoiceChip(
                key: const Key('settings_console_dark'),
                label: Text(_tr('深色', 'Dark')),
                selected: !followsSystem && consoleBrightness == Brightness.dark,
                onSelected: (_) => onConsoleBrightnessChanged(Brightness.dark),
              ),
              if (onFollowSystem != null)
                ChoiceChip(
                  key: const Key('settings_console_system'),
                  label: Text(_tr('跟随系统', 'Follow system')),
                  selected: followsSystem,
                  onSelected: (_) => onFollowSystem?.call(),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ThemePreview extends StatelessWidget {
  const _ThemePreview({
    super.key,
    required this.name,
    required this.isSelected,
    required this.colors,
    required this.shape,
    required this.icon,
    required this.onTap,
  });

  final String name;
  final bool isSelected;
  final LanTokens colors;
  final LanShape shape;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final outline = RoundedRectangleBorder(
      side: BorderSide(
        color: isSelected ? colors.accent : colors.borderStrong,
        width: isSelected ? 2.5 : 1,
      ),
      borderRadius: BorderRadius.circular(shape.cardRadius),
    );
    return Semantics(
      label: name,
      button: true,
      selected: isSelected,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: colors.bg2,
        shape: outline,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 98.0),
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Icon(icon, size: 24, color: colors.accent),
                      if (isSelected)
                        Icon(
                          Icons.check_circle,
                          size: 16,
                          color: colors.accent,
                        ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Text(
                    name,
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Container(
                    height: 5,
                    width: 36,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(shape.buttonRadius),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
