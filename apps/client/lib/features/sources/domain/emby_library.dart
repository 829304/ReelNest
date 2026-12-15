export '../../../domain/media_order.dart' show libraryTitleCompare;
export '../../../domain/video_library.dart';

enum EmbyVideoSection {
  videos('全部视频'),
  watchlist('想看'),
  favorites('收藏');

  const EmbyVideoSection(this.label);
  final String label;
}

typedef EmbyVideoDestination = ({
  String sourceId,
  EmbyVideoSection section,
  String? libraryId,
});
String embyVideoLocation(EmbyVideoDestination value) => Uri(
  pathSegments: ['', 'sources', value.sourceId],
  queryParameters: {
    if (value.libraryId != null) 'library': value.libraryId!,
    if (value.libraryId == null && value.section != EmbyVideoSection.videos)
      'section': value.section.name,
  },
).toString();
