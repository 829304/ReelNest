import 'package:flutter/material.dart';

import 'player_visuals.dart';

/// Shared row and choice geometry for the player's advanced settings tabs.
class PlayerSettingControls {
  const PlayerSettingControls(this.palette);

  final PlayerPalette palette;

  Widget row(String title, IconData icon, Widget control) => LayoutBuilder(
    builder: (context, box) {
      final stack =
          box.maxWidth < 350 * MediaQuery.textScalerOf(context).scale(1);
      final label = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Icon(icon, size: 16, color: palette.secondary),
          Flexible(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: palette.primary,
              ),
            ),
          ),
        ],
      );
      return Container(
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: palette.rowStroke)),
        ),
        child: stack
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 7,
                children: [label, control],
              )
            : Row(
                spacing: 12,
                children: [
                  SizedBox(width: 124, child: label),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: control,
                    ),
                  ),
                ],
              ),
      );
    },
  );

  Widget choices<T>(
    List<T> items,
    T selected,
    String Function(T) label,
    ValueChanged<T> onSelect, {
    Key Function(T)? keyFor,
    bool wrap = true,
  }) {
    Widget button(T item) => Semantics(
      selected: selected == item,
      button: true,
      child: InkWell(
        key: keyFor?.call(item),
        onTap: () => onSelect(item),
        borderRadius: BorderRadius.circular(9),
        child: Container(
          constraints: const BoxConstraints(minWidth: 42, minHeight: 28),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            color: selected == item ? palette.selectedFill : palette.rowFill,
            border: Border.all(
              color: selected == item
                  ? palette.selectedStroke
                  : palette.rowStroke,
            ),
          ),
          child: Text(
            label(item),
            textAlign: TextAlign.center,
            maxLines: wrap ? null : 1,
            overflow: wrap ? null : TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected == item ? palette.accent : palette.primary,
            ),
          ),
        ),
      ),
    );
    return wrap
        ? Wrap(
            alignment: WrapAlignment.end,
            spacing: 5,
            runSpacing: 5,
            children: items.map(button).toList(),
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 5,
            children: [for (final item in items) Flexible(child: button(item))],
          );
  }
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
      child: playerSwitch(palette, value, onChanged, key: toggleKey),
    ),
  );
}

Widget playerSwitch(
  PlayerPalette palette,
  bool value,
  ValueChanged<bool> onChanged, {
  Key? key,
}) => InkWell(
  key: key,
  onTap: () => onChanged(!value),
  borderRadius: BorderRadius.circular(14),
  child: AnimatedContainer(
    duration: const Duration(milliseconds: 140),
    width: 42,
    height: 24,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: value ? palette.accent : palette.trackBase,
      borderRadius: BorderRadius.circular(14),
    ),
    child: AnimatedAlign(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      child: const DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black26,
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: SizedBox.square(dimension: 18),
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
