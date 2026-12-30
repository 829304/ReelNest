import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/features/playback/presentation/player_realtime_stats_panel.dart';
import 'package:reelnest/features/playback/presentation/player_visuals.dart';
import 'package:reelnest/player/video_playback_stats.dart';

void main() {
  Widget subject(
    VideoPlaybackStats stats, {
    bool loading = false,
    bool buffering = false,
    bool playing = true,
    bool available = true,
  }) => MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 600,
        child: PlayerRealtimeStatsPanel(
          stats: stats,
          loading: loading,
          buffering: buffering,
          playing: playing,
          available: available,
          palette: const PlayerPalette(lightContent: true),
        ),
      ),
    ),
  );

  testWidgets('shows valid zeroes and keeps decoder and VO drops separate', (
    tester,
  ) async {
    await tester.pumpWidget(
      subject(
        const VideoPlaybackStats(
          estimatedFps: 0,
          decoderDroppedFrames: 0,
          outputDroppedFrames: 7,
          hardwareDecoder: 'd3d11va',
          renderPasses: [
            VideoRenderPass(
              name: 'upload',
              lastMilliseconds: 0,
              averageMilliseconds: 1.25,
            ),
          ],
          forwardCacheBytes: 0,
          forwardCacheSeconds: 0,
          avSyncSeconds: -0.0123,
        ),
      ),
    );

    expect(find.text('0.00  FPS', findRichText: true), findsOneWidget);
    expect(find.text('解码器丢帧'), findsOneWidget);
    expect(find.text('视频输出丢帧'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('d3d11va'), findsOneWidget);
    expect(find.text('0 B'), findsOneWidget);
    expect(find.text('0.0 s'), findsOneWidget);
    expect(find.text('-12.3  ms', findRichText: true), findsOneWidget);
    expect(find.text('upload'), findsOneWidget);
    for (final value in ['最近', '平均', '峰值', '0.000', '1.250', '--']) {
      expect(find.text(value), findsOneWidget);
    }
    expect(find.text('播放中'), findsOneWidget);
  });

  testWidgets('uses explicit unavailable values and playback state', (
    tester,
  ) async {
    await tester.pumpWidget(
      subject(const VideoPlaybackStats(), buffering: true),
    );

    expect(find.text('正在缓冲'), findsOneWidget);
    expect(find.text('--'), findsNWidgets(5));
    expect(find.text('--  FPS', findRichText: true), findsOneWidget);
    expect(find.text('--  ms', findRichText: true), findsOneWidget);
    expect(find.text('-- · 当前 VO 未提供统计'), findsOneWidget);

    await tester.pumpWidget(
      subject(const VideoPlaybackStats(), loading: true, available: false),
    );
    expect(find.text('正在载入'), findsOneWidget);
  });

  testWidgets('labels software decode and never exposes path-like pass names', (
    tester,
  ) async {
    await tester.pumpWidget(
      subject(
        const VideoPlaybackStats(
          hardwareDecoder: 'no',
          renderPasses: [
            VideoRenderPass(name: r'C:\private\movie.mkv', peakMilliseconds: 2),
          ],
          avSyncSeconds: 0,
        ),
        playing: false,
      ),
    );

    expect(find.text('软件解码'), findsOneWidget);
    expect(find.text('已暂停'), findsOneWidget);
    expect(find.text('0.0  ms', findRichText: true), findsOneWidget);
    expect(find.text('未命名 pass'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
  });

  testWidgets(
    'narrow inspector stacks metrics and preserves all render timings',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: const SizedBox(
                width: 280,
                child: SingleChildScrollView(
                  child: PlayerRealtimeStatsPanel(
                    palette: PlayerPalette(),
                    loading: false,
                    playing: true,
                    available: true,
                    buffering: false,
                    stats: VideoPlaybackStats(
                      estimatedFps: 23.976,
                      avSyncSeconds: .0035,
                      hardwareDecoder: 'https://private.invalid',
                      forwardCacheBytes: 1024,
                      renderPasses: [
                        VideoRenderPass(
                          name: 'a long renderer stage with a long description',
                          peakMilliseconds: 1.2,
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
      expect(tester.takeException(), isNull);
      expect(find.text('23.98  FPS', findRichText: true), findsOneWidget);
      expect(find.text('+3.5  ms', findRichText: true), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      expect(find.text('1.00 KB'), findsOneWidget);
      expect(find.text('1.200'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('音画同步偏差')).dy,
        greaterThan(tester.getTopLeft(find.text('输出帧率 · 估算')).dy),
      );
    },
  );
}
