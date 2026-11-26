import 'dart:convert';
import 'dart:math' as math;

class VoiceTrack {
  const VoiceTrack({
    required this.id,
    required this.title,
    required this.sourceUrl,
    required this.embedUrl,
    this.isPlaylist = false,
    this.playlistId = '',
  });

  final String id;
  final String title;
  final String sourceUrl;
  final String embedUrl;
  final bool isPlaylist;
  final String playlistId;

  bool get hasPlaylist => playlistId.isNotEmpty;
  bool get isPurePlaylist =>
      isPlaylist && playlistId.isNotEmpty && id == playlistId;

  VoiceTrack copyWith({
    String? id,
    String? title,
    String? sourceUrl,
    String? embedUrl,
    bool? isPlaylist,
    String? playlistId,
  }) => VoiceTrack(
    id: id ?? this.id,
    title: title ?? this.title,
    sourceUrl: sourceUrl ?? this.sourceUrl,
    embedUrl: embedUrl ?? this.embedUrl,
    isPlaylist: isPlaylist ?? this.isPlaylist,
    playlistId: playlistId ?? this.playlistId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'source_url': sourceUrl,
    'embed_url': embedUrl,
    'is_playlist': isPlaylist,
    if (playlistId.isNotEmpty) 'playlist_id': playlistId,
  };

  factory VoiceTrack.fromJson(Map<String, dynamic> j) {
    final isPlaylist = j['is_playlist'] == true;
    final embedUrl = j['embed_url'] as String? ?? '';
    var playlistId = j['playlist_id'] as String? ?? '';
    if (playlistId.isEmpty && isPlaylist && embedUrl.isNotEmpty) {
      playlistId = Uri.tryParse(embedUrl)?.queryParameters['list'] ?? '';
    }
    return VoiceTrack(
      id: j['id'] as String? ?? '',
      title: j['title'] as String? ?? 'YouTube Music',
      sourceUrl: j['source_url'] as String? ?? '',
      embedUrl: embedUrl,
      isPlaylist: isPlaylist,
      playlistId: playlistId,
    );
  }
}

const kVoiceJamTopic = 'coora-jam';

bool sameVoiceTrack(VoiceTrack a, VoiceTrack b) {
  if (a.isPurePlaylist || b.isPurePlaylist) {
    return a.isPurePlaylist &&
        b.isPurePlaylist &&
        a.playlistId == b.playlistId;
  }
  if (a.id.isNotEmpty && b.id.isNotEmpty) return a.id == b.id;
  return a.embedUrl == b.embedUrl;
}

VoiceTrack voiceTrackFromVideoId(String videoId, {String? title}) {
  final clean = title?.trim() ?? '';
  return VoiceTrack(
    id: videoId,
    title: clean.isNotEmpty ? clean : 'YouTube Music ($videoId)',
    sourceUrl: 'https://music.youtube.com/watch?v=$videoId',
    embedUrl: 'https://www.youtube.com/embed/$videoId?autoplay=1&rel=0',
  );
}

final _fallbackTitlePattern = RegExp(r'^YouTube Music \([a-zA-Z0-9_-]{6,}\)$');

bool isFallbackTrackTitle(String title) {
  final trimmed = title.trim();
  return trimmed.isEmpty ||
      trimmed == 'YouTube Music' ||
      trimmed == 'YouTube Music Playlist' ||
      _fallbackTitlePattern.hasMatch(trimmed);
}

/// Menghasilkan endpoint oEmbed resmi YouTube (mendukung CORS langsung dari browser).
String youtubeOEmbedUrl(VoiceTrack track) {
  final targetUrl = track.isPurePlaylist
      ? 'https://www.youtube.com/playlist?list=${track.playlistId}'
      : 'https://www.youtube.com/watch?v=${track.id}';
  return Uri.https('www.youtube.com', '/oembed', {
    'url': targetUrl,
    'format': 'json',
  }).toString();
}

String _decodeHtmlEntities(String raw) => raw.replaceAllMapped(
  RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'),
  (m) {
    final code = m.group(1)!;
    switch (code) {
      case 'amp':
        return '&';
      case 'quot':
        return '"';
      case 'apos':
        return "'";
      case 'lt':
        return '<';
      case 'gt':
        return '>';
    }
    if (code.startsWith('#x') || code.startsWith('#X')) {
      final v = int.tryParse(code.substring(2), radix: 16);
      if (v != null) return String.fromCharCode(v);
    } else if (code.startsWith('#')) {
      final v = int.tryParse(code.substring(1));
      if (v != null) return String.fromCharCode(v);
    }
    return m.group(0)!;
  },
);

/// Merapikan judul lagu & artis tanpa menduplikasi nama artis atau sufiks `- Topic`.
String? formatYouTubeTitle(String? rawTitle, {String? rawAuthor}) {
  final title = rawTitle?.trim() ?? '';
  if (title.isEmpty) return null;
  final author = (rawAuthor ?? '')
      .trim()
      .replaceFirst(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
      .trim();
  if (author.isNotEmpty &&
      !title.toLowerCase().contains(author.toLowerCase()) &&
      !title.contains(' - ') &&
      !title.contains(' — ')) {
    return '$title — $author';
  }
  return title;
}

/// Membaca judul dari JSON YouTube oEmbed, termasuk fallback atribut `title` di iframe `html`.
String? parseYouTubeOEmbedTitle(Map<String, dynamic> json) {
  var rawTitle = (json['title'] as String?)?.trim() ?? '';
  if (rawTitle.isEmpty) {
    final html = json['html'] as String? ?? '';
    final match = RegExp(r'title="([^"]+)"').firstMatch(html);
    if (match != null) {
      rawTitle = _decodeHtmlEntities(match.group(1)!).trim();
    }
  }
  return formatYouTubeTitle(
    rawTitle,
    rawAuthor: json['author_name'] as String?,
  );
}

/// Mengurai daftar ID lagu playlist menjadi item antrean terpisah menggantikan entri playlist.
({
  List<VoiceTrack> queue,
  VoiceTrack activeTrack,
  List<VoiceTrack> expandedTracks,
}) expandPlaylistInQueue(
  List<VoiceTrack> existingQueue,
  VoiceTrack playlistTrack,
  List<String> rawVideoIds, {
  String? activeVideoId,
  String? activeTitle,
  int maxTracks = 40,
}) {
  final cleanActiveId =
      (activeVideoId != null && _ytIdPattern.hasMatch(activeVideoId.trim()))
      ? activeVideoId.trim()
      : (!playlistTrack.isPurePlaylist && _ytIdPattern.hasMatch(playlistTrack.id))
      ? playlistTrack.id
      : null;

  final validIds = <String>[];
  final seenIds = <String>{};
  for (final raw in rawVideoIds) {
    final id = raw.trim();
    if (_ytIdPattern.hasMatch(id) && seenIds.add(id)) {
      validIds.add(id);
      if (validIds.length >= maxTracks) break;
    }
  }
  if (cleanActiveId != null && !seenIds.contains(cleanActiveId)) {
    if (validIds.length >= maxTracks && validIds.isNotEmpty) {
      validIds[validIds.length - 1] = cleanActiveId;
    } else {
      validIds.insert(0, cleanActiveId);
    }
  }
  if (validIds.isEmpty) {
    return (
      queue: existingQueue,
      activeTrack: playlistTrack,
      expandedTracks: const [],
    );
  }

  final knownTitles = <String, String>{};
  for (final item in existingQueue) {
    if (!item.isPurePlaylist &&
        item.id.isNotEmpty &&
        !isFallbackTrackTitle(item.title)) {
      knownTitles[item.id] = item.title;
    }
  }
  if (!playlistTrack.isPurePlaylist &&
      playlistTrack.id.isNotEmpty &&
      !isFallbackTrackTitle(playlistTrack.title)) {
    knownTitles.putIfAbsent(playlistTrack.id, () => playlistTrack.title);
  }
  final cleanActiveTitle = activeTitle?.trim() ?? '';
  if (cleanActiveId != null &&
      cleanActiveTitle.isNotEmpty &&
      !isFallbackTrackTitle(cleanActiveTitle)) {
    knownTitles[cleanActiveId] = cleanActiveTitle;
  }

  final expandedTracks = [
    for (final id in validIds)
      voiceTrackFromVideoId(id, title: knownTitles[id]),
  ];

  final playlistIdx = existingQueue.indexWhere(
    (t) =>
        t.embedUrl == playlistTrack.embedUrl ||
        (playlistTrack.hasPlaylist && t.playlistId == playlistTrack.playlistId),
  );

  final merged = <VoiceTrack>[];
  var inserted = false;
  bool containsTrack(VoiceTrack candidate) =>
      merged.any((m) => sameVoiceTrack(m, candidate));

  for (var i = 0; i < existingQueue.length; i++) {
    final item = existingQueue[i];
    if (i == playlistIdx) {
      inserted = true;
      for (final exp in expandedTracks) {
        if (!containsTrack(exp)) merged.add(exp);
      }
    } else if (playlistTrack.hasPlaylist &&
        item.playlistId == playlistTrack.playlistId) {
      continue;
    } else if (!containsTrack(item)) {
      merged.add(item);
    }
  }
  if (!inserted) {
    for (final exp in expandedTracks) {
      if (!containsTrack(exp)) merged.add(exp);
    }
  }

  final activeTrack = merged.firstWhere(
    (t) => cleanActiveId != null && t.id == cleanActiveId,
    orElse: () => expandedTracks.first,
  );
  return (
    queue: merged,
    activeTrack: activeTrack,
    expandedTracks: expandedTracks,
  );
}

/// Mencatat lagu yang diputar ke daftar baru diputar (terbaru dulu, unik, dibatasi [maxItems]).
List<VoiceTrack> recordRecentTrack(
  List<VoiceTrack> existing,
  VoiceTrack played, {
  int maxItems = 8,
}) {
  if (played.embedUrl.isEmpty) return existing;
  final next = <VoiceTrack>[
    played,
    for (final item in existing)
      if (!sameVoiceTrack(item, played)) item,
  ];
  return next.length > maxItems ? next.sublist(0, maxItems) : next;
}

class VoiceJamState {
  const VoiceJamState({
    this.track,
    this.queue = const [],
    this.playing = false,
    this.positionSec = 0,
    this.updatedAtMs = 0,
    this.hostId = '',
    this.hostName = '',
    this.revision = 0,
    this.exactPositionSec,
    this.localAnchorMs = 0,
  });

  final VoiceTrack? track;
  final List<VoiceTrack> queue;
  final bool playing;
  final int positionSec;
  final int updatedAtMs;
  final String hostId;
  final String hostName;
  final int revision;
  final double? exactPositionSec;
  final int localAnchorMs;

  bool get isActive => track != null;

  double currentPositionExactSec({DateTime? now}) {
    if (track == null) return 0;
    final base = math.max(0.0, exactPositionSec ?? positionSec.toDouble());
    if (!playing) return base;
    final anchor = localAnchorMs > 0 ? localAnchorMs : updatedAtMs;
    if (anchor <= 0) return base;
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final elapsedMs = nowMs - anchor;
    if (elapsedMs <= 0) return base;
    return base + (elapsedMs / 1000.0);
  }

  int currentPositionSec({DateTime? now}) {
    if (track == null) return 0;
    return currentPositionExactSec(now: now).floor();
  }

  VoiceJamState snapshotNow({
    DateTime? now,
    double? exactPosOverride,
    bool? playingOverride,
  }) {
    final snap = now ?? DateTime.now();
    final nowMs = snap.millisecondsSinceEpoch;
    final exact = math.max(
      0.0,
      exactPosOverride ?? currentPositionExactSec(now: snap),
    );
    return copyWith(
      playing: playingOverride ?? playing,
      positionSec: exact.floor(),
      exactPositionSec: exact,
      updatedAtMs: nowMs,
      localAnchorMs: nowMs,
    );
  }

  VoiceJamState copyWith({
    VoiceTrack? track,
    List<VoiceTrack>? queue,
    bool? playing,
    int? positionSec,
    int? updatedAtMs,
    String? hostId,
    String? hostName,
    int? revision,
    double? exactPositionSec,
    int? localAnchorMs,
  }) => VoiceJamState(
    track: track ?? this.track,
    queue: queue ?? this.queue,
    playing: playing ?? this.playing,
    positionSec: positionSec ?? this.positionSec,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    hostId: hostId ?? this.hostId,
    hostName: hostName ?? this.hostName,
    revision: revision ?? this.revision,
    exactPositionSec:
        exactPositionSec ??
        (positionSec != null ? positionSec.toDouble() : this.exactPositionSec),
    localAnchorMs: localAnchorMs ?? this.localAnchorMs,
  );

  Map<String, dynamic> toJson() => {
    if (track != null) 'track': track!.toJson(),
    'queue': [for (final t in queue) t.toJson()],
    'playing': playing,
    'position_sec': positionSec,
    'exact_position_sec': exactPositionSec ?? positionSec.toDouble(),
    'updated_at_ms': updatedAtMs,
    'host_id': hostId,
    'host_name': hostName,
    'revision': revision,
  };

  factory VoiceJamState.fromJson(Map<String, dynamic> j) {
    final rawTrack = j['track'];
    final posSec = (j['position_sec'] as num?)?.toInt() ?? 0;
    return VoiceJamState(
      track: rawTrack is Map
          ? VoiceTrack.fromJson(Map<String, dynamic>.from(rawTrack))
          : null,
      queue: [
        for (final item in (j['queue'] as List? ?? const []).whereType<Map>())
          VoiceTrack.fromJson(Map<String, dynamic>.from(item)),
      ],
      playing: j['playing'] == true,
      positionSec: posSec,
      exactPositionSec:
          (j['exact_position_sec'] as num?)?.toDouble() ?? posSec.toDouble(),
      updatedAtMs: (j['updated_at_ms'] as num?)?.toInt() ?? 0,
      hostId: j['host_id'] as String? ?? '',
      hostName: j['host_name'] as String? ?? '',
      revision: (j['revision'] as num?)?.toInt() ?? 0,
    );
  }
}

class VoiceJamSync {
  const VoiceJamSync({
    required this.trackId,
    required this.playing,
    required this.exactPositionSec,
    required this.revision,
    this.hostId = '',
    this.updatedAtMs = 0,
  });

  final String trackId;
  final bool playing;
  final double exactPositionSec;
  final int revision;
  final String hostId;
  final int updatedAtMs;

  Map<String, dynamic> toJson() => {
    'track_id': trackId,
    'playing': playing,
    'exact_position_sec': exactPositionSec,
    'position_sec': exactPositionSec.floor(),
    'revision': revision,
    'host_id': hostId,
    'updated_at_ms': updatedAtMs,
  };

  factory VoiceJamSync.fromJson(Map<String, dynamic> j) => VoiceJamSync(
    trackId: j['track_id'] as String? ?? '',
    playing: j['playing'] == true,
    exactPositionSec:
        (j['exact_position_sec'] as num?)?.toDouble() ??
        (j['position_sec'] as num?)?.toDouble() ??
        0.0,
    revision: (j['revision'] as num?)?.toInt() ?? 0,
    hostId: j['host_id'] as String? ?? '',
    updatedAtMs: (j['updated_at_ms'] as num?)?.toInt() ?? 0,
  );
}

class VoiceJamPacket {
  const VoiceJamPacket({required this.type, this.state, this.sync});
  final String type;
  final VoiceJamState? state;
  final VoiceJamSync? sync;
}

String encodeJamPacket(
  String type, {
  VoiceJamState? state,
  VoiceJamSync? sync,
}) => jsonEncode({
  'type': type,
  if (state != null) 'state': state.toJson(),
  if (sync != null) 'sync': sync.toJson(),
});

VoiceJamPacket? parseJamPacket(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) return null;
    final type = decoded['type'];
    if (type is! String) return null;
    if (type == 'jam.request' || type == 'jam.stop') {
      return VoiceJamPacket(type: type);
    }
    if (type == 'jam.state') {
      final rawState = decoded['state'];
      if (rawState is! Map) return null;
      return VoiceJamPacket(
        type: type,
        state: VoiceJamState.fromJson(Map<String, dynamic>.from(rawState)),
      );
    }
    if (type == 'jam.sync') {
      final rawSync = decoded['sync'];
      if (rawSync is! Map) return null;
      return VoiceJamPacket(
        type: type,
        sync: VoiceJamSync.fromJson(Map<String, dynamic>.from(rawSync)),
      );
    }
    return null;
  } catch (_) {
    return null;
  }
}

bool shouldSeekForJamDrift({
  required double localSec,
  required double targetSec,
  double thresholdSec = 1.6,
}) => (localSec - targetSec).abs() >= thresholdSec;

/// Membangun URL embed YouTube dengan kontrol JS API, posisi awal, dan origin untuk sinkronisasi Jam.
String buildSyncedEmbedUrl(
  VoiceTrack track, {
  int startSeconds = 0,
  bool autoplay = true,
  bool mute = false,
  String? origin,
}) {
  final uri = Uri.tryParse(track.embedUrl);
  if (uri == null) return track.embedUrl;
  final params = Map<String, String>.from(uri.queryParameters);
  params['enablejsapi'] = '1';
  params['rel'] = '0';
  params['autoplay'] = autoplay ? '1' : '0';
  params['mute'] = mute ? '1' : '0';
  if (uri.path != '/embed/videoseries' && startSeconds > 0) {
    params['start'] = '$startSeconds';
  } else {
    params.remove('start');
  }
  final cleanOrigin = origin?.trim() ?? '';
  if (cleanOrigin.isNotEmpty) {
    params['origin'] = cleanOrigin;
  }
  return uri.replace(queryParameters: params).toString();
}

final _ytIdPattern = RegExp(r'^[a-zA-Z0-9_-]{11}$');
final _ytListPattern = RegExp(r'^[a-zA-Z0-9_-]{6,}$');

/// Mengurai tautan YouTube Music atau YouTube (lagu atau playlist) menjadi [VoiceTrack] embed.
VoiceTrack? parseYouTubeMusicInput(String raw, {String? customTitle}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  const validHosts = {
    'music.youtube.com',
    'www.youtube.com',
    'youtube.com',
    'm.youtube.com',
    'youtu.be',
  };
  if (!validHosts.contains(host)) return null;

  String? videoId;
  if (host == 'youtu.be') {
    final seg = uri.pathSegments.where((s) => s.isNotEmpty).firstOrNull;
    if (seg != null && _ytIdPattern.hasMatch(seg)) videoId = seg;
  } else {
    final v = uri.queryParameters['v'];
    if (v != null && _ytIdPattern.hasMatch(v)) {
      videoId = v;
    } else if (uri.pathSegments.length >= 2 &&
        (uri.pathSegments[0] == 'shorts' ||
            uri.pathSegments[0] == 'embed' ||
            uri.pathSegments[0] == 'live')) {
      final candidate = uri.pathSegments[1];
      if (_ytIdPattern.hasMatch(candidate)) videoId = candidate;
    }
  }

  final rawList = uri.queryParameters['list'];
  final playlistId =
      (rawList != null && _ytListPattern.hasMatch(rawList)) ? rawList : null;

  final cleanCustom = customTitle?.trim() ?? '';
  if (videoId != null) {
    final listParam = playlistId != null ? '&list=$playlistId' : '';
    return VoiceTrack(
      id: videoId,
      title: cleanCustom.isNotEmpty ? cleanCustom : 'YouTube Music ($videoId)',
      sourceUrl: trimmed,
      embedUrl:
          'https://www.youtube.com/embed/$videoId?autoplay=1&rel=0$listParam',
      isPlaylist: playlistId != null,
      playlistId: playlistId ?? '',
    );
  }

  if (playlistId != null) {
    return VoiceTrack(
      id: playlistId,
      title: cleanCustom.isNotEmpty ? cleanCustom : 'YouTube Music Playlist',
      sourceUrl: trimmed,
      embedUrl:
          'https://www.youtube.com/embed/videoseries?list=$playlistId&autoplay=1&rel=0',
      isPlaylist: true,
      playlistId: playlistId,
    );
  }

  return null;
}

/// Membuat URL pencarian YouTube Music untuk membuka hasil judul lagu di tab baru.
String? youtubeMusicSearchUrl(String query) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return null;
  return Uri.https('music.youtube.com', '/search', {'q': trimmed}).toString();
}
