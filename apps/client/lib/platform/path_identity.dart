import 'dart:io';

bool get caseInsensitiveFilePaths => Platform.isWindows;

/// Fold case only on Windows. Callers decide whether to normalize or resolve
/// a path before deriving an identity, without changing stored file names.
String pathIdentity(String path) =>
    caseInsensitiveFilePaths ? path.toLowerCase() : path;
