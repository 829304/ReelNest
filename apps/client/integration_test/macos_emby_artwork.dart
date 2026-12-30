import 'dart:async';

import 'package:reelnest/features/home/presentation/home_page.dart';
import 'package:reelnest/features/home/presentation/widgets/home_hero.dart';
import 'package:reelnest/features/sources/presentation/local_media_detail_page.dart';

import 'macos_emby_soak.dart' as playback;
import 'local_playback_test.dart' show nativeEngineCount;
import 'macos_metal_probe.dart';
import 'artwork_wall_fixture.dart';

import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show FrameTiming;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:drift/native.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/artwork_decode_queue.dart';
import 'package:reelnest/features/sources/data/artwork_image_pipeline.dart';
import 'package:reelnest/features/sources/data/emby_browse_repository.dart';
import 'package:reelnest/features/sources/data/emby_cache_repository.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/domain/emby_library.dart';
import 'package:reelnest/features/sources/presentation/emby_video_library_page.dart';
import 'package:reelnest/features/sources/presentation/local_media_artwork.dart';
import 'package:reelnest/storage/credential_store.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:window_manager/window_manager.dart';

// Darwin sys/resource.h, rusage_info_v0: 16-byte UUID followed by ten
// uint64 fields. ri_phys_footprint is the eighth field after the UUID.
int? footprint() {
  final read = DynamicLibrary.process()
      .lookupFunction<
        Int32 Function(Int32, Int32, Pointer<Void>),
        int Function(int, int, Pointer<Void>)
      >('proc_pid_rusage');
  final buffer = calloc<Uint64>(12);
  try {
    return read(pid, 0, buffer.cast()) == 0 ? buffer[9] : null;
  } finally {
    calloc.free(buffer);
  }
}

class _Session implements CredentialStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async {
    value = v;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

class _Probe extends ArtworkImagePipeline {
  _Probe({required super.decodes});
  // The control arm bypasses only the new wall-specific budget.
  bool control = false;
  @override
  void enterWall(Object owner) {
    if (!control) super.enterWall(owner);
  }

  final keys = <ArtworkImageKey>{};
  int started = 0, received = 0, failed = 0;
  @override
  ImageProvider<ArtworkImageKey> image(
    ArtworkImageKey key,
    Future<Uint8List> Function() bytes,
  ) => super.image(key, () async {
    keys.add(key);
    started++;
    try {
      final result = await bytes();
      received++;
      return result;
    } catch (_) {
      failed++;
      rethrow;
    }
  });
}

void report(String line) => stdout.writeln('UI117 $line');
Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

({int missing, int cards, int shown, ScrollPosition? scroll}) inspect({
  String? library,
  bool visibleOnly = false,
}) {
  int cards = 0, shown = 0, missing = 0;
  ScrollPosition? scroll;
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  void visit(Element e) {
    if (e.widget is LocalMediaCard) {
      if (visibleOnly && view != null) {
        final box = e.findRenderObject();
        if (box is! RenderBox || !box.hasSize) return;
        final bounds = box.localToGlobal(Offset.zero) & box.size;
        if (!(Offset.zero & (view.physicalSize / view.devicePixelRatio))
            .overlaps(bounds)) {
          return;
        }
      }
      final item = (e.widget as LocalMediaCard).item;
      if (library != null && item.remote?.libraryId != library) {
        throw StateError('unexpected library');
      }
      if (item.posterPath == null) {
        missing++;
        return;
      }
      cards++;
      scroll ??= Scrollable.maybeOf(e)?.position;
      var ready = false;
      void scan(Element child) {
        final w = child.widget;
        if (w is RawImage && w.image != null) ready = true;
        child.visitChildren(scan);
      }

      e.visitChildren(scan);
      if (ready) shown++;
      return;
    }
    e.visitChildren(visit);
  }

  final root = WidgetsBinding.instance.rootElement;
  if (root != null) visit(root);
  return (missing: missing, cards: cards, shown: shown, scroll: scroll);
}

// Pass "browse" to exercise the visible grid for at least five minutes.
Future<void> main(List<String> args) async {
  final fixture = args.contains('fixture');
  if (fixture && args.contains('player')) exit(2);
  final browse = fixture || args.contains('browse');
  if (!Platform.isMacOS ||
      !const bool.fromEnvironment('REELNEST_ARTWORK_CHECK')) {
    exit(2);
  }
  const allowPlayer =
      bool.fromEnvironment('REELNEST_SOAK') &&
      bool.fromEnvironment('REELNEST_MEMORY_LIFECYCLE');
  if (args.firstOrNull == 'multi_window') {
    if (!allowPlayer) exit(2);
    await playback.child();
    return;
  }
  WidgetsFlutterBinding.ensureInitialized();
  final metal = MetalProbe.open();
  await windowManager.ensureInitialized();
  await windowManager.setSize(const Size(1280, 800));
  final latency = args.contains('latency');
  if (latency && (args.contains('pin') || args.contains('player'))) exit(2);
  if (args.contains('blank')) {
    runApp(const ColoredBox(color: Color(0xff101010)));
    await windowManager.show(inactive: true);
    await wait(7000);
    exit(0);
  }
  final root = await Directory.systemTemp.createTemp('ui117-');
  final repo = SourceRepository(
    database: LibraryDatabase(NativeDatabase.memory()),
    adapters: {},
  );
  final client = fixture
      ? ArtworkWallFixture()
      : EmbyClient(deviceId: 'ReelNest-UI116', deviceName: 'ReelNest');
  final credentials = _Session();
  final connections = EmbyConnectionRepository(
    sources: repo,
    client: Future.value(client),
    stores: (_) => credentials,
  );
  final counts = ArtworkCounters();
  final queue = ArtworkDecodeQueue(counters: counts);
  final cache = EmbyCacheRepository(
    decodeQueue: queue,
    sources: repo,
    connections: connections,
    cacheDirectory: () async => root,
  );
  final images = _Probe(decodes: cache.decodes)
    ..control = fixture && args.contains('control');
  final container = ProviderContainer(
    overrides: [
      sourceRepositoryProvider.overrideWithValue(repo),
      embyConnectionProvider.overrideWithValue(connections),
      embyCacheProvider.overrideWithValue(cache),
      embyImagePipelineProvider.overrideWithValue(images),
    ],
  );
  final binding = WidgetsBinding.instance;
  int errors = 0;
  FlutterError.onError = (_) {
    errors++;
  };
  int peakMetal = 0, peakBatch = 0, peakStreams = 0, lastDecoded = 0;
  int visibleCards = 0, painted = 0, emptySamples = 0, samples = 0;
  int peakPending = 0, peakRss = 0, peakPhys = 0;
  int focusedMs = 0, inactiveMs = 0, hiddenMs = 0;
  bool scrolling = false;
  final tick = Stopwatch()..start();
  void measure() {
    final ms = tick.elapsedMilliseconds;
    tick.reset();
    if (!browse || !scrolling) return;
    if (!binding.framesEnabled) {
      hiddenMs += ms;
    } else if (binding.lifecycleState == AppLifecycleState.resumed) {
      focusedMs += ms;
    } else {
      inactiveMs += ms;
    }
  }

  Future<void> visible() async {
    if (!browse || binding.framesEnabled) return;
    report('suspended');
    for (var n = 0; n < 900 && !binding.framesEnabled; n++) {
      await wait(100);
    }
    if (!binding.framesEnabled) throw TimeoutException('occluded');
  }

  var stage = 'login';
  Future<void> drive(Future<void> operation) async {
    if (!browse) return operation.timeout(const Duration(seconds: 4));
    final watch = Stopwatch()..start();
    int active = 0;
    final done = operation.then((_) => true);
    while (true) {
      final start = watch.elapsedMilliseconds;
      final enabled = binding.framesEnabled;
      if (await done.timeout(
        const Duration(milliseconds: 250),
        onTimeout: () => false,
      )) {
        return;
      }
      if (enabled && binding.framesEnabled) {
        active += watch.elapsedMilliseconds - start;
      } else if (!binding.framesEnabled) {
        report('paused stage=$stage');
        await visible();
      }
      if (active >= 5000 || watch.elapsed.inSeconds >= 100) {
        throw TimeoutException('frame');
      }
    }
  }

  final timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
    measure();
    if (scrolling) {
      final grid = inspect(visibleOnly: true);
      if (grid.cards > 0) {
        samples++;
        visibleCards += grid.cards;
        painted += grid.shown;
        if (grid.shown == 0) emptySamples++;
      }
    }
    if (browse) {
      final allocated = metal?.bytes ?? 0;
      if (allocated > peakMetal) peakMetal = allocated;
      if (counts.streams > peakStreams) peakStreams = counts.streams;
      final batch = counts.decoded - lastDecoded;
      if (batch > peakBatch) peakBatch = batch;
      lastDecoded = counts.decoded;
      final rss = ProcessInfo.currentRss;
      final phys = footprint() ?? 0;
      if (rss > peakRss) peakRss = rss;
      if (phys > peakPhys) peakPhys = phys;
    }
    if (images.cache.pendingImageCount > peakPending) {
      peakPending = images.cache.pendingImageCount;
    }
  });
  var hiddenFrame = false;
  void sample(String phase) {
    final grid = inspect();
    final c = images.cache;
    report(
      '$phase state=${binding.lifecycleState?.name} shown=${grid.shown}/${grid.cards} missing=${grid.missing} bytesOk=${images.received}/${images.started} failed=${images.failed} pending=${c.pendingImageCount} live=${c.liveImageCount} decoded=${c.currentSizeBytes} limit=${c.maximumSizeBytes} rss=${ProcessInfo.currentRss} phys=${footprint()} keys=${images.keys.length} disk=${counts.disk} network=${counts.network} decodedCount=${counts.decoded} hits=${counts.memory} prewarmed=${counts.prewarmed} joined=${counts.joined} streams=${counts.streams} metal=${metal?.bytes} hiddenFrame=$hiddenFrame errors=$errors',
    );
  }

  var ok = false;
  try {
    // Only use a non-echoing pipe or terminal. Never pass credentials as flags.
    if (!fixture && stdin.hasTerminal && stdin.echoMode) {
      throw StateError('disable terminal echo before providing credentials');
    }
    report('ready');
    final url = fixture ? ArtworkWallFixture.address : stdin.readLineSync()!;
    if (Uri.parse(url).scheme != 'https') throw StateError('https');
    final source = await connections.connect(
      url,
      fixture ? 'fixture' : stdin.readLineSync()!,
      fixture ? 'fixture' : stdin.readLineSync()!,
    );
    stage = 'catalog';
    final views = await EmbyBrowseRepository(
      repo,
      connections,
    ).catalog(source.id, ScanCancellation());
    final ids = [
      for (final type in ['movies', 'tvshows'])
        views.firstWhere((v) => v.collectionType == type).id,
    ];
    report('views=${views.length}');
    runApp(const SizedBox.shrink());
    if (latency) {
      stage = 'latency';
      await windowManager.show(inactive: true);
      await wait(500);
      await _browseLatency(container, source.id, ids);
      runApp(const SizedBox.shrink());
      await wait(500);
      sample('latencyEnd');
      ok = errors == 0;
    } else {
      await windowManager.show();
      await windowManager.focus();
      await wait(500);
      await windowManager.setSize(const Size(1280, 800));
      final size = await windowManager.getSize();
      if (browse && args.contains('pin')) {
        await windowManager.setAlwaysOnTop(true);
      }
      report('window=${size.width}x${size.height}');
      final builds = <int>[], rasters = <int>[];
      void timings(List<FrameTiming> batch) {
        for (final f in batch) {
          builds.add(f.buildDuration.inMicroseconds);
          rasters.add(f.rasterDuration.inMicroseconds);
        }
      }

      binding.addTimingsCallback(timings);
      var complete = true;
      final rounds = fixture
          ? 8
          : browse
          ? 20
          : 4;
      for (var i = 0; i < rounds; i++) {
        await visible();
        stage = 'grid$i';
        final watch = Stopwatch()..start();
        runApp(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.dark,
              home: Scaffold(
                body: IgnorePointer(
                  child: ExcludeFocus(
                    child: EmbyVideoLibraryPage(
                      key: ValueKey(i),
                      destination: (
                        sourceId: source.id,
                        section: EmbyVideoSection.videos,
                        libraryId: ids[i % 2],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await drive(binding.endOfFrame);
        while (inspect().shown == 0 && watch.elapsedMilliseconds < 30000) {
          await wait(100);
        }
        sample('first$i ms=${watch.elapsedMilliseconds}');
        await wait(800);
        final scroll = inspect().scroll;
        if (scroll == null || scroll.maxScrollExtent <= 0) {
          throw StateError('grid');
        }
        // Trigger pagination on the first two visits to each library, then
        // revisit the loaded range without growing the working set on purpose.
        final end =
            scroll.maxScrollExtent *
            (!browse
                ? .65
                : i < 4
                ? 1.0
                : .87);
        var distance = 0.0;
        for (
          var step = 0;
          step <
              (fixture
                  ? 8
                  : browse
                  ? 16
                  : 6);
          step++
        ) {
          stage = 'scroll$i-$step';
          await visible();
          final start = scroll.pixels;
          measure();
          scrolling = true;
          try {
            await drive(
              scroll.animateTo(
                step.isEven ? end : 0,
                duration: Duration(milliseconds: browse ? 1000 : 350),
                curve: Curves.linear,
              ),
            );
          } finally {
            measure();
            scrolling = false;
          }
          final moved = (scroll.pixels - start).abs();
          if (browse && moved < 1) throw StateError('stationary');
          distance += moved;
        }
        if (browse) {
          report(
            'round=$i distance=${distance.round()} focusedMs=$focusedMs inactiveMs=$inactiveMs hiddenMs=$hiddenMs peakRss=$peakRss peakPhys=$peakPhys',
          );
        }
        sample('rapid$i');
        final landing = Stopwatch()..start();
        if (browse) {
          var top = inspect(visibleOnly: true);
          while (top.shown < top.cards && landing.elapsedMilliseconds < 500) {
            await wait(16);
            top = inspect(visibleOnly: true);
          }
          report(
            'landing=$i ms=${landing.elapsedMilliseconds} top=${top.shown}/${top.cards} painted=$painted/$visibleCards empty=$emptySamples samples=$samples',
          );
        }
        final drain = Stopwatch()..start();
        do {
          await wait(250);
        } while (images.cache.pendingImageCount > 0 &&
            drain.elapsedMilliseconds < 20000);
        await wait(350);
        await visible();
        sample('settled$i drainMs=${drain.elapsedMilliseconds}');
        final grid = inspect(library: browse ? ids[i % 2] : null);
        complete =
            complete &&
            grid.cards > 0 &&
            grid.shown == grid.cards &&
            images.cache.pendingImageCount == 0;
      }
      if (browse) {
        complete =
            complete &&
            focusedMs + inactiveMs >= (fixture ? 60000 : 300000) &&
            peakPhys > 0;
      }
      report(
        'browsePeak metal=$peakMetal streams=$peakStreams batch100=$peakBatch concurrency=${counts.peakActive} queued=${counts.peakWaiting}',
      );
      binding.removeTimingsCallback(timings);
      int p95(List<int> times) {
        times.sort();
        return times[(times.length * .95).ceil() - 1];
      }

      complete = complete && builds.isNotEmpty;
      if (builds.isNotEmpty) {
        report(
          'frames=${builds.length} buildUs=${p95(builds)} rasterUs=${p95(rasters)} peakPending=$peakPending',
        );
      }
      stage = 'hidden';
      await visible();
      if (browse && args.contains('pin')) {
        await windowManager.setAlwaysOnTop(false);
      }
      if (allowPlayer && args.contains('player')) {
        stage = 'player';
        images.trimIdleArtwork();
        await wait(500);
        sample('prePlayer');
        await playback.checkReturn(
          client,
          await connections.session(source.id),
          ids.last,
          '${root.path}/player.sqlite',
          sample,
        );
        final closed = Stopwatch()..start();
        for (final ms in [500, 5000, 8000, 20000]) {
          final remaining = ms - closed.elapsedMilliseconds;
          if (remaining > 0) await wait(remaining);
          final windows = (await WindowController.getAll()).length;
          final engines = await nativeEngineCount();
          sample(
            "postPlayer ms=$ms windows=$windows engines=${engines ?? 'NA'}",
          );
          if (ms == 20000) {
            complete =
                complete && windows == 1 && (engines == null || engines == 1);
          }
        }
        final returned = inspect(library: ids.last);
        complete =
            complete && returned.cards > 0 && returned.shown == returned.cards;
      }
      await windowManager.minimize();
      await wait(1500);
      sample('hidden1');
      binding.addPostFrameCallback((_) => hiddenFrame = true);
      await wait(4500);
      await wait(1500);
      sample('hidden7');
      final trimmed =
          images.cache.maximumSizeBytes <= 32 * 1024 * 1024 &&
          images.cache.currentSizeBytes <= 32 * 1024 * 1024;
      await wait(8000);
      sample('hidden15');
      await windowManager.restore();
      await windowManager.show();
      await wait(2500);
      sample('return');
      final restored = inspect();
      final restoredBudget =
          images.cache.maximumSizeBytes == ArtworkImagePipeline.desktopBase;
      stage = 'detach';
      runApp(const SizedBox.shrink());
      await wait(2500);
      sample('detached');
      final released =
          images.cache.pendingImageCount == 0 &&
          images.cache.liveImageCount == 0;
      await wait(5000);
      sample('idle');
      // Isolated control only. Release the remaining LRU after all widgets leave.
      images.didHaveMemoryPressure();
      await wait(5000);
      sample('cleared');
      if (counts.streams != 0) {
        // A fully occluded macOS window can defer post-frame disposal. Bring
        // back only the empty test surface, without remounting any cards.
        await windowManager.show();
        await binding.endOfFrame.timeout(const Duration(seconds: 5));
        await wait(1000);
        sample('afterFrame');
      }
      if (allowPlayer && args.contains('player')) {
        await wait(15000);
        final engines = await nativeEngineCount();
        sample("finalIdle engines=${engines ?? 'NA'}");
      }
      ok =
          complete &&
          released &&
          counts.streams == 0 &&
          trimmed &&
          restored.cards > 0 &&
          restored.shown == restored.cards &&
          images.failed == 0 &&
          images.cache.pendingImageCount == 0 &&
          images.cache.liveImageCount == 0 &&
          restoredBudget &&
          errors == 0;
    }
  } catch (e) {
    sample('stopped');
    report('failure=$stage type=${e.runtimeType}');
  } finally {
    timer.cancel();
    metal?.dispose();
    container.dispose();
    images.dispose();
    await cache.dispose();
    queue.dispose();
    connections.dispose();
    client.close();
    await repo.close();
    await root.delete(recursive: true);
  }
  report('passed=$ok');
  exit(ok ? 0 : 1);
}

// Measure mounted content separately from image delivery. Never invoke playback.
Future<void> _browseLatency(
  ProviderContainer scope,
  String sourceId,
  List<String> ids,
) async {
  final page = ValueNotifier<Widget>(const SizedBox.shrink());
  runApp(
    UncontrolledProviderScope(
      container: scope,
      child: MaterialApp(
        theme: AppTheme.dark,
        builder: (_, child) => Stack(
          fit: StackFit.expand,
          children: [
            child!,
            const ColoredBox(color: Color(0xff101010)),
          ],
        ),
        home: Scaffold(
          body: IgnorePointer(
            child: ExcludeFocus(
              child: ValueListenableBuilder<Widget>(
                valueListenable: page,
                builder: (_, value, _) => value,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await wait(250);
  LocalMediaCard? first;
  Future<void> measure(
    String name,
    Widget view, {
    LocalMediaCard? selected,
  }) async {
    final clock = Stopwatch()..start();
    page.value = view;
    int? content, picture, metadata;
    while (clock.elapsed.inSeconds < 35) {
      await wait(20);
      final ms = clock.elapsedMilliseconds;
      void visit(Element e, [bool inside = false]) {
        final w = e.widget;
        final found = inside || identical(w, view);
        if (found) {
          if (w is HomeHero ||
              w.key == const ValueKey('media-detail-artwork-surface')) {
            content ??= ms;
          }
          if (w is LocalMediaCard && w.item.posterPath != null) {
            first ??= w;
            content ??= ms;
          }
          if (w is RawImage && w.image != null && content != null) {
            picture ??= ms;
          }
        }
        e.visitChildren((child) => visit(child, found));
      }

      WidgetsBinding.instance.rootElement!.visitChildren(visit);
      if (selected != null &&
          content != null &&
          scope
              .read(
                embyDetailProvider((
                  identity: selected.item.identity,
                  refresh: 0,
                )),
              )
              .hasValue) {
        metadata ??= ms;
      }
      if (picture != null && (selected == null || metadata != null)) break;
    }
    report('page=$name contentMs=$content imageMs=$picture detailMs=$metadata');
    if (picture == null || (selected != null && metadata == null)) {
      throw TimeoutException(name);
    }
  }

  await measure('home', const HomePage());
  for (var i = 0; i < 3; i++) {
    first = null;
    await measure(
      'wall$i',
      EmbyVideoLibraryPage(
        key: ValueKey(i),
        destination: (
          sourceId: sourceId,
          libraryId: ids[i % 2],
          section: EmbyVideoSection.videos,
        ),
      ),
    );
    await wait(600);
    final scroll = inspect(library: ids[i % 2]).scroll!;
    if (scroll.maxScrollExtent <= 0) throw StateError('empty wall');
    for (final target in [scroll.maxScrollExtent.clamp(0.0, 1800.0), 0.0]) {
      await scroll
          .animateTo(
            target,
            duration: const Duration(milliseconds: 650),
            curve: Curves.linear,
          )
          .timeout(const Duration(seconds: 5));
    }
    await wait(500);
    final grid = inspect(library: ids[i % 2], visibleOnly: true);
    report('wall=$i shown=${grid.shown}/${grid.cards}');
    if (grid.shown == 0) throw StateError('empty grid');
    if (i != 1) {
      await measure(
        'detail$i',
        LocalMediaDetailPage(identity: first!.item.identity),
        selected: first,
      );
    }
  }
  await measure('returnHome', const HomePage());
}
