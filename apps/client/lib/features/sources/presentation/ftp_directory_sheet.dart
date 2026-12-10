import 'package:flutter/material.dart';

import '../../../domain/ftp_location.dart';
import '../../../domain/media_source.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/app_sheet.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/ftp_providers.dart';
import '../application/source_providers.dart';
import 'emby_sheets.dart';

class FtpDirectorySheet extends StatefulWidget {
  const FtpDirectorySheet({
    required this.initialLocation,
    required this.browse,
    super.key,
  });

  final FtpLocation initialLocation;
  final Future<List<FtpFolder>> Function(String address) browse;

  @override
  State<FtpDirectorySheet> createState() => _FtpDirectorySheetState();
}

class _FtpDirectorySheetState extends State<FtpDirectorySheet> {
  late FtpLocation _location;
  late Future<List<FtpFolder>> _listing;

  @override
  void initState() {
    super.initState();
    _location = widget.initialLocation;
    _listing = _read(_location);
  }

  Future<List<FtpFolder>> _read(FtpLocation location) =>
      Future.sync(() => widget.browse(location.uri.toString()));

  void _open(FtpLocation location) => setState(() {
    _location = location;
    _listing = _read(location);
  });

  FtpLocation? get _parent {
    final parts = _location.segments;
    if (parts.isEmpty) return null;
    return FtpLocation.parse(
      _location.server
          .replace(pathSegments: [...parts.take(parts.length - 1), ''])
          .toString(),
    );
  }

  FtpLocation? _child(FtpFolder folder) {
    try {
      final child = _location.child(folder.name, directory: true);
      return FtpLocation.parse(folder.address).uri == child.uri ? child : null;
    } on SourceFailure {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final parent = _parent;
    final scheme = _location.server.scheme.toUpperCase();
    return FutureBuilder<List<FtpFolder>>(
      future: _listing,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final error = loading ? null : snapshot.error;
        final folders = loading || error != null
            ? const <(String, FtpLocation)>[]
            : [
                for (final folder in snapshot.data ?? const <FtpFolder>[])
                  if (_child(folder) case final child?) (folder.name, child),
              ];
        return EmbySheetFrame(
          title: '选择远程目录',
          subtitle: '$scheme · ${_location.server.host}',
          actions: [
            SourceSheetButton(
              label: '取消',
              outlined: true,
              onPressed: () => Navigator.pop(context),
            ),
            SourceSheetButton(
              key: const ValueKey('ftp-directory-select'),
              label: '选择此目录',
              prominent: true,
              onPressed: loading || error != null
                  ? null
                  : () => Navigator.pop(context, _location.uri.toString()),
            ),
          ],
          children: [
            AppSheetSection(
              title: '当前目录',
              subtitle: '/${_location.segments.join('/')}',
              icon: const Icon(Icons.folder_open_outlined, size: 17),
              colors: palette.section,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (parent != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SourceSheetButton(
                        key: const ValueKey('ftp-directory-parent'),
                        label: '上一级',
                        icon: const Icon(Icons.arrow_upward_rounded, size: 15),
                        onPressed: () => _open(parent),
                      ),
                    ),
                  if (loading)
                    const AppInlineNotice(
                      message: '正在读取远程目录…',
                      kind: AppFeedbackKind.information,
                    )
                  else if (error != null) ...[
                    AppInlineNotice(
                      key: const ValueKey('ftp-directory-error'),
                      message: sourceErrorMessage(error),
                      kind: AppFeedbackKind.error,
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SourceSheetButton(
                        label: '重试',
                        onPressed: () => _open(_location),
                      ),
                    ),
                  ] else if (folders.isEmpty)
                    const Text('当前目录没有子文件夹。')
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 270),
                      child: ListView.builder(
                        key: ValueKey(_location.uri),
                        primary: false,
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: folders.length,
                        itemBuilder: (context, index) {
                          final (name, uri) = folders[index];
                          return Material(
                            type: MaterialType.transparency,
                            child: ListTile(
                              dense: true,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              leading: Icon(
                                Icons.folder_outlined,
                                color: palette.selectedTint,
                              ),
                              title: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(
                                Icons.chevron_right_rounded,
                                size: 19,
                              ),
                              onTap: () => _open(uri),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
