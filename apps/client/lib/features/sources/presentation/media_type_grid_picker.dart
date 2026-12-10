import 'package:flutter/material.dart';

import '../../../domain/source_media_type.dart';
import '../../../ui/theme/source_sheet_palette.dart';

/// SourcesView.swift / MediaTypeGridPicker, retaining order except photos,
/// which the user removed from the current product scope.
/// SF Symbol assets remain a separate parity item; no Material substitutes.
class MediaTypeGridPicker extends StatelessWidget {
  const MediaTypeGridPicker({
    required this.selection,
    required this.onChanged,
    this.vaultName = '保险库',
    this.vaultUnlocked = false,
    this.allowPrivateCollection = true,
    super.key,
  });
  final SourceMediaType selection;
  final ValueChanged<SourceMediaType>? onChanged;
  final String vaultName;
  final bool vaultUnlocked;
  final bool allowPrivateCollection;
  static const mediaTypes = [
    SourceMediaType.auto,
    SourceMediaType.movie,
    SourceMediaType.tvShow,
    SourceMediaType.anime,
    SourceMediaType.documentary,
    SourceMediaType.variety,
    SourceMediaType.homeVideo,
    SourceMediaType.music,
    SourceMediaType.other,
    SourceMediaType.privateCollection,
  ];

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return LayoutBuilder(
      builder: (context, constraints) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final type in mediaTypes)
            if (allowPrivateCollection ||
                type != SourceMediaType.privateCollection)
              SizedBox(
                width: (constraints.maxWidth - 16) / 3,
                child: Semantics(
                  selected: selection == type,
                  child: Tooltip(
                    message: type == SourceMediaType.privateCollection
                        ? (vaultUnlocked ? vaultName : '请先解锁$vaultName')
                        : type.label,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(15),
                        boxShadow: selection == type
                            ? [
                                BoxShadow(
                                  color: palette.shadow.withValues(alpha: .08),
                                  blurRadius: 3,
                                  offset: const Offset(0, 1),
                                ),
                              ]
                            : [],
                      ),
                      child: TextButton(
                        key: ValueKey('media-type-${type.storageValue}'),
                        onPressed:
                            onChanged == null ||
                                (type == SourceMediaType.privateCollection &&
                                    !vaultUnlocked)
                            ? null
                            : () => onChanged!(type),
                        style: ButtonStyle(
                          minimumSize: const WidgetStatePropertyAll(
                            Size(0, 30),
                          ),
                          padding: const WidgetStatePropertyAll(
                            EdgeInsets.symmetric(horizontal: 10),
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.standard,
                          splashFactory: NoSplash.splashFactory,
                          textStyle: WidgetStatePropertyAll(
                            TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              fontFamily: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.fontFamily,
                            ),
                          ),
                          backgroundColor: WidgetStateProperty.resolveWith(
                            (states) => selection == type
                                ? palette.activePill
                                : states.contains(WidgetState.hovered)
                                ? palette.hoverPill
                                : Colors.transparent,
                          ),
                          foregroundColor: WidgetStateProperty.resolveWith(
                            (states) => selection == type
                                ? palette.activePillText
                                : states.contains(WidgetState.hovered)
                                ? palette.menuText
                                : palette.idlePillText,
                          ),
                          overlayColor: const WidgetStatePropertyAll(
                            Colors.transparent,
                          ),
                          side: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.focused)
                                ? BorderSide(color: palette.selectedTint)
                                : BorderSide.none,
                          ),
                          shape: WidgetStatePropertyAll(
                            RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                        ),
                        child: Text(
                          type == SourceMediaType.privateCollection
                              ? vaultName
                              : type.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
