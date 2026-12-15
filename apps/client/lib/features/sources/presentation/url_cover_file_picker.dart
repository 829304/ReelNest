import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../platform/file_picker.dart';
import '../data/custom_artwork_importer.dart';

typedef UrlCoverFilePicker = Future<String?> Function();

const urlCoverImageExtensions = CustomArtworkImporter.extensions;

Future<String?> _pickUrlCoverFile() =>
    pickFilePath('封面图片', urlCoverImageExtensions, confirmButtonText: '选择');

final urlCoverFilePickerProvider = Provider<UrlCoverFilePicker>(
  (_) => _pickUrlCoverFile,
);
