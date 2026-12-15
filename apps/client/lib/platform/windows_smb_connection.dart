import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import '../domain/media_source.dart';

typedef SmbConnect = Future<void> Function(
  String share, {
  String? username,
  String? password,
});

bool get supportsWindowsSmb => Platform.isWindows;

/// Use the Windows SMB redirector with a transient, deviceless connection.
Future<void> connectWindowsSmb(
  String share, {
  String? username,
  String? password,
}) async {
  if (!supportsWindowsSmb) {
    throw const SourceFailure('此平台的网络设备连接尚未接入。');
  }
  final result = await Isolate.run(() => _connect(share, username, password));
  switch (result) {
    case 0:
      return;
    case 5: // ERROR_ACCESS_DENIED
    case 86: // ERROR_INVALID_PASSWORD
    case 1326: // ERROR_LOGON_FAILURE
    case 2202: // ERROR_BAD_USERNAME
      throw const SourceFailure('SMB 登录失败，请检查账号、密码及共享权限。');
    case 1219: // ERROR_SESSION_CREDENTIAL_CONFLICT
      throw const SourceFailure('Windows 已用其他账号连接此设备。请断开冲突连接后重试。');
    case 53: // ERROR_BAD_NETPATH
    case 67: // ERROR_BAD_NET_NAME
    case 1222: // ERROR_NO_NETWORK
      throw const SourceFailure('无法访问 SMB 共享，请检查网络、设备及共享名称。');
    default:
      throw SourceFailure('无法连接 SMB 共享（Windows 错误 $result）。');
  }
}

/// The existing volume-management APIs do not reliably identify an SMB
/// directory. Read the index of the directory opened through the SMB session.
Future<String?> windowsSmbDirectoryIdentity(String path) async {
  if (!supportsWindowsSmb) return null;
  return Isolate.run(
    () => using((arena) {
      final handle = CreateFile(
        path.toPcwstr(allocator: arena),
        FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
        null,
        OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS,
        null,
      ).value;
      if (handle == INVALID_HANDLE_VALUE) return null;
      try {
        final info = arena<BY_HANDLE_FILE_INFORMATION>();
        if (!GetFileInformationByHandle(handle, info).value) return null;
        final value = info.ref;
        if ((value.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0 ||
            (value.nFileIndexHigh == 0 && value.nFileIndexLow == 0)) {
          return null;
        }
        return jsonEncode([
          'smb',
          path.toLowerCase(),
          value.dwVolumeSerialNumber,
          value.nFileIndexHigh,
          value.nFileIndexLow,
          value.ftCreationTime.dwHighDateTime,
          value.ftCreationTime.dwLowDateTime,
        ]);
      } finally {
        CloseHandle(handle);
      }
    }),
  );
}

final class _NetResource extends Struct {
  @Uint32()
  external int scope;
  @Uint32()
  external int type;
  @Uint32()
  external int displayType;
  @Uint32()
  external int usage;
  external Pointer<Utf16> localName;
  external Pointer<Utf16> remoteName;
  external Pointer<Utf16> comment;
  external Pointer<Utf16> provider;
}

int _connect(String share, String? username, String? password) => using((
  arena,
) {
  final connection = DynamicLibrary.open('mpr.dll')
      .lookupFunction<
        Uint32 Function(
          Pointer<_NetResource>,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Uint32,
        ),
        int Function(Pointer<_NetResource>, Pointer<Utf16>, Pointer<Utf16>, int)
      >('WNetAddConnection2W');
  final resource = arena<_NetResource>();
  resource.ref
    ..type =
        1 // RESOURCETYPE_DISK
    ..remoteName = share.toNativeUtf16(allocator: arena);
  // Null pointers tell WNet to use the logged-in Windows account. Explicit
  // empty strings let the SMB provider handle guest/anonymous policy instead.
  final secretText = password ?? '';
  final secret = secretText.toNativeUtf16(allocator: arena);
  try {
    return connection(
      resource,
      secret,
      (username ?? '').toNativeUtf16(allocator: arena),
      4, // CONNECT_TEMPORARY, no drive letter or profile update
    );
  } finally {
    secret
        .cast<Uint16>()
        .asTypedList(secretText.length + 1)
        .fillRange(0, secretText.length + 1, 0);
  }
});
