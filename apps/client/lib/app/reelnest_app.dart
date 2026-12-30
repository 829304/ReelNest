import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoTheme;
import 'package:flutter/material.dart';

import '../features/sources/application/emby_providers.dart';
import '../features/sources/application/automatic_scan_providers.dart';
import '../features/sources/application/source_providers.dart';
import '../features/metadata/application/automatic_tmdb_providers.dart';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../domain/media_source.dart';
import '../domain/video_library.dart';
import '../features/home/application/home_providers.dart';
import '../features/playback/application/transient_playback_providers.dart';
import '../features/playback/presentation/ios/ios_pip_overlay.dart';
import '../features/playback/presentation/ios/ios_playback_request.dart';
import '../features/settings/application/appearance_controller.dart';
import '../features/settings/application/library_backup_actions.dart';
import '../features/onboarding/application/onboarding_controller.dart';
import '../features/onboarding/presentation/onboarding_gate.dart';
import '../features/trakt/application/trakt_providers.dart';
import '../features/updates/presentation/app_update_presenter.dart';
import '../platform/app_platform.dart';
import '../ui/ios/ios_theme.dart';
import '../ui/theme/app_theme.dart';
import '../ui/widgets/app_feedback.dart';
import 'router.dart';

class ReelNestApp extends ConsumerStatefulWidget {
  const ReelNestApp({
    this.enableOnboarding = false,
    this.startupVideoPath,
    super.key,
  });

  /// Production desktop startup enables the persisted first-run flow. Tests
  /// and secondary app hosts opt in explicitly so route fixtures stay focused.
  final bool enableOnboarding;
  final String? startupVideoPath;

  @override
  ConsumerState<ReelNestApp> createState() => _ReelNestAppState();
}

class _ReelNestAppState extends ConsumerState<ReelNestApp>
    with WidgetsBindingObserver {
  bool _restoreFeedbackShown = false;
  bool _startupVideoScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!usesIosInterface) {
      ref.read(automaticScanIntervalProvider);
      ref.read(automaticTmdbMatcherProvider);
    }
    if (!usesIosInterface) {
      unawaited(ref.read(embyOfflineProvider).start());
    }
    if (widget.enableOnboarding) ref.read(traktProvider);
  }

  @override
  void didHaveMemoryPressure() => _releaseSearchCaches();

  void _releaseSearchCaches() {
    LibrarySearchMatcher.clearCachedForms();
    if (ref.exists(homeRepositoryProvider)) {
      ref.read(homeRepositoryProvider).releaseSearchIndexes();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    releaseWindowsTextInputOnFocusLoss(state);
    if (state == AppLifecycleState.hidden) _releaseSearchCaches();
    if (state == AppLifecycleState.resumed) {
      if (!usesIosInterface) {
        ref.read(embyOfflineProvider).request();
      } else {
        ref.invalidate(sourceReachabilityProvider);
      }
      if (widget.enableOnboarding) {
        ref.read(traktProvider.notifier).requestDrain();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _openStartupVideo(BuildContext context, String path) async {
    if (!context.mounted || !mounted) return;
    try {
      if (path.contains('://')) {
        throw const SourceFailure('启动参数需要使用视频文件路径。');
      }
      await ref.read(transientPlaybackLauncherProvider).openFile(path);
    } catch (error) {
      if (!context.mounted) return;
      showAppToast(
        context,
        error is SourceFailure ? error.message : '无法打开视频文件，请重试。',
        kind: AppFeedbackKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final ios = usesIosInterface;
    final onboardingComplete =
        !widget.enableOnboarding ||
        ref.watch(onboardingProvider).asData?.value == true;
    return MaterialApp.router(
      title: '映栖 · ReelNest',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ios ? IosTheme.light : AppTheme.light,
      darkTheme: ios ? IosTheme.dark : AppTheme.dark,
      themeMode: ref.watch(appearanceProvider),
      routerConfig: router,
      builder: (context, child) {
        final content = AppFeedbackScope(
          child: Builder(
            builder: (context) {
              final feedback = ref.read(libraryBackupActionsProvider)?.feedback;
              if (!_restoreFeedbackShown && feedback != null) {
                _restoreFeedbackShown = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!context.mounted) return;
                  showAppToast(
                    context,
                    feedback.message,
                    kind: feedback.error
                        ? AppFeedbackKind.error
                        : AppFeedbackKind.success,
                  );
                });
              }
              final startupVideo = widget.startupVideoPath;
              if (startupVideo != null && !_startupVideoScheduled) {
                _startupVideoScheduled = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  unawaited(_openStartupVideo(context, startupVideo));
                });
              }
              final content = child ?? const SizedBox.shrink();
              return AppUpdatePresenter(
                navigatorKey: router.routerDelegate.navigatorKey,
                checkOnStartup: widget.enableOnboarding,
                readyToPresent: onboardingComplete,
                child: widget.enableOnboarding
                    ? OnboardingGate(
                        onAddSource: () => router.go('/sources'),
                        child: content,
                      )
                    : content,
              );
            },
          ),
        );
        if (!ios) return content;
        final palette = IosPalette.of(context);
        // MaterialApp uses a red/yellow underlined fallback DefaultTextStyle that
        // expects a Material ancestor. iOS pages use CupertinoPageScaffold and
        // no Material surface, so provide an explicit iOS default style above
        // the navigator; otherwise every Text merges the fallback underline.
        return CupertinoTheme(
          data: IosTheme.cupertinoTheme(Theme.of(context).brightness),
          child: DefaultTextStyle(
            style: IosText.body(palette),
            child: Stack(
              fit: StackFit.expand,
              children: [
                content,
                Positioned.fill(child: _IosPipLayer(router: router)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Watches only whether the in-app PiP window is active so dragging the window
/// does not rebuild the whole app shell.
class _IosPipLayer extends ConsumerWidget {
  const _IosPipLayer({required this.router});

  final GoRouter router;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(
      iosPipControllerProvider.select((state) => state != null),
    );
    if (!active) return const SizedBox.shrink();
    return IosPlayerPipOverlay(
      onRestore: (pip) {
        ref.read(iosPipControllerProvider.notifier).clear();
        if (pip.session.isClosed) return;
        final request = IosPlaybackRequest(
          identity: pip.session.item?.identity ?? pip.request.identity,
          title: pip.request.title,
          subtitle: pip.request.subtitle,
          remoteMedia: pip.request.remoteMedia,
          source: pip.request.source,
        );
        unawaited(router.push('/player', extra: request));
      },
      resolveDialogContext: () =>
          router.routerDelegate.navigatorKey.currentState?.overlay?.context,
    );
  }
}

/// Windows Flutter currently keeps its legacy IME context attached when a
/// window loses native focus. Leaving an active TextField connected across a
/// long focus loss can make the restored window accept ordinary key events but
/// stop receiving Chinese/Japanese/Korean composition messages. Disconnect the
/// framework text client while the desktop window is inactive; the next click
/// reconnects it with the current input method.
@visibleForTesting
void releaseWindowsTextInputOnFocusLoss(AppLifecycleState state) {
  if (!Platform.isWindows) return;
  if (state == AppLifecycleState.inactive ||
      state == AppLifecycleState.hidden ||
      state == AppLifecycleState.paused) {
    FocusManager.instance.primaryFocus?.unfocus();
  }
}
