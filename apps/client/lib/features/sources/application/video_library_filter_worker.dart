import '../../../domain/media_source.dart';
import '../../home/data/home_search_worker.dart';
import '../../../domain/video_library.dart';

/// Large snapshots are filtered off the UI isolate using display models only.
Future<List<VideoLibraryEntry>> filterLibraryEntries(
  List<VideoLibraryEntry> entries,
  VideoLibrarySettings settings,
  double threshold,
  ScanCancellation cancellation, {
  bool preserveOrder = false,
}) async {
  List<VideoLibraryEntry> filter() => filterVideoLibrary(
    entries,
    settings,
    threshold,
    preserveOrder: preserveOrder,
  );
  return entries.length > 180
      ? runHomeSearchWorker(filter, cancellation)
      : filter();
}
