import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as mpv;

typedef MpvPreviewPixels = ({Uint8List bytes, int width, int height});

class MpvPreviewArguments {
  const MpvPreviewArguments({
    required this.library,
    required this.location,
    required this.position,
    required this.ready,
    this.format,
    this.sampleRatio,
    this.protocols = 'file,http,tcp',
    this.artworkImage = false,
    this.avoidBlackFrames = true,
    this.aspectOnly = false,
    this.localCover = false,
  });
  final String library;
  final String location;
  final Duration position;
  final String? format;
  final double? sampleRatio;
  final String protocols;
  final bool artworkImage, avoidBlackFrames, aspectOnly, localCover;
  final SendPort ready;
}

// Keep the Isolate.run closure outside the session/proxy stack. No player,
// credential repository or HTTP socket is accidentally captured and copied.
Future<MpvPreviewPixels?> decodeMpvPreview(MpvPreviewArguments arguments) =>
    Isolate.run(() => _decode(arguments));

Future<MpvPreviewPixels?> _decode(MpvPreviewArguments args) async {
  MpvPreviewPixels? unavailable(String code) {
    args.ready.send(code);
    return null;
  }

  final control = ReceivePort();
  var cancelled = false;
  control.listen((_) {
    cancelled = true;
  });
  args.ready.send(control.sendPort);
  final api = mpv.MPV(DynamicLibrary.open(args.library));
  final context = api.mpv_create();
  if (context == nullptr) {
    control.close();
    return unavailable('decoder_create');
  }
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  final maxPixels = args.artworkImage ? 32 * 1024 * 1024 : 9 * 1024 * 1024;
  int option(String name, String value) {
    final key = name.toNativeUtf8();
    final text = value.toNativeUtf8();
    try {
      return api.mpv_set_option_string(context, key.cast(), text.cast());
    } finally {
      calloc.free(key);
      calloc.free(text);
    }
  }

  int command(List<String> values, {Pointer<mpv.mpv_node>? result}) {
    final array = calloc<Pointer<Int8>>(values.length + 1);
    final strings = values.map((v) => v.toNativeUtf8()).toList();
    try {
      for (var i = 0; i < strings.length; i++) {
        array[i] = strings[i].cast();
      }
      return result == null
          ? api.mpv_command(context, array)
          : api.mpv_command_ret(context, array, result);
    } finally {
      for (final s in strings) {
        calloc.free(s);
      }
      calloc.free(array);
    }
  }

  double? property(String name) {
    final key = name.toNativeUtf8();
    final value = calloc<Double>();
    try {
      return api.mpv_get_property(
                context,
                key.cast(),
                mpv.mpv_format.MPV_FORMAT_DOUBLE,
                value.cast(),
              ) >=
              0
          ? value.value
          : null;
    } finally {
      calloc.free(key);
      calloc.free(value);
    }
  }

  try {
    for (final entry in {
      'vo': 'null',
      'vid': 'auto',
      'aid': 'no',
      'sid': 'no',
      'sub-auto': 'no',
      'pause': 'yes',
      'keep-open': 'yes',
      'force-window': 'no',
      'terminal': 'no',
      'msg-level': 'all=no',
      'hwdec': 'no',
      'cache': 'no',
      'cache-on-disk': 'no',
      'network-timeout': '5',
      'demuxer-max-bytes': '2097152',
      'demuxer-max-back-bytes': '0',
      'hr-seek': 'yes',
      'start': '${args.position.inMicroseconds / 1000000}',
      'demuxer-lavf-o':
          'protocol_whitelist=%${args.protocols.length}%${args.protocols}',
      if (args.format != null) 'demuxer-lavf-format': args.format!,
    }.entries) {
      if (option(entry.key, entry.value) < 0) {
        return unavailable('decoder_option');
      }
    }
    if (api.mpv_initialize(context) < 0) {
      return unavailable('decoder_initialize');
    }
    if (command(['loadfile', args.location]) < 0) {
      return unavailable('decoder_load');
    }
    var restarted = false;
    var awaitingSeek = false;
    var sampleSeconds = args.position.inMicroseconds / 1000000;
    var ratioApplied = args.sampleRatio == null;
    while (!cancelled && DateTime.now().isBefore(deadline)) {
      // Consume libmpv events on this worker, without any Flutter rendering
      // thread, output pipes, or synchronous wait on the UI isolate.
      final event = api.mpv_wait_event(context, .02);
      if (!ratioApplied &&
          event.ref.event_id == mpv.mpv_event_id.MPV_EVENT_PLAYBACK_RESTART) {
        ratioApplied = true;
        final duration = property('duration');
        if (duration != null && duration.isFinite && duration > 0) {
          sampleSeconds = math.max(
            1,
            duration * args.sampleRatio!.clamp(.01, .95),
          );
          if (args.localCover) {
            sampleSeconds = math.min(
              sampleSeconds,
              math.max(0, duration - .15),
            );
          }
          if (command(['seek', '$sampleSeconds', 'absolute+exact']) < 0) {
            return unavailable('decoder_seek');
          }
          // Seek only after initial playback restart. During loading mpv can
          // update time-pos before screenshot-raw has left frame zero.
          awaitingSeek = true;
          restarted = false;
        }
      }
      if (event.ref.event_id == mpv.mpv_event_id.MPV_EVENT_SEEK) {
        awaitingSeek = false;
        restarted = false;
      }
      if (!awaitingSeek &&
          event.ref.event_id == mpv.mpv_event_id.MPV_EVENT_PLAYBACK_RESTART) {
        if (args.aspectOnly) {
          final width = property('dwidth');
          final height = property('dheight');
          return width == null ||
                  height == null ||
                  !width.isFinite ||
                  !height.isFinite ||
                  width < 1 ||
                  height < 1
              ? null
              : (
                  bytes: Uint8List(0),
                  width: width.round(),
                  height: height.round(),
                );
        }
        restarted = true;
      }
      if (event.ref.event_id == mpv.mpv_event_id.MPV_EVENT_END_FILE) {
        return unavailable('decoder_end');
      }
      final pts = property('time-pos');
      if (ratioApplied &&
          restarted &&
          (args.artworkImage ||
              (pts != null && (pts - sampleSeconds).abs() <= 1.5))) {
        final w = property('video-out-params/w');
        final h = property('video-out-params/h');
        if (w == null || h == null || w < 1 || h < 1 || w * h > maxPixels) {
          return unavailable('frame_dimensions');
        }
        final result = calloc<mpv.mpv_node>();
        try {
          if (command(['screenshot-raw', 'video'], result: result) < 0 ||
              result.ref.format != mpv.mpv_format.MPV_FORMAT_NODE_MAP) {
            return unavailable('frame_capture');
          }
          final map = result.ref.u.list.ref;
          var width = 0, height = 0, stride = 0;
          Pointer<mpv.mpv_byte_array>? pixels;
          for (var i = 0; i < map.num; i++) {
            final key = map.keys[i].cast<Utf8>().toDartString();
            final value = map.values[i];
            if (value.format == mpv.mpv_format.MPV_FORMAT_INT64) {
              if (key == 'w') width = value.u.int64;
              if (key == 'h') height = value.u.int64;
              if (key == 'stride') stride = value.u.int64;
            } else if (key == 'data' &&
                value.format == mpv.mpv_format.MPV_FORMAT_BYTE_ARRAY) {
              pixels = value.u.ba;
            }
          }
          if (width < 1 ||
              height < 1 ||
              width * height > maxPixels ||
              stride < width * 4 ||
              stride > width * 4 + 256 ||
              pixels == null ||
              pixels.ref.size < stride * height ||
              pixels.ref.size >
                  maxPixels * 4 + (args.artworkImage ? height * 256 : 0)) {
            return unavailable('frame_pixels');
          }
          final source = pixels.ref.data.cast<Uint8>().asTypedList(
            pixels.ref.size,
          );
          final coverScale = math.min(
            1.0,
            math.min(900 / width, 1350 / height),
          );
          final outWidth = args.artworkImage
              ? width
              : args.sampleRatio == null
              ? 312
              : math.max(1, (width * coverScale).round());
          final outHeight = args.artworkImage
              ? height
              : args.sampleRatio == null
              ? 176
              : math.max(1, (height * coverScale).round());
          final rgba = Uint8List(outWidth * outHeight * 4);
          final scale = (outWidth / width < outHeight / height)
              ? outWidth / width
              : outHeight / height;
          final drawWidth = (width * scale).round().clamp(1, outWidth);
          final drawHeight = (height * scale).round().clamp(1, outHeight);
          final left = (outWidth - drawWidth) ~/ 2;
          final top = (outHeight - drawHeight) ~/ 2;
          var dark = 0;
          for (var y = 0; y < outHeight; y++) {
            for (var x = 0; x < outWidth; x++) {
              final to = (y * outWidth + x) * 4;
              rgba[to + 3] = 255;
              if (x < left ||
                  y < top ||
                  x >= left + drawWidth ||
                  y >= top + drawHeight) {
                continue;
              }
              final sx = ((x - left) / scale).floor().clamp(0, width - 1);
              final sy = ((y - top) / scale).floor().clamp(0, height - 1);
              final from = sy * stride + sx * 4;
              rgba[to] = source[from + 2];
              rgba[to + 1] = source[from + 1];
              rgba[to + 2] = source[from];
              if ((rgba[to] + rgba[to + 1] + rgba[to + 2]) / 3 < 14) dark++;
            }
          }
          var black = dark / (drawWidth * drawHeight) > .90;
          if (args.sampleRatio != null) {
            final count = math.min(800, outWidth * outHeight);
            var darkSamples = 0;
            for (var i = 0; i < count; i++) {
              final at =
                  (((i * 53) % outHeight) * outWidth + (i * 37) % outWidth) * 4;
              if ((rgba[at] + rgba[at + 1] + rgba[at + 2]) ~/ 3 < 16) {
                darkSamples++;
              }
            }
            black = darkSamples / count > .88;
          }
          return black && !args.artworkImage && args.avoidBlackFrames
              ? unavailable('frame_dark')
              : (bytes: rgba, width: outWidth, height: outHeight);
        } finally {
          api.mpv_free_node_contents(result);
          calloc.free(result);
        }
      }
      await Future<void>.delayed(
        Duration.zero,
      ); // Deliver cancellation messages.
    }
  } finally {
    control.close();
    api.mpv_terminate_destroy(context);
  }
  return unavailable(cancelled ? 'cancelled' : 'decoder_timeout');
}
