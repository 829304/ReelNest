import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

typedef HiddenPathLookup = Future<Set<String>> Function(List<String> paths);

/// Batches native queries off the UI isolate, including potentially slow UNC
/// paths. Dot names remain hidden on every platform, as in the existing scan.
Future<Set<String>> hiddenFilePaths(List<String> paths) async {
  final hidden = paths
      .where((path) => p.basename(path).startsWith('.'))
      .toSet();
  if (!Platform.isWindows && !Platform.isMacOS) return hidden;
  final candidates = paths.where((path) => !hidden.contains(path)).toList();
  if (candidates.isNotEmpty) {
    hidden.addAll(
      await Isolate.run(
        () => Platform.isMacOS
            ? _macHiddenPaths(candidates)
            : _windowsHiddenPaths(candidates),
      ),
    );
  }
  return hidden;
}

// Darwin sys/attr.h. Request FinderInfo and BSD flags without following links.
Set<String> _macHiddenPaths(List<String> paths) => using((arena) {
  final read = DynamicLibrary.process()
      .lookupFunction<
        Int32 Function(
          Pointer<Utf8>,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Size,
          UnsignedLong,
        ),
        int Function(Pointer<Utf8>, Pointer<Uint32>, Pointer<Uint32>, int, int)
      >('getattrlist');
  const finderInfo = 0x4000, flags = 0x40000, noFollow = 1;
  final attributes = arena<Uint32>(6);
  attributes.cast<Uint16>()[0] = 5; // ATTR_BIT_MAP_COUNT
  attributes[1] = finderInfo | flags;
  // Length, 32-byte FinderInfo (big-endian flags at byte 8), then st_flags.
  final result = arena<Uint32>(10);
  final hidden = <String>{};
  for (final path in paths) {
    if (read(
              path.toNativeUtf8(allocator: arena),
              attributes,
              result,
              40,
              noFollow,
            ) !=
            0 ||
        result[0] != 40) {
      throw FileSystemException('无法读取文件隐藏属性', path);
    }
    if ((result.cast<Uint8>()[12] & 0x40) != 0 || (result[9] & 0x8000) != 0) {
      hidden.add(path);
    }
  }
  return hidden;
});

Set<String> _windowsHiddenPaths(List<String> paths) => using((arena) {
  final hidden = <String>{};
  for (final path in paths) {
    final result = GetFileAttributes(path.toPcwstr(allocator: arena));
    // DWORD failure sentinel; GetLastError is meaningful only on failure.
    if (result.value == 0xffffffff) {
      throw FileSystemException(
        '无法读取文件隐藏属性',
        path,
        OSError('GetFileAttributesW failed', result.error),
      );
    }
    if ((result.value & FILE_ATTRIBUTE_HIDDEN) != 0) hidden.add(path);
  }
  return hidden;
});
