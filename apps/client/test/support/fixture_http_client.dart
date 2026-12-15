import 'dart:io';

class _FixtureHttp extends HttpOverrides {}

/// Connect to the test's loopback server without changing global overrides.
HttpClient fixtureHttpClient() =>
    HttpOverrides.runWithHttpOverrides(HttpClient.new, _FixtureHttp());
