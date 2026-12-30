import 'package:flutter/material.dart';

import '../theme/design_tokens.dart';
import '../theme/source_sheet_palette.dart';
import 'app_feedback.dart';

/// Stable-size loading surface used by desktop library pages.
///
/// MediaLib keeps the page header and controls in place while the body changes
/// between loading, empty and error states. Giving those states the same
/// minimum height avoids a vertical jump when a scan or retry completes.
class LibraryLoadingPanel extends StatelessWidget {
  const LibraryLoadingPanel({
    required this.palette,
    required this.title,
    this.subtitle = '正在准备当前页面',
    this.icon = Icons.video_library_outlined,
    this.minHeight = 420,
    this.rows = 4,
    this.rowKey,
    this.leading,
    this.inset = 16,
    super.key,
  });

  final int rows;
  final ValueKey<String> Function(int)? rowKey;
  final Widget? leading;
  final double inset;
  final double minHeight;
  final SourceSheetPalette palette;
  final String title;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return AppSkeleton(
      label: '$title，$subtitle',
      builder: (context, shimmer, _) => Container(
        width: double.infinity,
        constraints: BoxConstraints(minHeight: minHeight),
        padding: EdgeInsets.all(inset),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(DesignTokens.panelRadius),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DesignTokens.panelRadius),
          border: Border.all(color: palette.border, width: .8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: 38,
                  child: Center(
                    child:
                        leading ??
                        Icon(icon, size: 27, color: palette.selectedTint),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            for (var index = 0; index < rows; index++) ...[
              _SkeletonRow(
                key: rowKey?.call(index),
                palette: palette,
                shimmer: shimmer,
                widthFactor: .58 + index * .06,
              ),
              if (index != rows - 1) const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

class LibraryStatusPanel extends StatelessWidget {
  const LibraryStatusPanel({
    required this.palette,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.loading = false,
    this.kind = AppFeedbackKind.information,
    this.action,
    this.minHeight = 420,
    super.key,
  });

  final double minHeight;
  final SourceSheetPalette palette;
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool loading;

  final AppFeedbackKind kind;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    constraints: BoxConstraints(minHeight: minHeight),
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    decoration: BoxDecoration(
      color: palette.card,
      borderRadius: BorderRadius.circular(DesignTokens.panelRadius),
      border: Border.all(color: palette.border, width: .8),
    ),
    child: AppStateContent(
      title: title,
      message: message,
      icon: icon,
      kind: kind,
      busy: loading,
      action:
          action ??
          (actionLabel != null && onAction != null
              ? OutlinedButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: Text(actionLabel!),
                )
              : null),
    ),
  );
}

/// Shared content keeps page-specific frames, actions and minimum heights.
class AppStateContent extends StatelessWidget {
  const AppStateContent({
    required this.icon,
    required this.title,
    required this.message,
    this.kind = AppFeedbackKind.information,
    this.busy = false,
    this.action,
    super.key,
  });
  final IconData icon;
  final String title, message;
  final AppFeedbackKind kind;
  final bool busy;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tint = kind.tint(context);
    final palette = SourceSheetPalette.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 54,
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: palette.dark ? .15 : .09),
                border: Border.all(color: tint.withValues(alpha: .18)),
                borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
              ),
              child: busy && !MediaQuery.disableAnimationsOf(context)
                  ? SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: tint,
                      ),
                    )
                  : Icon(icon, size: 26, color: tint),
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: palette.text,
              ),
            ),
          ),
          const SizedBox(height: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: DesignTokens.callout,
                height: 1.45,
                color: palette.secondary,
              ),
            ),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

class LibraryPosterPlaceholder extends StatelessWidget {
  const LibraryPosterPlaceholder({this.retry, this.loading = true, super.key});

  final VoidCallback? retry;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.control,
        borderRadius: BorderRadius.circular(DesignTokens.posterRadius),
        border: Border.all(color: palette.border, width: .8),
      ),
      child: retry != null
          ? Center(
              child: OutlinedButton.icon(
                onPressed: retry,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('重试'),
              ),
            )
          : loading
          ? Center(
              child: MediaQuery.disableAnimationsOf(context)
                  ? Icon(
                      Icons.image_outlined,
                      semanticLabel: '正在加载海报',
                      color: palette.secondary,
                    )
                  : SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: palette.selectedTint,
                      ),
                    ),
            )
          : const SizedBox.expand(),
    );
  }
}

class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({
    super.key,
    required this.palette,
    required this.shimmer,
    required this.widthFactor,
  });

  final SourceSheetPalette palette;
  final double shimmer;
  final double widthFactor;

  @override
  Widget build(BuildContext context) => Container(
    height: 72,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: palette.card,
      borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
      border: Border.all(color: palette.border, width: .8),
    ),
    child: Row(
      children: [
        _block(width: 52, height: 52, radius: 8),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FractionallySizedBox(
                widthFactor: widthFactor.clamp(.4, .84),
                child: _block(height: 10, radius: 4),
              ),
              const SizedBox(height: 7),
              FractionallySizedBox(
                widthFactor: (widthFactor - .18).clamp(.28, .66),
                child: _block(height: 8, radius: 4),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _block({
    double? width,
    required double height,
    required double radius,
  }) => AppSkeletonBlock(
    width: width,
    height: height,
    radius: radius,
    palette: palette,
    shimmer: shimmer,
  );
}

/// One finite sweep per loading surface, never one ticker per placeholder.
class AppSkeleton extends StatelessWidget {
  const AppSkeleton({required this.label, required this.builder, super.key});
  final String label;
  final ValueWidgetBuilder<double> builder;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    excludeSemantics: true,
    label: label,
    child: RepaintBoundary(
      child: MediaQuery.disableAnimationsOf(context)
          ? builder(context, 1, null)
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: DesignTokens.skeletonMotion,
              curve: Curves.easeInOut,
              builder: builder,
            ),
    ),
  );
}

class AppSkeletonBlock extends StatelessWidget {
  const AppSkeletonBlock({
    required this.palette,
    required this.shimmer,
    required this.radius,
    required this.height,
    this.width,
    this.widthFactor,
    super.key,
  });

  final SourceSheetPalette palette;
  final double shimmer;
  final double radius;
  final double height;
  final double? width;
  final double? widthFactor;

  @override
  Widget build(BuildContext context) {
    final block = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment(-2.6 + shimmer * 4, 0),
          end: Alignment(-1.2 + shimmer * 4, 0),
          colors: [
            palette.control,
            Colors.white.withValues(alpha: palette.dark ? .10 : .58),
            palette.control,
          ],
        ),
      ),
    );
    if (widthFactor == null) return block;
    return FractionallySizedBox(widthFactor: widthFactor, child: block);
  }
}
