import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/realtime.dart';
import '../../shared/ui.dart';
import '../workspace/workspace_frame.dart';
import 'voice_controller.dart';
import 'voice_music_panel.dart';

/// F-16: voice room. Audio tidak direkam.
class VoicePage extends StatelessWidget {
  const VoicePage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => WorkspaceFrame(
    id: id,
    scroll: false,
    builder: (context, w, members, _) =>
        PageEnter(child: _Room(w: w, members: members)),
  );
}

class _Room extends StatefulWidget {
  const _Room({required this.w, required this.members});
  final Workspace w;
  final List<Member> members;
  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> {
  StreamSubscription<RealtimeEvent>? _sub;
  Timer? _poll;
  VoiceController? _voiceRef;
  bool _errorFallback = false;
  bool _musicOpen = false;
  bool _wasJamming = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scope = AppScope.of(context);
      _voiceRef = scope.voice..addListener(_onVoiceJamTick);
      _wasJamming =
          scope.voice.workspaceId == widget.w.id && scope.voice.isJamming;
      if (_wasJamming && !_musicOpen) {
        setState(() => _musicOpen = true);
      }
      _load();
      _sub = scope.realtime.watch(widget.w.id).listen((e) {
        if (e.type.startsWith('voice.')) {
          if (!scope.voicePresence.applyRealtimePayload(
            widget.w.id,
            e.type,
            e.payload,
          )) {
            _load();
          }
        } else if (e.type == RealtimeEvent.reconnected) {
          _load();
        }
      });
      _poll = Timer.periodic(const Duration(seconds: 8), (_) {
        if (!mounted) return;
        final v = scope.voice;
        if (!(v.workspaceId == widget.w.id && v.inCall)) {
          scope.voicePresence
              .fetch(widget.w.id)
              .then((_) {}, onError: (_) {});
        }
      });
    });
  }

  void _onVoiceJamTick() {
    if (!mounted) return;
    final v = _voiceRef;
    if (v == null) return;
    final jammingHere = v.workspaceId == widget.w.id && v.isJamming;
    if (jammingHere && !_wasJamming) {
      _wasJamming = true;
      if (!_musicOpen) setState(() => _musicOpen = true);
    } else if (!jammingHere && _wasJamming) {
      _wasJamming = false;
    }
  }

  @override
  void dispose() {
    _voiceRef?.removeListener(_onVoiceJamTick);
    _poll?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final scope = AppScope.of(context);
    try {
      await scope.voicePresence.fetch(widget.w.id);
      if (mounted && _errorFallback) setState(() => _errorFallback = false);
    } on ApiError {
      if (mounted && scope.voicePresence.statusOf(widget.w.id) == null) {
        setState(() => _errorFallback = true);
      }
    }
  }

  Future<void> _join() async {
    final scope = AppScope.of(context);
    await scope.voice.join(widget.w.id, widget.w.name);
    if (!mounted) return;
    unawaited(scope.home.refresh().then((_) {}, onError: (_) {}));
    await _load();
  }

  Future<void> _leave() async {
    final scope = AppScope.of(context);
    await scope.voice.leave();
    if (!mounted) return;
    unawaited(scope.home.refresh().then((_) {}, onError: (_) {}));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final voice = scope.voice;
    final presence = scope.voicePresence;
    return ListenableBuilder(
      listenable: Listenable.merge([voice, presence, scope.session]),
      builder: (context, _) {
        final here = voice.workspaceId == widget.w.id && voice.inCall;
        final liveStatus = presence.statusOf(widget.w.id) ??
            (_errorFallback
                ? VoiceStatus(configured: true, participants: const [])
                : null);
        final me = scope.session.user;
        final myAvatar = me?.avatarUrl ?? '';
        final memberAvatars = <String, String>{
          for (final m in widget.members) m.userId: m.avatarUrl,
          if (me != null && myAvatar.isNotEmpty) me.id: myAvatar,
        };
        final avatarsByName = <String, String>{
          for (final m in widget.members)
            if (m.avatarUrl.isNotEmpty)
              m.displayName.trim().toLowerCase(): m.avatarUrl,
          if (me != null && myAvatar.isNotEmpty) ...{
            me.displayName.trim().toLowerCase(): myAvatar,
            if (me.handle.isNotEmpty) me.handle.trim().toLowerCase(): myAvatar,
          },
        };
        final wide = MediaQuery.sizeOf(context).width >= 960;
        final mainRoom = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.mic_none, size: 18, color: C.icon),
                const SizedBox(width: S.s2),
                Expanded(
                  child: Text(
                    here
                        ? tr(
                            '${voice.peers.length} peserta',
                            enCount(voice.peers.length, 'participant'),
                          )
                        : tr('Voice room', 'Voice room'),
                    style: T.bodyStrong,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ChoicePill(
                  label: here && voice.isJamming
                      ? tr('Musik · Jam', 'Music · Jam')
                      : tr('Musik', 'Music'),
                  leading: const MusicIconBadge(size: 16),
                  selected: _musicOpen,
                  onTap: () => setState(() => _musicOpen = !_musicOpen),
                ),
                if (wide) ...[
                  const SizedBox(width: S.s3),
                  Text(
                    tr('Audio tidak direkam', 'Audio is not recorded'),
                    style: T.small,
                  ),
                ],
              ],
            ),
            const SizedBox(height: S.s3),
            if (voice.phase == VoicePhase.reconnecting && here)
              Padding(
                padding: const EdgeInsets.only(bottom: S.s3),
                child: Text(
                  tr(
                    'Koneksi terputus, menyambung ulang...',
                    'Connection lost, reconnecting...',
                  ),
                  style: T.smallStrong.copyWith(color: C.warning),
                ),
              ),
            if (voice.micBlocked && here)
              Padding(
                padding: const EdgeInsets.only(bottom: S.s3),
                child: Text(
                  tr(
                    'Mikrofon diblokir. Izinkan di pengaturan browser, kamu tetap bisa mendengar.',
                    'Microphone is blocked. Allow access in browser settings; you can still listen.',
                  ),
                  style: T.smallStrong.copyWith(color: C.danger),
                ),
              ),
            if (voice.audioBlocked && here)
              Padding(
                padding: const EdgeInsets.only(bottom: S.s3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(
                          'Browser menahan suara masuk. Klik tombol untuk memutar audio peserta lain.',
                          'Browser blocked incoming audio. Click to play audio from others.',
                        ),
                        style: T.smallStrong.copyWith(color: C.warning),
                      ),
                    ),
                    const SizedBox(width: S.s2),
                    Btn(
                      tr('Aktifkan suara', 'Enable audio'),
                      kind: BtnKind.primary,
                      onPressed: voice.enableAudio,
                    ),
                  ],
                ),
              ),
            Expanded(
              child: here
                  ? _Tiles(
                      voice.peers,
                      avatars: memberAvatars,
                      avatarsByName: avatarsByName,
                    )
                  : _Lobby(
                      w: widget.w,
                      status: liveStatus,
                      voice: voice,
                      avatars: memberAvatars,
                      avatarsByName: avatarsByName,
                      onJoin: _join,
                      onRefresh: _load,
                    ),
            ),
            if (here) ...[
              const SizedBox(height: S.s3),
              _Controls(
                voice,
                musicOpen: _musicOpen,
                onToggleMusic: () => setState(() => _musicOpen = !_musicOpen),
                onLeave: _leave,
              ),
            ],
          ],
        );
        return Container(
          padding: const EdgeInsets.all(S.s4),
          decoration: BoxDecoration(
            color: here ? C.subtle : null,
            gradient: here
                ? null
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: C.dark
                        ? const [
                            Color(0xFF1A2242),
                            Color(0xFF171D35),
                            Color(0xFF1F2A52),
                          ]
                        : const [
                            Color(0xFFEEF2FD),
                            Color(0xFFE7ECF9),
                            Color(0xFFDDE6FB),
                          ],
                  ),
            border: here ? null : Border.all(color: C.border),
            borderRadius: BorderRadius.circular(S.rLg),
          ),
          child: !_musicOpen
              ? mainRoom
              : wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: mainRoom),
                    const SizedBox(width: S.s3),
                    SizedBox(
                      width: 360,
                      child: VoiceMusicPanel(
                        workspaceId: widget.w.id,
                        voice: voice,
                        inThisVoice: here,
                        onJoinVoice: _join,
                        onClose: () => setState(() => _musicOpen = false),
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: mainRoom),
                    const SizedBox(height: S.s3),
                    SizedBox(
                      height: 380,
                      child: VoiceMusicPanel(
                        workspaceId: widget.w.id,
                        voice: voice,
                        inThisVoice: here,
                        onJoinVoice: _join,
                        onClose: () => setState(() => _musicOpen = false),
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _Lobby extends StatelessWidget {
  const _Lobby({
    required this.w,
    required this.status,
    required this.voice,
    this.avatars = const {},
    this.avatarsByName = const {},
    required this.onJoin,
    required this.onRefresh,
  });
  final Workspace w;
  final VoiceStatus? status;
  final VoiceController voice;
  final Map<String, String> avatars;
  final Map<String, String> avatarsByName;
  final VoidCallback onJoin;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final s = status;
    if (s == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (!s.configured) {
      return StateView(
        icon: Icons.mic_off_outlined,
        title: tr('Voice belum tersedia', 'Voice unavailable'),
        body: tr(
          'Server voice belum dikonfigurasi pada mode ini. Chat, papan tugas, dan kalender tetap bisa dipakai.',
          'Voice server is not configured in this mode. Chat, task board, and calendar remain available.',
        ),
        action: Wrap(
          spacing: S.s2,
          runSpacing: S.s2,
          alignment: WrapAlignment.center,
          children: [
            Btn(tr('Cek ulang', 'Retry'), onPressed: onRefresh),
            Btn(
              tr('Buka chat kelompok', 'Open group chat'),
              onPressed: () => context.go('/w/${w.id}/chat'),
            ),
          ],
        ),
      );
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: S.s5, horizontal: S.s4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (s.participants.isNotEmpty)
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: S.s2,
                  runSpacing: S.s2,
                  children: [
                    for (final p in s.participants.take(5))
                      Builder(
                        builder: (_) {
                          final pal = tintFor(p.displayName);
                          return Tooltip(
                            message: p.displayName,
                            child: Container(
                              width: 132,
                              height: 84,
                              decoration: BoxDecoration(
                                color: pal.bg,
                                borderRadius: BorderRadius.circular(S.rMd),
                                border: Border.all(
                                  color: pal.border.withValues(alpha: .28),
                                ),
                              ),
                              child: Center(
                                child: Avatar(
                                  p.displayName,
                                  size: 46,
                                  url: p.avatarUrl.isNotEmpty
                                      ? p.avatarUrl
                                      : (avatars[p.userId] ??
                                          avatarsByName[p.displayName
                                              .trim()
                                              .toLowerCase()] ??
                                          ''),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                )
              else
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: S.s2,
                  runSpacing: S.s2,
                  children: [
                    _EmptySlotCard(muted: true),
                    _EmptySlotCard(muted: false),
                    _EmptySlotCard(muted: true),
                  ],
                ),
              const SizedBox(height: S.s5),
              Semantics(
                header: true,
                child: Text(
                  w.name,
                  style: T.title.copyWith(fontSize: 26),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: S.s2),
              Text(
                voiceLobbySummary(s.participants),
                style: T.body.copyWith(color: C.textSecondary),
                textAlign: TextAlign.center,
              ),
              if (voice.error != null) ...[
                const SizedBox(height: S.s3),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.s3,
                    vertical: S.s2,
                  ),
                  decoration: BoxDecoration(
                    color: C.dangerBg,
                    borderRadius: BorderRadius.circular(S.rSm),
                  ),
                  child: Text(
                    voice.error!,
                    style: T.smallStrong.copyWith(color: C.danger),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              const SizedBox(height: S.s5),
              Btn(
                s.participants.isEmpty
                    ? tr('Mulai voice', 'Start voice')
                    : tr('Gabung voice', 'Join voice'),
                kind: BtnKind.primary,
                icon: Icons.mic_none,
                busy: voice.phase == VoicePhase.connecting,
                onPressed: onJoin,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptySlotCard extends StatelessWidget {
  const _EmptySlotCard({required this.muted});
  final bool muted;

  @override
  Widget build(BuildContext context) => Container(
    width: 120,
    height: 78,
    decoration: BoxDecoration(
      color: muted ? C.surface.withValues(alpha: .55) : C.surface,
      borderRadius: BorderRadius.circular(S.rMd),
      border: Border.all(color: muted ? C.border : C.accentDefault),
    ),
    child: Center(
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: muted ? C.subtle : C.accentSubtle,
          shape: BoxShape.circle,
        ),
        child: Icon(
          muted ? Icons.person_outline : Icons.mic_none,
          size: 20,
          color: muted ? C.textPlaceholder : C.primary,
        ),
      ),
    ),
  );
}

class _Tiles extends StatelessWidget {
  const _Tiles(
    this.peers, {
    this.avatars = const {},
    this.avatarsByName = const {},
  });
  final List<VoicePeer> peers;
  final Map<String, String> avatars;
  final Map<String, String> avatarsByName;

  @override
  Widget build(BuildContext context) {
    if (peers.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    return LayoutBuilder(
      builder: (context, box) {
        final cols = box.maxWidth < 560 ? 1 : (peers.length <= 4 ? 2 : 3);
        final w = (box.maxWidth - (cols - 1) * S.s3) / cols;
        return SingleChildScrollView(
          child: Wrap(
            spacing: S.s3,
            runSpacing: S.s3,
            alignment: WrapAlignment.center,
            children: [
              for (final p in peers)
                SizedBox(
                  width: w,
                  height: 180,
                  child: _Tile(
                    p,
                    avatarUrl: avatars[p.id] ??
                        avatarsByName[p.name.trim().toLowerCase()],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.p, {this.avatarUrl});
  final VoicePeer p;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        '${p.name}${p.muted ? tr(', mikrofon mati', ', muted') : ''}${p.speaking ? tr(', sedang bicara', ', speaking') : ''}',
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rMd),
        border: Border.all(
          color: p.speaking ? C.primary : C.border,
          width: p.speaking ? 2 : 1,
        ),
      ),
      child: Stack(
        children: [
          Center(child: Avatar(p.name, size: 72, url: avatarUrl)),
          Positioned(
            left: S.s2,
            bottom: S.s2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: C.subtle,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (p.muted) ...[
                    Icon(
                      Icons.mic_off_outlined,
                      size: 14,
                      color: C.danger,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(p.name, style: T.smallStrong),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Controls extends StatelessWidget {
  const _Controls(
    this.voice, {
    required this.musicOpen,
    required this.onToggleMusic,
    required this.onLeave,
  });
  final VoiceController voice;
  final bool musicOpen;
  final VoidCallback onToggleMusic;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: S.s2,
    runSpacing: S.s2,
    children: [
      Btn(
        voice.micOn
            ? tr('Matikan mikrofon', 'Mute mic')
            : tr('Nyalakan mikrofon', 'Unmute mic'),
        icon: voice.micOn ? Icons.mic_none : Icons.mic_off_outlined,
        onPressed: voice.toggleMic,
      ),
      Btn(
        voice.isJamming
            ? tr('Musik · Jam', 'Music · Jam')
            : tr('Musik (YouTube)', 'Music (YouTube)'),
        kind: musicOpen ? BtnKind.primary : BtnKind.secondary,
        icon: voice.isJamming
            ? Icons.graphic_eq_rounded
            : Icons.music_note_rounded,
        onPressed: onToggleMusic,
      ),
      Tooltip(
        message: tr(
          'Kamera hadir di paket Final Day',
          'Camera coming in Final Day pack',
        ),
        child: Btn(
          tr('Kamera', 'Camera'),
          icon: Icons.videocam_off_outlined,
          onPressed: null,
        ),
      ),
      Tooltip(
        message: tr(
          'Berbagi layar hadir di paket Final Day',
          'Screen share coming in Final Day pack',
        ),
        child: Btn(
          tr('Bagikan layar', 'Share screen'),
          icon: Icons.screen_share_outlined,
          onPressed: null,
        ),
      ),
      Btn(
        tr('Keluar voice', 'Leave voice'),
        kind: BtnKind.danger,
        icon: Icons.call_end,
        onPressed: onLeave,
      ),
    ],
  );
}
