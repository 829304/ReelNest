/// Applies an ordered batch of mpv properties and verifies each write. A
/// rejected write is included in rollback because it may have mutated mpv.
Future<void> applyMpvProperties<T>(
  Map<String, T> values, {
  required Future<void> Function(List<String>) command,
  required Future<String> Function(String) read,
  required bool Function(String name, String actual, T expected) matches,
  required String Function(T) encode,
  required bool Function(String actual, String previous) matchesPrevious,
  required String Function(String name) rejectionMessage,
  required Exception rollbackFailure,
}) async {
  final before = {for (final name in values.keys) name: await read(name)};
  final touched = <String>[];
  try {
    for (final entry in values.entries) {
      final name = entry.key;
      if (matches(name, before[name]!, entry.value)) continue;
      touched.add(name);
      await command(['set', name, encode(entry.value)]);
      if (!matches(name, await read(name), entry.value)) {
        throw StateError(rejectionMessage(name));
      }
    }
  } catch (error, stack) {
    var failed = false;
    for (final name in touched.reversed) {
      try {
        final previous = before[name]!;
        await command(['set', name, previous]);
        if (!matchesPrevious(await read(name), previous)) failed = true;
      } catch (_) {
        failed = true;
      }
    }
    if (failed) throw rollbackFailure;
    Error.throwWithStackTrace(error, stack);
  }
}
