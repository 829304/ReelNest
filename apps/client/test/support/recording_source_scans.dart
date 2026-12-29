import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';

/// Records manual sync requests without touching the database or network.
class RecordingSourceScans extends SourceScans {
  RecordingSourceScans([this.initial = const {}]);

  final Map<String, SourceScanState> initial;
  final scanned = <String>[];
  final scannedAll = <List<String>>[];

  @override
  Map<String, SourceScanState> build() => initial;

  @override
  Future<void> scan(String id) async {
    scanned.add(id);
  }

  @override
  Future<void> scanAll(Iterable<MediaSource> sources) async {
    scannedAll.add([for (final source in sources) source.id]);
  }
}
