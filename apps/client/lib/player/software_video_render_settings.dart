import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import '../features/playback/domain/video_render_settings.dart';
import '../storage/runtime_storage_paths.dart';
import 'mpv_owned_video_filters.dart';

/// CPU filters run before mpv composites subtitles and the OSD.
class MpvSoftwareRenderSettings {
  MpvSoftwareRenderSettings(this.filters);
  final MpvOwnedVideoFilters filters;

  static const toneLabel = 'reelnest-hdr';
  static const debandLabel = 'reelnest-deband';
  static const _targetNits = 100.0;
  Directory? _directory;
  final _luts = <double, File>{};
  Future<File>? _building;
  bool _closed = false;

  Future<bool> apply(VideoRenderSettings value, Object? videoParams) async {
    final params = videoParams is Map ? videoParams : const {};
    final hdr = params['gamma'] == 'pq' || params['gamma'] == 'hlg';
    final deband = value.debandMode;
    await filters.update({
      toneLabel: hdr
          ? MpvVideoFilter(toneLabel, 'lavfi', {
              'graph': await _toneGraph(value.toneMappingMode, _peak(params)),
            })
          : null,
      debandLabel: deband == VideoDebandMode.off
          ? null
          : MpvVideoFilter(debandLabel, 'lavfi', {
              'graph': _debandGraph(deband),
            }),
    });
    return hdr;
  }

  static double _peak(Map<dynamic, dynamic> params) {
    for (final value in [params['max-cll'], params['max-luma']]) {
      if (value is num && value.isFinite && value > 0) {
        return value.clamp(_targetNits, 10000).toDouble();
      }
    }
    return 1000;
  }

  Future<String> _toneGraph(VideoToneMappingMode mode, double nits) async {
    const output =
        'zscale=p=709:t=709:m=709:r=limited:npl=$_targetNits,format=yuv444p16le';
    if (mode == VideoToneMappingMode.auto ||
        mode == VideoToneMappingMode.bt2390) {
      if (nits <= _targetNits) {
        return 'zscale=t=linear:npl=$_targetNits,format=gbrpf32le,$output';
      }
      final file = await _curveFile(nits);
      final path = Platform.isWindows
          ? file.path.replaceAll(r'\', '/')
          : file.path;
      // Escape the AVOption value, then escape that result for the filtergraph.
      final option = _escape(path, r":'");
      final graph = _escape(option, r"[];,'");
      return 'zscale=m=gbr:t=smpte2084:npl=$_targetNits,format=gbrpf32le,'
          'lut3d=file=$graph:interp=tetrahedral,$output';
    }
    return 'zscale=t=linear:npl=$_targetNits,format=gbrpf32le,'
        'tonemap=${mode.mpvValue}:peak=${nits / _targetNits},$output';
  }

  static double _pq(double nits) {
    // SMPTE ST 2084 inverse EOTF, normalized to 10,000 cd/m².
    final light = math.pow(nits / 10000, 2610 / 16384);
    return math
        .pow(
          ((3424 / 4096) + (2413 / 128) * light) / (1 + (2392 / 128) * light),
          2523 / 32,
        )
        .toDouble();
  }

  static String _escape(String value, String chars) => String.fromCharCodes([
    for (final unit in value.codeUnits) ...[
      if (unit == 92 || chars.contains(String.fromCharCode(unit))) 92,
      unit,
    ],
  ]);

  Future<File> _curveFile(double nits) async {
    if (_closed) throw StateError('Software render settings are closed');
    if (_luts[nits] case final file?) return file;
    final building = _building = _writeCurve(nits);
    try {
      return await building;
    } finally {
      _building = null;
    }
  }

  Future<File> _writeCurve(double nits) async {
    final directory = _directory ??=
        await (await RuntimeStoragePaths.current.temporary()).createTemp(
          'reelnest-tone-map-',
        );
    final file = File.fromUri(directory.uri.resolve('${_luts.length}.cube'));
    try {
      final cube = await Isolate.run(() => _bt2390Cube(nits));
      await file.writeAsString(cube, flush: true);
      return _luts[nits] = file;
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  Future<void> dispose() async {
    _closed = true;
    try {
      await _building;
    } catch (_) {
      // A failed build already attempted to remove any partial file.
    }
    for (final file in _luts.values) {
      if (await file.exists()) await file.delete();
    }
    await _directory?.delete();
  }

  static String _bt2390Cube(double nits) {
    // ITU-R BT.2390 EETF with zero black and a 100-nit SDR target.
    // Map the PQ maximum with a Hermite shoulder and scale the three encoded
    // channels together. libavfilter interpolates the LUT in native code.
    const size = 33;
    final source = _pq(nits);
    final target = _pq(_targetNits) / source;
    final knee = 1.5 * target - .5;
    final width = 1 - knee;
    final scales = List.generate(size, (i) {
      final signal = i / (size - 1);
      final input = math.min(signal / source, 1.0);
      if (input <= knee || signal == 0) return 1.0;
      final t = (input - knee) / width;
      final t2 = t * t, t3 = t2 * t;
      final mapped =
          (2 * t3 - 3 * t2 + 1) * knee +
          (t3 - 2 * t2 + t) * width +
          (3 * t2 - 2 * t3) * target;
      return mapped * source / signal;
    });
    final buffer = StringBuffer('LUT_3D_SIZE $size\n');
    for (var blue = 0; blue < size; blue++) {
      for (var green = 0; green < size; green++) {
        for (var red = 0; red < size; red++) {
          final scale =
              scales[math.max(red, math.max(green, blue))] / (size - 1);
          buffer.writeln(
            '${(red * scale).toStringAsFixed(7)} '
            '${(green * scale).toStringAsFixed(7)} '
            '${(blue * scale).toStringAsFixed(7)}',
          );
        }
      }
    }
    return buffer.toString();
  }

  static String _debandGraph(VideoDebandMode mode) {
    // mpv expresses its thresholds on a shader scale of 16 × 255.
    final threshold = mode.threshold / (16 * 255);
    return 'deband=1thr=$threshold:2thr=$threshold:3thr=$threshold:'
        'range=${mode.range}';
  }
}
