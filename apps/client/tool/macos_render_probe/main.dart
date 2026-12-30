import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../test/support/video_fixture.dart';

const channel = MethodChannel('probe');

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final mode = args.isNotEmpty && args.first == 'probe' ? args[1] : 'parent';
  final layer = ValueNotifier<Widget>(const SizedBox.expand());
  runApp(MaterialApp(home: Scene(layer)));
  if (mode == 'parent') return;
  Player? player;
  VideoController? video;
  File? file;
  if (mode == 'texture') {
    final id = await channel.invokeMethod<int>('texture');
    layer.value = Texture(textureId: id!);
  } else if (mode == 'video' || mode == 'decode') {
    MediaKit.ensureInitialized();
    file = await createVideoFixture(
      '${Directory.systemTemp.path}/probe-$pid-${DateTime.now().microsecondsSinceEpoch}.avi',
    );
    player = Player(configuration: const PlayerConfiguration(muted: true));
    if (mode == 'decode') {
      // media_kit disables video until a VideoController attaches.
      await (player.platform as NativePlayer).setProperty('vid', 'auto');
    } else {
      video = VideoController(player);
      layer.value = Video(
        controller: video,
        controls: NoVideoControls,
        wakelock: false,
      );
    }
    await WidgetsBinding.instance.endOfFrame;
    await player.open(Media(file.path));
  } else if (mode != 'flutter') {
    exit(2);
  }
  await WidgetsBinding.instance.endOfFrame;
  channel.setMethodCallHandler((call) async {
    if (call.method != 'finish') throw MissingPluginException();
    var info = 'flutter';
    if (player case final active?) {
      final ms = active.state.position.inMilliseconds;
      final native = active.platform as NativePlayer;
      final width = await native.getProperty('video-params/w');
      if (video != null) {
        await video.waitUntilFirstFrameRendered.timeout(
          const Duration(seconds: 3),
        );
      }
      info = 'positionMs=$ms width=$width';
      if (ms <= 0 || width != '160') exit(5);
      await active.pause();
    }
    layer.value = const SizedBox.expand();
    await WidgetsBinding.instance.endOfFrame;
    await player?.dispose();
    await file?.delete();
    await channel.invokeMethod<void>('done', info);
  });
  await channel.invokeMethod<void>('ready');
}

class Scene extends StatefulWidget {
  const Scene(this.layer, {super.key});
  final ValueNotifier<Widget> layer;
  @override
  State<Scene> createState() => _SceneState();
}

class _SceneState extends State<Scene> with SingleTickerProviderStateMixin {
  late final animation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat(reverse: true);
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xff242124),
    child: Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder(
          valueListenable: widget.layer,
          builder: (_, child, _) => child,
        ),
        AnimatedBuilder(
          animation: animation,
          builder: (_, child) => Align(
            alignment: Alignment(animation.value * 2 - 1, 0),
            child: child,
          ),
          child: const Icon(Icons.play_arrow, size: 80, color: Colors.amber),
        ),
      ],
    ),
  );
  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }
}
