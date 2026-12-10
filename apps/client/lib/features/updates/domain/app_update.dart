class AppVersion implements Comparable<AppVersion> {
  const AppVersion._(this.display, this._core, this._pre);

  final String display;
  final List<int> _core;
  final List<String> _pre;
  bool get prerelease => _pre.isNotEmpty;

  static final _pattern = RegExp(
    r'^[vV]?((?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))'
    r'(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?'
    r'(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$',
  );
  static final _digits = RegExp(r'^[0-9]+$');

  static AppVersion? parse(String input) {
    if (input.length > 100) return null;
    final text = input.trim();
    final match = _pattern.firstMatch(text);
    if (match == null) return null;
    final core = match.group(1)!.split('.').map(int.tryParse).toList();
    if (core.any((n) => n == null)) return null;
    final pre = match.group(2)?.split('.') ?? const <String>[];
    if (pre.any(
      (part) =>
          part.length > 1 && part.startsWith('0') && _digits.hasMatch(part),
    )) {
      return null;
    }
    return AppVersion._(
      text.startsWith('v') || text.startsWith('V') ? text.substring(1) : text,
      core.cast<int>(),
      pre,
    );
  }

  @override
  int compareTo(AppVersion other) {
    for (var index = 0; index < _core.length; index++) {
      final cmp = _core[index].compareTo(other._core[index]);
      if (cmp != 0) return cmp;
    }
    if (_pre.isEmpty || other._pre.isEmpty) {
      return (prerelease ? 0 : 1).compareTo(other.prerelease ? 0 : 1);
    }
    final length = _pre.length < other._pre.length
        ? _pre.length
        : other._pre.length;
    for (var index = 0; index < length; index++) {
      final a = _pre[index], b = other._pre[index];
      if (a == b) continue;
      final aNumeric = _digits.hasMatch(a), bNumeric = _digits.hasMatch(b);
      if (aNumeric && bNumeric) {
        final cmp = a.length.compareTo(b.length);
        return cmp != 0 ? cmp : a.compareTo(b);
      }
      if (aNumeric != bNumeric) return aNumeric ? -1 : 1;
      return a.compareTo(b);
    }
    return _pre.length.compareTo(other._pre.length);
  }
}

enum UpdateCheckResult { available, current, unpublished, inProgress }

class AppUpdateAsset {
  const AppUpdateAsset({
    required this.name,
    required this.size,
    required this.url,
  });
  final String name;
  final int size;
  final Uri url;
}

class AppRelease {
  const AppRelease({
    required this.tag,
    required this.version,
    required this.title,
    required this.notes,
    required this.pageUrl,
    this.publishedAt,
    this.download,
  });
  final String tag, version, title, notes;
  final DateTime? publishedAt;
  final Uri pageUrl;
  final AppUpdateAsset? download;
}

class AppUpdateState {
  const AppUpdateState({this.checking = false, this.release, this.skippedTag});
  final bool checking;
  final AppRelease? release;
  final String? skippedTag;
}

final reelNestProjectUrl = Uri.https('github.com', '/829304/ReelNest');
final reelNestIssuesUrl = Uri.https('github.com', '/829304/ReelNest/issues');
final reelNestReleasesUrl = Uri.https(
  'github.com',
  '/829304/ReelNest/releases',
);
