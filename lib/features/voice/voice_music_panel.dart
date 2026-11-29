import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import '../../app/theme.dart';
import '../../shared/ui.dart';
import 'voice_controller.dart';
import 'voice_music.dart';
import 'youtube_player_bridge.dart';

class MusicIconBadge extends StatelessWidget {
  const MusicIconBadge({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: C.accentSubtle,
      shape: BoxShape.circle,
    ),
    alignment: Alignment.center,
    child: Icon(
      Icons.music_note_rounded,
      size: size * .65,
      color: C.primary,
    ),
  );
}

enum _MusicTab { recent, queue }

class VoiceMusicPanel extends StatefulWidget {
  const VoiceMusicPanel({
    super.key,
    required this.workspaceId,
    required this.voice,
    required this.inThisVoice,
    required this.onJoinVoice,
    required this.onClose,
  });

  final String workspaceId;
  final VoiceController voice;
  final bool inThisVoice;
  final Future<void> Function() onJoinVoice;
  final VoidCallback onClose;

  @override
  State<VoiceMusicPanel> createState() => _VoiceMusicPanelState();
}

class _VoiceMusicPanelState extends State<VoiceMusicPanel> {
  final _urlCtrl = TextEditingController();
  final Map<String, String> _titleCache = {};
  final Map<String, Future<String?>> _titleInFlight = {};
  final Set<String> _resolvingKeys = {};

  List<VoiceTrack> _localQueue = [];
  VoiceTrack? _localCurrent;
  bool _localPlaying = true;
  int _localSyncNonce = 0;
  List<VoiceTrack> _recent = [];
  _MusicTab _tab = _MusicTab.recent;
  String? _error;
  // Volume pemutar milik Coora (0-100), disimpan per browser.
  static const _volumeKey = 'coora.music.volume';
  int _volume = 100;
  String _previewKey = '';
  String? _previewTitle;
  bool _previewLoading = false;
  bool _joiningJam = false;

  web.HTMLDivElement? _playerHostEl;
  bool _playerMounted = false;
  int _mountSeq = 0;
  int _playerMountId = 0;
  VoiceTrack? _lastLoadedTrack;
  int _lastLoadedNonce = -1;
  int _lastSeekNonce = -1;
  bool? _lastPlayerPlaying;
  bool? _lastPlayerMuted;
  String? _lastRecordedJamUrl;
  Timer? _driftTimer;
  bool _pendingSnapToJam = false;
  bool _hasReceivedHostPlaying = false;
  DateTime _suppressHostReportUntil = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastDriftSeekAt = DateTime.fromMillisecondsSinceEpoch(0);

  String get _prefKey => 'coora.voice.music.${widget.workspaceId}';
  String get _recentPrefKey => 'coora.voice.music.recent.${widget.workspaceId}';

  ({double? positionSec, int? playerState}) _readLocalPlayerSnapshot() {
    if (!_playerMounted) return (positionSec: null, playerState: null);
    return (
      positionSec: YouTubePlayerBridge.currentTimeSec(),
      playerState: YouTubePlayerBridge.playerState(),
    );
  }

  @override
  void initState() {
    super.initState();
    modalOverlayCount.addListener(_syncPlayerPointerEvents);
    _urlCtrl.addListener(_onInputChanged);
    widget.voice.addListener(_onVoiceChanged);
    widget.voice.localJamPlayerReader = _readLocalPlayerSnapshot;
    _driftTimer = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) => _checkListenerDrift(),
    );
    _loadPrefs();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPlayerPointerEvents();
  }

  void _syncPlayerPointerEvents() {
    final host = _playerHostEl;
    if (host == null || !mounted) return;
    final routeHidden = ModalRoute.of(context)?.isCurrent == false;
    final blocked = modalOverlayCount.value > 0 || routeHidden;
    host.style.pointerEvents = blocked ? 'none' : 'auto';
  }

  @override
  void didUpdateWidget(covariant VoiceMusicPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.voice != widget.voice) {
      oldWidget.voice.removeListener(_onVoiceChanged);
      if (oldWidget.voice.localJamPlayerReader == _readLocalPlayerSnapshot) {
        oldWidget.voice.localJamPlayerReader = null;
      }
      widget.voice.addListener(_onVoiceChanged);
      widget.voice.localJamPlayerReader = _readLocalPlayerSnapshot;
    }
    if (oldWidget.workspaceId != widget.workspaceId) {
      _mountSeq++;
      YouTubePlayerBridge.unmount();
      _playerMounted = false;
      _playerHostEl = null;
      _lastLoadedTrack = null;
      _lastLoadedNonce = -1;
      _lastSeekNonce = -1;
      _lastPlayerPlaying = null;
      _lastPlayerMuted = null;
      _pendingSnapToJam = false;
      _hasReceivedHostPlaying = false;
      _suppressHostReportUntil = DateTime.fromMillisecondsSinceEpoch(0);
      _lastDriftSeekAt = DateTime.fromMillisecondsSinceEpoch(0);
      _playerMountId++;
      _localQueue = [];
      _localCurrent = null;
      _localPlaying = true;
      _localSyncNonce = 0;
      _recent = [];
      _lastRecordedJamUrl = null;
      _loadPrefs();
    } else if (oldWidget.inThisVoice != widget.inThisVoice) {
      _syncRecentFromActiveJam(notifyState: false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncPlayerToState();
      });
    }
  }

  @override
  void dispose() {
    modalOverlayCount.removeListener(_syncPlayerPointerEvents);
    _mountSeq++;
    _driftTimer?.cancel();
    _driftTimer = null;
    YouTubePlayerBridge.unmount();
    if (widget.voice.localJamPlayerReader == _readLocalPlayerSnapshot) {
      widget.voice.localJamPlayerReader = null;
    }
    widget.voice.removeListener(_onVoiceChanged);
    _urlCtrl
      ..removeListener(_onInputChanged)
      ..dispose();
    super.dispose();
  }

  String _cacheKey(VoiceTrack t) =>
      t.isPurePlaylist ? 'pl:${t.playlistId}' : 'v:${t.id}';

  Future<String?> _fetchOEmbedTitle(VoiceTrack track) {
    if (track.id.isEmpty) return Future.value(null);
    final key = _cacheKey(track);
    final cached = _titleCache[key];
    if (cached != null) return Future.value(cached);
    return _titleInFlight[key] ??= () async {
      try {
        final resp = await http
            .get(Uri.parse(youtubeOEmbedUrl(track)))
            .timeout(const Duration(seconds: 6));
        if (resp.statusCode == 200) {
          final decoded = jsonDecode(resp.body);
          if (decoded is Map) {
            final title = parseYouTubeOEmbedTitle(
              Map<String, dynamic>.from(decoded),
            );
            if (title != null && title.isNotEmpty) {
              _titleCache[key] = title;
              return title;
            }
          }
        }
      } catch (_) {
      } finally {
        _titleInFlight.remove(key);
      }
      return null;
    }();
  }

  void _onInputChanged() {
    if (!mounted) return;
    final parsed = parseYouTubeMusicInput(_urlCtrl.text);
    final nextKey = parsed == null ? '' : _cacheKey(parsed);
    if (nextKey == _previewKey) {
      if (_error != null) setState(() => _error = null);
      return;
    }
    _previewKey = nextKey;
    if (parsed == null) {
      setState(() {
        _previewTitle = null;
        _previewLoading = false;
        if (_error != null) _error = null;
      });
      return;
    }
    final cached = _titleCache[nextKey];
    if (cached != null) {
      setState(() {
        _previewTitle = cached;
        _previewLoading = false;
        if (_error != null) _error = null;
      });
      return;
    }
    setState(() {
      _previewTitle = null;
      _previewLoading = true;
      if (_error != null) _error = null;
    });
    unawaited(() async {
      final title = await _fetchOEmbedTitle(parsed);
      if (!mounted || _previewKey != nextKey) return;
      setState(() {
        _previewLoading = false;
        _previewTitle = title;
      });
    }());
  }

  void _applyResolvedTitles(Map<String, String> resolvedById) {
    if (!mounted || resolvedById.isEmpty) return;

    var localQueueChanged = false;
    var recentChanged = false;

    VoiceTrack maybeUpgrade(VoiceTrack t, void Function() markDirty) {
      if (!isFallbackTrackTitle(t.title)) return t;
      final title = resolvedById[t.id];
      if (title != null && title.trim().isNotEmpty && title != t.title) {
        markDirty();
        return t.copyWith(title: title.trim());
      }
      return t;
    }

    final nextCurrent = _localCurrent == null
        ? null
        : maybeUpgrade(_localCurrent!, () => localQueueChanged = true);
    final nextQueue = [
      for (final item in _localQueue)
        maybeUpgrade(item, () => localQueueChanged = true),
    ];
    final nextRecent = [
      for (final item in _recent)
        maybeUpgrade(item, () => recentChanged = true),
    ];

    if (localQueueChanged || recentChanged) {
      setState(() {
        if (localQueueChanged) {
          _localCurrent = nextCurrent;
          _localQueue = nextQueue;
        }
        if (recentChanged) {
          _recent = nextRecent;
        }
      });
      if (localQueueChanged) _saveLocalQueue();
      if (recentChanged) _saveRecent(nextRecent);
    }

    if (widget.inThisVoice && widget.voice.isJamming) {
      widget.voice.jamUpdateTrackTitles(resolvedById);
    }
  }

  void _resolveTitlesForTracks(List<VoiceTrack> tracks) {
    final pending = <VoiceTrack>[];
    final immediate = <String, String>{};
    final seen = <String>{};
    for (final t in tracks) {
      if (t.id.isEmpty || !isFallbackTrackTitle(t.title)) continue;
      final key = _cacheKey(t);
      final cached = _titleCache[key];
      if (cached != null) {
        immediate[t.id] = cached;
        continue;
      }
      if (_resolvingKeys.contains(key) || !seen.add(key)) continue;
      pending.add(t);
    }
    if (immediate.isNotEmpty) {
      _applyResolvedTitles(immediate);
    }
    if (pending.isEmpty) return;
    for (final t in pending) {
      _resolvingKeys.add(_cacheKey(t));
    }
    unawaited(() async {
      try {
        for (var i = 0; i < pending.length; i += 5) {
          if (!mounted) return;
          final end = i + 5 > pending.length ? pending.length : i + 5;
          final chunk = pending.sublist(i, end);
          final resolved = <String, String>{};
          await Future.wait([
            for (final item in chunk)
              () async {
                final title = await _fetchOEmbedTitle(item);
                if (title != null && title.isNotEmpty) {
                  resolved[item.id] = title;
                }
              }(),
          ]);
          if (!mounted) return;
          if (resolved.isNotEmpty) {
            _applyResolvedTitles(resolved);
          }
        }
      } finally {
        for (final t in pending) {
          _resolvingKeys.remove(_cacheKey(t));
        }
      }
    }());
  }

  void _syncRecentFromActiveJam({bool notifyState = true}) {
    final jam = widget.inThisVoice ? widget.voice.jam : null;
    final jamTrack = jam?.track;
    if (jam != null && jam.isActive && jamTrack != null) {
      if (_lastRecordedJamUrl != jamTrack.embedUrl) {
        _lastRecordedJamUrl = jamTrack.embedUrl;
        _recordRecent(jamTrack, notifyState: notifyState);
      }
    } else {
      _lastRecordedJamUrl = null;
    }
  }

  void _onVoiceChanged() {
    if (!mounted) return;
    final jam = widget.inThisVoice ? widget.voice.jam : null;
    final jamTrack = jam?.track;
    if (jam != null && jam.isActive && jamTrack != null) {
      _syncRecentFromActiveJam(notifyState: false);
      if (isFallbackTrackTitle(jamTrack.title) ||
          jam.queue.any((t) => isFallbackTrackTitle(t.title))) {
        _resolveTitlesForTracks([jamTrack, ...jam.queue]);
      }
    } else {
      _lastRecordedJamUrl = null;
    }
    _syncPlayerToState();
    setState(() {});
  }

  Future<void> _mountInitialPlayer(
    web.HTMLDivElement host,
    VoiceTrack initialTrack, {
    required double startSeconds,
    required bool autoplay,
    required bool mute,
    required int nonce,
    required int seekNonce,
  }) async {
    _playerHostEl = host;
    _playerMounted = false;
    _lastLoadedTrack = initialTrack;
    _lastLoadedNonce = nonce;
    _lastSeekNonce = seekNonce;
    _lastPlayerPlaying = autoplay;
    _lastPlayerMuted = mute;
    _pendingSnapToJam =
        widget.inThisVoice && (widget.voice.jam?.isActive ?? false);
    _hasReceivedHostPlaying = false;
    _suppressHostReportUntil = DateTime.now().add(
      const Duration(milliseconds: 1500),
    );
    final myMount = ++_mountSeq;
    try {
      await YouTubePlayerBridge.mount(
        host,
        videoId: initialTrack.isPurePlaylist ? '' : initialTrack.id,
        playlistId: initialTrack.playlistId,
        startSeconds: startSeconds,
        autoplay: autoplay,
        mute: mute,
        onPlaylistLoaded: _handlePlaylistLoaded,
        onTrackMetadata: _handleTrackMetadata,
        onTrackEnded: _handleTrackEnded,
        onPlayerStateChange: _handlePlayerStateChange,
      );
    } catch (_) {
      return;
    }
    if (!mounted || myMount != _mountSeq) return;
    _playerMounted = true;
    YouTubePlayerBridge.setVolume(_volume);
    _syncPlayerToState();
  }

  void _setVolume(double v) {
    final next = v.round().clamp(0, 100);
    if (next == _volume) return;
    setState(() => _volume = next);
    YouTubePlayerBridge.setVolume(next);
  }

  Future<void> _saveVolume() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(_volumeKey, _volume);
  }

  /// Slider volume Coora. Popover volume bawaan YouTube di pemutar sempit
  /// vertikal dan langsung hilang saat kursor bergerak, jadi kontrolnya
  /// dipindah ke luar iframe.
  Widget _volumeRow() => Row(
    children: [
      Icon(
        _volume == 0 ? Icons.volume_off_outlined : Icons.volume_up_outlined,
        size: 18,
        color: C.icon,
      ),
      Expanded(
        child: Semantics(
          label: tr('Volume musik', 'Music volume'),
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              activeTrackColor: C.primary,
              inactiveTrackColor: C.border,
              thumbColor: C.primary,
              overlayColor: C.primary.withValues(alpha: .12),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            ),
            child: Slider(
              value: _volume.toDouble(),
              min: 0,
              max: 100,
              onChanged: _setVolume,
              onChangeEnd: (_) => _saveVolume(),
            ),
          ),
        ),
      ),
      SizedBox(
        width: 34,
        child: Text(
          '$_volume',
          textAlign: TextAlign.right,
          style: T.small,
        ),
      ),
    ],
  );

  void _syncPlayerToState() {
    final jam = widget.inThisVoice ? widget.voice.jam : null;
    final isRoomJam = widget.inThisVoice && (jam?.isActive ?? false);
    final track = isRoomJam ? jam!.track : _localCurrent;
    final isPlaying = isRoomJam ? jam!.playing : _localPlaying;
    final isMuted = isRoomJam ? widget.voice.jamMuted : false;
    final startSec = isRoomJam ? jam!.currentPositionExactSec() : 0.0;
    final nonce = isRoomJam ? widget.voice.jamSyncNonce : _localSyncNonce;
    final seekNonce = isRoomJam ? widget.voice.jamSeekNonce : 0;

    if (track == null) {
      if (_playerMounted || _playerHostEl != null) {
        _mountSeq++;
        YouTubePlayerBridge.unmount();
        _playerMounted = false;
        _playerHostEl = null;
        _lastLoadedTrack = null;
        _lastLoadedNonce = -1;
        _lastSeekNonce = -1;
        _lastPlayerPlaying = null;
        _lastPlayerMuted = null;
        _pendingSnapToJam = false;
        _hasReceivedHostPlaying = false;
        _suppressHostReportUntil = DateTime.fromMillisecondsSinceEpoch(0);
        _playerMountId++;
      }
      return;
    }

    if (!_playerMounted || _playerHostEl == null) return;

    final prev = _lastLoadedTrack;
    final nonceChanged = _lastLoadedNonce != nonce;
    final trackDiff = prev == null || !sameVoiceTrack(prev, track);
    final currentPlayerVid = YouTubePlayerBridge.currentVideoId();
    final expandedToAlreadyPlayingTrack =
        prev != null &&
        prev.hasPlaylist &&
        !track.isPurePlaylist &&
        track.id.isNotEmpty &&
        currentPlayerVid == track.id &&
        !nonceChanged;

    if (expandedToAlreadyPlayingTrack) {
      _lastLoadedTrack = track;
    } else if (trackDiff || nonceChanged) {
      _lastLoadedTrack = track;
      _lastLoadedNonce = nonce;
      _lastSeekNonce = seekNonce;
      _lastPlayerPlaying = isPlaying;
      _lastPlayerMuted = isMuted;
      _pendingSnapToJam = isRoomJam;
      _hasReceivedHostPlaying = false;
      _suppressHostReportUntil = DateTime.now().add(
        const Duration(milliseconds: 1500),
      );
      unawaited(
        YouTubePlayerBridge.load(
          videoId: track.isPurePlaylist ? '' : track.id,
          playlistId: track.playlistId,
          startSeconds: startSec,
          autoplay: isPlaying,
          mute: isMuted,
        ),
      );
      return;
    }

    final seekChanged = isRoomJam && _lastSeekNonce != seekNonce;
    final playChanged = _lastPlayerPlaying != isPlaying;
    if (seekChanged) {
      _lastSeekNonce = seekNonce;
      _suppressHostReportUntil = DateTime.now().add(
        const Duration(milliseconds: 900),
      );
      YouTubePlayerBridge.seekTo(startSec);
      if (isPlaying) {
        _pendingSnapToJam = true;
      }
    }
    if (playChanged) {
      _lastPlayerPlaying = isPlaying;
      _suppressHostReportUntil = DateTime.now().add(
        const Duration(milliseconds: 900),
      );
      if (isRoomJam) {
        YouTubePlayerBridge.seekTo(startSec);
        if (isPlaying) {
          _pendingSnapToJam = true;
        }
      }
      YouTubePlayerBridge.setPlaying(isPlaying);
    }
    if (_lastPlayerMuted != isMuted) {
      _lastPlayerMuted = isMuted;
      YouTubePlayerBridge.setMuted(isMuted);
    }
  }

  void _handlePlayerStateChange(int state) {
    if (!mounted || !widget.inThisVoice) return;
    final jam = widget.voice.jam;
    if (jam == null || !jam.isActive) return;
    if (widget.voice.isJamHost) {
      final now = DateTime.now();
      if (state == 1) {
        _hasReceivedHostPlaying = true;
        final pos =
            YouTubePlayerBridge.currentTimeSec() ??
            jam.currentPositionExactSec();
        final effectivePlaying = now.isAfter(_suppressHostReportUntil)
            ? true
            : jam.playing;
        if (!effectivePlaying) {
          YouTubePlayerBridge.setPlaying(false);
        }
        widget.voice.jamReportHostPlayback(
          positionSec: pos,
          isPlaying: effectivePlaying,
        );
      } else if (state == 2 &&
          _hasReceivedHostPlaying &&
          now.isAfter(_suppressHostReportUntil)) {
        final pos =
            YouTubePlayerBridge.currentTimeSec() ??
            jam.currentPositionExactSec();
        widget.voice.jamReportHostPlayback(positionSec: pos, isPlaying: false);
      }
      return;
    }
    if (state == 1 && _pendingSnapToJam) {
      _pendingSnapToJam = false;
      final target = jam.currentPositionExactSec();
      final local = YouTubePlayerBridge.currentTimeSec();
      if (local == null ||
          shouldSeekForJamDrift(
            localSec: local,
            targetSec: target,
            thresholdSec: 0.75,
          )) {
        _lastDriftSeekAt = DateTime.now();
        YouTubePlayerBridge.seekTo(target);
      }
    } else if ((state == -2 || state == 5) && jam.playing) {
      YouTubePlayerBridge.setPlaying(true);
    }
  }

  void _checkListenerDrift() {
    if (!mounted || !_playerMounted || !widget.inThisVoice) return;
    final jam = widget.voice.jam;
    if (jam == null || !jam.isActive || widget.voice.isJamHost) return;
    final ytState = YouTubePlayerBridge.playerState();
    if (ytState == 3 || ytState == 0) return;
    final target = jam.currentPositionExactSec();
    final now = DateTime.now();
    if (jam.playing && (ytState == 2 || ytState == 5)) {
      if (now.difference(_lastDriftSeekAt) >= const Duration(seconds: 2)) {
        _lastDriftSeekAt = now;
        _pendingSnapToJam = true;
        YouTubePlayerBridge.seekTo(target);
        YouTubePlayerBridge.setPlaying(true);
      }
      return;
    }
    if (!jam.playing && ytState == 1) {
      _lastDriftSeekAt = now;
      YouTubePlayerBridge.setPlaying(false);
      YouTubePlayerBridge.seekTo(target);
      return;
    }
    if (ytState != 1 && ytState != 2) return;
    final local = YouTubePlayerBridge.currentTimeSec();
    if (local == null) return;
    final threshold = jam.playing ? 1.6 : 0.9;
    if (shouldSeekForJamDrift(
          localSec: local,
          targetSec: target,
          thresholdSec: threshold,
        ) &&
        now.difference(_lastDriftSeekAt) >= const Duration(seconds: 3)) {
      _lastDriftSeekAt = now;
      YouTubePlayerBridge.seekTo(target);
    }
  }

  void _handlePlaylistLoaded(
    String playlistId,
    List<String> videoIds,
    String activeVideoId,
    String activeTitle,
    String activeAuthor,
  ) {
    if (!mounted || playlistId.isEmpty || videoIds.isEmpty) return;

    final formattedActiveTitle = formatYouTubeTitle(
      activeTitle,
      rawAuthor: activeAuthor,
    );
    if (activeVideoId.isNotEmpty && formattedActiveTitle != null) {
      _titleCache['v:$activeVideoId'] = formattedActiveTitle;
    }

    final jam = widget.inThisVoice ? widget.voice.jam : null;
    final isRoomJam = widget.inThisVoice && (jam?.isActive ?? false);

    if (isRoomJam) {
      VoiceTrack? match;
      if (jam!.track?.playlistId == playlistId) {
        match = jam.track;
      } else {
        for (final t in jam.queue) {
          if (t.playlistId == playlistId) {
            match = t;
            break;
          }
        }
      }
      if (match == null) return;
      final previewExpanded = expandPlaylistInQueue(
        jam.queue,
        match,
        videoIds,
        activeVideoId: activeVideoId,
        activeTitle: formattedActiveTitle,
      );
      if (previewExpanded.expandedTracks.isEmpty) return;
      widget.voice.jamExpandPlaylist(
        match,
        videoIds,
        activeVideoId: activeVideoId,
        activeTitle: formattedActiveTitle,
      );
      _lastRecordedJamUrl = previewExpanded.activeTrack.embedUrl;
      _recordRecent(previewExpanded.activeTrack);
      if (previewExpanded.expandedTracks.length > 1 && _tab != _MusicTab.queue) {
        setState(() => _tab = _MusicTab.queue);
      }
      _resolveTitlesForTracks(previewExpanded.expandedTracks);
      return;
    }

    VoiceTrack? localMatch;
    if (_localCurrent?.playlistId == playlistId) {
      localMatch = _localCurrent;
    } else {
      for (final t in _localQueue) {
        if (t.playlistId == playlistId) {
          localMatch = t;
          break;
        }
      }
    }
    if (localMatch == null) return;
    final expanded = expandPlaylistInQueue(
      _localQueue,
      localMatch,
      videoIds,
      activeVideoId: activeVideoId,
      activeTitle: formattedActiveTitle,
    );
    if (expanded.expandedTracks.isEmpty) return;
    setState(() {
      _localQueue = expanded.queue;
      if (_localCurrent == null || _localCurrent!.playlistId == playlistId) {
        _localCurrent = expanded.activeTrack;
      }
      if (expanded.expandedTracks.length > 1) {
        _tab = _MusicTab.queue;
      }
    });
    _saveLocalQueue();
    _recordRecent(expanded.activeTrack);
    _syncPlayerToState();
    _resolveTitlesForTracks(expanded.expandedTracks);
  }

  void _handleTrackMetadata(String videoId, String title, String author) {
    if (!mounted || videoId.isEmpty) return;
    final formatted = formatYouTubeTitle(title, rawAuthor: author);
    if (formatted == null || formatted.isEmpty) return;
    _titleCache['v:$videoId'] = formatted;
    _applyResolvedTitles({videoId: formatted});

    final jam = widget.inThisVoice ? widget.voice.jam : null;
    if (jam != null &&
        jam.isActive &&
        jam.track?.id != videoId &&
        jam.track?.isPurePlaylist != true &&
        jam.queue.any((t) => t.id == videoId)) {
      widget.voice.jamSyncPlayerTrack(videoId, title: formatted);
    }
  }

  void _handleTrackEnded(String videoId) {
    if (!mounted) return;
    if (widget.inThisVoice && widget.voice.isJamming) {
      widget.voice.jamOnTrackEnded(videoId);
      return;
    }
    if (_localQueue.isEmpty || _localCurrent == null) return;
    final idx = _localQueue.indexWhere(
      (t) => sameVoiceTrack(t, _localCurrent!),
    );
    if (idx >= 0 && idx + 1 < _localQueue.length) {
      final next = _localQueue[idx + 1];
      setState(() {
        _localCurrent = next;
        _localPlaying = true;
        _localSyncNonce++;
      });
      _saveLocalQueue();
      _recordRecent(next);
      _syncPlayerToState();
      _resolveTitlesForTracks([next]);
    } else {
      setState(() => _localPlaying = false);
    }
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    _volume = (p.getInt(_volumeKey) ?? 100).clamp(0, 100);
    YouTubePlayerBridge.setVolume(_volume);

    var loadedQueue = <VoiceTrack>[];
    VoiceTrack? loadedCurrent;
    final raw = p.getString(_prefKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          loadedQueue = (decoded['queue'] as List? ?? const [])
              .whereType<Map>()
              .map((m) => VoiceTrack.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          final curMap = decoded['current'];
          if (curMap is Map) {
            loadedCurrent = VoiceTrack.fromJson(
              Map<String, dynamic>.from(curMap),
            );
          }
        }
      } catch (_) {}
    }

    var loadedRecent = <VoiceTrack>[];
    final rawRecent = p.getString(_recentPrefKey);
    if (rawRecent != null && rawRecent.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawRecent);
        if (decoded is List) {
          loadedRecent = decoded
              .whereType<Map>()
              .map((m) => VoiceTrack.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      } catch (_) {}
    }

    setState(() {
      _localQueue = loadedQueue;
      _localCurrent = loadedCurrent;
      _recent = loadedRecent;
    });
    _syncRecentFromActiveJam();
    _resolveTitlesForTracks([
      ?loadedCurrent,
      ...loadedQueue,
      ...loadedRecent,
    ]);
  }

  Future<void> _saveLocalQueue() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _prefKey,
      jsonEncode({
        'queue': [for (final t in _localQueue) t.toJson()],
        'current': _localCurrent?.toJson(),
      }),
    );
  }

  Future<void> _saveRecent(List<VoiceTrack> items) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _recentPrefKey,
      jsonEncode([for (final t in items) t.toJson()]),
    );
  }

  void _recordRecent(VoiceTrack track, {bool notifyState = true}) {
    final cached = _titleCache[_cacheKey(track)];
    final toSave =
        (cached != null && isFallbackTrackTitle(track.title))
            ? track.copyWith(title: cached)
            : track;
    final updated = recordRecentTrack(_recent, toSave);
    if (notifyState && mounted) {
      setState(() => _recent = updated);
    } else {
      _recent = updated;
    }
    _saveRecent(updated);
  }

  void _clearRecent() {
    setState(() => _recent = []);
    _saveRecent(const []);
  }

  void _playTrack(VoiceTrack track, {bool addToQueue = true}) {
    final cached = _titleCache[_cacheKey(track)];
    final resolved =
        (cached != null && isFallbackTrackTitle(track.title))
            ? track.copyWith(title: cached)
            : track;

    setState(() {
      _error = null;
      _localCurrent = resolved;
      _localPlaying = true;
      _localSyncNonce++;
      if (addToQueue &&
          !_localQueue.any((t) => sameVoiceTrack(t, resolved))) {
        _localQueue.add(resolved);
      }
    });
    _saveLocalQueue();
    if (widget.inThisVoice) {
      _lastRecordedJamUrl = resolved.embedUrl;
      widget.voice.jamPlayTrack(resolved, seedQueue: _localQueue);
    } else {
      _syncPlayerToState();
    }
    _recordRecent(resolved);
    _resolveTitlesForTracks([resolved]);
  }

  void _queueTrack(VoiceTrack track) {
    final cached = _titleCache[_cacheKey(track)];
    final resolved =
        (cached != null && isFallbackTrackTitle(track.title))
            ? track.copyWith(title: cached)
            : track;

    setState(() {
      _error = null;
      if (!_localQueue.any((t) => sameVoiceTrack(t, resolved))) {
        _localQueue.add(resolved);
      }
      if (!widget.inThisVoice && _localCurrent == null) {
        _localCurrent = resolved;
        _localPlaying = true;
        _localSyncNonce++;
      }
    });
    _saveLocalQueue();
    if (widget.inThisVoice) {
      if (widget.voice.isJamming) {
        widget.voice.jamAddToQueue(resolved);
      } else {
        _lastRecordedJamUrl = resolved.embedUrl;
        widget.voice.jamPlayTrack(resolved, seedQueue: _localQueue);
        _recordRecent(resolved);
      }
    } else if (_localCurrent != null &&
        sameVoiceTrack(_localCurrent!, resolved)) {
      _recordRecent(resolved);
      _syncPlayerToState();
    }
    _resolveTitlesForTracks([resolved]);
  }

  void _submitInput({required bool queueOnly}) {
    final raw = _urlCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _error = tr(
          'Tempel link lagu atau playlist YouTube Music / YouTube.',
          'Paste a YouTube Music / YouTube track or playlist link.',
        );
      });
      return;
    }

    final parsed = parseYouTubeMusicInput(raw);
    if (parsed == null) {
      setState(() {
        _error = tr(
          'Tempel link lagu atau playlist YouTube Music / YouTube yang valid.',
          'Paste a valid YouTube Music / YouTube track or playlist link.',
        );
      });
      return;
    }

    final knownTitle = _titleCache[_cacheKey(parsed)] ?? _previewTitle;
    final track = (knownTitle != null && knownTitle.isNotEmpty)
        ? parsed.copyWith(title: knownTitle)
        : parsed;
    _urlCtrl.clear();
    _previewKey = '';
    _previewTitle = null;
    _previewLoading = false;
    if (queueOnly) {
      _queueTrack(track);
    } else {
      _playTrack(track);
    }
  }

  void _stepLocalQueue(int delta) {
    if (_localQueue.isEmpty) return;
    final idx = _localCurrent == null
        ? -1
        : _localQueue.indexWhere((t) => sameVoiceTrack(t, _localCurrent!));
    final nextIdx =
        idx < 0 ? 0 : (idx + delta + _localQueue.length) % _localQueue.length;
    final next = _localQueue[nextIdx];
    setState(() {
      _localCurrent = next;
      _localPlaying = true;
      _localSyncNonce++;
    });
    _saveLocalQueue();
    _recordRecent(next);
    _syncPlayerToState();
    _resolveTitlesForTracks([next]);
  }

  void _removeFromLocalQueue(VoiceTrack track) {
    setState(() {
      _localQueue.removeWhere((t) => sameVoiceTrack(t, track));
      if (_localCurrent != null && sameVoiceTrack(_localCurrent!, track)) {
        _localCurrent = _localQueue.firstOrNull;
        _localPlaying = _localCurrent != null;
        _localSyncNonce++;
      }
    });
    _saveLocalQueue();
    _syncPlayerToState();
  }

  Future<void> _joinAndJam(VoiceTrack track) async {
    if (_joiningJam) return;
    setState(() => _joiningJam = true);
    try {
      await widget.onJoinVoice();
      if (mounted &&
          widget.voice.inCall &&
          widget.voice.workspaceId == widget.workspaceId) {
        _lastRecordedJamUrl = track.embedUrl;
        widget.voice.jamPlayTrack(track, seedQueue: _localQueue);
        _recordRecent(track);
      }
    } finally {
      if (mounted) setState(() => _joiningJam = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final jam = widget.inThisVoice ? widget.voice.jam : null;
    final isRoomJam = widget.inThisVoice && (jam?.isActive ?? false);
    final track = isRoomJam ? jam!.track : _localCurrent;
    final queue = isRoomJam ? jam!.queue : _localQueue;
    final isPlaying = isRoomJam ? jam!.playing : _localPlaying;
    final isMuted = isRoomJam ? widget.voice.jamMuted : false;
    final startSec = isRoomJam ? jam!.currentPositionExactSec() : 0.0;
    final nonce = isRoomJam ? widget.voice.jamSyncNonce : _localSyncNonce;
    final seekNonce = isRoomJam ? widget.voice.jamSeekNonce : 0;
    final parsedPreview = parseYouTubeMusicInput(_urlCtrl.text);

    return Container(
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rMd),
        border: Border.all(color: C.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(S.s3, S.s2, S.s2, S.s2),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: C.border)),
            ),
            child: Row(
              children: [
                const MusicIconBadge(size: 22),
                const SizedBox(width: S.s2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Musik (YouTube)', 'Music (YouTube)'),
                        style: T.bodyStrong,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (isRoomJam)
                        Text(
                          jam!.playing
                              ? tr(
                                  'Jamming · DJ: ${jam.hostName}',
                                  'Jamming · DJ: ${jam.hostName}',
                                )
                              : tr(
                                  'Jam dijeda · DJ: ${jam.hostName}',
                                  'Jam paused · DJ: ${jam.hostName}',
                                ),
                          style: T.small.copyWith(
                            color: C.primaryText,
                            fontSize: 11,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                IconBtn(
                  Icons.open_in_new,
                  label: tr('Buka YouTube Music', 'Open YouTube Music'),
                  onTap: () => openExternalTab('https://music.youtube.com/'),
                ),
                IconBtn(
                  Icons.close,
                  label: tr('Tutup pemutar musik', 'Close music player'),
                  onTap: widget.onClose,
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(S.s3),
              children: [
                if (track != null) ...[
                  // YouTube IFrame Player API mewajibkan viewport minimal 200x200 px.
                  SizedBox(
                    height: 204,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(S.rSm),
                      child: ColoredBox(
                        color: Colors.black,
                        child: HtmlElementView.fromTagName(
                          key: ValueKey(
                            'yt-player-${widget.workspaceId}-$_playerMountId',
                          ),
                          tagName: 'div',
                          onElementCreated: (e) {
                            final host = e as web.HTMLDivElement;
                            host.style
                              ..width = '100%'
                              ..height = '100%';
                            _playerHostEl = host;
                            _syncPlayerPointerEvents();
                            unawaited(
                              _mountInitialPlayer(
                                host,
                                track,
                                startSeconds: startSec,
                                autoplay: isPlaying,
                                mute: isMuted,
                                nonce: nonce,
                                seekNonce: seekNonce,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: S.s2),
                  Text(
                    track.title,
                    style: T.bodyStrong,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: S.s1),
                  _volumeRow(),
                  const SizedBox(height: S.s1),
                  Wrap(
                    spacing: S.s1,
                    runSpacing: S.s1,
                    children: isRoomJam
                        ? [
                            Btn(
                              jam!.playing
                                  ? tr('Jeda', 'Pause')
                                  : tr('Putar', 'Play'),
                              kind: BtnKind.primary,
                              icon: jam.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              onPressed: widget.voice.jamTogglePlayPause,
                            ),
                            Btn(
                              tr('Sebelumnya', 'Prev'),
                              icon: Icons.skip_previous_rounded,
                              onPressed: queue.length > 1
                                  ? () => widget.voice.jamStep(-1)
                                  : null,
                            ),
                            Btn(
                              tr('Berikutnya', 'Next'),
                              icon: Icons.skip_next_rounded,
                              onPressed: queue.length > 1
                                  ? () => widget.voice.jamStep(1)
                                  : null,
                            ),
                            Btn(
                              isMuted
                                  ? tr('Bunyikan', 'Unmute jam')
                                  : tr('Bisukan', 'Mute jam'),
                              icon: isMuted
                                  ? Icons.volume_off_outlined
                                  : Icons.volume_up_outlined,
                              onPressed: widget.voice.toggleJamMuted,
                            ),
                            Btn(
                              tr('Hentikan', 'Stop Jam'),
                              kind: BtnKind.danger,
                              icon: Icons.stop_circle_outlined,
                              onPressed: widget.voice.jamStop,
                            ),
                          ]
                        : [
                            Btn(
                              tr('Sebelumnya', 'Prev'),
                              icon: Icons.skip_previous_rounded,
                              onPressed: _localQueue.length > 1
                                  ? () => _stepLocalQueue(-1)
                                  : null,
                            ),
                            Btn(
                              tr('Berikutnya', 'Next'),
                              icon: Icons.skip_next_rounded,
                              onPressed: _localQueue.length > 1
                                  ? () => _stepLocalQueue(1)
                                  : null,
                            ),
                            Btn(
                              widget.inThisVoice
                                  ? tr('Jam di Voice', 'Jam in Voice')
                                  : tr(
                                      'Gabung Voice & Jam',
                                      'Join Voice & Jam',
                                    ),
                              kind: BtnKind.primary,
                              icon: Icons.spatial_audio_off_rounded,
                              busy: _joiningJam,
                              onPressed: widget.inThisVoice
                                  ? () {
                                      _lastRecordedJamUrl = track.embedUrl;
                                      widget.voice.jamPlayTrack(
                                        track,
                                        seedQueue: _localQueue,
                                      );
                                      _recordRecent(track);
                                    }
                                  : () => _joinAndJam(track),
                            ),
                          ],
                  ),
                ] else
                  Container(
                    padding: const EdgeInsets.all(S.s4),
                    decoration: BoxDecoration(
                      color: C.subtle,
                      borderRadius: BorderRadius.circular(S.rSm),
                    ),
                    child: Column(
                      children: [
                        const MusicIconBadge(size: 36),
                        const SizedBox(height: S.s2),
                        Text(
                          tr(
                            'Jamming bareng di Voice',
                            'Jam together in Voice',
                          ),
                          style: T.bodyStrong,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr(
                            'Tempel link lagu atau playlist YouTube Music untuk mulai memutar atau Jam bareng.',
                            'Paste a YouTube Music track or playlist link to play or Jam together.',
                          ),
                          style: T.small,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: S.s3),
                Text(
                  tr(
                    'Link YouTube Music',
                    'YouTube Music link',
                  ),
                  style: T.smallStrong,
                ),
                const SizedBox(height: S.s1),
                TextField(
                  controller: _urlCtrl,
                  style: T.small.copyWith(color: C.text),
                  decoration: InputDecoration(
                    hintText: tr(
                      'Tempel link lagu atau playlist YouTube Music...',
                      'Paste YouTube Music track or playlist link...',
                    ),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _submitInput(queueOnly: false),
                ),
                if (parsedPreview != null) ...[
                  const SizedBox(height: S.s1),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: S.s2,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: C.subtle,
                      borderRadius: BorderRadius.circular(S.rSm),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          parsedPreview.hasPlaylist
                              ? Icons.playlist_play_rounded
                              : Icons.music_note_rounded,
                          size: 16,
                          color: C.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _previewLoading
                                ? tr(
                                    'Membaca judul dari link...',
                                    'Reading title from link...',
                                  )
                                : (_previewTitle ?? parsedPreview.title),
                            style: T.smallStrong.copyWith(color: C.text),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: S.s1),
                  Text(_error!, style: T.small.copyWith(color: C.danger)),
                ],
                const SizedBox(height: S.s2),
                Row(
                  children: [
                    Expanded(
                      child: Btn(
                        widget.inThisVoice
                            ? tr('Putar & Jam', 'Play & Jam')
                            : tr('Putar sekarang', 'Play now'),
                        kind: BtnKind.primary,
                        icon: Icons.play_arrow_rounded,
                        onPressed: () => _submitInput(queueOnly: false),
                      ),
                    ),
                    const SizedBox(width: S.s2),
                    Btn(
                      tr('Antrean', 'Queue'),
                      icon: Icons.add,
                      onPressed: () => _submitInput(queueOnly: true),
                    ),
                  ],
                ),
                const SizedBox(height: S.s3),
                Wrap(
                  spacing: S.s1,
                  runSpacing: S.s1,
                  children: [
                    ChoicePill(
                      label: _recent.isEmpty
                          ? tr('Baru diputar', 'Recently played')
                          : tr(
                              'Baru diputar (${_recent.length})',
                              'Recently played (${_recent.length})',
                            ),
                      selected: _tab == _MusicTab.recent,
                      onTap: () => setState(() => _tab = _MusicTab.recent),
                    ),
                    ChoicePill(
                      label: queue.isEmpty
                          ? tr('Antrean', 'Queue')
                          : tr(
                              'Antrean (${queue.length})',
                              'Queue (${queue.length})',
                            ),
                      selected: _tab == _MusicTab.queue,
                      onTap: () => setState(() => _tab = _MusicTab.queue),
                    ),
                  ],
                ),
                if (_tab == _MusicTab.recent && _recent.isNotEmpty) ...[
                  const SizedBox(height: S.s2),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextLink(
                      tr('Hapus riwayat', 'Clear history'),
                      onTap: _clearRecent,
                    ),
                  ),
                  const SizedBox(height: S.s1),
                  for (final item in _recent)
                    _TrackTile(
                      item: item,
                      active: track != null && sameVoiceTrack(item, track),
                      leadingIcon: item.isPurePlaylist
                          ? Icons.playlist_play_rounded
                          : Icons.history_rounded,
                      onTap: () => _playTrack(item),
                      trailing: IconBtn(
                        Icons.playlist_add_rounded,
                        label: tr('Tambah ke antrean', 'Add to queue'),
                        onTap: () => _queueTrack(item),
                      ),
                    ),
                ],
                if (_tab == _MusicTab.queue) ...[
                  const SizedBox(height: S.s2),
                  if (queue.isEmpty)
                    Text(
                      tr(
                        'Belum ada lagu di antrean.',
                        'No tracks in queue yet.',
                      ),
                      style: T.small,
                    )
                  else ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isRoomJam
                                ? tr(
                                    'Antrean Voice (${queue.length})',
                                    'Voice queue (${queue.length})',
                                  )
                                : tr(
                                    'Antrean (${queue.length})',
                                    'Queue (${queue.length})',
                                  ),
                            style: T.smallStrong,
                          ),
                        ),
                        TextLink(
                          tr('Kosongkan', 'Clear'),
                          onTap: () {
                            if (isRoomJam) {
                              widget.voice.jamClearQueue();
                            } else {
                              _mountSeq++;
                              YouTubePlayerBridge.unmount();
                              setState(() {
                                _playerMounted = false;
                                _playerHostEl = null;
                                _lastLoadedTrack = null;
                                _lastLoadedNonce = -1;
                                _lastPlayerPlaying = null;
                                _lastPlayerMuted = null;
                                _playerMountId++;
                                _localQueue.clear();
                                _localCurrent = null;
                                _localPlaying = false;
                              });
                              _saveLocalQueue();
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: S.s1),
                    for (final item in queue)
                      _TrackTile(
                        item: item,
                        active: track != null && sameVoiceTrack(item, track),
                        leadingIcon: item.isPurePlaylist
                            ? Icons.playlist_play_rounded
                            : (track != null && sameVoiceTrack(item, track)
                                  ? Icons.graphic_eq_rounded
                                  : Icons.music_note_outlined),
                        subtitle: item.isPurePlaylist
                            ? tr(
                                'Playlist · otomatis terbuka saat diputar',
                                'Playlist · expands into tracks when played',
                              )
                            : null,
                        onTap: () => _playTrack(item, addToQueue: false),
                        trailing: IconBtn(
                          Icons.close,
                          label: tr('Hapus lagu', 'Remove track'),
                          onTap: () {
                            if (isRoomJam) {
                              widget.voice.jamRemoveFromQueue(item);
                            } else {
                              _removeFromLocalQueue(item);
                            }
                          },
                        ),
                      ),
                  ],
                ],
                const SizedBox(height: S.s2),
                Text(
                  tr(
                    'Memakai YouTube Embedded Player resmi di tiap browser dan tersinkron ke semua peserta Voice room.',
                    'Uses the official YouTube Embedded Player in each browser, synced in real time across the Voice room.',
                  ),
                  style: T.small,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.item,
    required this.active,
    required this.leadingIcon,
    this.subtitle,
    required this.onTap,
    required this.trailing,
  });

  final VoiceTrack item;
  final bool active;
  final IconData leadingIcon;
  final String? subtitle;
  final VoidCallback onTap;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 4),
    decoration: BoxDecoration(
      color: active ? C.accentSubtle : C.canvas,
      borderRadius: BorderRadius.circular(S.rSm),
    ),
    child: ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: S.s2, right: 4),
      leading: Icon(
        leadingIcon,
        size: 16,
        color: active ? C.primary : C.icon,
      ),
      title: Text(
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: T.smallStrong,
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.small.copyWith(fontSize: 11),
            ),
      onTap: onTap,
      trailing: trailing,
    ),
  );
}
