import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../shared/ui.dart';
import '../workspace/workspace_frame.dart';
import 'voice_controller.dart';

/// F-16: voice room. Audio tidak direkam.
class VoicePage extends StatelessWidget {
  const VoicePage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => WorkspaceFrame(
    id: id,
    scroll: false,
    builder: (context, w, members, _) => PageEnter(child: _Room(w: w)),
  );
}

class _Room extends StatefulWidget {
  const _Room({required this.w});
  final Workspace w;
  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> {
  VoiceStatus? _status;
  StreamSubscription<Object?>? _sub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
      _sub = AppScope.of(context).realtime.watch(widget.w.id).listen((e) {
        if (e.type.startsWith('voice.') || e.type == 'ws.reconnected') _load();
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await AppScope.of(context).session.api.voiceStatus(widget.w.id);
      if (mounted) setState(() => _status = s);
    } on ApiError {
      if (mounted) {
        setState(
          () =>
              _status ??= VoiceStatus(configured: true, participants: const []),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final voice = AppScope.of(context).voice;
    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) {
        final here = voice.workspaceId == widget.w.id && voice.inCall;
        return Container(
          padding: const EdgeInsets.all(S.s4),
          decoration: BoxDecoration(
            color: C.subtle,
            borderRadius: BorderRadius.circular(S.rLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.mic_none, size: 18, color: C.icon),
                  const SizedBox(width: S.s2),
                  Expanded(
                    child: Text(
                      here
                          ? '${voice.peers.length} peserta'
                          : 'Voice ${widget.w.name}',
                      style: T.bodyStrong,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text('Audio tidak direkam', style: T.small),
                ],
              ),
              const SizedBox(height: S.s3),
              if (voice.phase == VoicePhase.reconnecting && here)
                Padding(
                  padding: const EdgeInsets.only(bottom: S.s3),
                  child: Text(
                    'Koneksi terputus, menyambung ulang...',
                    style: T.smallStrong.copyWith(color: C.warning),
                  ),
                ),
              if (voice.micBlocked && here)
                Padding(
                  padding: const EdgeInsets.only(bottom: S.s3),
                  child: Text(
                    'Mikrofon diblokir. Izinkan di pengaturan browser, kamu tetap bisa mendengar.',
                    style: T.smallStrong.copyWith(color: C.danger),
                  ),
                ),
              Expanded(
                child: here
                    ? _Tiles(voice.peers)
                    : _Lobby(w: widget.w, status: _status, voice: voice),
              ),
              if (here) ...[const SizedBox(height: S.s3), _Controls(voice)],
            ],
          ),
        );
      },
    );
  }
}

class _Lobby extends StatelessWidget {
  const _Lobby({required this.w, required this.status, required this.voice});
  final Workspace w;
  final VoiceStatus? status;
  final VoiceController voice;

  @override
  Widget build(BuildContext context) {
    final s = status;
    if (s == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (!s.configured) {
      return StateView(
        icon: Icons.mic_off_outlined,
        title: 'Voice belum tersedia',
        body:
            'Server voice belum dikonfigurasi pada mode ini. Chat, papan tugas, dan kalender tetap bisa dipakai.',
        action: Btn(
          'Buka chat kelompok',
          onPressed: () => context.go('/w/${w.id}/chat'),
        ),
      );
    }
    final names = s.participants.map((p) => p.displayName).join(', ');
    return StateView(
      icon: Icons.mic_none,
      title: s.participants.isEmpty
          ? 'Belum ada yang di voice'
          : '${s.participants.length} orang di voice',
      body:
          voice.error ??
          (s.participants.isEmpty
              ? 'Mulai ngobrol, anggota lain bisa menyusul.'
              : names),
      action: Btn(
        s.participants.isEmpty ? 'Mulai voice' : 'Gabung voice',
        kind: BtnKind.primary,
        busy: voice.phase == VoicePhase.connecting,
        onPressed: () => voice.join(w.id, w.name),
      ),
    );
  }
}

class _Tiles extends StatelessWidget {
  const _Tiles(this.peers);
  final List<VoicePeer> peers;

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
                SizedBox(width: w, height: 180, child: _Tile(p)),
            ],
          ),
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.p);
  final VoicePeer p;

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        '${p.name}${p.muted ? ', mikrofon mati' : ''}${p.speaking ? ', sedang bicara' : ''}',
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
          Center(child: Avatar(p.name, size: 72)),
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
                    const Icon(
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
  const _Controls(this.voice);
  final VoiceController voice;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: S.s2,
    runSpacing: S.s2,
    children: [
      Btn(
        voice.micOn ? 'Matikan mikrofon' : 'Nyalakan mikrofon',
        icon: voice.micOn ? Icons.mic_none : Icons.mic_off_outlined,
        onPressed: voice.toggleMic,
      ),
      const Tooltip(
        message: 'Kamera hadir di paket Final Day',
        child: Btn(
          'Kamera',
          icon: Icons.videocam_off_outlined,
          onPressed: null,
        ),
      ),
      const Tooltip(
        message: 'Berbagi layar hadir di paket Final Day',
        child: Btn(
          'Bagikan layar',
          icon: Icons.screen_share_outlined,
          onPressed: null,
        ),
      ),
      Btn(
        'Keluar voice',
        kind: BtnKind.danger,
        icon: Icons.call_end,
        onPressed: voice.leave,
      ),
    ],
  );
}
