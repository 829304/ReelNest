import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/custom_artwork_importer.dart';

typedef UrlCoverFilePicker = Future<String?> Function();

const urlCoverImageExtensions = CustomArtworkImporter.extensions;

Future<String?> _pickUrlCoverFile() async {
  final file = await openFile(
    confirmButtonText: '选择',
    acceptedTypeGroups: const [
      XTypeGroup(label: '封面图片', extensions: urlCoverImageExtensions),
    ],
  );
  return file?.path;
}

final urlCoverFilePickerProvider = Provider<UrlCoverFilePicker>(
  (_) => _pickUrlCoverFile,
);
