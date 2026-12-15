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

Widget playerInfoRow(
  PlayerPalette palette,
  String title,
  IconData icon,
  String value,
) => Row(
  spacing: 10,
  children: [
    SizedBox(
      width: 112,
      child: Row(
        spacing: 7,
        children: [
          SizedBox(
            width: 20,
            child: Icon(icon, size: 14, color: palette.secondary),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.secondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
    Expanded(
      child: Container(
        constraints: const BoxConstraints(minHeight: 29),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: palette.choiceFill,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: palette.rowStroke, width: .7),
        ),
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.primary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  ],
);
