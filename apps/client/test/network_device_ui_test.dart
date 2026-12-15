import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:reelnest/domain/library_health.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/domain/source_options.dart';
import 'package:reelnest/features/health/application/health_providers.dart';
import 'package:reelnest/features/health/presentation/library_health_page.dart';
import 'package:reelnest/features/sources/application/ftp_providers.dart';
import 'package:reelnest/features/sources/application/network_device_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/emby_sheets.dart';
import 'package:reelnest/features/sources/presentation/network_device_sheet.dart';
import 'package:reelnest/features/sources/presentation/sources_page.dart';
import 'package:reelnest/platform/macos_network.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/widgets/source_policy_switch.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

import 'support/test_database.dart';
import 'support/test_window.dart';

void main() {
  testWidgets('source selection exposes the network device card on Windows', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: SourceKindSheet(networkDeviceSupported: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('source-kind-networkDevice')),
      findsOneWidget,
    );
    expect(find.text('网络设备'), findsOneWidget);
    expect(find.text('SMB 共享目录、FTP 或 FTPS'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: SourceKindSheet()),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('source-kind-networkDevice')),
      findsNothing,
    );
  });

  testWidgets('macOS SMB picker can retry after cancellation and saves once', (
    tester,
  ) async {
    setTestWindow(tester, const Size(900, 760));
    final sources = _MountedSources();
    addTearDown(sources.close);
    var picks = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(sources),
          macosNetworkShareProvider.overrideWithValue(_MountedShare()),
          networkDeviceDirectoryPickerProvider.overrideWithValue((
            initial,
          ) async {
            expect(initial, '/Volumes/Movies');
            return ++picks == 1 ? null : '$initial/Selected';
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: NetworkDeviceAddSheet()),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('network-device-address')),
      'smb://nas/Movies',
    );
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    final submit = find.byKey(const ValueKey('network-device-primary-action'));
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(sources.saved, isEmpty);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(sources.saved, [
      (MediaSourceKind.mountedNas, '/Volumes/Movies/Selected'),
    ]);
  });

  testWidgets('anonymous SMB flow selects one directory and returns options', (
    tester,
  ) async {
    setTestWindow(tester, const Size(900, 760));
    final harness = _Harness();
    addTearDown(harness.dispose);
    String? pickerInitial;
    MediaSource? result;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          macosNetworkShareProvider.overrideWithValue(null),
          networkDeviceProvider.overrideWithValue(harness.network),
          networkDeviceDirectoryPickerProvider.overrideWithValue((
            initial,
          ) async {
            pickerInitial = initial;
            return r'\\nas\Movies\Features';
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showDialog<MediaSource>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const NetworkDeviceAddSheet(),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('network-device-address')),
      'smb://NAS/Movies',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('media-type-movie')));
    await tester.tap(find.byKey(const ValueKey('media-type-movie')));
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('确认扫描、健康检查和元数据策略。'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '自动扫描'));
    await tester.tap(find.widgetWithText(TextButton, '参与健康检查'));
    await tester.tap(
      find.byKey(const ValueKey('network-device-primary-action')),
    );
    await tester.pumpAndSettle();

    expect(harness.network.connections, hasLength(1));
    expect(harness.network.connections.single.location.host, 'nas');
    expect(harness.network.connections.single.username, isNull);
    expect(harness.network.connections.single.password, isNull);
    expect(pickerInitial, r'\\nas\Movies');
    expect(harness.network.additions, hasLength(1));
    final addition = harness.network.additions.single;
    expect(addition.directory, r'\\nas\Movies\Features');
    expect(addition.username, isNull);
    expect(addition.password, isNull);
    expect(addition.mediaType, SourceMediaType.movie);
    expect(addition.options.autoScan, isFalse);
    expect(addition.options.includeInHealthCheck, isFalse);
    expect(result?.kind, MediaSourceKind.networkDevice);
    expect(tester.takeException(), isNull);
  });

  testWidgets('account SMB flow obscures password and reports safe failures', (
    tester,
  ) async {
    final harness = _Harness()
      ..network.connectFailure = const SourceFailure('SMB 登录失败，请检查账号、密码及共享权限。');
    addTearDown(harness.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          macosNetworkShareProvider.overrideWithValue(null),
          networkDeviceProvider.overrideWithValue(harness.network),
          networkDeviceDirectoryPickerProvider.overrideWithValue(
            (_) async => fail('连接失败后不应打开目录选择器'),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: NetworkDeviceAddSheet())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('network-device-address')),
      'smb://nas/Movies',
    );
    await tester.tap(find.byKey(const ValueKey('network-device-anonymous')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('network-device-username')),
      'alice',
    );
    await tester.enterText(
      find.byKey(const ValueKey('network-device-password')),
      'top-secret',
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('network-device-password')),
          )
          .obscureText,
      isTrue,
    );
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('network-device-primary-action')),
    );
    await tester.pumpAndSettle();

    expect(harness.network.connections.single.username, 'alice');
    expect(harness.network.connections.single.password, 'top-secret');
    expect(find.textContaining('SMB 登录失败'), findsOneWidget);
    expect(find.textContaining('top-secret'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'FTPS browses directories in the app and adds the selected path',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ftp = _FtpSourceRepository();
      MediaSource? result;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ftpSourceRepositoryProvider.overrideWithValue(ftp),
            networkDeviceDirectoryPickerProvider.overrideWithValue(
              (_) async =>
                  fail('FTPS must not open the native SMB directory picker'),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async => result = await showDialog<MediaSource>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const NetworkDeviceAddSheet(),
                  ),
                  child: const Text('添加测试来源'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('添加测试来源'));
      await tester.pumpAndSettle();
      final address = find.byKey(const ValueKey('network-device-address'));
      await tester.enterText(address, 'ftps://user:password@nas.example/Films');
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('network-device-error')),
        findsOneWidget,
      );
      expect(ftp.requests, isEmpty);

      await tester.enterText(address, 'ftps://nas.example:21/Films');
      await tester.pump();
      expect(find.byKey(const ValueKey('media-type-music')), findsOneWidget);
      expect(find.text('保险库'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('network-device-anonymous')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('network-device-username')),
        'fixture',
      );
      await tester.enterText(
        find.byKey(const ValueKey('network-device-password')),
        'test-secret',
      );
      await tester.tap(find.byKey(const ValueKey('media-type-movie')));
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      final nfo = find.byWidgetPredicate(
        (widget) =>
            widget is SourcePolicySwitch && widget.label == '元数据优先写入源目录',
      );
      expect(tester.widget<SourcePolicySwitch>(nfo).value, isFalse);
      await tester.tap(find.text('元数据优先写入源目录'));
      await tester.pumpAndSettle();
      expect(tester.widget<SourcePolicySwitch>(nfo).value, isTrue);
      await tester.tap(find.text('上一步'));
      await tester.pumpAndSettle();
      final musicCategory = find.byKey(const ValueKey('media-type-music'));
      await tester.ensureVisible(musicCategory);
      await tester.pumpAndSettle();
      await tester.tap(musicCategory);
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      expect(nfo, findsNothing);
      await tester.tap(find.text('连接并选择目录'));
      await tester.pumpAndSettle();
      expect(ftp.requests.single.address, 'ftps://nas.example:21/Films/');
      expect(ftp.requests.single.username, 'fixture');
      expect(ftp.requests.single.password, 'test-secret');
      expect(find.text('异常地址'), findsNothing);
      await tester.tap(find.text('新片'));
      await tester.pumpAndSettle();
      expect(find.text('当前目录没有子文件夹。'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ftp-directory-parent')));
      await tester.pumpAndSettle();
      expect(find.text('新片'), findsOneWidget);
      await tester.tap(find.text('新片'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ftp-directory-select')));
      await tester.pumpAndSettle();
      expect(
        ftp.additions.single.address,
        'ftps://nas.example:21/Films/%E6%96%B0%E7%89%87/',
      );
      expect(ftp.additions.single.mediaType, SourceMediaType.music);
      expect(ftp.additions.single.options.preferMetadataWriteToSource, isFalse);
      expect(result?.kind, MediaSourceKind.ftp);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('FTP connection failure offers retry and cancel does not add', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final ftp = _FtpSourceRepository()
      ..failure = const SourceFailure('FTP 登录失败，请检查账号与密码。');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [ftpSourceRepositoryProvider.overrideWithValue(ftp)],
        child: const MaterialApp(home: Scaffold(body: NetworkDeviceAddSheet())),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('network-device-address')),
      'ftp://nas.example',
    );
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('连接并选择目录'));
    await tester.pumpAndSettle();
    expect(find.text('FTP 登录失败，请检查账号与密码。'), findsOneWidget);
    expect(ftp.requests.single.username, isNull);
    expect(ftp.requests.single.password, isNull);
    expect(
      tester
          .widget<SourceSheetButton>(
            find.byKey(const ValueKey('ftp-directory-select')),
          )
          .onPressed,
      isNull,
    );
    ftp.failure = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(ftp.requests, hasLength(2));
    expect(find.text('当前目录没有子文件夹。'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(ftp.additions, isEmpty);
    expect(find.text('连接并选择目录'), findsOneWidget);
  });

  testWidgets(
    'FTP source row opens the file library, scans and removes through FTP',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1088, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = _Harness();
      addTearDown(harness.dispose);
      final ftp = _FtpSourceRepository();
      final source = await ftp.add('ftp://nas.example/Films/');
      final scans = _Scans();
      final router = GoRouter(
        initialLocation: '/sources',
        routes: [
          GoRoute(
            path: '/sources',
            builder: (_, _) => const Scaffold(body: SourcesPage()),
            routes: [
              GoRoute(
                path: ':id',
                builder: (_, state) =>
                    Scaffold(body: Text('浏览 ${state.pathParameters['id']}')),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(harness.sources),
            sourcesProvider.overrideWith((_) async => [source]),
            sourceReachabilityProvider.overrideWith(
              (_) async => {source.id: true},
            ),
            sourceScansProvider.overrideWith(() => scans),
            ftpSourceRepositoryProvider.overrideWithValue(ftp),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(source.name));
      await tester.pumpAndSettle();
      expect(find.text('浏览 ${source.id}'), findsOneWidget);
      router.go('/sources');
      await tester.pumpAndSettle();

      final more = find.byKey(ValueKey('source-more-${source.id}'));
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('source-relocate-${source.id}')),
        findsNothing,
      );
      expect(
        find.byKey(ValueKey('source-reconnect-${source.id}')),
        findsNothing,
      );
      await tester.tap(find.byKey(ValueKey('source-scan-${source.id}')));
      await tester.pumpAndSettle();
      expect(scans.scanned, [source.id]);
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('source-remove-${source.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      expect(ftp.removed, [source.id]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('offline source and health rows expose SMB remount', (
    tester,
  ) async {
    setTestWindow(tester, const Size(1088, 900));
    final harness = _Harness();
    addTearDown(harness.dispose);
    final source = harness.network.source;
    final scans = _Scans();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(harness.sources),
          sourcesProvider.overrideWith((_) async => [source]),
          sourceReachabilityProvider.overrideWith(
            (_) async => {source.id: false},
          ),
          sourceScansProvider.overrideWith(() => scans),
          networkDeviceSupportedProvider.overrideWithValue(true),
          networkDeviceProvider.overrideWithValue(harness.network),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: SourcesPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('source-more-${source.id}')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey('source-reconnect-${source.id}')),
      findsOneWidget,
    );
    expect(find.byKey(ValueKey('source-relocate-${source.id}')), findsNothing);
    await tester.tap(find.byKey(ValueKey('source-reconnect-${source.id}')));
    await tester.pumpAndSettle();
    expect(harness.network.reconnected, [source.id]);
    await tester.pumpWidget(const SizedBox.shrink());

    final snapshot = LibraryHealthSnapshot(
      inventory: (sources: [source], items: const <IndexedMedia>[]),
      missing: const {},
      safeMissing: const {},
      offline: {source.id},
      metadataGaps: const {},
      evaluationComplete: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(harness.sources),
          libraryHealthProvider.overrideWith((_) async => snapshot),
          sourceScansProvider.overrideWith(_Scans.new),
          networkDeviceSupportedProvider.overrideWithValue(true),
          networkDeviceProvider.overrideWithValue(harness.network),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: LibraryHealthPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final remount = find.byTooltip('重新挂载');
    await tester.scrollUntilVisible(
      remount,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(remount, findsOneWidget);
    await tester.tap(remount);
    await tester.pumpAndSettle();
    expect(harness.network.reconnected, [source.id, source.id]);
    expect(tester.takeException(), isNull);
  });
}

class _Harness {
  _Harness() : sources = memorySources(adapters: const {}) {
    network = _NetworkDeviceRepository(sources);
  }

  final SourceRepository sources;
  late final _NetworkDeviceRepository network;

  Future<void> dispose() => sources.close();
}

class _NetworkDeviceRepository extends NetworkDeviceRepository {
  _NetworkDeviceRepository(SourceRepository sources)
    : super(
        sources: sources,
        connectShare: (_, {username, password}) async {},
        stores: (_) => throw StateError('credentials are not used by UI fake'),
      );

  final connections =
      <({SmbLocation location, String? username, String? password})>[];
  final additions =
      <
        ({
          SmbLocation location,
          String directory,
          String? username,
          String? password,
          SourceMediaType mediaType,
          SourceOptions options,
        })
      >[];
  final reconnected = <String>[];
  final removed = <String>[];
  Object? connectFailure;

  final source = MediaSource(
    id: 'network-device',
    kind: MediaSourceKind.networkDevice,
    name: 'SMB nas',
    location: r'\\nas\Movies',
    mediaType: SourceMediaType.movie,
    createdAt: DateTime.utc(2026, 11, 16),
    updatedAt: DateTime.utc(2026, 11, 16),
  );

  @override
  Future<String> connect(
    SmbLocation location, {
    String? username,
    String? password,
  }) async {
    connections.add((
      location: location,
      username: username,
      password: password,
    ));
    final failure = connectFailure;
    if (failure != null) throw failure;
    return location.directory;
  }

  @override
  Future<MediaSource> add(
    SmbLocation location, {
    required String directory,
    String? username,
    String? password,
    SourceMediaType mediaType = SourceMediaType.auto,
    SourceOptions options = const SourceOptions.defaults(),
  }) async {
    additions.add((
      location: location,
      directory: directory,
      username: username,
      password: password,
      mediaType: mediaType,
      options: options,
    ));
    return source;
  }

  @override
  Future<void> reconnect(MediaSource requested) async {
    reconnected.add(requested.id);
  }

  @override
  Future<void> remove(String id) async {
    removed.add(id);
  }
}

class _Scans extends SourceScans {
  final scanned = <String>[];

  @override
  Map<String, SourceScanState> build() => const {};

  @override
  Future<void> scan(String id) async => scanned.add(id);
}

class _FtpSourceRepository extends Fake implements FtpSourceRepository {
  final requests = <({String address, String? username, String? password})>[];
  final additions =
      <({String address, SourceMediaType mediaType, SourceOptions options})>[];
  SourceFailure? failure;
  final removed = <String>[];

  @override
  Future<void> remove(String id) async => removed.add(id);

  @override
  Future<List<FtpFolder>> browse(
    String address, {
    String? username,
    String? password,
  }) async {
    requests.add((address: address, username: username, password: password));
    if (failure case final error?) throw error;
    return address.endsWith('/Films/')
        ? [
            FtpFolder(name: '新片', address: '$address%E6%96%B0%E7%89%87/'),
            const FtpFolder(
              name: '异常地址',
              address: 'ftps://other.example/Films/',
            ),
          ]
        : const [];
  }

  @override
  Future<MediaSource> add(
    String address, {
    String? username,
    String? password,
    SourceMediaType mediaType = SourceMediaType.auto,
    SourceOptions options = const SourceOptions.defaults(),
  }) async {
    additions.add((address: address, mediaType: mediaType, options: options));
    return MediaSource(
      id: 'ftp-fixture',
      kind: MediaSourceKind.ftp,
      name: 'FTP nas',
      location: address,
      mediaType: mediaType,
      options: options,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
  }
}

class _MountedShare extends MacosNetworkShare {
  @override
  Future<String> mount(
    SmbLocation location, {
    String? username,
    String? password,
  }) async => '/Volumes/${location.share}';
  @override
  Future<String> validate(String initial, String selection) async => selection;
}

class _MountedSources extends SourceRepository {
  _MountedSources() : super(database: memoryLibraryDatabase(), adapters: {});
  final saved = <(MediaSourceKind, String)>[];
  @override
  Future<MediaSource> add({
    String? sourceId,
    required MediaSourceKind kind,
    required String name,
    required String location,
    bool recursive = true,
    bool ignoreHidden = true,
    SourceMediaType mediaType = SourceMediaType.auto,
    int? minimumFileSize,
    SourceOptions options = const SourceOptions.defaults(),
  }) async {
    saved.add((kind, location));
    return MediaSource(
      id: 'mounted',
      kind: kind,
      name: name,
      location: location,
      mediaType: mediaType,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
  }
}
