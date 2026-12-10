import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../platform/external_links.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../sources/presentation/local_media_artwork.dart';
import '../application/tmdb_providers.dart';
import '../application/tmdb_video_service.dart';
import '../domain/tmdb_models.dart';

class TmdbDetailExtras extends StatefulWidget {
  const TmdbDetailExtras({required this.metadata, super.key});

  final TmdbMetadata metadata;

  @override
  State<TmdbDetailExtras> createState() => _TmdbDetailExtrasState();
}

class _TmdbDetailExtrasState extends State<TmdbDetailExtras> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final metadata = widget.metadata;
    if (metadata.crew.isEmpty &&
        metadata.cast.isEmpty &&
        metadata.detailArtwork.isEmpty &&
        metadata.recommendations.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      key: const ValueKey('tmdb-movie-detail-extras'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton(
          key: const ValueKey('toggle-tmdb-details'),
          onPressed: () => setState(() => _expanded = !_expanded),
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          child: Row(
            children: [
              AnimatedRotation(
                turns: _expanded ? .25 : 0,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: const Icon(Icons.chevron_right_rounded, size: 17),
              ),
              const SizedBox(width: 10),
              const Text(
                '详情',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
            ],
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 14),
          if (metadata.crew.isNotEmpty)
            _PeopleSection(
              title: '主创',
              icon: Icons.person_outline_rounded,
              people: metadata.crew,
            ),
          if (metadata.cast.isNotEmpty)
            _PeopleSection(
              title: '演员',
              icon: Icons.people_outline_rounded,
              people: metadata.cast,
            ),
          if (metadata.detailArtwork.isNotEmpty)
            _ArtworkSection(artwork: metadata.detailArtwork),
          if (metadata.recommendations.isNotEmpty)
            _RecommendationSection(values: metadata.recommendations),
        ],
      ],
    );
  }
}

class _ArtworkSection extends StatelessWidget {
  const _ArtworkSection({required this.artwork});

  final List<TmdbDetailArtwork> artwork;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final hasPoster = artwork.any((image) => image.isPoster);
    return _ExtrasSection(
      title: '艺术照',
      icon: Icons.photo_library_outlined,
      palette: palette,
      child: SizedBox(
        height: hasPoster ? 164 : 132,
        child: ListView.separated(
          key: const ValueKey('tmdb-detail-artwork'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          itemCount: artwork.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, index) {
            final image = artwork[index];
            final width = image.isPoster ? 104.0 : 220.0;
            final height = image.isPoster ? 156.0 : 124.0;
            return Align(
              alignment: Alignment.topLeft,
              child: Tooltip(
                message: image.isPoster ? '查看海报' : '查看艺术照',
                child: InkWell(
                  key: ValueKey('tmdb-detail-artwork-$index'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => showDialog<void>(
                    context: context,
                    useSafeArea: false,
                    builder: (_) => _TmdbArtworkViewer(
                      artwork: artwork,
                      initialIndex: index,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: width,
                      height: height,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _NetworkDetailImage(
                            url: image.thumbUrl,
                            palette: palette,
                          ),
                          Align(
                            alignment: Alignment.bottomLeft,
                            child: Container(
                              margin: const EdgeInsets.all(6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: .48),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                image.isPoster ? '海报' : '剧照',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RecommendationSection extends StatelessWidget {
  const _RecommendationSection({required this.values});

  final List<TmdbCandidate> values;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return _ExtrasSection(
      title: '更多推荐',
      icon: Icons.auto_awesome_outlined,
      palette: palette,
      child: SizedBox(
        height: 206,
        child: ListView.separated(
          key: const ValueKey('tmdb-detail-recommendations'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          itemCount: values.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, index) {
            final value = values[index];
            return SizedBox(
              key: ValueKey('tmdb-detail-recommendation-${value.id}'),
              width: 108,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 104,
                      height: 156,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _NetworkDetailImage(
                            url: value.posterUrl,
                            palette: palette,
                            icon: Icons.movie_outlined,
                          ),
                          Align(
                            alignment: Alignment.bottomLeft,
                            child: Container(
                              margin: const EdgeInsets.all(6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: .68),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: const Text(
                                '发现',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    value.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (value.year != null)
                    Text(
                      '${value.year}',
                      style: TextStyle(fontSize: 11, color: palette.secondary),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ExtrasSection extends StatelessWidget {
  const _ExtrasSection({
    required this.title,
    required this.icon,
    required this.palette,
    required this.child,
  });

  final String title;
  final IconData icon;
  final SourceSheetPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: palette.menuText),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 13),
            child,
          ],
        ),
      ),
    ),
  );
}

bool _hasArtworkScope(BuildContext context) {
  try {
    ProviderScope.containerOf(context, listen: false);
    return true;
  } on StateError {
    return false;
  }
}

class _NetworkDetailImage extends StatelessWidget {
  const _NetworkDetailImage({
    required this.url,
    required this.palette,
    this.icon = Icons.photo_outlined,
    this.fit = BoxFit.contain,
  });

  final String? url;
  final SourceSheetPalette palette;
  final IconData icon;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: palette.control,
      child: Center(child: Icon(icon, color: palette.secondary, size: 26)),
    );
    if (url == null || url!.isEmpty || !_hasArtworkScope(context)) {
      return placeholder;
    }
    return Consumer(
      builder: (context, ref, _) => ref
          .watch(tmdbDetailArtworkBytesProvider(url!))
          .when(
            loading: () => placeholder,
            error: (_, _) => placeholder,
            data: (bytes) => Image.memory(
              bytes,
              fit: fit,
              width: double.infinity,
              height: double.infinity,
              excludeFromSemantics: true,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => placeholder,
            ),
          ),
    );
  }
}

class _TmdbArtworkViewer extends StatefulWidget {
  const _TmdbArtworkViewer({required this.artwork, required this.initialIndex});

  final List<TmdbDetailArtwork> artwork;
  final int initialIndex;

  @override
  State<_TmdbArtworkViewer> createState() => _TmdbArtworkViewerState();
}

class _TmdbArtworkViewerState extends State<_TmdbArtworkViewer> {
  late final PageController _controller;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _controller = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    key: const ValueKey('tmdb-artwork-viewer'),
    color: const Color(0xF5000000),
    child: SafeArea(
      child: Stack(
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: widget.artwork.length,
            onPageChanged: (value) => setState(() => _index = value),
            itemBuilder: (context, index) {
              final image = widget.artwork[index];
              return InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Center(
                  child: _NetworkDetailImage(
                    url: image.fullUrl,
                    palette: SourceSheetPalette(true),
                    fit: BoxFit.contain,
                    icon: Icons.broken_image_outlined,
                  ),
                ),
              );
            },
          ),
          Positioned(
            top: 14,
            left: 18,
            child: Text(
              '${_index + 1} / ${widget.artwork.length}',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton(
              key: const ValueKey('close-tmdb-artwork-viewer'),
              tooltip: '关闭',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded, color: Colors.white),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Compatibility wrapper for existing movie-only presentation tests.
class TmdbMovieDetailExtras extends TmdbDetailExtras {
  const TmdbMovieDetailExtras({required super.metadata, super.key});
}

class _PeopleSection extends StatelessWidget {
  const _PeopleSection({
    required this.title,
    required this.icon,
    required this.people,
  });

  final String title;
  final IconData icon;
  final List<TmdbPerson> people;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: palette.menuText),
                  const SizedBox(width: 8),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              SizedBox(
                height: 150,
                child: ListView.separated(
                  key: ValueKey('tmdb-${title == '主创' ? 'crew' : 'cast'}'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 4,
                  ),
                  itemCount: people.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (_, index) =>
                      _PersonCard(person: people[index], palette: palette),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({required this.person, required this.palette});

  final TmdbPerson person;
  final SourceSheetPalette palette;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '查看${person.name}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('tmdb-person-${person.id}-${person.role}'),
          borderRadius: BorderRadius.circular(12),
          onTap: !_hasArtworkScope(context)
              ? null
              : () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => TmdbPersonPage(person: person),
                  ),
                ),
          child: SizedBox(
            width: 88,
            child: Column(
              children: [
                ClipOval(
                  child: SizedBox.square(
                    dimension: 72,
                    child: _NetworkDetailImage(
                      url: person.profileUrl,
                      palette: palette,
                      icon: Icons.person_rounded,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  person.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  person.role,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: palette.secondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Counterpart of the original PersonDetailView. Persisted library credits
/// remain available offline while the public profile and filmography load.
class TmdbPersonPage extends ConsumerWidget {
  const TmdbPersonPage({required this.person, super.key});

  final TmdbPerson person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final works = ref.watch(tmdbPersonWorksProvider(person.id));
    final detail = ref.watch(tmdbPersonDetailProvider(person.id));
    return Scaffold(
      key: const ValueKey('tmdb-person-page'),
      backgroundColor: palette.page,
      body: SafeArea(
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).pop(),
          },
          child: Focus(
            autofocus: true,
            child: FocusTraversalGroup(
              policy: ReadingOrderTraversalPolicy(),
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(32, 28, 32, 8),
                    sliver: SliverToBoxAdapter(
                      child: _TmdbPersonHeader(
                        person: person,
                        detail: detail.value,
                        palette: palette,
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(32, 8, 32, 8),
                    sliver: SliverToBoxAdapter(
                      child: _TmdbPersonHero(
                        person: person,
                        detail: detail.value,
                        loading: detail.isLoading,
                        palette: palette,
                      ),
                    ),
                  ),
                  if (detail.hasError)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(32, 8, 32, 8),
                      sliver: SliverToBoxAdapter(
                        child: _TmdbPersonLoadError(
                          palette: palette,
                          onRetry: () => ref.invalidate(
                            tmdbPersonDetailProvider(person.id),
                          ),
                        ),
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(32, 8, 32, 8),
                    sliver: SliverToBoxAdapter(
                      child: _TmdbPersonWorks(
                        person: person,
                        palette: palette,
                        value: works,
                        onRetry: () =>
                            ref.invalidate(tmdbPersonWorksProvider(person.id)),
                      ),
                    ),
                  ),
                  if (detail.value case final value?)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(32, 8, 32, 28),
                      sliver: SliverToBoxAdapter(
                        child: _TmdbPersonRemoteSections(
                          detail: value,
                          localWorks: works.value ?? const [],
                          palette: palette,
                        ),
                      ),
                    )
                  else
                    const SliverToBoxAdapter(child: SizedBox(height: 20)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TmdbPersonHeader extends StatelessWidget {
  const _TmdbPersonHeader({
    required this.person,
    required this.detail,
    required this.palette,
  });

  final TmdbPerson person;
  final TmdbPersonDetail? detail;
  final SourceSheetPalette palette;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: palette.iconChip,
          borderRadius: BorderRadius.circular(13),
        ),
        child: SizedBox.square(
          dimension: 43,
          child: Icon(
            Icons.person_outline_rounded,
            color: palette.accent,
            size: 23,
          ),
        ),
      ),
      const SizedBox(width: 13),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '人物',
              style: TextStyle(
                color: palette.text,
                fontSize: 28,
                fontWeight: FontWeight.w700,
              ),
            ),
            if ((detail?.knownForDepartment ?? person.role).trim().isNotEmpty)
              Text(
                _localizedDepartment(detail?.knownForDepartment ?? person.role),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.secondary, fontSize: 13),
              ),
          ],
        ),
      ),
      const SizedBox(width: 16),
      OutlinedButton.icon(
        key: const ValueKey('tmdb-person-back'),
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.chevron_left_rounded, size: 17),
        label: const Text('返回'),
      ),
    ],
  );
}

class _TmdbPersonHero extends ConsumerWidget {
  const _TmdbPersonHero({
    required this.person,
    required this.detail,
    required this.loading,
    required this.palette,
  });

  final TmdbPerson person;
  final TmdbPersonDetail? detail;
  final bool loading;
  final SourceSheetPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) => DecoratedBox(
    decoration: BoxDecoration(
      color: palette.staticSurface,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: palette.border),
      boxShadow: [
        BoxShadow(
          color: palette.shadow.withValues(alpha: .06),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ],
    ),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final portrait = ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: SizedBox(
              width: constraints.maxWidth < 620 ? 150 : 180,
              height: constraints.maxWidth < 620 ? 200 : 240,
              child: _NetworkDetailImage(
                url: detail?.profileUrl ?? person.profileUrl,
                palette: palette,
                icon: Icons.person_rounded,
                fit: BoxFit.cover,
              ),
            ),
          );
          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                detail?.name ?? person.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.text,
                  fontSize: 32,
                  height: 1.12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 7,
                children: [
                  _TmdbPersonChip(
                    icon: Icons.badge_outlined,
                    label: _localizedDepartment(
                      detail?.knownForDepartment ?? person.role,
                    ),
                    palette: palette,
                  ),
                  if (detail?.birthday case final birthday?)
                    _TmdbPersonChip(
                      icon: Icons.cake_outlined,
                      label: birthday,
                      palette: palette,
                    ),
                  if (detail?.placeOfBirth case final place?)
                    _TmdbPersonChip(
                      icon: Icons.location_on_outlined,
                      label: place,
                      palette: palette,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                loading
                    ? '正在获取人物资料与作品履历…'
                    : detail?.biography?.trim().isNotEmpty == true
                    ? detail!.biography!.trim()
                    : '暂无人物简介。',
                key: const ValueKey('tmdb-person-biography'),
                maxLines: 12,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.secondary,
                  fontSize: 13,
                  height: 1.55,
                ),
              ),
              if (detail != null) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('tmdb-person-open-tmdb'),
                      onPressed: () => _openPersonLink(
                        context,
                        ref,
                        Uri.https(
                          'www.themoviedb.org',
                          '/person/${detail!.id}',
                        ),
                      ),
                      icon: const Icon(Icons.person_outline_rounded, size: 16),
                      label: const Text('TMDB'),
                    ),
                    if (detail!.imdbId case final imdb?)
                      OutlinedButton.icon(
                        key: const ValueKey('tmdb-person-open-imdb'),
                        onPressed: () => _openPersonLink(
                          context,
                          ref,
                          Uri.https('www.imdb.com', '/name/$imdb/'),
                        ),
                        icon: const Icon(Icons.movie_outlined, size: 16),
                        label: const Text('IMDb'),
                      ),
                  ],
                ),
              ],
            ],
          );
          if (constraints.maxWidth < 620) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [portrait, const SizedBox(height: 18), details],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              portrait,
              const SizedBox(width: 24),
              Expanded(child: details),
            ],
          );
        },
      ),
    ),
  );
}

String _localizedDepartment(String value) => switch (value.toLowerCase()) {
  'acting' => '演员',
  'directing' => '导演',
  'writing' => '编剧',
  'production' => '制片',
  '' => '人物',
  _ => value,
};

Future<void> _openPersonLink(
  BuildContext context,
  WidgetRef ref,
  Uri uri,
) async {
  try {
    await ref.read(externalLinkOpenerProvider)(uri);
  } catch (_) {
    if (context.mounted) {
      showAppToast(context, '无法打开外部链接。', kind: AppFeedbackKind.error);
    }
  }
}

class _TmdbPersonChip extends StatelessWidget {
  const _TmdbPersonChip({
    required this.icon,
    required this.label,
    required this.palette,
  });

  final IconData icon;
  final String label;
  final SourceSheetPalette palette;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: palette.control,
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: palette.border),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: palette.secondary),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: palette.secondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

class _TmdbPersonLoadError extends StatelessWidget {
  const _TmdbPersonLoadError({required this.palette, required this.onRetry});

  final SourceSheetPalette palette;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const ValueKey('tmdb-person-profile-error'),
    decoration: BoxDecoration(
      color: palette.control,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: palette.border),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.cloud_off_outlined, color: palette.secondary, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '人物资料暂时无法更新，正在显示本机已有信息。',
              style: TextStyle(color: palette.secondary, fontSize: 12),
            ),
          ),
          TextButton(
            key: const ValueKey('tmdb-person-detail-retry'),
            onPressed: onRetry,
            child: const Text('重试'),
          ),
        ],
      ),
    ),
  );
}

class _TmdbPersonRemoteSections extends StatelessWidget {
  const _TmdbPersonRemoteSections({
    required this.detail,
    required this.localWorks,
    required this.palette,
  });

  final TmdbPersonDetail detail;
  final List<TmdbPersonWork> localWorks;
  final SourceSheetPalette palette;

  @override
  Widget build(BuildContext context) {
    final local = {
      for (final work in localWorks) '${work.kind.name}|${work.tmdbId}': work,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (detail.knownFor.isNotEmpty)
          _TmdbRemoteWorksSection(
            title: '代表作',
            credits: detail.knownFor,
            local: local,
            palette: palette,
          ),
        if (detail.filmography.isNotEmpty)
          _TmdbFilmographySection(
            credits: detail.filmography,
            local: local,
            palette: palette,
          ),
      ],
    );
  }
}

class _TmdbRemoteWorksSection extends StatelessWidget {
  const _TmdbRemoteWorksSection({
    required this.title,
    required this.credits,
    required this.local,
    required this.palette,
  });

  final String title;
  final List<TmdbPersonCredit> credits;
  final Map<String, TmdbPersonWork> local;
  final SourceSheetPalette palette;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.movie_filter_outlined,
                  size: 17,
                  color: palette.menuText,
                ),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 230,
              child: ListView.separated(
                key: const ValueKey('tmdb-person-known-for'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(2, 2, 2, 14),
                itemCount: credits.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, index) {
                  final credit = credits[index];
                  return _TmdbRemoteWorkCard(
                    credit: credit,
                    local: local['${credit.kind.name}|${credit.tmdbId}'],
                    palette: palette,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _TmdbRemoteWorkCard extends ConsumerWidget {
  const _TmdbRemoteWorkCard({
    required this.credit,
    required this.local,
    required this.palette,
  });

  final TmdbPersonCredit credit;
  final TmdbPersonWork? local;
  final SourceSheetPalette palette;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    if (local case final work?) {
      _openTmdbLocalWork(context, work);
      return;
    }
    await _openPersonLink(
      context,
      ref,
      Uri.https(
        'www.themoviedb.org',
        '/${credit.kind == TmdbMediaKind.movie ? 'movie' : 'tv'}/${credit.tmdbId}',
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => SizedBox(
    key: ValueKey('tmdb-person-known-${credit.identity}'),
    width: 112,
    child: InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: () => _open(context, ref),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: SizedBox(
              width: 112,
              height: 168,
              child: _NetworkDetailImage(
                url: credit.posterUrl,
                palette: palette,
                icon: Icons.movie_outlined,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            credit.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 3),
          Text(
            [
              if (credit.year case final year?) '$year',
              if (credit.role?.trim().isNotEmpty == true) credit.role!,
              if (local != null) '在库',
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.secondary, fontSize: 10.5),
          ),
        ],
      ),
    ),
  );
}

class _TmdbFilmographySection extends StatefulWidget {
  const _TmdbFilmographySection({
    required this.credits,
    required this.local,
    required this.palette,
  });

  final List<TmdbPersonCredit> credits;
  final Map<String, TmdbPersonWork> local;
  final SourceSheetPalette palette;

  @override
  State<_TmdbFilmographySection> createState() =>
      _TmdbFilmographySectionState();
}

class _TmdbFilmographySectionState extends State<_TmdbFilmographySection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final groups = <TmdbMediaKind, List<TmdbPersonCredit>>{};
    for (final credit in widget.credits) {
      (groups[credit.kind] ??= []).add(credit);
    }
    final limit = _expanded ? 1 << 30 : 40;
    final visible = groups.values.fold<int>(
      0,
      (total, values) => total + values.length.clamp(0, limit),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: widget.palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: widget.palette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          key: const ValueKey('tmdb-person-filmography'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.list_alt_rounded,
                  size: 17,
                  color: widget.palette.menuText,
                ),
                const SizedBox(width: 8),
                const Text(
                  '完整履历',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  _expanded || visible >= widget.credits.length
                      ? '${widget.credits.length} 项'
                      : '先显示 $visible/${widget.credits.length} 项',
                  style: TextStyle(
                    color: widget.palette.secondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            for (final entry in groups.entries) ...[
              Text(
                entry.key == TmdbMediaKind.movie ? '电影' : '电视',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              for (final credit in entry.value.take(limit))
                _TmdbFilmographyRow(
                  credit: credit,
                  local: widget.local['${credit.kind.name}|${credit.tmdbId}'],
                  palette: widget.palette,
                ),
              const SizedBox(height: 12),
            ],
            if (!_expanded && visible < widget.credits.length)
              OutlinedButton.icon(
                key: const ValueKey('tmdb-person-filmography-expand'),
                onPressed: () => setState(() => _expanded = true),
                icon: const Icon(Icons.expand_more_rounded, size: 16),
                label: Text('展开全部 ${widget.credits.length} 项履历'),
              ),
          ],
        ),
      ),
    );
  }
}

class _TmdbFilmographyRow extends ConsumerWidget {
  const _TmdbFilmographyRow({
    required this.credit,
    required this.local,
    required this.palette,
  });

  final TmdbPersonCredit credit;
  final TmdbPersonWork? local;
  final SourceSheetPalette palette;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    if (local case final work?) {
      _openTmdbLocalWork(context, work);
      return;
    }
    await _openPersonLink(
      context,
      ref,
      Uri.https(
        'www.themoviedb.org',
        '/${credit.kind == TmdbMediaKind.movie ? 'movie' : 'tv'}/${credit.tmdbId}',
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => InkWell(
    key: ValueKey('tmdb-person-credit-${credit.identity}-${credit.role}'),
    borderRadius: BorderRadius.circular(10),
    onTap: () => _open(context, ref),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              credit.year?.toString() ?? '—',
              style: TextStyle(
                color: palette.secondary,
                fontSize: 11,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Text(
              credit.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (credit.role?.trim().isNotEmpty == true) ...[
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                credit.role!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.secondary, fontSize: 11),
              ),
            ),
          ],
          if (local != null) ...[
            const SizedBox(width: 10),
            Text(
              '在库',
              style: TextStyle(
                color: palette.accent,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _TmdbPersonWorks extends StatelessWidget {
  const _TmdbPersonWorks({
    required this.person,
    required this.palette,
    required this.value,
    required this.onRetry,
  });

  final TmdbPerson person;
  final SourceSheetPalette palette;
  final AsyncValue<List<TmdbPersonWork>> value;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final scaleDelta = (textScale - 1).clamp(0.0, 1.0).toDouble();
    final frameHeight = 230.0 + (scaleDelta * 34.0);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.video_library_outlined,
                  size: 17,
                  color: palette.menuText,
                ),
                const SizedBox(width: 8),
                const Text(
                  '库中作品',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (value.value case final works?)
                  Text(
                    '${works.length} 部 · 已穿透本地来源',
                    style: TextStyle(color: palette.secondary, fontSize: 11),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              key: const ValueKey('tmdb-person-works-frame'),
              height: frameHeight,
              child: value.when(
                loading: () => Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '正在读取人物作品…',
                        style: TextStyle(color: palette.secondary),
                      ),
                    ],
                  ),
                ),
                error: (_, _) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        color: palette.secondary,
                      ),
                      const SizedBox(height: 8),
                      const Text('人物作品读取失败。'),
                      const SizedBox(height: 8),
                      TextButton(onPressed: onRetry, child: const Text('重试')),
                    ],
                  ),
                ),
                data: (works) => works.isEmpty
                    ? Center(
                        child: Text(
                          '当前媒体库范围内暂无${person.name}的已匹配作品。',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: palette.secondary),
                        ),
                      )
                    : Scrollbar(
                        scrollbarOrientation: ScrollbarOrientation.bottom,
                        child: ListView.separated(
                          key: const ValueKey('tmdb-person-works'),
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(2, 2, 2, 14),
                          itemCount: works.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 14),
                          itemBuilder: (context, index) =>
                              _TmdbPersonWorkCard(work: works[index]),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TmdbPersonWorkCard extends StatelessWidget {
  const _TmdbPersonWorkCard({required this.work});

  final TmdbPersonWork work;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: ValueKey(
      'tmdb-person-work-${work.item.identity.sourceId}-${work.item.identity.localId}',
    ),
    width: 112,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          height: 168,
          child: LocalMediaCard(
            source: work.source,
            item: work.item,
            onOpen: () => _openTmdbLocalWork(context, work),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          work.item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 3),
        Text(
          [
            if (work.item.year case final year?) '$year',
            if (work.role.trim().isNotEmpty) work.role,
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 10.5,
          ),
        ),
      ],
    ),
  );
}

void _openTmdbLocalWork(BuildContext context, TmdbPersonWork work) {
  final router = GoRouter.of(context);
  Navigator.of(context).pop();
  router.pushNamed(
    'local-media-detail',
    pathParameters: {
      'sourceId': work.item.identity.sourceId,
      'mediaKey': base64Url
          .encode(utf8.encode(work.item.identity.localId))
          .replaceAll('=', ''),
    },
  );
}
