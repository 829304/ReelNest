import 'dart:io';

class _FixtureHttp extends HttpOverrides {}

/// Connect to the test's loopback server without changing global overrides.
HttpClient fixtureHttpClient() => HttpOverrides.runWithHttpOverrides(() {
  final client = HttpClient();
  // Flutter's fake async binding treats the default 15-second keep-alive
  // timer as a leaked timer after a widget test disposes its tree. Fixture
  // clients never need a pooled idle connection, so close it immediately.
  client.idleTimeout = Duration.zero;
  return client;
}, _FixtureHttp());
