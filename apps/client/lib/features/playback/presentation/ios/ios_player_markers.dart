import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors, LinearProgressIndicator;

import '../../application/playback_session.dart';
import '../../domain/playback_marker.dart';
import 'ios_player_panels.dart';
import 'ios_player_popovers.dart';

const _sheetBackground = Color(0xF21C1C1E);
const _sheetBorder = Color(0x26FFFFFF);
const _sheetDivider = Color(0x1FFFFFFF);
const _sheetSecondary = Color(0x99FFFFFF);

/// Compact prompt shown while the playhead is inside an accepted intro/credits
/// marker. Automatic skipping is handled by [PlaybackSession]; this widget
/// only exposes the manual confirmation required by prompt mode.
class IosPlayerMarkerSkipPrompt extends StatelessWidget {
  const IosPlayerMarkerSkipPrompt({required this.session, super.key});

  final PlaybackSession session;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([session, session.precision]),
    builder: (context, _) {
      final state = session.precision.value;
      final marker = state.skipBehavior == VideoMarkerSkipBehavior.prompt
          ? state.activeSkipMarker
          : null;
      final enabled =
          marker != null &&
          !session.loading &&
          session.engine != null &&
          session.error == null;
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 160),
        reverseDuration: const Duration(milliseconds: 120),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, .24),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: marker == null || !enabled
            ? const SizedBox.shrink(
                key: ValueKey('ios-player-skip-marker-empty'),
              )
            : KeyedSubtree(
                key: ValueKey('skip-marker-${marker.id}'),
                child: Semantics(
                  button: true,
                  label: '跳过${marker.kind.title}',
                  child: CupertinoButton(
                    key: const ValueKey('ios-player-skip-marker'),
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 36),
                    onPressed: () =>
                        unawaited(session.skipPlaybackMarker(marker.id)),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 15),
                          decoration: BoxDecoration(
                            color: const Color(0xCC202022),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: const Color(0x38FFFFFF),
                              width: .7,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                CupertinoIcons.forward_end,
                                size: 15,
                                color: iosPlayerAccent,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                '跳过${marker.kind.title}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      );
    },
  );
}

/// Bottom sheet for intro/credits markers, bookmarks, manual chapters and
/// candidate review. Persistence uses the shared marker repository.
Future<void> showIosMarkerSheet({
  required BuildContext context,
  required PlaybackSession session,
}) => showCupertinoModalPopup<void>(
  context: context,
  barrierColor: const Color(0x80000000),
  builder: (_) => _IosMarkerSheet(session: session),
);

class _IosMarkerSheet extends StatefulWidget {
  const _IosMarkerSheet({required this.session});

  final PlaybackSession session;

  @override
  State<_IosMarkerSheet> createState() => _IosMarkerSheetState();
}

class _IosMarkerSheetState extends State<_IosMarkerSheet> {
  bool _busy = false;
  String? _status;

  PlaybackSession get session => widget.session;

  Future<void> _perform(Future<void> Function() action, String success) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await action();
      if (!mounted) return;
      setState(() {
        _status = session.controlError ?? success;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _status = session.controlError ?? '操作失败，请重试。');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _analyze() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final count = await session.analyzeIntroOutroMarkers();
      if (!mounted) return;
      setState(() {
        _status =
            session.controlError ??
            (count == null
                ? '暂时无法检测片头片尾'
                : count == 0
                ? '未发现可用的片头或片尾'
                : '已生成 $count 个片头片尾候选');
      });
    } catch (_) {
      if (mounted) {
        setState(() => _status = session.controlError ?? '片头片尾检测失败，请重试。');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .8,
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
              child: Container(
                key: const ValueKey('ios-markers-sheet'),
                decoration: const BoxDecoration(
                  color: _sheetBackground,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                  border: Border(
                    top: BorderSide(color: _sheetBorder, width: .7),
                  ),
                ),
                child: AnimatedBuilder(
                  animation: Listenable.merge([
                    session,
                    session.precision,
                    session.timeline,
                  ]),
                  builder: (context, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 6),
                      Center(
                        child: Container(
                          width: 34,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .35),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      _header(
                        session.clock.position,
                        session.precision.value.markers.length,
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          child: _content(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(Duration position, int count) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 10, 8, 6),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '播放标记',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '当前 ${formatIosPopoverTime(position)} · $count 个标记',
                key: const ValueKey('ios-markers-current-time'),
                style: const TextStyle(
                  color: _sheetSecondary,
                  fontSize: 12,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        CupertinoButton(
          key: const ValueKey('ios-markers-close'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: const Size(44, 36),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            '完成',
            style: TextStyle(
              color: iosPlayerAccent,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _content() {
    final state = session.precision.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(
              minHeight: 2,
              color: iosPlayerAccent,
              backgroundColor: _sheetDivider,
            ),
          ),
        if (_status case final status?)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              status,
              key: const ValueKey('ios-markers-feedback'),
              style: const TextStyle(
                color: iosPlayerAccent,
                fontSize: 12,
                height: 1.3,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        _sectionTitle('跳过行为'),
        _skipBehaviorChoices(state.skipBehavior),
        const SizedBox(height: 12),
        _sectionTitle('片头片尾'),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _actionButton(
                    key: const ValueKey('ios-marker-intro-start'),
                    label: '片头开始',
                    onTap: () => _perform(
                      () => session.setMarkerBoundary(
                        PlaybackMarkerKind.intro,
                        isStart: true,
                      ),
                      '已记录片头开始',
                    ),
                  ),
                  _actionButton(
                    key: const ValueKey('ios-marker-intro-end'),
                    label: '片头结束',
                    onTap: () => _perform(
                      () => session.setMarkerBoundary(
                        PlaybackMarkerKind.intro,
                        isStart: false,
                      ),
                      '已记录片头结束',
                    ),
                  ),
                  _actionButton(
                    key: const ValueKey('ios-marker-credits-start'),
                    label: '片尾开始',
                    onTap: () => _perform(
                      () => session.setMarkerBoundary(
                        PlaybackMarkerKind.credits,
                        isStart: true,
                      ),
                      '已记录片尾开始',
                    ),
                  ),
                  _actionButton(
                    key: const ValueKey('ios-marker-credits-end'),
                    label: '片尾结束',
                    onTap: () => _perform(
                      () => session.setMarkerBoundary(
                        PlaybackMarkerKind.credits,
                        isStart: false,
                      ),
                      '已记录片尾结束',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _wideAction(
                key: const ValueKey('ios-marker-analyze'),
                icon: CupertinoIcons.arrow_2_circlepath,
                label: '检测片头片尾',
                onTap: _busy ? null : () => unawaited(_analyze()),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _wideAction(
                      key: const ValueKey('ios-marker-add-bookmark'),
                      icon: CupertinoIcons.bookmark,
                      label: '添加书签',
                      onTap: _busy
                          ? null
                          : () =>
                                _perform(() => session.addBookmark(), '已添加书签'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _wideAction(
                      key: const ValueKey('ios-marker-add-chapter'),
                      icon: CupertinoIcons.list_bullet,
                      label: '添加章节',
                      onTap: _busy
                          ? null
                          : () => _perform(() => session.addChapter(), '已添加章节'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionTitle('标记列表'),
        if (state.markers.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '暂无片头片尾、书签或章节标记。',
              key: ValueKey('ios-markers-empty'),
              style: TextStyle(color: _sheetSecondary, fontSize: 12.5),
            ),
          )
        else
          for (final marker in state.markers) _markerRow(marker),
      ],
    );
  }

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 4, 2, 6),
    child: Text(
      title,
      style: const TextStyle(
        color: _sheetSecondary,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        letterSpacing: .2,
      ),
    ),
  );

  Widget _skipBehaviorChoices(VideoMarkerSkipBehavior current) => Row(
    children: [
      for (var i = 0; i < VideoMarkerSkipBehavior.values.length; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            button: true,
            selected: VideoMarkerSkipBehavior.values[i] == current,
            child: GestureDetector(
              key: ValueKey(
                'ios-marker-skip-${VideoMarkerSkipBehavior.values[i].name}',
              ),
              behavior: HitTestBehavior.opaque,
              onTap: _busy
                  ? null
                  : () => unawaited(
                      session.setMarkerSkipBehavior(
                        VideoMarkerSkipBehavior.values[i],
                      ),
                    ),
              child: Container(
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: VideoMarkerSkipBehavior.values[i] == current
                      ? const Color(0x40E3A84B)
                      : const Color(0x14FFFFFF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: VideoMarkerSkipBehavior.values[i] == current
                        ? const Color(0x99E3A84B)
                        : _sheetDivider,
                    width: .6,
                  ),
                ),
                child: Text(
                  VideoMarkerSkipBehavior.values[i].title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: VideoMarkerSkipBehavior.values[i] == current
                        ? iosPlayerAccent
                        : Colors.white.withValues(alpha: .82),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ],
  );

  Widget _card({required Widget child}) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0x12FFFFFF),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _sheetDivider, width: .5),
    ),
    child: child,
  );

  Widget _actionButton({
    required Key key,
    required String label,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    child: GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: _busy ? null : onTap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: const Color(0x18FFFFFF),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: _busy ? .45 : .9),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _wideAction({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) => Semantics(
    button: true,
    enabled: onTap != null,
    child: GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0x18FFFFFF),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: Colors.white.withValues(alpha: onTap == null ? .4 : .82),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: onTap == null ? .4 : .9),
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _markerRow(PlaybackMarker marker) {
    final pending = marker.isPendingReview;
    return Container(
      key: ValueKey('ios-marker-${marker.id}'),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: const Color(0x12FFFFFF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _sheetDivider, width: .5),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Navigator.of(context).pop();
                unawaited(session.seekPlaybackMarker(marker.id));
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      marker.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _markerSubtitle(marker),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _sheetSecondary,
                        fontSize: 11,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (pending) ...[
            _iconAction(
              key: ValueKey('ios-marker-reject-${marker.id}'),
              icon: CupertinoIcons.xmark,
              label: '忽略自动标记',
              onTap: _busy
                  ? null
                  : () => _perform(
                      () => session.reviewAutomaticPlaybackMarker(
                        marker,
                        accepted: false,
                      ),
                      '已忽略自动标记',
                    ),
            ),
            _iconAction(
              key: ValueKey('ios-marker-accept-${marker.id}'),
              icon: CupertinoIcons.checkmark,
              label: '采用自动标记',
              onTap: _busy
                  ? null
                  : () => _perform(
                      () => session.reviewAutomaticPlaybackMarker(
                        marker,
                        accepted: true,
                      ),
                      '已采用自动标记',
                    ),
            ),
          ] else if (marker.origin == PlaybackMarkerOrigin.manual)
            _iconAction(
              key: ValueKey('ios-marker-delete-${marker.id}'),
              icon: CupertinoIcons.trash,
              label: '删除标记',
              onTap: _busy
                  ? null
                  : () => _perform(
                      () => session.deletePlaybackMarker(marker.id),
                      '已删除标记',
                    ),
            ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _iconAction({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) => Semantics(
    button: true,
    label: label,
    child: CupertinoButton(
      key: key,
      padding: EdgeInsets.zero,
      minimumSize: const Size(36, 36),
      onPressed: onTap,
      child: Icon(
        icon,
        size: 17,
        color: Colors.white.withValues(alpha: onTap == null ? .3 : .8),
      ),
    ),
  );

  String _markerSubtitle(PlaybackMarker marker) {
    final origin = switch (marker.origin) {
      PlaybackMarkerOrigin.embedded => '内嵌章节',
      PlaybackMarkerOrigin.manual => '手动标记',
      PlaybackMarkerOrigin.automatic =>
        '${marker.isPendingReview ? '待审核' : '自动标记'}${marker.confidence == null ? '' : ' · ${(marker.confidence! * 100).round()}%'}',
    };
    final start = formatIosPopoverTime(marker.start);
    final end = marker.end != null && marker.end! > marker.start
        ? ' – ${formatIosPopoverTime(marker.end!)}'
        : '';
    return '$origin · $start$end';
  }
}
