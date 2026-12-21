import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/video_engine.dart';
import '../../../home/application/home_providers.dart';
import '../../application/ios_playback_backend.dart';
import '../../application/playback_providers.dart';
import '../../application/playback_session.dart';
import 'ios_playback_request.dart';
import 'ios_player_save_dialog.dart';

/// State of the in-app picture-in-picture window.
///
/// The same [PlaybackSession] keeps running while the window is visible over
/// the app; PiP is an iOS app-level overlay because media_kit's FlutterTexture
/// surface cannot be handed to the system AVPictureInPicture controller.
@immutable
class IosPipOverlayState {
  const IosPipOverlayState({
    required this.session,
    required this.backend,
    required this.request,
    this.position,
  });

  final PlaybackSession session;
  final IosPlaybackCoordinator backend;
  final IosPlaybackRequest request;
  final Offset? position;
}

class IosPipController extends Notifier<IosPipOverlayState?> {
  @override
  IosPipOverlayState? build() => null;

  void start({
    required PlaybackSession session,
    required IosPlaybackCoordinator backend,
    required IosPlaybackRequest request,
  }) {
    state = IosPipOverlayState(
      session: session,
      backend: backend,
      request: request,
    );
  }

  void move(Offset position) {
    final current = state;
    if (current == null) return;
    state = IosPipOverlayState(
      session: current.session,
      backend: current.backend,
      request: current.request,
      position: position,
    );
  }

  void clearFor(PlaybackSession session) {
    if (identical(state?.session, session)) state = null;
  }

  void clear() {
    if (state != null) state = null;
  }
}

final iosPipControllerProvider =
    NotifierProvider<IosPipController, IosPipOverlayState?>(
      IosPipController.new,
    );

/// Floating 16:9 player window shown above the iOS navigator. Dragging moves
/// it within the safe area; tapping restores the full player route; the close
/// button commits progress and closes the session (with the same save-error
/// retry/discard flow as the full player).
class IosPlayerPipOverlay extends ConsumerStatefulWidget {
  const IosPlayerPipOverlay({
    required this.onRestore,
    required this.resolveDialogContext,
    super.key,
  });

  final void Function(IosPipOverlayState state) onRestore;
  final BuildContext? Function() resolveDialogContext;

  @override
  ConsumerState<IosPlayerPipOverlay> createState() =>
      _IosPlayerPipOverlayState();
}

class _IosPlayerPipOverlayState extends ConsumerState<IosPlayerPipOverlay> {
  bool _closing = false;
  Offset? _dragPosition;
  VideoEngine? _surfaceEngine;
  Widget? _surface;

  Widget? _surfaceFor(PlaybackSession session) {
    final engine = session.engine;
    if (!identical(engine, _surfaceEngine)) {
      _surfaceEngine = engine;
      _surface = engine == null
          ? null
          : KeyedSubtree(
              key: const ValueKey('ios-pip-surface'),
              child: engine.surface(),
            );
    }
    return _surface;
  }

  void _startDrag(Offset position) {
    if (_closing) return;
    setState(() => _dragPosition = position);
  }

  void _updateDrag(
    DragUpdateDetails details,
    double minX,
    double maxX,
    double minY,
    double maxY,
  ) {
    if (_closing) return;
    final current = _dragPosition ?? Offset.zero;
    final next = Offset(
      (current.dx + details.delta.dx).clamp(minX, maxX).toDouble(),
      (current.dy + details.delta.dy).clamp(minY, maxY).toDouble(),
    );
    setState(() => _dragPosition = next);
  }

  void _endDrag() {
    final position = _dragPosition;
    if (position == null) return;
    ref.read(iosPipControllerProvider.notifier).move(position);
    setState(() => _dragPosition = null);
  }

  void _restore(IosPipOverlayState pip) {
    if (_closing) return;
    widget.onRestore(pip);
  }

  Future<void> _close(IosPipOverlayState pip) async {
    if (_closing) return;
    setState(() => _closing = true);
    final identity = pip.session.item?.identity ?? pip.request.identity;
    try {
      while (true) {
        final remaining = await pip.backend.close();
        if (remaining == null) break;
        if (!mounted) {
          await pip.backend.close(discardProgress: true);
          break;
        }
        var dialogContext = widget.resolveDialogContext();
        if (dialogContext == null || !dialogContext.mounted) {
          await WidgetsBinding.instance.endOfFrame;
          dialogContext = widget.resolveDialogContext();
        }
        if (dialogContext == null || !dialogContext.mounted) {
          await pip.backend.close(discardProgress: true);
          break;
        }
        final choice = await showIosPlayerSaveFailureDialog(dialogContext);
        if (choice == 'discard') {
          await pip.backend.close(discardProgress: true);
          break;
        }
      }
      if (!mounted) return;
      ref.read(playbackCheckpointProvider.notifier).refresh(identity);
      ref.read(homePlaybackRevisionsProvider.notifier).refresh([
        identity.sourceId,
      ]);
      ref.read(iosPipControllerProvider.notifier).clearFor(pip.session);
    } catch (_) {
      if (mounted) setState(() => _closing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pip = ref.watch(iosPipControllerProvider);
    if (pip == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: pip.session,
      builder: (context, _) {
        final session = pip.session;
        if (session.isClosed) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              ref.read(iosPipControllerProvider.notifier).clearFor(session);
            }
          });
          return const SizedBox.shrink();
        }
        final media = MediaQuery.of(context);
        return LayoutBuilder(
          builder: (context, constraints) {
            final screen = constraints.biggest;
            final width = math.min(184.0, screen.width * .46);
            final height = width * 9 / 16;
            const edge = 8.0;
            final maxLeft = math.max(edge, screen.width - width - edge);
            final minTop = media.padding.top + edge;
            final maxTop = math.max(
              minTop,
              screen.height - height - media.padding.bottom - edge,
            );
            final defaultPosition = Offset(maxLeft, maxTop);
            final raw = _dragPosition ?? pip.position ?? defaultPosition;
            final position = Offset(
              raw.dx.clamp(edge, maxLeft).toDouble(),
              raw.dy.clamp(minTop, maxTop).toDouble(),
            );
            final surface = _surfaceFor(session);
            return Stack(
              children: [
                Positioned(
                  left: position.dx,
                  top: position.dy,
                  width: width,
                  height: height,
                  child: Semantics(
                    button: true,
                    label: '画中画播放窗口，点按返回播放页',
                    child: GestureDetector(
                      key: const ValueKey('ios-pip-overlay'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _restore(pip),
                      onPanStart: (_) => _startDrag(position),
                      onPanUpdate: (details) =>
                          _updateDrag(details, edge, maxLeft, minTop, maxTop),
                      onPanEnd: (_) => _endDrag(),
                      onPanCancel: _endDrag,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0x40FFFFFF),
                            width: .8,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x73000000),
                              blurRadius: 18,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(13.2),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (surface != null)
                                surface
                              else
                                const ColoredBox(
                                  color: Color(0xff101010),
                                  child: Center(
                                    child: Icon(
                                      CupertinoIcons.tv,
                                      size: 26,
                                      color: Color(0x66FFFFFF),
                                    ),
                                  ),
                                ),
                              Positioned(
                                top: 2,
                                right: 2,
                                child: Semantics(
                                  button: true,
                                  label: '关闭画中画',
                                  child: GestureDetector(
                                    key: const ValueKey('ios-pip-close'),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _closing
                                        ? null
                                        : () => unawaited(_close(pip)),
                                    child: SizedBox(
                                      width: 32,
                                      height: 32,
                                      child: Center(
                                        child: Container(
                                          width: 22,
                                          height: 22,
                                          decoration: const BoxDecoration(
                                            color: Color(0xB3000000),
                                            shape: BoxShape.circle,
                                          ),
                                          alignment: Alignment.center,
                                          child: const Icon(
                                            CupertinoIcons.xmark,
                                            size: 12,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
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
                ),
              ],
            );
          },
        );
      },
    );
  }
}
