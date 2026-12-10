import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/updates/application/update_provider.dart';
import 'package:reelnest/features/updates/data/github_release_client.dart';
import 'package:reelnest/storage/library_database.dart';

AppVersion version(String value) => AppVersion.parse(value)!;

void main() {
  test(
    'SemVer orders stable and preview versions, ignoring build metadata',
    () {
      expect(
        version('v0.2.0-beta.10').compareTo(version('0.2.0-beta.2')),
        greaterThan(0),
      );
      expect(version('0.2.0').compareTo(version('0.2.0-rc.2')), greaterThan(0));
      expect(version('0.1.0+90').compareTo(version('0.1.0+1')), 0);
      expect(AppVersion.parse('v0.2.0-beta.01'), isNull);
      expect(AppVersion.parse('stable-latest'), isNull);
    },
  );

  late HttpServer server;
  late GitHubReleaseClient client;
  late SourceRepository sources;
  late ProviderContainer container;
  late DateTime now;
  late List<Map<String, Object?>> releases;
  late int count, status;

  setUp(() async {
    now = DateTime(2026, 12, 7, 9);
    count = 0;
    status = HttpStatus.ok;
    releases = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      count++;
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(releases));
      await request.response.close();
    });
    client = GitHubReleaseClient(
      endpoint: Uri.http('127.0.0.1:${server.port}', '/releases'),
    );
    sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {},
    );
    container = ProviderContainer(
      overrides: [
        appVersionProvider.overrideWith((_) async => version('0.1.0+1')),
        sourceRepositoryProvider.overrideWithValue(sources),
        githubReleaseClientProvider.overrideWithValue(client),
        updateClockProvider.overrideWithValue(() => now),
      ],
    );
    await container.read(appUpdateProvider.future);
  });

  tearDown(() async {
    container.dispose();
    client.close();
    await server.close(force: true);
    await sources.close();
  });

  test('stable update picks highest release and only the official platform package', () async {
    releases = [
      release('v2.0.0-beta.1', prerelease: true),
      release('v3.0.0', draft: true),
      release('v0.3.0'),
      release(
        'v0.7.0',
        assets: [
          asset(
            'https://github.com/other/project/releases/download/v0.7.0/reelnest-windows-x64.zip',
          ),
          asset(
            'https://github.com/829304/ReelNest/releases/download/v0.7.0/reelnest-windows-x64.zip',
          ),
        ],
      ),
    ];
    final result = await client.latest(
      version('0.1.0'),
      ScanCancellation(),
      platform: 'windows',
    );
    expect(result?.tag, 'v0.7.0');
    expect(result?.download?.size, 1500);
    expect(result?.download?.url.path, contains('/829304/ReelNest/'));
    final preview = await client.latest(
      version('0.1.0-beta.1'),
      ScanCancellation(),
      platform: 'linux',
    );
    expect(preview?.tag, 'v2.0.0-beta.1');
    expect(preview?.download, isNull);
  });

  test(
    'manual, background, skipped version and newer release stay consistent',
    () async {
      final controller = container.read(appUpdateProvider.notifier);
      releases = [release('v0.2.0')];
      expect(
        await controller.check(manual: false),
        UpdateCheckResult.available,
      );
      await controller.skip('v0.2.0');
      expect(container.read(appUpdateProvider).requireValue.release, isNull);
      expect(
        await controller.check(manual: false),
        UpdateCheckResult.inProgress,
      );
      expect(count, 1);

      now = now.add(const Duration(days: 1));
      expect(await controller.check(manual: false), UpdateCheckResult.current);
      expect(container.read(appUpdateProvider).requireValue.release, isNull);
      expect(await controller.check(), UpdateCheckResult.available);
      await controller.restoreReminder();
      expect(container.read(appUpdateProvider).requireValue.skippedTag, isNull);

      await controller.skip('v0.2.0');
      now = now.add(const Duration(days: 1));
      releases = [release('v0.3.0')];
      expect(
        await controller.check(manual: false),
        UpdateCheckResult.available,
      );
      expect(container.read(appUpdateProvider).requireValue.skippedTag, isNull);
    },
  );

  test('empty release list and service failure have separate results and retry clocks', () async {
    final controller = container.read(appUpdateProvider.notifier);
    status = HttpStatus.notFound;
    await expectLater(
      controller.check(manual: false),
      throwsA(isA<SourceFailure>()),
    );
    expect(await controller.check(manual: false), UpdateCheckResult.inProgress);
    now = now.add(const Duration(hours: 5));
    status = HttpStatus.ok;
    expect(
      await controller.check(manual: false),
      UpdateCheckResult.unpublished,
    );
    expect(count, 2);
    releases = [release('v0.1.0')];
    expect(await controller.check(), UpdateCheckResult.current);
  });
}

Map<String, Object?> release(
  String tag, {
  bool draft = false,
  bool prerelease = false,
  List<Map<String, Object?>> assets = const [],
}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': prerelease,
  'name': 'Release $tag',
  'body': 'Release notes',
  'published_at': '2026-12-07T00:00:00Z',
  'assets': assets,
};

Map<String, Object?> asset(String url) => {
  'name': 'reelnest-windows-x64.zip',
  'state': 'uploaded',
  'size': 1500,
  'browser_download_url': url,
};
