import 'package:file_selector/file_selector.dart';

/// Return the selected path unchanged so the platform grant remains valid.
Future<String?> pickFilePath(
  String label,
  List<String> extensions, {
  String? confirmButtonText,
}) async {
  final file = await openFile(
    confirmButtonText: confirmButtonText,
    acceptedTypeGroups: [XTypeGroup(label: label, extensions: extensions)],
  );
  return file?.path;
}
