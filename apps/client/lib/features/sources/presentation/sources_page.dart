import '../../home/application/home_source.dart';
import '../domain/emby_library.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../../../domain/media_source.dart';
import '../../../domain/source_scan.dart';
import '../../../domain/source_media_type.dart';
import '../../../domain/source_settings_draft.dart';
import '../../../domain/source_options.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/page_content.dart';
import '../../../ui/widgets/library_state_panel.dart';
import '../../../ui/theme/design_tokens.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/context_menu_shortcut.dart';
import '../../../ui/widgets/source_icons.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/source_providers.dart';
import '../../vault/application/vault_controller.dart';
import '../application/ftp_providers.dart';
import '../application/network_device_providers.dart';
import 'add_source_dialog.dart';
import 'emby_sheets.dart';
import '../application/emby_providers.dart';
import '../application/url_video_providers.dart';
import 'media_server_brand_mark.dart';
import 'network_device_sheet.dart';
import 'source_page_sections.dart';
import 'source_settings_sheet.dart';
import 'source_alias_dialog.dart';
import 'source_confirmation_dialog.dart';
import 'url_source_sheet.dart';

class SourcesPage extends ConsumerStatefulWidget {
  const SourcesPage({super.key});
  @override
  ConsumerState<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends ConsumerState<SourcesPage>
    with WidgetsBindingObserver {
  String? _selectedId;
  Widget _sourceDetails(
    WidgetRef ref,
    MediaSource source,
    Widget actions,
    bool connected,
  ) {
    final colors = Theme.of(context).colorScheme;
    final host = Uri.tryParse(source.location)?.host ?? '';
    final selected = source.options.selectedEmbyLibraryIDs;
    final catalog = source.kind.isRemoteVideoSource && source.lastScan != null
        ? ref.watch(embyBrowseCatalogProvider(source.id))
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              colors: [
                colors.primary.withValues(alpha: .22),
                colors.surfaceContainerHigh,
              ],
            ),
          ),
          child: Row(
            children: [
              _SourceAvatar(
                source: source,
                connected: connected,
                accent: colors.primary,
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${source.kind.label}  ·  ${connected ? "已连接" : "未连接"}  ·  ${source.itemCount} 项',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        actions,
        if (catalog != null) ...[
          const SizedBox(height: 22),
          Text('媒体库', style: Theme.of(context).textTheme.titleLarge),
          catalog.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => TextButton(
              onPressed: () =>
                  ref.invalidate(embyBrowseCatalogProvider(source.id)),
              child: const Text('重新读取媒体库'),
            ),
            data: (views) {
              final libraries = views.where(
                (v) =>
                    (selected.isEmpty || selected.contains(v.id)) &&
                    v.collectionType?.toLowerCase() != 'photos',
              );
              if (libraries.isEmpty) return const Text('暂无可显示的媒体库');
              return Column(
                children: [
                  for (final v in libraries)
                    ListTile(
                      key: ValueKey('source-library-${source.id}-${v.id}'),
                      leading: Icon(
                        v.collectionType?.toLowerCase() == 'music'
                            ? Icons.music_note
                            : Icons.movie_outlined,
                      ),
                      title: Text(v.name),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.go(
                        v.collectionType?.toLowerCase() == 'music'
                            ? '/sources/${Uri.encodeComponent(source.id)}/music?section=albums'
                            : embyVideoLocation((
                                sourceId: source.id,
                                section: EmbyVideoSection.videos,
                                libraryId: v.id,
                              )),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
        const SizedBox(height: 22),
        Text('连接信息', style: Theme.of(context).textTheme.titleLarge),
        if (source.kind.isRemoteVideoSource && host.isNotEmpty)
          ListTile(leading: const Icon(Icons.dns_outlined), title: Text(host)),
        ListTile(
          leading: const Icon(Icons.schedule),
          title: Text(
            source.lastScan == null
                ? '尚未完成同步'
                : '上次同步  ${source.lastScan!.toLocal().toString().split(".").first}',
          ),
        ),
      ],
    );
  }

  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(sourceReachabilityProvider);
    }
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    while (true) {
      if (!mounted) return;
      final kind = await showDialog<MediaSourceKind>(
        context: context,
        builder: (_) => SourceKindSheet(
          networkDeviceSupported: ref.read(networkDeviceSupportedProvider),
        ),
      );
      if (kind == null || !mounted) return;
      if (kind == MediaSourceKind.url) {
        await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const UrlSourceAddSheet(),
        );
        if (mounted) {
          ref.invalidate(sourcesProvider);
          ref.invalidate(sourceReachabilityProvider);
        }
        return;
      }
      if (kind == MediaSourceKind.networkDevice) {
        final added = await showDialog<MediaSource>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const NetworkDeviceAddSheet(),
        );
        if (mounted) {
          ref.invalidate(sourcesProvider);
          ref.invalidate(sourceReachabilityProvider);
          if (added != null) {
            unawaited(ref.read(sourceScansProvider.notifier).scan(added.id));
          }
        }
        return;
      }
      if (kind.isRemoteVideoSource) {
        final added = await showDialog<MediaSource>(
          context: context,
          barrierDismissible: false,
          builder: (_) => EmbyConnectionSheet(
            repository: ref.read(embyConnectionProvider),
            kind: kind,
          ),
        );
        if (mounted) {
          ref.invalidate(sourceReachabilityProvider);
          if (added != null) {
            unawaited(ref.read(sourceScansProvider.notifier).scan(added.id));
          }
        }
        return;
      }
      final draft = await showDialog<SourceDraft>(
        context: context,
        builder: (_) {
          final vault = ref.read(vaultProvider).asData?.value;
          return AddSourceDialog(
            access: ref.read(directoryAccessProvider),
            vaultName: vault?.name ?? '保险库',
            vaultUnlocked: vault?.unlocked == true,
          );
        },
      );
      if (draft == null || !mounted) return;
      if (draft.backToSourceSelection) continue;
      await _perform(() async {
        if (draft.mediaType == SourceMediaType.privateCollection &&
            !ref.read(vaultProvider.notifier).unlocked) {
          throw vaultLockedFailure;
        }
        final scans = ref.read(sourceScansProvider.notifier);
        final result = await ref
            .read(sourceRepositoryProvider)
            .addFolders(
              locations: draft.locations,
              mediaType: draft.mediaType,
              options: SourceOptions(
                autoScan: draft.autoScan,
                includeInMetadataFetch: draft.includeInMetadataFetch,
                includeInHealthCheck: draft.includeInHealthCheck,
                preferMetadataWriteToSource: draft.preferMetadataWriteToSource,
              ),
            );
        if (result.added.isNotEmpty) {
          unawaited(scans.scanAll(result.added));
        }
        if (mounted && result.failures.isNotEmpty) {
          final private = draft.mediaType == SourceMediaType.privateCollection;
          final details = result.failures
              .map((failure) {
                final name = private ? '保险库目录' : p.basename(failure.location);
                return '$name：${sourceErrorMessage(failure.error)}';
              })
              .join('\n');
          setState(() {
            _error =
                '已添加 ${result.added.length} 个来源，'
                '${result.failures.length} 个目录添加失败。\n$details';
          });
        }
      });
      return;
    }
  }

  Future<void> _relocate(MediaSource source) => _perform(() async {
    final location = await ref.read(directoryAccessProvider).choose();
    if (location == null || !mounted) return;
    // A full scan prunes absent index rows. Make the mapping explicit.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => SourceConfirmationDialog(
        title: '重新定位来源',
        subtitle: source.name,
        message: '请确认这是原目录的新位置：\n$location\n\n会保留来源 ID 和已有索引，重新扫描后更新文件状态。',
        confirmLabel: '确认位置',
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(sourceRepositoryProvider).relocate(source.id, location);
    if (mounted) {
      unawaited(ref.read(sourceScansProvider.notifier).scan(source.id));
    }
  });

  Future<void> _settings(MediaSource source) async {
    if (source.kind == MediaSourceKind.url) {
      await showDialog<void>(
        context: context,
        builder: (_) => const UrlSourceManagementSheet(),
      );
      if (mounted) {
        ref.invalidate(sourcesProvider);
        ref.invalidate(sourceReachabilityProvider);
      }
      return;
    }
    if (source.kind.isRemoteVideoSource) {
      final scopeChanged = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => EmbyLibrarySheet(
          source: source,
          repository: ref.read(embyConnectionProvider),
        ),
      );
      if (mounted) {
        ref.invalidate(sourceReachabilityProvider);
        if (scopeChanged == true) {
          unawaited(ref.read(sourceScansProvider.notifier).scan(source.id));
        }
      }
      return;
    }
    final draft = await showDialog<SourceSettingsDraft>(
      context: context,
      builder: (_) {
        final vault = ref.read(vaultProvider).asData?.value;
        return SourceSettingsSheet(
          source: source,
          vaultName: vault?.name ?? '保险库',
          vaultUnlocked: vault?.unlocked == true,
        );
      },
    );
    if (draft == null || !mounted) return;
    await _perform(() async {
      if ((source.mediaType == SourceMediaType.privateCollection ||
              draft.mediaType == SourceMediaType.privateCollection) &&
          !ref.read(vaultProvider.notifier).unlocked) {
        throw vaultLockedFailure;
      }
      await ref
          .read(sourceScansProvider.notifier)
          .saveSettings(source.id, draft);
      if (!mounted) return;
      showAppToast(context, '媒体源设置已保存', kind: AppFeedbackKind.success);
    });
  }

  Future<void> _reauthenticate(MediaSource source) async {
    await showDialog<MediaSource>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EmbyConnectionSheet(
        source: source,
        repository: ref.read(embyConnectionProvider),
      ),
    );
    if (mounted) ref.invalidate(sourceReachabilityProvider);
  }

  Future<void> _reconnectNetworkDevice(MediaSource source) =>
      _perform(() async {
        await ref.read(networkDeviceProvider).reconnect(source);
        if (!mounted) return;
        ref.invalidate(sourceReachabilityProvider);
        showAppToast(
          context,
          '${source.name} 已重新挂载，可以继续扫描或播放。',
          kind: AppFeedbackKind.success,
        );
      });

  Future<void> _remove(MediaSource source) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => SourceConfirmationDialog(
        title: '移除媒体源？',
        subtitle: source.name,
        message: '将移除该来源及其应用内索引，原目录和媒体文件不会被删除。',
        confirmLabel: '移除',
        destructive: true,
      ),
    );
    if (confirmed == true && mounted) {
      await _perform(() async {
        if (source.kind == MediaSourceKind.url) {
          final items = await ref.read(urlVideoRepositoryProvider).list();
          await ref
              .read(urlVideoRepositoryProvider)
              .remove(items.map((item) => item.identity).toSet());
          ref.invalidate(urlVideosProvider);
        } else if (source.kind == MediaSourceKind.networkDevice) {
          await ref.read(networkDeviceProvider).remove(source.id);
        } else if (source.kind == MediaSourceKind.ftp) {
          await ref.read(ftpSourceRepositoryProvider).remove(source.id);
        } else if (source.kind.isRemoteVideoSource) {
          await ref.read(embyConnectionProvider).remove(source.id);
        } else {
          await ref.read(sourceRepositoryProvider).remove(source.id);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final unlocked = ref.watch(vaultProvider).asData?.value.unlocked == true;
    final sources = ref
        .watch(sourcesProvider)
        .whenData(
          (items) => items
              .where(
                (source) =>
                    unlocked ||
                    source.mediaType != SourceMediaType.privateCollection,
              )
              .toList(),
        );
    final scans = ref.watch(sourceScansProvider);
    final reachable = ref.watch(sourceReachabilityProvider);
    final access = ref.watch(directoryAccessProvider);
    final isScanning = scans.values.any((scan) => scan.busy);
    return PageContent(
      title: '媒体源',
      subtitle: sourcesSubtitle,
      header: SourcesHeader(
        actions: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SourceSheetButton(
              key: const ValueKey('add-source'),
              label: '添加媒体源…',
              prominent: true,
              onPressed: _busy ? null : _add,
              icon: const SourceLineIcon(
                SourceGlyph.plus,
                size: 15,
                lineWidth: 2.2,
              ),
            ),
            SourceSheetButton(
              key: const ValueKey('scan-all'),
              label: '扫描全部',
              outlined: true,
              onPressed:
                  _busy ||
                      isScanning ||
                      !(sources.asData?.value.any(
                            (s) =>
                                (s.kind.isDirectorySource ||
                                s.kind.isRemoteVideoSource),
                          ) ??
                          false)
                  ? null
                  : () => ref
                        .read(sourceScansProvider.notifier)
                        .scanAll(sources.requireValue),
              icon: const SourceLineIcon(SourceGlyph.refresh, size: 15),
            ),
          ],
        ),
      ),
      children: [
        if (!access.supported) ...[
          AppInlineNotice(
            kind: AppFeedbackKind.warning,
            message: access.unavailableReason,
          ),
          const SizedBox(height: 18),
        ],
        if (_busy) ...[
          const AppInlineNotice(
            icon: Icons.sync_rounded,
            loading: true,
            message: '正在处理媒体源，请稍候…',
          ),
          const SizedBox(height: 18),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: AppInlineNotice(
              kind: AppFeedbackKind.error,
              message: _error!,
            ),
          ),
        ...sources.when(
          loading: () => [const _SourcesLoadingState()],
          error: (error, stack) => [
            AppInlineNotice(
              kind: AppFeedbackKind.error,
              message: sourceErrorMessage(error),
            ),
          ],
          data: (items) {
            if (items.isEmpty) return [const _SourcesEmptyState()];
            return reachable.when(
              loading: () => [const _SourcesLoadingState(rows: 2)],
              error: (error, stack) => [
                AppInlineNotice(
                  kind: AppFeedbackKind.error,
                  message: sourceErrorMessage(error),
                ),
              ],
              data: (statuses) {
                final current =
                    items.where((s) => s.id == _selectedId).firstOrNull ??
                    items.first;
                return [
                  LayoutBuilder(
                    builder: (context, box) => Consumer(
                      builder: (context, ref, child) {
                        Widget card(MediaSource source) => _sourceCard(
                          ref,
                          source,
                          scans[source.id] ?? const SourceScanState(),
                          connected: statuses[source.id] == true,
                          isScanning: isScanning,
                          canChoose: access.supported,
                        );
                        List<Widget> grouped() => [
                          for (final connected in [true, false])
                            if (items.any(
                              (source) => statuses[source.id] == connected,
                            )) ...[
                              SourceSectionHeading(
                                connected: connected,
                                count: items
                                    .where(
                                      (source) =>
                                          statuses[source.id] == connected,
                                    )
                                    .length,
                              ),
                              const SizedBox(height: 22),
                              for (final source in items.where(
                                (source) => statuses[source.id] == connected,
                              )) ...[card(source), const SizedBox(height: 14)],
                              const SizedBox(height: 8),
                            ],
                        ];
                        if (!usesDesktopShell || box.maxWidth < 900) {
                          return Column(children: grouped());
                        }
                        final colors = Theme.of(context).colorScheme;
                        return Material(
                          type: MaterialType.transparency,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 214,
                                child: Column(
                                  children: [
                                    for (final item in items)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 6,
                                        ),
                                        child: ListTile(
                                          key: ValueKey(
                                            'manage-source-${item.id}',
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                          ),
                                          selected: item.id == current.id,
                                          selectedTileColor: colors.primary
                                              .withValues(alpha: .13),
                                          leading: Icon(
                                            item.kind.isRemoteVideoSource
                                                ? Icons.dns_outlined
                                                : Icons.folder_outlined,
                                          ),
                                          title: Text(
                                            item.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          subtitle: Text(
                                            statuses[item.id] == true
                                                ? '已连接'
                                                : '未连接',
                                          ),
                                          onTap: () => setState(
                                            () => _selectedId = item.id,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                child: _sourceDetails(
                                  ref,
                                  current,
                                  card(current),
                                  statuses[current.id] == true,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ];
              },
            );
          },
        ),
      ],
    );
  }

  // SourcesView.SourceRowView: one compact row, with state and actions kept at
  // the same visual level instead of the earlier dashboard-card treatment.
  Widget _sourceCard(
    WidgetRef ref,
    MediaSource source,
    SourceScanState scan, {
    required bool connected,
    required bool isScanning,
    required bool canChoose,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = SourceSheetPalette(dark);
    final ftp = source.kind == MediaSourceKind.ftp;
    final statusColor = connected
        ? Color(dark ? 0xFF45D67F : 0xFF1F9D57)
        : Color(dark ? 0xFFFFB84D : 0xFFD98A00);
    final accent = !connected
        ? statusColor
        : source.kind == MediaSourceKind.url
        ? const Color(0xFF22CDA4)
        : source.kind.isRemoteVideoSource
        ? mediaServerBrandColor(source.kind)
        : ftp ||
              source.kind == MediaSourceKind.mountedNas ||
              source.mediaType == SourceMediaType.homeVideo
        ? const Color(0xFF38BDF8)
        : source.mediaType == SourceMediaType.music
        ? Color(dark ? 0xFFFFC66D : 0xFFD98A00)
        : palette.selectedTint;
    final secondaryTextStyle = TextStyle(
      fontSize: 11.5,
      height: 1.4,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final urlItems = source.kind == MediaSourceKind.url
        ? ref.watch(urlVideosProvider).value
        : null;
    final urlHealth = source.kind == MediaSourceKind.url
        ? ref.watch(urlVideoHealthProvider)
        : const <MediaIdentity, UrlVideoHealth>{};
    final unhealthyUrls = urlHealth.values
        .where((state) => state.isUnhealthy)
        .length;
    final status = _sourceRowStatus(
      source: source,
      scan: scan,
      connected: connected,
      unhealthyUrls: unhealthyUrls,
      dark: dark,
    );
    final detail = scan.running
        ? source.kind.isRemoteVideoSource
              ? scan.progress.phase == SourceScanPhase.persisting
                    ? '正在入库 ${scan.progress.processedFiles}/${scan.progress.totalFiles} 个媒体条目'
                    : '已读取 ${scan.progress.processedFiles} 个媒体条目'
              : '已处理 ${scan.progress.processedFiles}/${scan.progress.totalFiles} 个文件'
        : scan.queued
        ? (scan.message ?? (source.kind.isRemoteVideoSource ? '等待同步' : '等待扫描'))
        : scan.message ??
              (source.kind == MediaSourceKind.url
                  ? '${urlItems?.length ?? source.itemCount} 个视频地址 · 在「其他视频」中查看'
                  : source.location);
    final menuController = MenuController();
    return _SourceCardSurface(
      key: ValueKey('source-${source.id}'),
      sourceId: source.id,
      accent: accent,
      selected: scan.busy,
      menuController: menuController,
      onTap: () => context.go('/sources/${source.id}'),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _SourceAvatar(
                  key: ValueKey('source-avatar-${source.id}'),
                  source: source,
                  connected: connected,
                  accent: accent,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _SourceRowIdentity(
                    title: source.kind.isRemoteVideoSource
                        ? source.kind.label
                        : source.name,
                    detail: detail,
                    detailTooltip: source.kind == MediaSourceKind.url
                        ? detail
                        : source.location,
                    detailStyle: secondaryTextStyle,
                    statusBadge: _SourceBadge(
                      key: ValueKey('source-status-${source.id}'),
                      label: status.label,
                      color: status.color,
                      icon: SourceLineIcon(
                        status.icon,
                        size: 11.5,
                        lineWidth: 1.9,
                      ),
                    ),
                    kindBadge: _SourceBadge(
                      label:
                          ftp && Uri.tryParse(source.location)?.scheme == 'ftps'
                          ? 'FTPS'
                          : source.kind.label,
                      color: accent,
                      icon: source.kind == MediaSourceKind.url
                          ? const Icon(Icons.link_rounded, size: 12)
                          : ftp
                          ? const Icon(Icons.lan_outlined, size: 12)
                          : SourceLineIcon(
                              source.kind.isRemoteVideoSource
                                  ? SourceGlyph.server
                                  : SourceGlyph.drive,
                              size: 11.5,
                              lineWidth: 1.9,
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _SourceRowActions(
                  key: ValueKey('source-actions-${source.id}'),
                  controller: menuController,
                  source: source,
                  scan: scan,
                  showAlias: source.kind != MediaSourceKind.url,
                  showRelocate:
                      source.kind.isFileSource &&
                      source.kind != MediaSourceKind.networkDevice,
                  showReconnect:
                      source.kind == MediaSourceKind.networkDevice &&
                      !connected &&
                      ref.watch(networkDeviceSupportedProvider),
                  showReauthenticate: source.kind.isRemoteVideoSource,
                  onSettings:
                      _busy || (source.kind.isRemoteVideoSource && scan.busy)
                      ? null
                      : () => _settings(source),
                  onScan: source.kind == MediaSourceKind.url
                      ? null
                      : scan.busy
                      ? () => ref
                            .read(sourceScansProvider.notifier)
                            .cancel(source.id)
                      : _busy || isScanning || !connected
                      ? null
                      : () => ref
                            .read(sourceScansProvider.notifier)
                            .scan(source.id),
                  onAlias: _busy || scan.busy
                      ? null
                      : () => showSourceAliasDialog(
                          context,
                          source: source,
                          repository: ref.read(sourceRepositoryProvider),
                        ),
                  onRelocate:
                      _busy ||
                          scan.busy ||
                          !canChoose ||
                          !source.kind.isFileSource
                      ? null
                      : () => _relocate(source),
                  onReconnect: _busy || scan.busy || connected
                      ? null
                      : () => _reconnectNetworkDevice(source),
                  onReauthenticate:
                      _busy || scan.busy || !source.kind.isRemoteVideoSource
                      ? null
                      : () => _reauthenticate(source),
                  onRemove: _busy || scan.busy ? null : () => _remove(source),
                ),
              ],
            ),
          ),
          Positioned(
            left: 86,
            right: 18,
            bottom: 0,
            child: IgnorePointer(
              child: AnimatedOpacity(
                key: ValueKey('source-progress-${source.id}'),
                opacity: scan.busy ? 1 : 0,
                duration: Duration(
                  milliseconds: MediaQuery.disableAnimationsOf(context)
                      ? 0
                      : 160,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    value: !scan.busy || scan.queued
                        ? 0
                        : scan.running && scan.progress.totalFiles > 0
                        ? scan.progress.fraction
                        : null,
                    color: accent,
                    backgroundColor: accent.withValues(alpha: .10),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  ({String label, Color color, SourceGlyph icon}) _sourceRowStatus({
    required MediaSource source,
    required SourceScanState scan,
    required bool connected,
    required int unhealthyUrls,
    required bool dark,
  }) {
    final good = Color(dark ? 0xFF45D67F : 0xFF1F9D57);
    final warning = Color(dark ? 0xFFFFB84D : 0xFFD98A00);
    final failure = Color(dark ? 0xFFFF7B8F : 0xFFD9304F);
    final working = Color(dark ? 0xFF78B7FF : 0xFF2C7CE0);
    if (scan.queued) {
      return (
        label: source.kind.isRemoteVideoSource ? '等待同步' : '等待扫描',
        color: working,
        icon: SourceGlyph.info,
      );
    }
    if (scan.running) {
      return (
        label: source.kind.isRemoteVideoSource ? '正在同步' : '正在扫描',
        color: working,
        icon: SourceGlyph.refresh,
      );
    }
    if (scan.failed) {
      return (
        label: source.kind.isRemoteVideoSource ? '同步失败' : '扫描失败',
        color: failure,
        icon: SourceGlyph.warning,
      );
    }
    if (scan.cancelled) {
      return (label: '已取消', color: warning, icon: SourceGlyph.warning);
    }
    if (!connected) {
      return (label: '不可访问', color: warning, icon: SourceGlyph.warning);
    }
    if (source.kind == MediaSourceKind.url && unhealthyUrls > 0) {
      return (
        label: '$unhealthyUrls 个链接失效',
        color: warning,
        icon: SourceGlyph.warning,
      );
    }
    return (
      label: source.kind == MediaSourceKind.url ? '链接正常' : '可访问',
      color: good,
      icon: SourceGlyph.checkCircle,
    );
  }
}

class _SourceRowIdentity extends StatelessWidget {
  const _SourceRowIdentity({
    required this.title,
    required this.detail,
    required this.detailTooltip,
    required this.detailStyle,
    required this.statusBadge,
    required this.kindBadge,
  });

  final String title;
  final String detail;
  final String detailTooltip;
  final TextStyle detailStyle;
  final Widget statusBadge;
  final Widget kindBadge;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact =
          constraints.maxWidth < 420 ||
          MediaQuery.textScalerOf(context).scale(13) > 17;
      final titleWidget = Tooltip(
        message: title,
        waitDuration: const Duration(milliseconds: 550),
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      );
      final badges = Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [statusBadge, kindBadge],
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (compact) ...[
            titleWidget,
            const SizedBox(height: 6),
            badges,
          ] else
            Row(
              children: [
                Flexible(child: titleWidget),
                const SizedBox(width: 8),
                badges,
              ],
            ),
          const SizedBox(height: 6),
          Tooltip(
            message: detailTooltip,
            waitDuration: const Duration(milliseconds: 550),
            child: Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: detailStyle,
            ),
          ),
        ],
      );
    },
  );
}

class _SourceRowActions extends StatelessWidget {
  const _SourceRowActions({
    required this.controller,
    required this.source,
    required this.scan,
    required this.showAlias,
    required this.showRelocate,
    required this.showReconnect,
    required this.showReauthenticate,
    required this.onSettings,
    required this.onScan,
    required this.onAlias,
    required this.onRelocate,
    required this.onReconnect,
    required this.onReauthenticate,
    required this.onRemove,
    super.key,
  });

  final MenuController controller;
  final MediaSource source;
  final SourceScanState scan;
  final bool showAlias;
  final bool showRelocate;
  final bool showReconnect;
  final bool showReauthenticate;
  final VoidCallback? onSettings;
  final VoidCallback? onScan;
  final VoidCallback? onAlias;
  final VoidCallback? onRelocate;
  final VoidCallback? onReconnect;
  final VoidCallback? onReauthenticate;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final settingsLabel = source.kind == MediaSourceKind.url
        ? '管理 URL 视频地址'
        : source.kind.isRemoteVideoSource
        ? '管理媒体库'
        : '来源设置';
    final scanLabel = scan.busy
        ? (source.kind.isRemoteVideoSource ? '取消同步' : '取消扫描')
        : source.kind.isRemoteVideoSource
        ? '同步媒体'
        : '扫描媒体';
    final removeLabel = source.kind.isRemoteVideoSource
        ? '断开并移除'
        : source.kind == MediaSourceKind.url
        ? '移除 URL 媒体源'
        : '移除媒体源';
    return MenuAnchor(
      controller: controller,
      menuChildren: [
        MenuItemButton(
          key: ValueKey('source-settings-${source.id}'),
          leadingIcon: const SourceLineIcon(SourceGlyph.sliders, size: 17),
          onPressed: onSettings,
          child: Text(settingsLabel),
        ),
        if (source.kind != MediaSourceKind.url)
          MenuItemButton(
            key: ValueKey('source-scan-${source.id}'),
            leadingIcon: Icon(
              scan.busy ? Icons.close_rounded : Icons.refresh_rounded,
              size: 18,
            ),
            onPressed: onScan,
            child: Text(scanLabel),
          ),
        if (showAlias)
          MenuItemButton(
            key: ValueKey('source-alias-${source.id}'),
            leadingIcon: const Icon(Icons.edit_outlined, size: 17),
            onPressed: onAlias,
            child: const Text('编辑名称'),
          ),
        if (showRelocate)
          MenuItemButton(
            key: ValueKey('source-relocate-${source.id}'),
            leadingIcon: const Icon(Icons.drive_file_move_outline, size: 17),
            onPressed: onRelocate,
            child: const Text('重新定位'),
          ),
        if (showReconnect)
          MenuItemButton(
            key: ValueKey('source-reconnect-${source.id}'),
            leadingIcon: const Icon(Icons.sync_rounded, size: 17),
            onPressed: onReconnect,
            child: const Text('重新挂载'),
          ),
        if (showReauthenticate)
          MenuItemButton(
            key: ValueKey('source-reauthenticate-${source.id}'),
            leadingIcon: const Icon(Icons.key_rounded, size: 17),
            onPressed: onReauthenticate,
            child: const Text('重新认证'),
          ),
        const Divider(height: 9),
        MenuItemButton(
          key: ValueKey('source-remove-${source.id}'),
          leadingIcon: const Icon(
            Icons.delete_outline_rounded,
            size: 18,
            color: Color(0xFFFF4D6B),
          ),
          onPressed: onRemove,
          child: Text(
            removeLabel,
            style: const TextStyle(color: Color(0xFFFF4D6B)),
          ),
        ),
      ],
      builder: (context, anchorController, child) => ContextMenuShortcut(
        controller: anchorController,
        child: _SourceRowIconButton(
          key: ValueKey('source-more-${source.id}'),
          tooltip: '来源操作',
          selected: anchorController.isOpen,
          onPressed: () => anchorController.isOpen
              ? anchorController.close()
              : anchorController.open(),
          child: const Icon(Icons.more_horiz_rounded, size: 19),
        ),
      ),
    );
  }
}

class _SourceRowIconButton extends StatelessWidget {
  const _SourceRowIconButton({
    required this.tooltip,
    required this.onPressed,
    required this.child,
    this.selected = false,
    super.key,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final Widget child;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size.square(34)),
        maximumSize: const WidgetStatePropertyAll(Size.square(34)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? palette.secondary.withValues(alpha: .34)
              : palette.secondary,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => selected || states.contains(WidgetState.pressed)
              ? palette.iconChip.withValues(alpha: .92)
              : states.contains(WidgetState.hovered)
              ? palette.control.withValues(alpha: .86)
              : Colors.transparent,
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      icon: child,
    );
  }
}

class _SourceCardSurface extends StatefulWidget {
  const _SourceCardSurface({
    required this.sourceId,
    required this.accent,
    required this.selected,
    required this.menuController,
    required this.onTap,
    required this.child,
    super.key,
  });

  final String sourceId;
  final Color accent;
  final bool selected;
  final MenuController menuController;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_SourceCardSurface> createState() => _SourceCardSurfaceState();
}

class _SourceCardSurfaceState extends State<_SourceCardSurface> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'source-row');
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final fill = _pressed
        ? Color.lerp(palette.staticSurface, widget.accent, .13)!
        : widget.selected
        ? Color.lerp(palette.staticSurface, widget.accent, .07)!
        : _hovered
        ? Color.lerp(palette.staticSurface, palette.iconChip, .16)!
        : palette.staticSurface;
    final border = _focused
        ? widget.accent.withValues(alpha: .82)
        : _pressed
        ? widget.accent.withValues(alpha: .42)
        : widget.selected
        ? widget.accent.withValues(alpha: .34)
        : _hovered
        ? widget.accent.withValues(alpha: .24)
        : palette.border;
    final pressScale = _pressed && !reduceMotion ? .995 : 1.0;
    final transform = Matrix4.diagonal3Values(
      pressScale,
      pressScale,
      1,
    )..setTranslationRaw(0, _hovered && !_pressed && !reduceMotion ? -4 : 0, 0);
    return Semantics(
      button: true,
      selected: widget.selected,
      child: ContextMenuShortcut(
        controller: widget.menuController,
        child: FocusableActionDetector(
          onShowHoverHighlight: (value) => setState(() => _hovered = value),
          onShowFocusHighlight: (value) => setState(() => _focused = value),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onSecondaryTapUp: (_) => widget.menuController.open(),
            child: AnimatedContainer(
              key: ValueKey('source-surface-${widget.sourceId}'),
              duration: Duration(milliseconds: reduceMotion ? 0 : 180),
              curve: Curves.easeOutCubic,
              transform: transform,
              transformAlignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(16),
                boxShadow: _hovered && !_pressed
                    ? [
                        BoxShadow(
                          color: palette.shadow.withValues(
                            alpha: palette.dark ? .20 : .11,
                          ),
                          blurRadius: 22,
                          offset: const Offset(0, 9),
                        ),
                      ]
                    : const [],
              ),
              // Swift strokeBorder overlays the row without adding layout insets.
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border, width: _focused ? 1.6 : 1),
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: ValueKey('source-browse-${widget.sourceId}'),
                  focusNode: _focusNode,
                  onTap: widget.onTap,
                  onHighlightChanged: (value) {
                    if (_pressed != value) setState(() => _pressed = value);
                  },
                  borderRadius: BorderRadius.circular(16),
                  hoverColor: Colors.transparent,
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  focusColor: Colors.transparent,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceAvatar extends StatelessWidget {
  const _SourceAvatar({
    required this.source,
    required this.connected,
    required this.accent,
    super.key,
  });

  final MediaSource source;
  final bool connected;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 52,
      height: 52,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: connected ? 1 : .92),
            accent.withValues(alpha: connected ? .72 : .64),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: dark ? .24 : .42),
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: connected ? .30 : .14),
            blurRadius: 16,
            offset: const Offset(-5, 8),
          ),
          BoxShadow(
            color: const Color(0xFF2E90FA)
                .withValues(alpha: connected ? .16 : .08),
            blurRadius: 10,
            offset: const Offset(5, -4),
          ),
        ],
      ),
      child: !connected
          ? const SourceLineIcon(
              SourceGlyph.warning,
              size: 25,
              color: Colors.white,
            )
          : source.kind.isRemoteVideoSource
          ? const SourceLineIcon(
              SourceGlyph.server,
              size: 25,
              color: Colors.white,
            )
          : source.kind == MediaSourceKind.url
          ? const Icon(Icons.link_rounded, size: 27, color: Colors.white)
          : source.kind == MediaSourceKind.ftp
          ? const Icon(Icons.lan_outlined, size: 25, color: Colors.white)
          : const SourceLineIcon(
              SourceGlyph.drive,
              size: 25,
              color: Colors.white,
            ),
    );
  }
}

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({
    required this.label,
    required this.color,
    required this.icon,
    super.key,
  });

  final String label;
  final Color color;
  final Widget icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: .13)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconTheme(
          data: IconThemeData(color: color),
          child: icon,
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    ),
  );
}

class _SourcesLoadingState extends StatelessWidget {
  const _SourcesLoadingState({this.rows = 3});
  final int rows;
  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return LibraryLoadingPanel(
      key: const ValueKey('sources-loading-state'),
      title: '正在加载媒体源',
      leading: SourceLineIcon(
        SourceGlyph.drive,
        size: 32,
        color: palette.selectedTint,
      ),
      minHeight: 320,
      inset: 18,
      rows: rows,
      palette: palette,
      rowKey: (index) => ValueKey('sources-loading-row-$index'),
    );
  }
}

class _SourcesEmptyState extends StatefulWidget {
  const _SourcesEmptyState();

  @override
  State<_SourcesEmptyState> createState() => _SourcesEmptyStateState();
}

class _SourcesEmptyStateState extends State<_SourcesEmptyState> {
  bool _appeared = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_appeared) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _appeared = true;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _appeared = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedOpacity(
      key: const ValueKey('sources-empty-state'),
      opacity: _appeared ? 1 : 0,
      duration: reduceMotion
          ? Duration.zero
          : DesignTokens.contentCrossfadeMotion,
      curve: Curves.easeOutCubic,
      child: AnimatedSlide(
        offset: _appeared ? Offset.zero : const Offset(0, .035),
        duration: reduceMotion
            ? Duration.zero
            : DesignTokens.contentCrossfadeMotion,
        curve: Curves.easeOutCubic,
        child: _buildContent(context, palette),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    SourceSheetPalette palette,
  ) => Container(
    constraints: const BoxConstraints(minHeight: 320),
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 112,
          height: 104,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                key: const ValueKey('sources-empty-icon-glow'),
                width: 104,
                height: 104,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(-.28, -.44),
                    radius: .72,
                    colors: [
                      Colors.white.withValues(alpha: palette.dark ? .12 : .64),
                      palette.selectedTint.withValues(
                        alpha: palette.dark ? .14 : .20,
                      ),
                      palette.solar.withValues(alpha: palette.dark ? .08 : .16),
                      Colors.transparent,
                    ],
                    stops: const [0, .34, .68, 1],
                  ),
                ),
              ),
              Container(
                key: const ValueKey('sources-empty-icon-tile'),
                width: 76,
                height: 76,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.control.withValues(
                    alpha: palette.dark ? .40 : .72,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(
                      alpha: palette.dark ? .22 : .74,
                    ),
                  ),
                ),
                child: SourceLineIcon(
                  SourceGlyph.drive,
                  size: 46,
                  lineWidth: 2.2,
                  color: palette.selectedTint.withValues(alpha: .92),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          '媒体源待添加',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Text(
            '接入本地文件夹、移动硬盘、网络挂载、URL 视频、Emby、Jellyfin 或 Plex 媒体库后，ReelNest 会整理索引。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
  );
}
