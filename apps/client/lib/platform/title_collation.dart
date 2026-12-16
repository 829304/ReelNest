import 'dart:io';

import 'package:objective_c/objective_c.dart'
    show NSString, NSStringExtensionMethods, autoReleasePool;

/// SQLite and the search worker run on separate isolates. Foundation's
/// synchronous comparator works in both without a window method channel.
Comparator<String>? systemTitleComparator({bool cacheTitles = false}) {
  if (!Platform.isMacOS) return null;
  final cache = cacheTitles ? <String, NSString>{} : null;
  NSString title(String value) =>
      cache?.putIfAbsent(value, () => NSString(value)) ?? NSString(value);
  return (a, b) {
    if (a == b) return 0;
    return autoReleasePool(
      () => title(a).localizedStandardCompare(title(b)).value,
    );
  };
}
