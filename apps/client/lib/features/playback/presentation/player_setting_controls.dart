import 'package:flutter/material.dart';

import 'player_visuals.dart';

/// Shared row and choice geometry for the player's advanced settings tabs.
class PlayerSettingControls {
  const PlayerSettingControls(this.palette);

  final PlayerPalette palette;

  Widget row(String title, IconData icon, Widget control) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 32),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        SizedBox(
          width: 112,
          height: 32,
          child: Row(
            spacing: 7,
            children: [
              SizedBox(
                width: 20,
                child: Icon(icon, size: 13, color: palette.secondary),
              ),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.secondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Align(alignment: Alignment.topRight, child: control),
        ),
      ],
    ),
  );

  Widget choices<T>(
    List<T> items,
    T selected,
    String Function(T) label,
    ValueChanged<T> onSelect, {
    required Key Function(T) keyFor,
  }) => Wrap(
    alignment: WrapAlignment.end,
    spacing: 5,
    runSpacing: 5,
    children: [
      for (final item in items)
        Semantics(
          selected: selected == item,
          button: true,
          child: InkWell(
            key: keyFor(item),
            onTap: () => onSelect(item),
            borderRadius: BorderRadius.circular(8),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              height: 24,
              constraints: const BoxConstraints(minWidth: 42),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected == item
                    ? palette.choiceSelectedFill
                    : palette.choiceFill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected == item
                      ? palette.selectedStroke
                      : palette.rowStroke,
                  width: .8,
                ),
              ),
              child: Text(
                label(item),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: selected == item
                      ? palette.choiceSelectedForeground
                      : palette.primary,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class PlayerSettingToggle extends StatelessWidget {
  const PlayerSettingToggle({
    required this.toggleKey,
    required this.value,
    required this.palette,
    required this.onChanged,
    this.label,
    super.key,
  });

  final Key toggleKey;
  final bool value;
  final PlayerPalette palette;
  final ValueChanged<bool> onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Semantics(
      toggled: value,
      label: label ?? (value ? '开启' : '关闭'),
      child: InkWell(
        key: toggleKey,
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(11),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 40,
          height: 22,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: value ? palette.selectedFill : palette.choiceFill,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: palette.rowStroke, width: .8),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 140),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 16,
              height: 16,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Non-animated switch. Each settings row supplies its own semantics.
Widget playerSwitch(
  PlayerPalette palette,
  bool value,
  ValueChanged<bool> onChanged,
) => InkWell(
  onTap: () => onChanged(!value),
  borderRadius: BorderRadius.circular(11),
  child: Container(
    width: 40,
    height: 22,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: value ? palette.selectedFill : palette.choiceFill,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: palette.rowStroke, width: .8),
    ),
    child: Align(
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        width: 16,
        height: 16,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
      ),
    ),
  ),
);

class PlayerAdjustmentControls extends StatelessWidget {
  const PlayerAdjustmentControls({
    required this.value,
    required this.palette,
    required this.onDecrease,
    required this.onReset,
    required this.onIncrease,
    required this.keyPrefix,
    this.colorAdjustment = false,
    super.key,
  });

  final String value;
  final PlayerPalette palette;
  final VoidCallback onDecrease;
  final VoidCallback onReset;
  final VoidCallback onIncrease;
  final String keyPrefix;
  final bool colorAdjustment;

  Widget _button(
    String suffix,
    String tooltip,
    IconData icon,
    VoidCallback onPressed,
  ) {
    final key = ValueKey('$keyPrefix-$suffix');
    return colorAdjustment
        ? _ColorAdjustmentButton(
            key: key,
            tooltip: tooltip,
            icon: icon,
            palette: palette,
            onPressed: onPressed,
          )
        : _SmallButton(
            key: key,
            tooltip: tooltip,
            icon: icon,
            palette: palette,
            onPressed: onPressed,
          );
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      _button('decrease', '减少', Icons.remove_rounded, onDecrease),
      Container(
        key: ValueKey('$keyPrefix-value'),
        width: colorAdjustment ? 76 : 72,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.choiceFill,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: palette.rowStroke, width: .8),
        ),
        child: Text(
          value,
          maxLines: colorAdjustment ? 1 : null,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFeatures: colorAdjustment
                ? const [FontFeature.tabularFigures()]
                : null,
            color: palette.primary,
          ),
        ),
      ),
      _button('reset', '恢复默认', Icons.refresh_rounded, onReset),
      _button('increase', '增加', Icons.add_rounded, onIncrease),
    ],
  );
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({
    required this.tooltip,
    required this.icon,
    required this.palette,
    required this.onPressed,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final PlayerPalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 26,
    child: PlayerControlSurface(
      palette: palette,
      enabled: true,
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        onPressed: onPressed,
        icon: Icon(icon, size: 14, color: palette.primary),
      ),
    ),
  );
}

class _ColorAdjustmentButton extends StatelessWidget {
  const _ColorAdjustmentButton({
    required this.tooltip,
    required this.icon,
    required this.palette,
    required this.onPressed,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final PlayerPalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: SizedBox(
      width: 28,
      height: 26,
      child: PlayerMenuRowSurface(
        palette: palette,
        radius: 8,
        minHeight: 26,
        padding: EdgeInsets.zero,
        fill: palette.choiceFill,
        stroke: palette.rowStroke,
        onTap: onPressed,
        child: Center(child: Icon(icon, size: 13, color: palette.secondary)),
      ),
    ),
  );
}
