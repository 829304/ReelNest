import '../domain/media_source.dart';

enum EmbyError {
  address,
  authentication,
  restricted,
  network,
  response,
  tooLarge,
}

class EmbyFailure extends SourceFailure {
  const EmbyFailure(this.kind, String message, {this.status, this.policy})
    : super(message);
  final EmbyError kind;
  final int? status;
  final RemoteMediaPolicy? policy;
}

Uri embyServerUri(String value) {
  final text = value.trim();
  final uri = Uri.tryParse(text.contains('://') ? text : 'http://$text');
  if (text.isEmpty ||
      uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      RegExp(r'\s').hasMatch(text)) {
    throw const EmbyFailure(
      EmbyError.address,
      '请输入有效的服务器地址，例如 http://192.168.1.20:8096。',
    );
  }
  return uri.replace(path: uri.path.replaceFirst(RegExp(r'/+$'), ''));
}

/// A missing field preserves the last explicit decision for this login.
class RemoteMediaPolicy {
  const RemoteMediaPolicy({
    this.playback,
    this.video,
    this.audio,
    this.remux,
    this.download,
  });
  final bool? playback, video, audio, remux, download;
  @override
  bool operator ==(Object other) =>
      other is RemoteMediaPolicy &&
      playback == other.playback &&
      video == other.video &&
      audio == other.audio &&
      remux == other.remux &&
      download == other.download;
  @override
  int get hashCode => Object.hash(playback, video, audio, remux, download);

  bool get canTranscode =>
      playback != false && video != false && audio != false;
  bool get canDownload => playback != false && download != false;

  RemoteMediaPolicy updated(Object? raw) {
    if (raw is! Map) return this;
    bool? flag(String key, bool? fallback) =>
        raw[key] is bool ? raw[key] as bool : fallback;
    return RemoteMediaPolicy(
      playback: flag('EnableMediaPlayback', playback),
      video: flag('EnableVideoPlaybackTranscoding', video),
      audio: flag('EnableAudioPlaybackTranscoding', audio),
      remux: flag('EnablePlaybackRemuxing', remux),
      download: flag('EnableContentDownloading', download),
    );
  }

  Map<String, bool?> toJson() => {
    'EnableMediaPlayback': playback,
    'EnableVideoPlaybackTranscoding': video,
    'EnableAudioPlaybackTranscoding': audio,
    'EnablePlaybackRemuxing': remux,
    'EnableContentDownloading': download,
  };

  void requireAccess({bool transcode = false, bool caching = false}) {
    if (playback == false) {
      throw EmbyFailure(EmbyError.restricted, '当前账号没有播放权限。', policy: this);
    }
    if (caching && !canDownload) {
      throw EmbyFailure(EmbyError.restricted, '当前账号没有下载权限。', policy: this);
    }
    if (transcode && !canTranscode) {
      throw EmbyFailure(
        EmbyError.restricted,
        '当前账号没有转码权限，请使用原画。',
        policy: this,
      );
    }
  }
}

class EmbySession {
  const EmbySession({
    required this.server,
    required this.username,
    required this.userId,
    required this.token,
    this.kind = MediaSourceKind.emby,
    this.serverIdentity,
    this.policy = const RemoteMediaPolicy(),
  });
  EmbySession withPolicy(RemoteMediaPolicy value) => EmbySession(
    server: server,
    username: username,
    userId: userId,
    token: token,
    kind: kind,
    serverIdentity: serverIdentity,
    policy: value,
  );
  final RemoteMediaPolicy policy;
  final Uri server;
  final String username, userId, token;
  final MediaSourceKind kind;
  final String? serverIdentity;
  Map<String, dynamic> toJson() => {
    'policy': policy.toJson(),
    'server': server.toString(),
    'username': username,
    'userId': userId,
    'token': token,
    'kind': kind.name,
    'serverIdentity': serverIdentity,
  };
  factory EmbySession.fromJson(Map<String, dynamic> data) => EmbySession(
    policy: const RemoteMediaPolicy().updated(data['policy']),
    server: embyServerUri(data['server'] as String),
    username: data['username'] as String,
    userId: requireRemoteText(data['userId']),
    token: requireRemoteText(data['token']),
    kind: _provider(data['kind']),
    serverIdentity: _serverIdentity(data),
  );
}

String? _serverIdentity(Map<String, dynamic> data) {
  if (data['kind'] != MediaSourceKind.plex.name) {
    return data['serverIdentity'] as String?;
  }
  final identity = requireRemoteText(data['serverIdentity']);
  return identity;
}

MediaSourceKind _provider(Object? value) {
  final kind = value == null
      ? MediaSourceKind.emby
      : MediaSourceKind.values.byName(value as String);
  if (!kind.isRemoteVideoSource) throw const SourceFailure('无效的媒体服务器类型。');
  return kind;
}

String requireRemoteText(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const EmbyFailure(EmbyError.response, '服务器没有返回有效的媒体服务器数据。');
  }
  return value;
}

class EmbyLibrary {
  const EmbyLibrary({
    required this.id,
    required this.name,
    this.collectionType,
  });
  final String id, name;
  final String? collectionType;
  String get typeLabel => switch (collectionType?.toLowerCase()) {
    'movies' => '电影',
    'tvshows' => '电视剧',
    'music' => '音乐',
    'photos' => '照片',
    'homevideos' => '其他视频',
    'boxsets' => '合集',
    'playlists' => '播放列表',
    'livetv' => '直播电视',
    _ => '媒体库',
  };
}
