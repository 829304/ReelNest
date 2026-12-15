import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Call on a worker isolate after the caller validates the target.
bool shellOpenWindows(String location) => using(
  (arena) =>
      ShellExecute(
        null,
        'open'.toPcwstr(allocator: arena),
        location.toPcwstr(allocator: arena),
        null,
        null,
        SW_SHOWNORMAL,
      ).address >
      32,
);
