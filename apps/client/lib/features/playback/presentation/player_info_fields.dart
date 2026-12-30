import 'package:flutter/material.dart';

import 'player_visuals.dart';

String formatPlayerBytes(int value) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var number = value.toDouble();
  var unit = 0;
  while (number >= 1024 && unit < units.length - 1) {
    number /= 1024;
    unit++;
  }
  final digits = number >= 100 || unit == 0
      ? 0
      : number >= 10
      ? 1
      : 2;
  return '${number.toStringAsFixed(digits)} ${units[unit]}';
}

const playerFigures = [FontFeature.tabularFigures()];

Widget playerInfoGroup(PlayerPalette palette, List<Widget> rows) =>
    DecoratedBox(
      decoration: BoxDecoration(
        color: palette.rowFill,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: palette.rowStroke),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        child: Column(
          children: [
            for (final (index, row) in rows.indexed) ...[
              if (index > 0) Divider(height: 1, color: palette.rowStroke),
              row,
            ],
          ],
        ),
      ),
    );

Widget playerInfoRow(
  PlayerPalette palette,
  String title,
  IconData icon,
  String value,
) => MergeSemantics(
  child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      spacing: 9,
      children: [
        Icon(icon, size: 16, color: palette.secondary),
        Expanded(
          flex: 5,
          child: Text(
            title,
            style: TextStyle(color: palette.secondary, fontSize: 13),
          ),
        ),
        Flexible(
          flex: 6,
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: palette.primary,
                fontFeatures: playerFigures,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    ),
  ),
);
