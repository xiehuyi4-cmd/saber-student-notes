import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/components/theming/adaptive_switch.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/home/settings.dart';
import 'package:stow/stow.dart';

class SettingsColor extends HookWidget {
  const new({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconBuilder,
    required this.pref,
    this.afterChange,
  }) : assert(
         icon == null || iconBuilder == null,
         'Cannot set both icon and iconBuilder',
       );

  final String title;
  final String? subtitle;
  final IconData? icon;
  final IconData? Function(Color?)? iconBuilder;

  final Stow<dynamic, Color?, dynamic> pref;
  final ValueChanged<Color?>? afterChange;

  /// Curated low-glare minimalist theme presets so users can switch cleanly
  /// without ever falling into muddy Material yellow tints.
  static const curatedPresets = <({String name, Color? color, Color swatch})>[
    (name: '宝石蓝（默认）', color: null, swatch: Color(0xFF2563EB)),
    (name: '曜石极简黑', color: Color(0xFF18181B), swatch: Color(0xFF18181B)),
    (name: '松石青', color: Color(0xFF0F766E), swatch: Color(0xFF0F766E)),
    (name: '暮光靛', color: Color(0xFF4F46E5), swatch: Color(0xFF4F46E5)),
    (name: '暖陶橘', color: Color(0xFFC2410C), swatch: Color(0xFFC2410C)),
    (name: '莓果红', color: Color(0xFFBE123C), swatch: Color(0xFFBE123C)),
  ];

  /// The last non-null color we know of (defaults to curated Cobalt Blue).
  static var _lastKnownColor = const Color(0xFF2563EB);

  AdaptiveAlertDialog buildDialog(BuildContext context) {
    return AdaptiveAlertDialog(
      title: Text(t.settings.accentColorPicker.pickAColor),
      content: StatefulBuilder(
        builder: (context, setDialogState) {
          final current = pref.value;
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              children: [
                const Text(
                  '精选极简配色',
                  style: TextStyle(fontSize: 12.5, fontWeight: .w600),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in curatedPresets)
                      ChoiceChip(
                        avatar: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: preset.swatch,
                            shape: .circle,
                          ),
                        ),
                        label: Text(preset.name),
                        selected: preset.color == null
                            ? current == null
                            : current?.toARGB32() == preset.color!.toARGB32(),
                        onSelected: (_) {
                          stows.studentThemeV2Migrated.value = true;
                          stows.accentColor.value = preset.color;
                          setDialogState(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                const Divider(height: 1),
                const SizedBox(height: 10),
                ColorPicker(
                  color: current ?? _lastKnownColor,
                  pickersEnabled: const {ColorPickerType.wheel: true},
                  onColorChanged: (Color color) {
                    stows.studentThemeV2Migrated.value = true;
                    stows.accentColor.value = color;
                    setDialogState(() {});
                  },
                ),
              ],
            ),
          );
        },
      ),
      actions: [
        CupertinoDialogAction(
          child: Text(MaterialLocalizations.of(context).saveButtonLabel),
          onPressed: () {
            Navigator.of(context).pop(true);
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = useValueListenable(pref);
    useMemoized(() {
      if (color != null && color != Colors.transparent) {
        _lastKnownColor = color;
      }
      afterChange?.call(color);
    }, [color]);

    final icon = this.icon ?? iconBuilder?.call(color) ?? Icons.settings;

    return ListTile(
      contentPadding: const .symmetric(vertical: 4, horizontal: 16),
      leading: AnimatedSwitcher(
        duration: const Duration(milliseconds: 100),
        child: Icon(icon, key: ValueKey(icon)),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 16,
          fontWeight: .w500,
          fontStyle: color != pref.defaultValue ? FontStyle.italic : null,
        ),
      ),
      subtitle: Text(
        subtitle ?? (color == null ? '当前：宝石蓝（默认极简主题）' : '已启用自定义强调色'),
        style: const TextStyle(fontSize: 12.5),
      ),
      trailing: Row(
        mainAxisSize: .min,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color ?? const Color(0xFF2563EB),
              shape: .circle,
              border: Border.all(
                color: ColorScheme.of(context).outlineVariant,
              ),
            ),
          ),
          const SizedBox(width: 8),
          AdaptiveSwitch(
            value: color != null && color != Colors.transparent,
            onChanged: (value) {
              stows.studentThemeV2Migrated.value = true;
              pref.value = value ? _lastKnownColor : null;
            },
          ),
        ],
      ),
      onTap: () async {
        final previousColor = color;

        final bool? confirmChange = await showDialog(
          context: context,
          builder: buildDialog,
        );

        if (confirmChange != true) {
          pref.value = previousColor;
        }
      },
      onLongPress: () {
        SettingsPage.showResetDialog(
          context: context,
          pref: pref,
          prefTitle: title,
        );
      },
    );
  }
}
