import 'dart:io';

/// Match the canonical paths returned by the scanner and safe writers.
/// On macOS /var is a symlink to /private/var.
final testTempRoot = Directory(Directory.systemTemp.resolveSymbolicLinksSync());
