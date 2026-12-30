import 'package:flutter/cupertino.dart';
import 'package:path/path.dart' as path;

import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../application/playback_session.dart';

Future<void> showIosPlaybackInfoSheet({
  required BuildContext context,
  required PlaybackSession session,
}) => showCupertinoModalPopup<void>(
  context: context,
  barrierColor: const Color(0x8C000000),
  builder: (_) => _IosPlaybackInfoSheet(session: session),
);

class _IosPlaybackInfoSheet extends StatelessWidget {
  const _IosPlaybackInfoSheet({required this.session});

  final PlaybackSession session;

  String _durationLabel(Duration value) {
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([session, session.tracks, session.timeline]),
      builder: (context, _) {
        final item = session.item;
        final remote = item?.remote;
        final externalId = remote?.externalId;
        final tracks = session.tracks.value;
        final audio = tracks.audio
            .where((track) => track.id == tracks.audioId)
            .firstOrNull;
        final subtitle = tracks.subtitles
            .where((track) => track.id == tracks.subtitleId)
            .firstOrNull;
        final file = session.filePath;
        final quality = session.quality;
        final display = session.displaySettings;
        Widget row(String label, String value, {Key? key}) => Padding(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 86,
                child: Text(label, style: IosText.caption(p)),
              ),
              Expanded(
                child: Text(
                  value,
                  style: IosText.footnote(p).copyWith(color: p.label),
                ),
              ),
            ],
          ),
        );
        return IosBottomSheetPanel(
          key: const ValueKey('ios-playback-info-sheet'),
          title: '播放信息',
          subtitle: item?.cardTitle ?? '当前播放',
          maxHeightFactor: .78,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (item == null)
                Text('当前没有可读取的播放条目。', style: IosText.footnote(p))
              else ...[
                row(
                  '条目',
                  item.title,
                  key: const ValueKey('ios-playback-info-title'),
                ),
                row('类型', item.type),
                row('条目 ID', item.identity.localId),
                if (externalId != null && externalId != item.identity.localId)
                  row('远程项 ID', externalId),
                if (remote?.mediaSourceId != null)
                  row('媒体源 ID', remote!.mediaSourceId!),
                row(
                  '来源',
                  file != null ? '本地文件' : (remote != null ? '远程流' : '临时播放'),
                ),
                if (file != null) row('文件', path.basename(file)),
                if (remote?.container != null) row('容器', remote!.container!),
                if (remote?.resolution != null) row('分辨率', remote!.resolution!),
                if (remote?.videoCodec != null || remote?.audioCodec != null)
                  row(
                    '编码',
                    [?remote?.videoCodec, ?remote?.audioCodec].join(' / '),
                  ),
                row('时长', _durationLabel(session.clock.duration)),
                row(
                  '当前画质',
                  quality.original
                      ? quality.label
                      : '${quality.label} · ${quality.detail}',
                  key: const ValueKey('ios-playback-info-quality'),
                ),
                row(
                  '音频',
                  audio?.displayName ?? (tracks.audio.isEmpty ? '未知' : '自动'),
                ),
                row(
                  '字幕',
                  subtitle?.displayName ??
                      (tracks.subtitleId == null ? '关闭' : '未知'),
                ),
                row('倍速', '${session.clock.rate.toStringAsFixed(2)}x'),
                row(
                  '画面',
                  '${display.aspectOverride.displayName} · ${display.cropMode.displayName}',
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
