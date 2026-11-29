import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../core/realtime.dart';
import '../../core/web_media.dart';
import '../../shared/blocks.dart';
import '../../shared/ui.dart';
import '../workspace/workspace_frame.dart';
import 'chat_attachments.dart';
import 'chat_mentions.dart';

final Map<String, ({List<double> peaks, double durationSeconds})>
_sessionVoiceWaveCache = {};
final Map<String, int> _sessionFileSizeCache = {};

void _rememberSessionFileSize(String key, int bytes) {
  if (key.isEmpty || bytes <= 0) return;
  if (_sessionFileSizeCache.length >= 120) {
    _sessionFileSizeCache.remove(_sessionFileSizeCache.keys.first);
  }
  _sessionFileSizeCache[key] = bytes;
}

void _rememberSessionVoiceWave(
  String key,
  List<double> peaks,
  double durationSeconds,
) {
  if (key.isEmpty || peaks.isEmpty) return;
  if (_sessionVoiceWaveCache.length >= 120) {
    _sessionVoiceWaveCache.remove(_sessionVoiceWaveCache.keys.first);
  }
  _sessionVoiceWaveCache[key] = (
    peaks: List<double>.unmodifiable(peaks),
    durationSeconds: durationSeconds,
  );
}

/// F-15: chat kelompok realtime.
class ChatPage extends StatelessWidget {
  const ChatPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => WorkspaceFrame(
    id: id,
    scroll: false,
    hideHeaderOnCompact: true,
    builder: (context, w, members, _) => _Chat(w: w, members: members),
  );
}

class _Pending {
  _Pending(
    this.key,
    this.content, {
    this.replyToId,
    this.attachment,
    this.preview = '',
  });
  final String key, content, preview;
  final String? replyToId;
  final ChatAttachment? attachment;
  bool failed = false;
}

class _Chat extends StatefulWidget {
  const _Chat({required this.w, required this.members});
  final Workspace w;
  final List<Member> members;
  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _byId = <String, ChatMessage>{};
  final _pending = <_Pending>[];
  final _msgKeys = <String, GlobalKey>{};
  List<String> _pinnedIds = [];
  int _pinCursor = 0;
  ChatMessage? _replyTo;
  ActiveMention? _activeMention;
  int _mentionIndex = 0;
  String? _highlightedId;
  Timer? _highlightTimer;
  StreamSubscription<RealtimeEvent>? _sub;
  bool _loading = true, _older = false, _hasMore = true, _loadedOlder = false;
  Object? _error;
  int _seq = 0;

  ChatAttachment? _pendingAttachment;
  bool _emojiOpen = false;
  final _attachPortal = OverlayPortalController();
  final _attachLink = LayerLink();
  bool get _attachOpen => _attachPortal.isShowing;
  int _emojiCategory = 1;
  final List<String> _recentEmojis = [];
  bool _hasDraft = false;
  bool _attachBusy = false;
  VoiceNoteRecorder? _recorder;
  bool _recording = false;
  bool _startingRecording = false;
  bool _sendingVoice = false;
  int _recordSeconds = 0;
  // Harus growable: tiap level baru menggeser jendela (removeAt + add).
  final List<double> _recordLevels = List<double>.filled(
    96,
    0.06,
    growable: true,
  );
  final List<double> _recordedPeaks = <double>[];
  Timer? _recordTimer;
  Realtime? _realtime;
  // Status mengetik/merekam anggota lain: userId -> (state, kedaluwarsa).
  final _typers = <String, ({String state, DateTime until})>{};
  Timer? _typersTimer;
  Timer? _typingIdleTimer;
  String _myTypingState = 'idle';
  DateTime _lastTypingSent = DateTime.fromMillisecondsSinceEpoch(0);
  String _lastDraftText = '';
  // Centang baca: userId -> waktu baca terakhir (GET /messages/reads).
  Map<String, DateTime> _reads = const {};
  bool _receiptsOn = true;
  String? _lastMarkedId;
  Timer? _markTimer;
  final Map<String, Future<({Uint8List bytes, String mimeType})>> _mediaCache =
      {};
  static const _maxVoiceSeconds = 600;

  Future<({Uint8List bytes, String mimeType})> _loadMedia(String urlOrPath) {
    final existing = _mediaCache[urlOrPath];
    if (existing != null) return existing;
    if (_mediaCache.length >= 40) {
      _mediaCache.remove(_mediaCache.keys.first);
    }
    final fut = _api.fetchProtectedMedia(urlOrPath).catchError((Object err) {
      _mediaCache.remove(urlOrPath);
      throw err;
    });
    _mediaCache[urlOrPath] = fut;
    return fut;
  }

  void _hideAttachMenu() {
    if (_attachPortal.isShowing) {
      _attachPortal.hide();
    }
  }

  CooraApi get _api => AppScope.of(context).session.api;
  String? get _me => AppScope.of(context).session.user?.id;
  String get _pinPrefKey => 'coora.chat.pinned.${widget.w.id}';
  String get _cacheKey => 'chat-${widget.w.id}';

  void _rememberCache() {
    pageCache[_cacheKey] = _byId.values.toList();
  }

  @override
  void initState() {
    super.initState();
    final cached = pageCache[_cacheKey];
    if (cached is List<ChatMessage> && cached.isNotEmpty) {
      for (final m in cached) {
        _byId[m.id] = m;
      }
      _loading = false;
    }
    _scroll.addListener(_onScroll);
    _input.addListener(_syncMention);
    _input.addListener(_onDraftChanged);
    _loadPinned();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scope = AppScope.of(context);
      scope.onlinePresence.fetch(widget.w.id).then((_) {}, onError: (_) {});
      _load();
      _realtime = scope.realtime;
      _sub = scope.realtime.watch(widget.w.id).listen(_onEvent);
    });
  }

  /// Kirim status mengetik/merekam. Status sama dikirim ulang tiap 3 detik
  /// sebagai detak, supaya penerima tahu status masih berlangsung.
  void _emitTyping(String state) {
    if (state == 'idle' && _myTypingState == 'idle') return;
    final now = DateTime.now();
    if (state == _myTypingState &&
        now.difference(_lastTypingSent) < const Duration(seconds: 3)) {
      return;
    }
    _myTypingState = state;
    _lastTypingSent = now;
    _realtime?.send(widget.w.id, 'typing.update', {'state': state});
  }

  void _onDraftChanged() {
    final text = _input.text;
    if (text == _lastDraftText) return;
    _lastDraftText = text;
    if (_recording || _startingRecording) return;
    _typingIdleTimer?.cancel();
    if (text.trim().isEmpty) {
      _emitTyping('idle');
      return;
    }
    _emitTyping('typing');
    _typingIdleTimer = Timer(const Duration(seconds: 4), () {
      if (_myTypingState == 'typing') _emitTyping('idle');
    });
  }

  void _onTypingEvent(RealtimeEvent e) {
    final p = e.payload is Map ? e.payload as Map : const {};
    final actor = e.actorId.isNotEmpty
        ? e.actorId
        : (p['user_id'] as String? ?? '');
    if (actor.isEmpty || actor == _me) return;
    final state = p['state'] as String? ?? 'idle';
    setState(() {
      if (state == 'typing' || state == 'recording') {
        _typers[actor] = (
          state: state,
          until: DateTime.now().add(const Duration(seconds: 7)),
        );
      } else {
        _typers.remove(actor);
      }
    });
    if (_typers.isNotEmpty && _typersTimer == null) {
      _typersTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final now = DateTime.now();
        final before = _typers.length;
        _typers.removeWhere((_, v) => v.until.isBefore(now));
        if (_typers.length != before) setState(() {});
        if (_typers.isEmpty) {
          _typersTimer?.cancel();
          _typersTimer = null;
        }
      });
    }
  }

  String? _typingLabel() {
    if (_typers.isEmpty) return null;
    String nameOf(String id) {
      for (final m in widget.members) {
        if (m.userId == id) {
          final first = m.displayName.trim().split(RegExp(r'\s+')).first;
          return first.isNotEmpty ? first : tr('Anggota', 'Member');
        }
      }
      return tr('Anggota', 'Member');
    }

    final recording = [
      for (final e in _typers.entries)
        if (e.value.state == 'recording') nameOf(e.key),
    ];
    final typing = [
      for (final e in _typers.entries)
        if (e.value.state == 'typing') nameOf(e.key),
    ];
    String join(List<String> names) {
      if (names.length == 1) return names.first;
      if (names.length == 2) {
        return tr('${names[0]} dan ${names[1]}', '${names[0]} and ${names[1]}');
      }
      return tr('${names.length} orang', '${names.length} people');
    }

    final parts = <String>[
      if (recording.isNotEmpty)
        tr(
          '${join(recording)} sedang merekam voice note',
          recording.length == 1
              ? '${join(recording)} is recording a voice note'
              : '${join(recording)} are recording voice notes',
        ),
      if (typing.isNotEmpty)
        tr(
          '${join(typing)} sedang mengetik',
          typing.length == 1
              ? '${join(typing)} is typing'
              : '${join(typing)} are typing',
        ),
    ];
    return parts.join(' · ');
  }

  @override
  void dispose() {
    _sub?.cancel();
    _highlightTimer?.cancel();
    _recordTimer?.cancel();
    _typersTimer?.cancel();
    _typingIdleTimer?.cancel();
    _markTimer?.cancel();
    _emitTyping('idle');
    _recorder?.dispose();
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _input
      ..removeListener(_syncMention)
      ..removeListener(_onDraftChanged)
      ..dispose();
    _focus.dispose();
    super.dispose();
  }

  List<Member> _resolvedMembers(AppScope scope) =>
      syncMembersWithSessionUser(widget.members, scope.session.user);

  List<({String handle, String title, Member? member})> _mentionCandidates(
    String query,
    List<Member> members,
  ) {
    final q = query.trim().toLowerCase();
    final out = <({String handle, String title, Member? member})>[];
    if (q.isEmpty || 'all'.startsWith(q) || 'semua'.startsWith(q)) {
      out.add((
        handle: 'all',
        title: tr(
          'Semua anggota (${members.length})',
          'All members (${members.length})',
        ),
        member: null,
      ));
    }
    final sorted = [...members]
      ..sort((a, b) {
        final am = a.userId == _me ? 1 : 0;
        final bm = b.userId == _me ? 1 : 0;
        if (am != bm) return am.compareTo(bm);
        return a.displayName.toLowerCase().compareTo(
          b.displayName.toLowerCase(),
        );
      });
    for (final m in sorted) {
      final handle = memberMentionHandle(m);
      if (q.isEmpty ||
          handle.contains(q) ||
          m.username.toLowerCase().contains(q) ||
          m.displayName.toLowerCase().contains(q)) {
        out.add((
          handle: handle,
          title: m.userId == _me
              ? tr('${m.displayName} (kamu)', '${m.displayName} (you)')
              : m.displayName,
          member: m,
        ));
      }
    }
    return out;
  }

  void _syncMention() {
    final hasText = _input.text.trim().isNotEmpty;
    final sel = _input.selection;
    final cursor = sel.isValid ? sel.extentOffset : _input.text.length;
    final next = detectActiveMention(_input.text, cursor);
    final changed =
        next?.start != _activeMention?.start ||
        next?.end != _activeMention?.end ||
        next?.query != _activeMention?.query;
    if (!changed && hasText == _hasDraft) return;
    setState(() {
      _hasDraft = hasText;
      if (changed) {
        _activeMention = next;
        _mentionIndex = 0;
      }
    });
  }

  void _pickMention(String handle) {
    final active = _activeMention;
    if (active == null) return;
    final applied = applyMention(_input.text, active, handle);
    _input.value = TextEditingValue(
      text: applied.text,
      selection: TextSelection.collapsed(offset: applied.cursorOffset),
    );
    setState(() {
      _activeMention = null;
      _mentionIndex = 0;
    });
    _focus.requestFocus();
  }

  void _insertAtTrigger() {
    final text = _input.text;
    final sel = _input.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final before = text.substring(0, start);
    final after = text.substring(end);
    final needSpace =
        before.isNotEmpty && !RegExp(r'\s$').hasMatch(before);
    final insert = needSpace ? ' @' : '@';
    _input.value = TextEditingValue(
      text: '$before$insert$after',
      selection: TextSelection.collapsed(offset: before.length + insert.length),
    );
    _focus.requestFocus();
  }

  void _insertEmoji(String emoji) {
    final text = _input.text;
    final sel = _input.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final before = text.substring(0, start);
    final after = text.substring(end);
    _input.value = TextEditingValue(
      text: '$before$emoji$after',
      selection: TextSelection.collapsed(offset: before.length + emoji.length),
    );
    setState(() {
      _recentEmojis.remove(emoji);
      _recentEmojis.insert(0, emoji);
      if (_recentEmojis.length > 24) {
        _recentEmojis.removeRange(24, _recentEmojis.length);
      }
    });
    _focus.requestFocus();
  }

  Future<void> _pickImageAttachment() async {
    if (_attachBusy) return;
    // Buka file dialog sinkron di gestur klik agar tidak diblokir browser.
    final pickFuture = pickChatImageData(maxBytes: 10 * 1024 * 1024);
    _hideAttachMenu();
    setState(() {
      _attachBusy = true;
      _emojiOpen = false;
    });
    try {
      final picked = await pickFuture;
      if (picked != null && mounted) {
        setState(() {
          _pendingAttachment = ChatAttachment(
            kind: ChatAttachmentKind.image,
            name: picked.name,
            mimeType: normalizeChatImageMime(picked.mimeType, picked.name),
            sizeBytes: picked.sizeBytes,
            dataUrl: picked.dataUrl,
            bytes: picked.bytes,
          );
        });
        _focus.requestFocus();
      }
    } on FormatException catch (e) {
      if (mounted) {
        toast(
          context,
          switch (e.message) {
            'file_too_large' => tr(
              'Ukuran gambar melebihi batas maksimal 10 MB.',
              'Image exceeds the 10 MB size limit.',
            ),
            'unsupported_file_type' => tr(
              'Format SVG atau HTML tidak diizinkan. Gunakan PNG, JPEG, GIF, atau WebP.',
              'SVG or HTML files are not allowed. Use PNG, JPEG, GIF, or WebP.',
            ),
            _ => tr('File gambar tidak valid.', 'Invalid image file.'),
          },
        );
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _attachBusy = false);
    }
  }

  Future<void> _pickFileAttachment() async {
    if (_attachBusy) return;
    // Buka file dialog sinkron di gestur klik agar tidak diblokir browser.
    final pickFuture = pickChatFileData(maxBytes: 10 * 1024 * 1024);
    _hideAttachMenu();
    setState(() {
      _attachBusy = true;
      _emojiOpen = false;
    });
    try {
      final picked = await pickFuture;
      if (picked != null && mounted) {
        setState(() {
          _pendingAttachment = ChatAttachment(
            kind: ChatAttachmentKind.file,
            name: picked.name,
            mimeType: picked.mimeType,
            sizeBytes: picked.sizeBytes,
            dataUrl: picked.dataUrl,
            bytes: picked.bytes,
          );
        });
        _focus.requestFocus();
      }
    } on FormatException catch (e) {
      if (mounted) {
        toast(
          context,
          switch (e.message) {
            'file_too_large' => tr(
              'Ukuran file melebihi batas maksimal 10 MB.',
              'File exceeds the 10 MB size limit.',
            ),
            'unsupported_file_type' => tr(
              'File SVG atau HTML tidak diizinkan demi keamanan.',
              'SVG or HTML files are not allowed for security.',
            ),
            _ => tr('Gagal membaca file.', 'Failed to read file.'),
          },
        );
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _attachBusy = false);
    }
  }

  Future<void> _startRecording() async {
    if (_recording || _startingRecording || _sendingVoice) return;
    final rec = VoiceNoteRecorder();
    _startingRecording = true;
    try {
      _hideAttachMenu();
      _recordedPeaks.clear();
      setState(() {
        _emojiOpen = false;
        for (var i = 0; i < _recordLevels.length; i++) {
          _recordLevels[i] = 0.06;
        }
      });
      await rec.start(
        onLevel: (lvl) {
          if (!mounted || (!_recording && !_startingRecording)) return;
          final clamped = lvl.clamp(0.05, 1.0);
          if (_recordedPeaks.length < 12000) {
            _recordedPeaks.add(clamped);
          }
          setState(() {
            _recordLevels
              ..removeAt(0)
              ..add(clamped);
          });
        },
      );
      if (!mounted) {
        rec.dispose();
        return;
      }
      _recorder?.dispose();
      _recorder = rec;
      _recordTimer?.cancel();
      _hideAttachMenu();
      setState(() {
        _recording = true;
        _recordSeconds = 0;
        _emojiOpen = false;
      });
      _typingIdleTimer?.cancel();
      _emitTyping('recording');
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_recording) return;
        _emitTyping('recording');
        final next = _recordSeconds + 1;
        if (next >= _maxVoiceSeconds) {
          _finishRecordingAndSend();
        } else {
          setState(() => _recordSeconds = next);
        }
      });
    } catch (_) {
      rec.dispose();
      _recordedPeaks.clear();
      if (mounted) {
        toast(
          context,
          tr(
            'Tidak bisa mengakses mikrofon. Periksa izin mikrofon di browser.',
            'Could not access microphone. Check browser microphone permissions.',
          ),
        );
      }
    } finally {
      _startingRecording = false;
    }
  }

  void _cancelRecording() {
    _recordTimer?.cancel();
    _emitTyping('idle');
    _recorder?.cancel();
    _recordedPeaks.clear();
    setState(() {
      _recording = false;
      _recordSeconds = 0;
    });
  }

  Future<void> _finishRecordingAndSend() async {
    if (!_recording || _sendingVoice) return;
    _recordTimer?.cancel();
    _emitTyping('idle');
    final capturedPeaks = _recordedPeaks.any((v) => v > 0.09)
        ? resampleWaveformPeaks(_recordedPeaks, targetCount: 36)
        : null;
    _recordedPeaks.clear();
    setState(() => _sendingVoice = true);
    try {
      final recorded = await _recorder?.stop();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _recordSeconds = 0;
        _sendingVoice = false;
      });
      if (recorded == null) return;
      final hasBytes = recorded.bytes != null && recorded.bytes!.isNotEmpty;
      if (!hasBytes && recorded.dataUrl.isEmpty) return;
      final att = ChatAttachment(
        kind: ChatAttachmentKind.audio,
        name: recorded.fileName,
        mimeType: recorded.mimeType,
        sizeBytes: recorded.sizeBytes,
        durationSeconds: recorded.durationSeconds,
        dataUrl: recorded.dataUrl,
        bytes: recorded.bytes,
        isVoiceNote: true,
        waveformPeaks: capturedPeaks,
      );
      await _sendAttachment(att, '');
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          _recording = false;
          _recordSeconds = 0;
          _sendingVoice = false;
        });
        toast(
          context,
          e.message == 'file_too_large'
              ? tr(
                  'Ukuran voice note melebihi batas 5 MB.',
                  'Voice note exceeds the 5 MB size limit.',
                )
              : tr('Gagal merekam voice note.', 'Failed to record voice note.'),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _recording = false;
          _recordSeconds = 0;
          _sendingVoice = false;
        });
        toast(
          context,
          tr('Gagal merekam voice note.', 'Failed to record voice note.'),
        );
      }
    }
  }

  Future<void> _loadPinned() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _pinnedIds = List<String>.from(p.getStringList(_pinPrefKey) ?? const []);
    });
  }

  Future<void> _savePinned() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_pinPrefKey, _pinnedIds);
  }

  void _onScroll() {
    if (_loading || _older || !_hasMore || !_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 160) {
      _loadOlder();
    }
  }

  Future<void> _loadReads() async {
    if (!_receiptsOn) return;
    try {
      final reads = await _api.chatReads(widget.w.id);
      if (mounted) setState(() => _reads = reads);
    } on ApiError catch (e) {
      // Backend lama belum punya endpoint ini: centang tetap abu-abu.
      if (e.status == 404 || e.status == 405) _receiptsOn = false;
    } catch (_) {}
  }

  /// Laporkan pesan terbaru yang sudah tampil sebagai terbaca (debounce).
  void _scheduleMarkRead() {
    if (!_receiptsOn) return;
    _markTimer?.cancel();
    _markTimer = Timer(const Duration(milliseconds: 800), () async {
      if (!mounted || _byId.isEmpty) return;
      final latest = _byId.values.reduce(
        (a, b) => a.createdAt.isAfter(b.createdAt) ? a : b,
      );
      if (latest.id == _lastMarkedId) return;
      _lastMarkedId = latest.id;
      try {
        await _api.markChatRead(widget.w.id, latest.id);
      } on ApiError catch (e) {
        if (e.status == 404 || e.status == 405) _receiptsOn = false;
      } catch (_) {
        _lastMarkedId = null;
      }
    });
  }

  void _onReceiptEvent(RealtimeEvent e) {
    final p = e.payload is Map ? e.payload as Map : const {};
    final uid = (p['user_id'] as String?) ?? e.actorId;
    final at = DateTime.tryParse('${p['last_read_at'] ?? ''}');
    if (uid.isEmpty || at == null) return;
    final prev = _reads[uid];
    if (prev != null && !at.isAfter(prev)) return;
    setState(() => _reads = {..._reads, uid: at});
  }

  void _onEvent(RealtimeEvent e) {
    if (e.type == 'typing.updated') {
      _onTypingEvent(e);
      return;
    }
    if (e.type == 'receipt.updated') {
      _onReceiptEvent(e);
      return;
    }
    if (e.type == 'chat.message_created' && e.payload is Map) {
      _typers.remove(e.actorId);
      if (e.actorId != _me) _scheduleMarkRead();
      final nearBottom = !_scroll.hasClients || _scroll.position.pixels <= 140;
      final m = ChatMessage.fromJson(
        Map<String, dynamic>.from(e.payload as Map),
      );
      setState(() => _byId[m.id] = m);
      _rememberCache();
      if (nearBottom) _toBottom();
    } else if (e.type == 'chat.message_updated' && e.payload is Map) {
      final m = ChatMessage.fromJson(
        Map<String, dynamic>.from(e.payload as Map),
      );
      final prev = _byId[m.id];
      final fallbackMember = tr('Anggota', 'Member');
      final hasRealName =
          m.senderName.trim().isNotEmpty &&
          m.senderName != 'Anggota' &&
          m.senderName != 'Member';
      final resolvedName = hasRealName
          ? m.senderName
          : (prev?.senderName ?? fallbackMember);
      setState(() {
        _byId[m.id] = m.copyWith(
          senderName: resolvedName,
          editedAt: m.editedAt ?? DateTime.now(),
        );
      });
      _rememberCache();
    } else if (e.type == 'chat.message_deleted') {
      final id = e.payload is Map ? (e.payload as Map)['id'] as String? : null;
      if (id != null && id.isNotEmpty) {
        setState(() {
          _byId.remove(id);
          _msgKeys.remove(id);
          if (_replyTo?.id == id) _replyTo = null;
          _pinnedIds.remove(id);
        });
        _rememberCache();
        _savePinned();
      } else {
        _load();
      }
    } else if (e.type.startsWith('chat.') ||
        e.type == RealtimeEvent.reconnected) {
      _load();
    }
  }

  Future<void> _load() async {
    final wasEmpty = _byId.isEmpty;
    final nearBottom = !_scroll.hasClients || _scroll.position.pixels <= 140;
    try {
      final list = await _api.messages(widget.w.id);
      if (!mounted) return;
      setState(() {
        final keepOlder = _loadedOlder && list.isNotEmpty
            ? _byId.values.where((m) => m.createdAt.isBefore(_oldest(list)))
            : const <ChatMessage>[];
        final merged = {
          for (final m in keepOlder) m.id: m,
          for (final m in list) m.id: m,
        };
        _byId
          ..clear()
          ..addAll(merged);
        _hasMore = list.length >= 50;
        _loading = false;
        _error = null;
      });
      _rememberCache();
      if (wasEmpty || nearBottom) _toBottom();
      unawaited(_loadReads());
      _scheduleMarkRead();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  DateTime _oldest(List<ChatMessage> l) =>
      l.map((m) => m.createdAt).reduce((a, b) => a.isBefore(b) ? a : b);

  Future<void> _loadOlder() async {
    if (_older || !_hasMore || _byId.isEmpty) return;
    setState(() => _older = true);
    try {
      final list = await _api.messages(
        widget.w.id,
        before: _oldest(_byId.values.toList()),
      );
      if (!mounted) return;
      setState(() {
        if (list.isNotEmpty) _loadedOlder = true;
        for (final m in list) {
          _byId[m.id] = m;
        }
        _hasMore = list.length >= 50;
        _older = false;
      });
      _rememberCache();
    } catch (e) {
      if (mounted) {
        setState(() => _older = false);
        toast(context, errorText(e));
      }
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  Future<void> _send([_Pending? retry]) async {
    if (retry != null) {
      if (retry.attachment != null) {
        await _sendAttachment(retry.attachment!, retry.content, retry: retry);
      } else {
        await _sendEncodedContent(retry.content, retry: retry);
      }
      return;
    }
    final rawText = _input.text.trim();
    final att = _pendingAttachment;
    if (att != null) {
      await _sendAttachment(att, rawText);
      return;
    }
    if (rawText.isEmpty) return;
    await _sendEncodedContent(rawText);
  }

  Future<void> _sendAttachment(
    ChatAttachment att,
    String caption, {
    _Pending? retry,
  }) async {
    final replyId = retry != null ? retry.replyToId : _replyTo?.id;
    final preview = formatAttachmentPreviewLabel(att, caption: caption);
    final p =
        retry ??
        _Pending(
          'p${_seq++}',
          caption,
          replyToId: replyId,
          attachment: att,
          preview: preview,
        );
    setState(() {
      p.failed = false;
      if (retry == null) {
        _pending.add(p);
        _input.clear();
        _hasDraft = false;
        _replyTo = null;
        _pendingAttachment = null;
        _emojiOpen = false;
        _hideAttachMenu();
      }
    });
    _toBottom();
    _focus.requestFocus();
    try {
      var m = await () async {
        final bytes = att.bytes;
        if (bytes != null && bytes.isNotEmpty) {
          return att.isVoiceNote
              ? _api.sendVoiceNoteMessage(
                  widget.w.id,
                  bytes: bytes,
                  fileName: att.name,
                  mimeType: att.mimeType,
                  durationSeconds: att.durationSeconds,
                  replyToId: replyId,
                )
              : _api.sendAttachmentMessage(
                  widget.w.id,
                  bytes: bytes,
                  fileName: att.name,
                  mimeType: att.kind == ChatAttachmentKind.image
                      ? normalizeChatImageMime(att.mimeType, att.name)
                      : att.mimeType,
                  caption: caption,
                  replyToId: replyId,
                );
        }
        return _api.sendMessage(
          widget.w.id,
          encodeChatAttachment(att, caption: caption),
          replyToId: replyId,
        );
      }();
      final bytes = att.bytes;
      if (bytes != null && bytes.isNotEmpty) {
        final serverAtt = m.attachment;
        if (serverAtt != null) {
          final remoteUrl = ChatAttachment.fromServer(
            serverAtt,
            workspaceId: widget.w.id,
          ).remoteUrl;
          if (serverAtt.sizeBytes <= 0 ||
              (serverAtt.isVoiceNote &&
                  serverAtt.durationSeconds <= 0 &&
                  att.durationSeconds > 0)) {
            m = m.copyWith(
              attachment: serverAtt.copyWith(
                sizeBytes: serverAtt.sizeBytes > 0
                    ? serverAtt.sizeBytes
                    : bytes.length,
                durationSeconds: serverAtt.durationSeconds > 0
                    ? serverAtt.durationSeconds
                    : att.durationSeconds,
              ),
            );
          }
          if (remoteUrl.isNotEmpty) {
            _mediaCache[remoteUrl] = Future.value((
              bytes: bytes,
              mimeType: att.kind == ChatAttachmentKind.image
                  ? normalizeChatImageMime(att.mimeType, att.name)
                  : att.mimeType,
            ));
            _rememberSessionFileSize(remoteUrl, bytes.length);
            if (att.waveformPeaks != null && att.waveformPeaks!.isNotEmpty) {
              _rememberSessionVoiceWave(
                remoteUrl,
                att.waveformPeaks!,
                att.durationSeconds.toDouble(),
              );
            }
          }
        }
      }
      if (mounted) {
        setState(() {
          _pending.remove(p);
          _byId[m.id] = m;
        });
        _rememberCache();
        _toBottom();
      }
    } catch (e) {
      if (mounted) {
        setState(() => p.failed = true);
        toast(context, errorText(e));
      }
    }
  }

  Future<void> _sendEncodedContent(String content, {_Pending? retry}) async {
    final replyId = retry != null ? retry.replyToId : _replyTo?.id;
    final p = retry ?? _Pending('p${_seq++}', content, replyToId: replyId);
    setState(() {
      p.failed = false;
      if (retry == null) {
        _pending.add(p);
        _input.clear();
        _hasDraft = false;
        _replyTo = null;
        _pendingAttachment = null;
        _emojiOpen = false;
        _hideAttachMenu();
      }
    });
    _toBottom();
    _focus.requestFocus();
    try {
      final m = await _api.sendMessage(
        widget.w.id,
        content,
        replyToId: replyId,
      );
      if (mounted) {
        setState(() {
          _pending.remove(p);
          _byId[m.id] = m;
        });
        _rememberCache();
        _toBottom();
      }
    } catch (e) {
      if (mounted) {
        setState(() => p.failed = true);
        toast(context, errorText(e));
      }
    }
  }

  void _startReply(ChatMessage m) {
    setState(() => _replyTo = m);
    _focus.requestFocus();
  }

  Future<void> _copyMessage(ChatMessage m) async {
    final parsed = resolveChatMessageAttachment(m, workspaceId: widget.w.id);
    final textToCopy = parsed.caption.isNotEmpty
        ? parsed.caption
        : chatMessageDisplayPreview(m);
    await Clipboard.setData(ClipboardData(text: textToCopy));
    if (mounted) toast(context, tr('Pesan disalin.', 'Message copied.'));
  }

  void _togglePin(ChatMessage m) {
    final wasPinned = _pinnedIds.contains(m.id);
    setState(() {
      if (wasPinned) {
        _pinnedIds.remove(m.id);
        _pinCursor = 0;
      } else {
        _pinnedIds.remove(m.id);
        _pinnedIds.insert(0, m.id);
        _pinCursor = 0;
      }
    });
    _savePinned();
    toast(
      context,
      wasPinned
          ? tr('Sematan dilepas.', 'Message unpinned.')
          : tr('Pesan disematkan.', 'Message pinned.'),
    );
  }

  void _jumpToMessage(String id) {
    final ctx = _msgKeys[id]?.currentContext;
    if (ctx == null) {
      toast(
        context,
        tr('Pesan berada di riwayat yang lebih lama.', 'Message is in older history.'),
      );
      return;
    }
    Scrollable.ensureVisible(
      ctx,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: kEaseOut,
      alignment: 0.35,
    );
    _highlightTimer?.cancel();
    setState(() => _highlightedId = id);
    _highlightTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && _highlightedId == id) {
        setState(() => _highlightedId = null);
      }
    });
  }

  Future<void> _edit(ChatMessage m) async {
    final parsed = resolveChatMessageAttachment(m, workspaceId: widget.w.id);
    final c = TextEditingController(text: parsed.caption);
    final next = await showCooraDialog<String>(
      context,
      title: parsed.attachment != null
          ? tr('Edit keterangan', 'Edit caption')
          : tr('Edit pesan', 'Edit message'),
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldLabel(
            parsed.attachment != null
                ? tr('Keterangan', 'Caption')
                : tr('Isi pesan', 'Message'),
          ),
          TextField(
            controller: c,
            autofocus: allowAutofocus,
            minLines: 2,
            maxLines: 5,
            style: T.body,
          ),
          const SizedBox(height: S.s4),
          Align(
            alignment: Alignment.centerRight,
            child: Btn(
              tr('Simpan', 'Save'),
              kind: BtnKind.primary,
              onPressed: () => Navigator.of(ctx).pop(c.text.trim()),
            ),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 300), c.dispose);
    if (next == null || !mounted) return;
    if (parsed.attachment == null && next.isEmpty) return;
    final nextEncoded = m.attachment != null
        ? next
        : (parsed.attachment != null
              ? encodeChatAttachment(parsed.attachment!, caption: next)
              : next);
    if (nextEncoded == m.content) return;
    try {
      final u = await _api.editMessage(widget.w.id, m.id, nextEncoded);
      if (mounted) {
        setState(() {
          _byId[u.id] = u.copyWith(
            senderName: u.senderName.isEmpty ? m.senderName : u.senderName,
            editedAt: u.editedAt ?? DateTime.now(),
            messageType: u.messageType != 'text' ? u.messageType : m.messageType,
            attachment: u.attachment ?? m.attachment,
          );
        });
        _rememberCache();
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _delete(ChatMessage m) async {
    final ok = await showCooraDialog<bool>(
      context,
      title: tr('Hapus pesan ini?', 'Delete this message?'),
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              'Pesan hilang untuk semua anggota.',
              'Message will be deleted for all members.',
            ),
            style: T.body,
          ),
          const SizedBox(height: S.s5),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn(
                tr('Batal', 'Cancel'),
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              const SizedBox(width: S.s2),
              Btn(
                tr('Hapus pesan', 'Delete message'),
                kind: BtnKind.danger,
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _api.deleteMessage(widget.w.id, m.id);
      if (mounted) {
        setState(() {
          _byId.remove(m.id);
          _msgKeys.remove(m.id);
          if (_replyTo?.id == m.id) _replyTo = null;
          _pinnedIds.remove(m.id);
        });
        _rememberCache();
        _savePinned();
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.onlinePresence, scope.session]),
      builder: (context, _) => _buildChat(context, scope),
    );
  }

  Widget _buildChat(BuildContext context, AppScope scope) {
    final compact = isCompact(context);
    final onlinePresence = scope.onlinePresence;
    final members = _resolvedMembers(scope);
    final meAvatar = scope.session.user?.avatarUrl ?? '';
    final avatars = {
      for (final m in members) m.userId: m.avatarUrl,
      if (_me != null && meAvatar.isNotEmpty) _me!: meAvatar,
    };
    final onlineCount = onlinePresence.onlineCount(
      widget.w.id,
      members.map((m) => m.userId),
    );
    final knownHandles = <String>{
      for (final m in members) ...memberMentionHandles(m),
    };
    final meMember = members.where((m) => m.userId == _me).firstOrNull;
    final myHandle = meMember == null ? null : memberMentionHandle(meMember);
    final mentionCandidates = _activeMention == null
        ? const <({String handle, String title, Member? member})>[]
        : _mentionCandidates(_activeMention!.query, members);
    final selectedMentionIdx = mentionCandidates.isEmpty
        ? 0
        : _mentionIndex.clamp(0, mentionCandidates.length - 1);
    final msgs = _byId.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final pinnedMsgs = [
      for (final id in _pinnedIds) ?_byId[id],
    ];
    final currentPinIdx = pinnedMsgs.isEmpty
        ? 0
        : _pinCursor.clamp(0, pinnedMsgs.length - 1);
    final activePinned = pinnedMsgs.isEmpty ? null : pinnedMsgs[currentPinIdx];
    final pinnedSet = _pinnedIds.toSet();

    final items = <_ChatListItem>[];
    if (_older && msgs.isNotEmpty) {
      items.add(const _ChatOlderItem());
    }
    DateTime? day;
    String? lastSender;
    for (final m in msgs) {
      final d = DateTime(m.createdAt.year, m.createdAt.month, m.createdAt.day);
      if (d != day) {
        items.add(_ChatDayItem(d));
        day = d;
        lastSender = null;
      }
      final key = _msgKeys.putIfAbsent(m.id, () => GlobalKey());
      final replyTarget = m.replyToId == null ? null : _byId[m.replyToId!];
      items.add(
        _ChatMessageItem(
          key: key,
          m: m,
          showName: m.senderId != lastSender,
          replyTarget: replyTarget,
        ),
      );
      lastSender = m.senderId;
    }
    for (final p in _pending) {
      final replyTarget = p.replyToId == null ? null : _byId[p.replyToId!];
      items.add(_ChatPendingItem(p: p, replyTarget: replyTarget));
    }

    final Widget list;
    if (_loading) {
      list = const DelayedSpinner();
    } else if (_error != null && msgs.isEmpty) {
      list = StateView(
        icon: Icons.cloud_off_outlined,
        title: tr('Gagal memuat chat', 'Failed to load chat'),
        body: errorText(_error!),
        action: Btn(tr('Coba lagi', 'Try again'), onPressed: _load),
      );
    } else if (items.isEmpty) {
      final starters = [
        tr('Halo tim, yuk mulai bagi tugas!', 'Hi team, let\'s split up tasks!'),
        tr('Kapan kita rapat minggu ini?', 'When should we meet this week?'),
        tr('Aku sudah update progres di papan tugas.', 'I updated my progress on the task board.'),
      ];
      list = StateView(
        icon: Icons.chat_bubble_outline,
        title: tr('Belum ada pesan', 'No messages yet'),
        body: tr(
          'Sapa kelompokmu. Pesan hanya terlihat oleh anggota ${widget.w.name}.',
          'Say hi to your group. Messages are only visible to ${widget.w.name} members.',
        ),
        action: Wrap(
          spacing: S.s2,
          runSpacing: S.s2,
          alignment: WrapAlignment.center,
          children: [
            for (final s in starters)
              ActionChip(
                label: Text(s, style: T.smallStrong),
                backgroundColor: C.subtle,
                side: BorderSide(color: C.border),
                onPressed: () {
                  _input.text = s;
                  _focus.requestFocus();
                },
              ),
          ],
        ),
      );
    } else {
      list = ListView.builder(
        controller: _scroll,
        reverse: true,
        padding: const EdgeInsets.all(S.s4),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final item = items[items.length - 1 - i];
          return switch (item) {
            _ChatOlderItem() => const Padding(
              padding: EdgeInsets.symmetric(vertical: S.s2),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
            _ChatDayItem(:final day) => _DayChip(day),
            _ChatMessageItem(:final key, :final m, :final showName, :final replyTarget) =>
              _Bubble(
                key: key,
                m: m,
                workspaceId: widget.w.id,
                loadMedia: _loadMedia,
                senderAvatar: avatars[m.senderId],
                senderOnline: onlinePresence.isOnline(widget.w.id, m.senderId),
                mine: m.senderId == _me,
                receipt: m.senderId == _me && _me != null
                    ? receiptFor(
                        messageAt: m.createdAt,
                        me: _me!,
                        memberIds: widget.members.map((x) => x.userId),
                        reads: _reads,
                      )
                    : null,
                showName: showName,
                pinned: pinnedSet.contains(m.id),
                highlighted: _highlightedId == m.id,
                knownHandles: knownHandles,
                myHandle: myHandle,
                replyTarget: replyTarget,
                compact: compact,
                onReply: () => _startReply(m),
                onCopy: () => _copyMessage(m),
                onTogglePin: () => _togglePin(m),
                onJumpToReply: m.replyToId == null
                    ? null
                    : () => _jumpToMessage(m.replyToId!),
                onEdit: () => _edit(m),
                onDelete: () => _delete(m),
              ),
            _ChatPendingItem(:final p, :final replyTarget) => _PendingBubble(
              p: p,
              replyTarget: replyTarget,
              onRetry: () => _send(p),
            ),
          };
        },
      );
    }

    final chatBox = Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rLg),
        border: Border.all(color: C.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 54,
            padding: const EdgeInsets.symmetric(horizontal: S.s4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: C.border)),
            ),
            child: Row(
              children: [
                WorkspaceMark(
                  widget.w.name,
                  size: 28,
                  url: widget.w.avatarUrl,
                ),
                const SizedBox(width: S.s2),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      compact ? widget.w.name : tr('Chat kelompok', 'Group chat'),
                      style: T.section,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (onlineCount > 0) ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFF22C55E),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr(
                      '$onlineCount online · ${widget.members.length} anggota',
                      '$onlineCount online · ${enCount(widget.members.length, 'member')}',
                    ),
                    style: T.small,
                  ),
                ] else
                  Text(
                    tr(
                      '${widget.members.length} anggota',
                      enCount(widget.members.length, 'member'),
                    ),
                    style: T.small,
                  ),
              ],
            ),
          ),
          if (activePinned != null)
            _PinnedBanner(
              message: activePinned,
              index: currentPinIdx,
              total: pinnedMsgs.length,
              onTap: () {
                _jumpToMessage(activePinned.id);
                if (pinnedMsgs.length > 1) {
                  setState(() {
                    _pinCursor = (currentPinIdx + 1) % pinnedMsgs.length;
                  });
                }
              },
              onUnpin: () => _togglePin(activePinned),
            ),
          Expanded(child: _loading ? list : PageEnter(child: list)),
          Container(
            padding: const EdgeInsets.all(S.s3),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: C.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _TypingIndicator(label: _typingLabel()),
                if (mentionCandidates.isNotEmpty) ...[
                  Container(
                    constraints: const BoxConstraints(maxHeight: 210),
                    margin: const EdgeInsets.only(bottom: S.s2),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: C.surface,
                      borderRadius: BorderRadius.circular(S.rMd),
                      border: Border.all(color: C.border),
                      boxShadow: E.raised,
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: mentionCandidates.length,
                        itemBuilder: (context, i) {
                          final item = mentionCandidates[i];
                          final active = i == selectedMentionIdx;
                          return InkWell(
                            hoverColor: C.accentSubtle,
                            onHover: (hovering) {
                              if (hovering && _mentionIndex != i) {
                                setState(() => _mentionIndex = i);
                              }
                            },
                            onTap: () => _pickMention(item.handle),
                            child: Container(
                              color: active ? C.accentSubtle : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: S.s3,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  if (item.member == null)
                                    Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: C.accentSubtle,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(
                                        Icons.groups_outlined,
                                        size: 16,
                                        color: C.primary,
                                      ),
                                    )
                                  else
                                    Avatar(
                                      item.member!.displayName,
                                      size: 28,
                                      url: avatars[item.member!.userId] ??
                                          item.member!.avatarUrl,
                                      online: onlinePresence.isOnline(
                                        widget.w.id,
                                        item.member!.userId,
                                      ),
                                    ),
                                  const SizedBox(width: S.s2),
                                  Expanded(
                                    child: Text(
                                      item.title,
                                      style: T.bodyStrong.copyWith(fontSize: 13.5),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: S.s2),
                                  Text(
                                    '@${item.handle}',
                                    style: T.smallStrong.copyWith(
                                      fontSize: 12,
                                      color: C.primaryText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
                if (_replyTo != null) ...[
                  _ReplyComposerBanner(
                    target: _replyTo!,
                    mine: _replyTo!.senderId == _me,
                    onCancel: () => setState(() => _replyTo = null),
                  ),
                  const SizedBox(height: S.s2),
                ],
                if (_pendingAttachment != null) ...[
                  _PendingAttachmentBanner(
                    att: _pendingAttachment!,
                    onRemove: () => setState(() => _pendingAttachment = null),
                  ),
                  const SizedBox(height: S.s2),
                ],
                if (_emojiOpen) ...[
                  _EmojiPickerPanel(
                    selectedCategory: _emojiCategory,
                    recentEmojis: _recentEmojis,
                    onSelectCategory: (idx) =>
                        setState(() => _emojiCategory = idx),
                    onPickEmoji: _insertEmoji,
                    onClose: () => setState(() => _emojiOpen = false),
                  ),
                  const SizedBox(height: S.s2),
                ],
                if (_recording)
                  _RecordingBar(
                    seconds: _recordSeconds,
                    maxSeconds: _maxVoiceSeconds,
                    levels: _recordLevels,
                    sending: _sendingVoice,
                    onCancel: _cancelRecording,
                    onSend: _finishRecordingAndSend,
                  )
                else
                  Builder(
                    builder: (_) {
                      final showSend = _hasDraft || _pendingAttachment != null;
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: C.canvas,
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: C.border),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  _ComposerIconBtn(
                                    icon: _emojiOpen
                                        ? Icons.keyboard_alt_outlined
                                        : Icons.sentiment_satisfied_outlined,
                                    label: tr('Pilih emoticon', 'Pick emoji'),
                                    active: _emojiOpen,
                                    onTap: () {
                                      _hideAttachMenu();
                                      setState(() => _emojiOpen = !_emojiOpen);
                                      if (!_emojiOpen) _focus.requestFocus();
                                    },
                                  ),
                                  Expanded(
                                    child: Focus(
                                      onKeyEvent: (_, e) {
                                        if (e is! KeyDownEvent) {
                                          return KeyEventResult.ignored;
                                        }
                                        if (mentionCandidates.isNotEmpty) {
                                          if (e.logicalKey ==
                                              LogicalKeyboardKey.arrowDown) {
                                            setState(() {
                                              _mentionIndex =
                                                  (selectedMentionIdx + 1) %
                                                  mentionCandidates.length;
                                            });
                                            return KeyEventResult.handled;
                                          }
                                          if (e.logicalKey ==
                                              LogicalKeyboardKey.arrowUp) {
                                            setState(() {
                                              _mentionIndex =
                                                  (selectedMentionIdx -
                                                      1 +
                                                      mentionCandidates.length) %
                                                  mentionCandidates.length;
                                            });
                                            return KeyEventResult.handled;
                                          }
                                          if (e.logicalKey ==
                                              LogicalKeyboardKey.escape) {
                                            setState(() {
                                              _activeMention = null;
                                              _mentionIndex = 0;
                                            });
                                            return KeyEventResult.handled;
                                          }
                                          if ((e.logicalKey ==
                                                      LogicalKeyboardKey.enter &&
                                                  !HardwareKeyboard
                                                      .instance
                                                      .isShiftPressed) ||
                                              e.logicalKey ==
                                                  LogicalKeyboardKey.tab) {
                                            _pickMention(
                                              mentionCandidates[
                                                      selectedMentionIdx]
                                                  .handle,
                                            );
                                            return KeyEventResult.handled;
                                          }
                                        }
                                        final enter = e.logicalKey ==
                                            LogicalKeyboardKey.enter;
                                        if (enter &&
                                            !HardwareKeyboard
                                                .instance
                                                .isShiftPressed) {
                                          _send();
                                          return KeyEventResult.handled;
                                        }
                                        return KeyEventResult.ignored;
                                      },
                                      child: TextField(
                                        controller: _input,
                                        focusNode: _focus,
                                        minLines: 1,
                                        maxLines: 4,
                                        style: T.body,
                                        decoration: InputDecoration(
                                          hintText: _pendingAttachment != null
                                              ? tr(
                                                  'Tambah keterangan (opsional)...',
                                                  'Add caption (optional)...',
                                                )
                                              : tr(
                                                  'Ketik pesan...',
                                                  'Message...',
                                                ),
                                          hintMaxLines: 1,
                                          filled: false,
                                          isDense: true,
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 10,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (!compact)
                                    _ComposerIconBtn(
                                      icon: Icons.alternate_email,
                                      label: tr(
                                        'Tag @all atau anggota',
                                        'Mention @all or member',
                                      ),
                                      onTap: _insertAtTrigger,
                                    ),
                                  if (_attachBusy)
                                    Container(
                                      width: 36,
                                      height: 36,
                                      margin: const EdgeInsets.symmetric(
                                        vertical: 2,
                                      ),
                                      alignment: Alignment.center,
                                      child: SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: C.primary,
                                        ),
                                      ),
                                    )
                                  else
                                    CompositedTransformTarget(
                                      link: _attachLink,
                                      child: OverlayPortal(
                                        controller: _attachPortal,
                                        overlayChildBuilder: (_) => Stack(
                                          children: [
                                            Positioned.fill(
                                              child: GestureDetector(
                                                behavior:
                                                    HitTestBehavior.translucent,
                                                onTap: () {
                                                  _hideAttachMenu();
                                                  setState(() {});
                                                },
                                              ),
                                            ),
                                            CompositedTransformFollower(
                                              link: _attachLink,
                                              showWhenUnlinked: false,
                                              targetAnchor: Alignment.topRight,
                                              followerAnchor:
                                                  Alignment.bottomRight,
                                              offset: const Offset(0, -10),
                                              child: Material(
                                                type: MaterialType.transparency,
                                                child: _AttachPopupMenu(
                                                  onPickImage:
                                                      _pickImageAttachment,
                                                  onPickFile:
                                                      _pickFileAttachment,
                                                  onMention: () {
                                                    _hideAttachMenu();
                                                    setState(() {});
                                                    _insertAtTrigger();
                                                  },
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        child: _ComposerIconBtn(
                                          icon: _attachOpen
                                              ? Icons.close
                                              : Icons.add_rounded,
                                          label: tr(
                                            'Lampirkan atau tag anggota',
                                            'Attach or mention member',
                                          ),
                                          active: _attachOpen,
                                          onTap: () {
                                            setState(() {
                                              if (_attachPortal.isShowing) {
                                                _attachPortal.hide();
                                              } else {
                                                _emojiOpen = false;
                                                _attachPortal.show();
                                              }
                                            });
                                          },
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Tooltip(
                            message: showSend
                                ? tr('Kirim pesan', 'Send message')
                                : tr('Rekam voice note', 'Record voice note'),
                            child: Semantics(
                              button: true,
                              label: showSend
                                  ? tr('Kirim', 'Send')
                                  : tr(
                                      'Rekam voice note',
                                      'Record voice note',
                                    ),
                              child: Material(
                                color: C.primary,
                                shape: const CircleBorder(),
                                elevation: 1,
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: showSend
                                      ? () => _send()
                                      : _startRecording,
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 160,
                                      ),
                                      transitionBuilder: (child, anim) =>
                                          ScaleTransition(
                                        scale: anim,
                                        child: child,
                                      ),
                                      child: Icon(
                                        showSend
                                            ? Icons.send_rounded
                                            : Icons.mic_rounded,
                                        key: ValueKey(showSend),
                                        size: 20,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    if (MediaQuery.sizeOf(context).width < 1100) return chatBox;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: chatBox),
        const SizedBox(width: S.s4),
        SizedBox(
          width: 260,
          child: ListView(
            children: [
              SectionCard(
                title: 'Voice room',
                child: Padding(
                  padding: const EdgeInsets.all(S.s4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        tr(
                          'Diskusi cepat tanpa merekam audio.',
                          'Quick voice discussion without recording.',
                        ),
                        style: T.small,
                      ),
                      const SizedBox(height: S.s3),
                      Btn(
                        tr('Gabung voice', 'Join voice'),
                        icon: Icons.mic_none,
                        onPressed: () => context.go('/w/${widget.w.id}/voice'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: S.s3),
              SectionCard(
                title: tr('Anggota', 'Members'),
                count: widget.members.length,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.s4,
                    vertical: S.s3,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final m in widget.members)
                        Builder(
                          builder: (_) {
                            final online = onlinePresence.isOnline(
                              widget.w.id,
                              m.userId,
                            );
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  Avatar(
                                    m.displayName,
                                    size: 30,
                                    url: avatars[m.userId],
                                    online: online,
                                  ),
                                  const SizedBox(width: S.s2),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          m.userId == _me
                                              ? tr(
                                                  '${m.displayName} (kamu)',
                                                  '${m.displayName} (you)',
                                                )
                                              : m.displayName,
                                          style: T.smallStrong,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                workspaceRoleLabel(
                                                  m,
                                                  resolveWorkspaceOwnerId(
                                                    widget.w,
                                                    widget.members,
                                                  ),
                                                ),
                                                style: T.small.copyWith(
                                                  fontSize: 12,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            OnlineStatusText(
                                              online: online,
                                              fontSize: 11,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PinnedBanner extends StatelessWidget {
  const _PinnedBanner({
    required this.message,
    required this.index,
    required this.total,
    required this.onTap,
    required this.onUnpin,
  });

  final ChatMessage message;
  final int index;
  final int total;
  final VoidCallback onTap;
  final VoidCallback onUnpin;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: C.accentSubtle,
      border: Border(bottom: BorderSide(color: C.border)),
    ),
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: S.s4, vertical: S.s2),
        child: Row(
          children: [
            Icon(Icons.push_pin, size: 15, color: C.accentText),
            const SizedBox(width: S.s2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    total > 1
                        ? tr(
                            'Pesan disematkan (${index + 1}/$total)',
                            'Pinned message (${index + 1}/$total)',
                          )
                        : tr('Pesan disematkan', 'Pinned message'),
                    style: T.smallStrong.copyWith(
                      fontSize: 12,
                      color: C.accentText,
                    ),
                  ),
                  Text(
                    '${message.senderName}: ${chatMessageDisplayPreview(message)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.small.copyWith(color: C.text),
                  ),
                ],
              ),
            ),
            IconBtn(
              Icons.close,
              label: tr('Lepas sematan', 'Unpin chat'),
              onTap: onUnpin,
            ),
          ],
        ),
      ),
    ),
  );
}

class _ReplyComposerBanner extends StatelessWidget {
  const _ReplyComposerBanner({
    required this.target,
    required this.mine,
    required this.onCancel,
  });

  final ChatMessage target;
  final bool mine;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: S.s3, vertical: S.s2),
    decoration: BoxDecoration(
      color: C.subtle,
      borderRadius: BorderRadius.circular(S.rSm),
      border: Border(left: BorderSide(color: C.primary, width: 3)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(
                  'Membalas ${mine ? 'dirimu sendiri' : target.senderName}',
                  'Replying to ${mine ? 'yourself' : target.senderName}',
                ),
                style: T.smallStrong.copyWith(fontSize: 12, color: C.primaryText),
              ),
              Text(
                chatMessageDisplayPreview(target),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.small,
              ),
            ],
          ),
        ),
        IconBtn(
          Icons.close,
          label: tr('Batalkan balasan', 'Cancel reply'),
          onTap: onCancel,
        ),
      ],
    ),
  );
}

class _DayChip extends StatelessWidget {
  const _DayChip(this.d);
  final DateTime d;

  @override
  Widget build(BuildContext context) {
    final n = daysFromToday(d);
    final label = n == 0
        ? tr('Hari ini', 'Today')
        : (n == -1 ? tr('Kemarin', 'Yesterday') : longDate(d));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: S.s3),
      child: Row(
        children: [
          const Expanded(child: Divider(height: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.s3),
            child: Text(
              label,
              style: T.smallStrong.copyWith(color: C.textSecondary),
            ),
          ),
          const Expanded(child: Divider(height: 1)),
        ],
      ),
    );
  }
}

typedef _MediaLoader = Future<({Uint8List bytes, String mimeType})> Function(
  String urlOrPath,
);

class _Bubble extends StatefulWidget {
  const _Bubble({
    super.key,
    required this.m,
    required this.workspaceId,
    required this.loadMedia,
    required this.mine,
    required this.showName,
    required this.pinned,
    required this.highlighted,
    required this.compact,
    required this.knownHandles,
    required this.onReply,
    required this.onCopy,
    required this.onTogglePin,
    required this.onEdit,
    required this.onDelete,
    this.senderAvatar,
    this.senderOnline = false,
    this.myHandle,
    this.replyTarget,
    this.onJumpToReply,
    this.receipt,
  });

  /// Centang untuk pesan sendiri; null untuk pesan orang lain.
  final ReceiptState? receipt;
  final ChatMessage m;
  final String workspaceId;
  final _MediaLoader loadMedia;
  final ChatMessage? replyTarget;
  final bool mine, showName, pinned, highlighted, compact, senderOnline;
  final Set<String> knownHandles;
  final String? senderAvatar;
  final String? myHandle;
  final VoidCallback onReply, onCopy, onTogglePin, onEdit, onDelete;
  final VoidCallback? onJumpToReply;

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  bool _hover = false;
  bool _menuOpen = false;

  PopupMenuItem<String> _item(
    String value,
    IconData icon,
    String label, {
    Color? color,
  }) => PopupMenuItem<String>(
    value: value,
    height: 38,
    child: Row(
      children: [
        Icon(icon, size: 17, color: color ?? C.icon),
        const SizedBox(width: 10),
        Text(
          label,
          style: T.body.copyWith(color: color ?? C.text),
        ),
      ],
    ),
  );

  List<PopupMenuEntry<String>> _menuItems() {
    final parsed = resolveChatMessageAttachment(
      widget.m,
      workspaceId: widget.workspaceId,
    );
    final hideEdit =
        parsed.attachment?.kind == ChatAttachmentKind.audio &&
        parsed.caption.isEmpty;
    return [
      _item('reply', Icons.reply_rounded, tr('Balas', 'Reply')),
      _item('copy', Icons.copy_rounded, tr('Salin pesan', 'Copy message')),
      _item(
        'pin',
        widget.pinned ? Icons.push_pin_outlined : Icons.push_pin,
        widget.pinned
            ? tr('Lepas sematan', 'Unpin chat')
            : tr('Sematkan pesan', 'Pin chat'),
        color: widget.pinned ? null : C.primary,
      ),
      if (widget.mine) ...[
        const PopupMenuDivider(height: 8),
        if (!hideEdit) _item('edit', Icons.edit_outlined, 'Edit'),
        _item(
          'delete',
          Icons.delete_outline,
          tr('Hapus', 'Delete'),
          color: C.danger,
        ),
      ],
    ];
  }

  void _handleAction(String? selected) {
    switch (selected) {
      case 'reply':
        widget.onReply();
      case 'copy':
        widget.onCopy();
      case 'pin':
        widget.onTogglePin();
      case 'edit':
        widget.onEdit();
      case 'delete':
        widget.onDelete();
    }
  }

  Future<void> _openMenuAt(Offset globalPos) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    setState(() => _menuOpen = true);
    final selected = await showMenu<String>(
      context: context,
      color: C.surface,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(S.rMd),
        side: BorderSide(color: C.border),
      ),
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPos.dx, globalPos.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: _menuItems(),
    );
    if (!mounted) return;
    setState(() => _menuOpen = false);
    _handleAction(selected);
  }

  Widget _buildPopupButton(Widget child) => PopupMenuButton<String>(
    tooltip: '',
    padding: EdgeInsets.zero,
    position: PopupMenuPosition.under,
    offset: const Offset(0, 2),
    color: C.surface,
    elevation: 6,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(S.rMd),
      side: BorderSide(color: C.border),
    ),
    onOpened: () => setState(() => _menuOpen = true),
    onCanceled: () {
      if (mounted) setState(() => _menuOpen = false);
    },
    onSelected: (v) {
      if (mounted) setState(() => _menuOpen = false);
      _handleAction(v);
    },
    itemBuilder: (_) => _menuItems(),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final mine = widget.mine;
    final meta =
        '${hhmm(m.createdAt)}${m.editedAt != null ? tr(' · diedit', ' · edited') : ''}';
    final bubbleBg = mine ? C.primary : C.subtle;
    final fg = mine ? Colors.white : C.text;
    final subFg = mine
        ? Colors.white.withValues(alpha: .78)
        : C.textSecondary;
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(S.rMd),
      topRight: const Radius.circular(S.rMd),
      bottomLeft: Radius.circular(mine ? S.rMd : 4),
      bottomRight: Radius.circular(mine ? 4 : S.rMd),
    );
    final parsed = resolveChatMessageAttachment(
      m,
      workspaceId: widget.workspaceId,
    );
    final segments = parsed.caption.isEmpty
        ? const <MentionSegment>[]
        : parseMentionSegments(
            parsed.caption,
            knownHandles: widget.knownHandles,
            myHandle: widget.myHandle,
          );
    final isMentioned =
        !mine &&
        segments.any(
          (s) => s.kind == MentionKind.all || s.kind == MentionKind.self,
        );
    final showDesktopTrigger = !widget.compact && (_hover || _menuOpen);

    final bubble = Stack(
      children: [
        Container(
          constraints: const BoxConstraints(minWidth: 84, maxWidth: 460),
          clipBehavior: Clip.antiAlias,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: bubbleBg,
            borderRadius: radius,
            border: widget.highlighted
                ? Border.all(
                    color: mine ? C.accentDefault : C.primary,
                    width: 2,
                  )
                : (isMentioned
                      ? Border.all(
                          color: C.primary.withValues(alpha: .45),
                          width: 1.2,
                        )
                      : null),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (m.replyToId != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: GestureDetector(
                    onTap: widget.onJumpToReply,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: mine
                            ? Colors.white.withValues(alpha: .16)
                            : C.surface,
                        borderRadius: BorderRadius.circular(S.rSm),
                        border: Border(
                          left: BorderSide(
                            color: mine ? Colors.white : C.primary,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.replyTarget?.senderName ??
                                tr('Balasan', 'Reply'),
                            style: T.smallStrong.copyWith(
                              fontSize: 11.5,
                              color: mine ? Colors.white : C.primaryText,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            widget.replyTarget == null
                                ? tr(
                                    'Pesan asli tidak tersedia',
                                    'Original message unavailable',
                                  )
                                : chatMessageDisplayPreview(widget.replyTarget!),
                            style: T.small.copyWith(
                              fontSize: 12,
                              color: mine
                                  ? Colors.white.withValues(alpha: .88)
                                  : C.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (parsed.attachment != null) ...[
                _AttachmentView(
                  attachment: parsed.attachment!,
                  loadMedia: widget.loadMedia,
                  mine: mine,
                  senderName: m.senderName,
                  senderAvatar: widget.senderAvatar,
                  caption: parsed.caption,
                ),
                if (parsed.caption.isNotEmpty) const SizedBox(height: 6),
              ],
              if (parsed.caption.isNotEmpty)
                SelectableText.rich(
                  TextSpan(
                    style: T.body.copyWith(color: fg),
                    children: [
                      for (final seg in segments)
                        TextSpan(
                          text: seg.text,
                          style: switch (seg.kind) {
                            MentionKind.all || MentionKind.self => TextStyle(
                              fontWeight: FontWeight.w600,
                              color: mine ? Colors.white : C.primaryText,
                              backgroundColor: mine
                                  ? Colors.white.withValues(alpha: .22)
                                  : C.accentSubtle,
                            ),
                            MentionKind.user => TextStyle(
                              fontWeight: FontWeight.w600,
                              color: mine ? Colors.white : C.accentText,
                              backgroundColor: mine
                                  ? Colors.white.withValues(alpha: .14)
                                  : C.accentSubtle.withValues(alpha: .65),
                            ),
                            MentionKind.plain => null,
                          },
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.pinned) ...[
                    Icon(Icons.push_pin, size: 11, color: subFg),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    meta,
                    style: T.small.copyWith(fontSize: 11, color: subFg),
                  ),
                  if (widget.receipt != null) ...[
                    const SizedBox(width: 4),
                    _ReceiptTicks(state: widget.receipt!, onBlue: widget.mine),
                  ],
                  if (widget.compact) ...[
                    const SizedBox(width: 4),
                    _buildPopupButton(
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: subFg,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        if (showDesktopTrigger)
          Positioned(
            top: 0,
            right: 0,
            child: ClipRRect(
              borderRadius: BorderRadius.only(
                topRight: radius.topRight,
              ),
              child: Container(
                width: 46,
                height: 28,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      bubbleBg.withValues(alpha: 0),
                      bubbleBg.withValues(alpha: .94),
                      bubbleBg,
                    ],
                    stops: const [0.0, 0.36, 1.0],
                  ),
                ),
                alignment: Alignment.topRight,
                child: _buildPopupButton(
                  SizedBox(
                    width: 30,
                    height: 28,
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4, right: 5),
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: mine
                              ? Colors.white.withValues(alpha: .92)
                              : C.icon,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    final interactiveBubble = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapDown: (d) => _openMenuAt(d.globalPosition),
        child: bubble,
      ),
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: widget.highlighted
            ? C.accentSubtle.withValues(alpha: .7)
            : C.clear,
        borderRadius: BorderRadius.circular(S.rMd),
      ),
      padding: EdgeInsets.only(
        top: widget.showName ? S.s3 : S.s1,
        bottom: 2,
        left: 2,
        right: 2,
      ),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!mine) ...[
            SizedBox(
              width: 32,
              child: widget.showName
                  ? Avatar(
                      m.senderName,
                      size: 30,
                      url: widget.senderAvatar,
                      online: widget.senderOnline,
                    )
                  : null,
            ),
            const SizedBox(width: S.s2),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (!mine && widget.showName)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(m.senderName, style: T.smallStrong),
                  ),
                interactiveBubble,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dua centang: abu-abu = terkirim, biru = sudah dibaca semua anggota.
/// Gelembung sendiri berwarna kobalt, jadi "biru" di sini memakai biru
/// muda terang agar tetap terlihat di atas kobalt.
class _ReceiptTicks extends StatelessWidget {
  const _ReceiptTicks({required this.state, required this.onBlue});
  final ReceiptState state;
  final bool onBlue;

  static const _readOnCobalt = Color(0xFF9EE7FF);

  @override
  Widget build(BuildContext context) {
    final read = state == ReceiptState.readByAll;
    final color = read
        ? (onBlue ? _readOnCobalt : C.primaryText)
        : (onBlue ? Colors.white.withValues(alpha: .72) : C.textSecondary);
    final label = read
        ? tr('Dibaca semua anggota', 'Read by everyone')
        : tr('Terkirim', 'Sent');
    // Tooltip memberi petunjuk selain warna.
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        child: Icon(Icons.done_all_rounded, size: 15, color: color),
      ),
    );
  }
}

class _PendingBubble extends StatelessWidget {
  const _PendingBubble({
    required this.p,
    required this.onRetry,
    this.replyTarget,
  });
  final _Pending p;
  final ChatMessage? replyTarget;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: S.s2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 460),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: C.accentDefault,
            borderRadius: BorderRadius.circular(S.rMd),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (replyTarget != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    color: C.surface.withValues(alpha: .7),
                    borderRadius: BorderRadius.circular(S.rSm),
                    border: Border(
                      left: BorderSide(color: C.primary, width: 3),
                    ),
                  ),
                  child: Text(
                    '${replyTarget!.senderName}: ${chatMessageDisplayPreview(replyTarget!)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.small,
                  ),
                ),
              ],
              Text(
                p.preview.isNotEmpty
                    ? p.preview
                    : chatMessagePreviewText(p.content),
                style: T.body,
              ),
            ],
          ),
        ),
        if (p.failed)
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                tr('Belum terkirim.', 'Not sent.'),
                style: T.small.copyWith(color: C.danger),
              ),
              TextLink(tr('Coba lagi', 'Try again'), onTap: onRetry),
            ],
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(tr('Mengirim...', 'Sending...'), style: T.small),
          ),
      ],
    ),
  );
}

class _ComposerIconBtn extends StatelessWidget {
  const _ComposerIconBtn({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: active ? C.accentSubtle : C.clear,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 20, color: active ? C.primary : C.icon),
        ),
      ),
    ),
  );
}

IconData _emojiTabIcon(String key) => switch (key) {
  'gestures' => Icons.front_hand_outlined,
  'animals' => Icons.pets_outlined,
  'food' => Icons.restaurant_outlined,
  'activity' => Icons.sports_soccer_outlined,
  'travel' => Icons.flight_takeoff_outlined,
  'objects' => Icons.lightbulb_outline,
  _ => Icons.sentiment_satisfied_alt_outlined,
};

class _EmojiPickerPanel extends StatelessWidget {
  const _EmojiPickerPanel({
    required this.selectedCategory,
    required this.recentEmojis,
    required this.onSelectCategory,
    required this.onPickEmoji,
    required this.onClose,
  });

  final int selectedCategory;
  final List<String> recentEmojis;
  final ValueChanged<int> onSelectCategory;
  final ValueChanged<String> onPickEmoji;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final totalTabs = kChatEmojiCategories.length + 1;
    final idx = selectedCategory.clamp(0, totalTabs - 1);
    final isRecent = idx == 0;
    final cat = isRecent ? null : kChatEmojiCategories[idx - 1];
    final emojis = isRecent ? recentEmojis : cat!.emojis;
    final title = isRecent ? tr('Terbaru', 'Recent') : cat!.label;

    return Container(
      padding: const EdgeInsets.all(S.s2),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rMd),
        border: Border.all(color: C.border),
        boxShadow: E.raised,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _EmojiCategoryTabBtn(
                        icon: Icons.access_time_rounded,
                        label: tr('Terbaru', 'Recent'),
                        selected: idx == 0,
                        onTap: () => onSelectCategory(0),
                      ),
                      for (var i = 0; i < kChatEmojiCategories.length; i++) ...[
                        const SizedBox(width: 2),
                        _EmojiCategoryTabBtn(
                          icon: _emojiTabIcon(kChatEmojiCategories[i].iconKey),
                          label: kChatEmojiCategories[i].label,
                          selected: idx == i + 1,
                          onTap: () => onSelectCategory(i + 1),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconBtn(
                Icons.close,
                label: tr('Tutup emoticon', 'Close emoji picker'),
                onTap: onClose,
              ),
            ],
          ),
          const Divider(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(
              title,
              style: T.smallStrong.copyWith(color: C.textSecondary),
            ),
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 196, minHeight: 96),
            child: emojis.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(S.s3),
                      child: Text(
                        tr(
                          'Emoji yang baru dipakai akan muncul di sini.',
                          'Recently used emojis will appear here.',
                        ),
                        style: T.small,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final e in emojis)
                          InkWell(
                            onTap: () => onPickEmoji(e),
                            borderRadius: BorderRadius.circular(S.rSm),
                            child: Container(
                              width: 36,
                              height: 36,
                              alignment: Alignment.center,
                              child: Text(
                                e,
                                style: const TextStyle(fontSize: 22),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _EmojiCategoryTabBtn extends StatelessWidget {
  const _EmojiCategoryTabBtn({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(S.rSm),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: selected ? C.accentSubtle : C.clear,
          borderRadius: BorderRadius.circular(S.rSm),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: selected ? C.primary : C.icon),
      ),
    ),
  );
}

class _PendingAttachmentBanner extends StatelessWidget {
  const _PendingAttachmentBanner({
    required this.att,
    required this.onRemove,
  });

  final ChatAttachment att;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final mem = att.kind == ChatAttachmentKind.image
        ? (att.bytes ?? decodeDataUrlImage(att.dataUrl))
        : null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.s3, vertical: S.s2),
      decoration: BoxDecoration(
        color: C.subtle,
        borderRadius: BorderRadius.circular(S.rSm),
        border: Border.all(color: C.border),
      ),
      child: Row(
        children: [
          if (mem != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Builder(
                builder: (context) {
                  final cachePx = (38 * MediaQuery.devicePixelRatioOf(context))
                      .ceil()
                      .clamp(38, 160);
                  return Image.memory(
                    mem,
                    width: 38,
                    height: 38,
                    cacheWidth: cachePx,
                    cacheHeight: cachePx,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: C.accentSubtle,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        _iconForFileName(att.name),
                        size: 20,
                        color: C.primary,
                      ),
                    ),
                  );
                },
              ),
            )
          else
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: C.accentSubtle,
                borderRadius: BorderRadius.circular(6),
              ),
              alignment: Alignment.center,
              child: Icon(_iconForFileName(att.name), size: 20, color: C.primary),
            ),
          const SizedBox(width: S.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  att.name,
                  style: T.smallStrong,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(fileCardSubtitle(att), style: T.small),
              ],
            ),
          ),
          IconBtn(
            Icons.close,
            label: tr('Hapus lampiran', 'Remove attachment'),
            onTap: onRemove,
          ),
        ],
      ),
    );
  }
}

class _AttachPopupMenu extends StatelessWidget {
  const _AttachPopupMenu({
    required this.onPickImage,
    required this.onPickFile,
    required this.onMention,
  });

  final VoidCallback onPickImage;
  final VoidCallback onPickFile;
  final VoidCallback onMention;

  @override
  Widget build(BuildContext context) => Container(
    width: 224,
    padding: const EdgeInsets.symmetric(vertical: 6),
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(S.rMd),
      border: Border.all(color: C.border),
      boxShadow: E.raised,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AttachPopupItem(
          icon: Icons.image_outlined,
          label: tr('Kirim gambar', 'Send image'),
          onTap: onPickImage,
        ),
        _AttachPopupItem(
          icon: Icons.description_outlined,
          label: tr('Kirim dokumen / file', 'Send document / file'),
          onTap: onPickFile,
        ),
        _AttachPopupItem(
          icon: Icons.alternate_email,
          label: tr('Tag @all atau anggota', 'Tag @all or member'),
          onTap: onMention,
        ),
      ],
    ),
  );
}

class _AttachPopupItem extends StatefulWidget {
  const _AttachPopupItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_AttachPopupItem> createState() => _AttachPopupItemState();
}

class _AttachPopupItemState extends State<_AttachPopupItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final active = _hovered;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        hoverColor: const Color(0x00000000),
        highlightColor: C.accentSubtle,
        splashColor: C.accentSubtle,
        onHover: (v) {
          if (_hovered != v) setState(() => _hovered = v);
        },
        onTap: widget.onTap,
        child: Container(
          decoration: BoxDecoration(
            color: active ? C.accentSubtle : null,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          child: Row(
            children: [
              Icon(widget.icon, size: 18, color: active ? C.primary : C.icon),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.label,
                  style: T.body.copyWith(
                    color: active ? C.primaryText : C.text,
                    fontWeight: active ? FontWeight.w500 : null,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Baris kecil di atas kolom pesan: "Bayu sedang mengetik" / merekam voice note.
class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator({required this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    final text = label;
    return AnimatedSize(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      alignment: Alignment.bottomLeft,
      child: text == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(left: 4, bottom: S.s2),
              child: Row(
                children: [
                  const _TypingDots(),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.small.copyWith(color: C.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return SizedBox(
      width: 22,
      height: 10,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(3, (i) {
            final t = reduce ? 1.0 : (_c.value - i * 0.18) % 1.0;
            final lift = t < 0.4 ? math.sin(t / 0.4 * math.pi) : 0.0;
            return Transform.translate(
              offset: Offset(0, -2.5 * lift),
              child: Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: C.textSecondary.withValues(alpha: 0.45 + 0.55 * lift),
                  shape: BoxShape.circle,
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _RecordingBar extends StatelessWidget {
  const _RecordingBar({
    required this.seconds,
    required this.maxSeconds,
    required this.levels,
    required this.sending,
    required this.onCancel,
    required this.onSend,
  });

  final int seconds;
  final int maxSeconds;
  final List<double> levels;
  final bool sending;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: C.dangerBg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: C.danger.withValues(alpha: .35)),
            ),
            child: Row(
              children: [
                Tooltip(
                  message: tr('Batalkan rekaman', 'Cancel recording'),
                  child: InkWell(
                    onTap: sending ? null : onCancel,
                    borderRadius: BorderRadius.circular(18),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: C.danger,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedOpacity(
                  opacity: seconds.isEven ? 1.0 : 0.4,
                  duration: const Duration(milliseconds: 300),
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: C.danger,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatDurationSeconds(seconds),
                  style: T.bodyStrong.copyWith(color: C.danger),
                ),
                if (!compact)
                  Text(
                    ' / ${formatDurationSeconds(maxSeconds)}',
                    style: T.small.copyWith(
                      color: C.danger.withValues(alpha: .72),
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 28,
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final count = box.maxWidth < 120
                            ? 18
                            : math.min(
                                levels.length,
                                math.max(24, (box.maxWidth / 5.5).floor()),
                              );
                        final visible = count <= 0
                            ? const <double>[]
                            : levels.sublist(levels.length - count);
                        return CustomPaint(
                          size: Size(box.maxWidth, 28),
                          painter: _LiveRecordingWavePainter(
                            levels: visible,
                            color: C.danger,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: tr('Kirim voice note', 'Send voice note'),
          child: Material(
            color: C.primary,
            shape: const CircleBorder(),
            elevation: 1,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: sending ? null : onSend,
              child: SizedBox(
                width: 44,
                height: 44,
                child: sending
                    ? const Center(
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        ),
                      )
                    : const Icon(
                        Icons.send_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

IconData _iconForFileName(String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.pdf')) return Icons.picture_as_pdf_outlined;
  if (lower.endsWith('.xls') ||
      lower.endsWith('.xlsx') ||
      lower.endsWith('.csv')) {
    return Icons.table_chart_outlined;
  }
  if (lower.endsWith('.zip') ||
      lower.endsWith('.rar') ||
      lower.endsWith('.7z')) {
    return Icons.folder_zip_outlined;
  }
  return Icons.insert_drive_file_outlined;
}

class _AttachmentView extends StatelessWidget {
  const _AttachmentView({
    required this.attachment,
    required this.loadMedia,
    required this.mine,
    this.senderName,
    this.senderAvatar,
    this.caption = '',
  });

  final ChatAttachment attachment;
  final _MediaLoader loadMedia;
  final bool mine;
  final String? senderName;
  final String? senderAvatar;
  final String caption;

  void _openImageDialog(
    BuildContext context,
    Uint8List bytes, {
    String? mimeType,
  }) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: attachment.name,
      barrierColor: Colors.black.withValues(alpha: .92),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (ctx, _, _) => _ImageLightbox(
        bytes: bytes,
        fileName: attachment.name,
        mimeType: mimeType ?? attachment.mimeType,
        dataUrl: attachment.dataUrl,
        senderName: senderName,
        senderAvatar: senderAvatar,
        caption: caption,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (attachment.kind) {
      case ChatAttachmentKind.image:
        final localBytes = attachment.bytes ??
            (attachment.dataUrl.isNotEmpty
                ? decodeDataUrlImage(attachment.dataUrl)
                : null);
        if (localBytes != null) {
          return GestureDetector(
            onTap: () => _openImageDialog(context, localBytes),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(S.rSm),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 260,
                    maxHeight: 240,
                  ),
                  child: Image.memory(
                    localBytes,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => _FileAttachmentCard(
                      attachment: attachment,
                      loadMedia: loadMedia,
                      mine: mine,
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        if (attachment.remoteUrl.isNotEmpty) {
          return _RemoteImageTile(
            attachment: attachment,
            loadMedia: loadMedia,
            mine: mine,
            onOpen: (bytes, mime) =>
                _openImageDialog(context, bytes, mimeType: mime),
          );
        }
        return Text(
          '[${attachment.name}]',
          style: T.small.copyWith(color: mine ? Colors.white : C.textSecondary),
        );
      case ChatAttachmentKind.audio:
        return _VoiceNotePlayer(
          attachment: attachment,
          loadMedia: loadMedia,
          mine: mine,
          senderName: senderName,
          senderAvatar: senderAvatar,
        );
      case ChatAttachmentKind.file:
        return _FileAttachmentCard(
          attachment: attachment,
          loadMedia: loadMedia,
          mine: mine,
        );
    }
  }
}

class _LiveRecordingWavePainter extends CustomPainter {
  const _LiveRecordingWavePainter({
    required this.levels,
    required this.color,
  });

  final List<double> levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (levels.isEmpty || size.width <= 0 || size.height <= 0) return;
    final n = levels.length;
    final barW = math.min(3.2, math.max(2.0, (size.width / (n * 1.85))));
    final spacing = n > 1 ? (size.width - n * barW) / (n - 1) : 0.0;
    final centerY = size.height / 2;
    final maxH = size.height - 2.0;

    for (var i = 0; i < n; i++) {
      final lvl = levels[i].clamp(0.05, 1.0);
      final h = (4.0 + (maxH - 4.0) * lvl).clamp(4.0, maxH);
      final edgeFade = n <= 4 ? 1.0 : (0.45 + 0.55 * (i / (n - 1)));
      final alpha = ((0.38 + 0.62 * lvl) * edgeFade).clamp(0.28, 1.0);
      final paint = Paint()
        ..color = color.withValues(alpha: alpha)
        ..style = PaintingStyle.fill;
      final left = n == 1 ? (size.width - barW) / 2 : i * (barW + spacing);
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(left + barW / 2, centerY),
          width: barW,
          height: h,
        ),
        const Radius.circular(2),
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _LiveRecordingWavePainter oldDelegate) => true;
}

class _FileAttachmentCard extends StatefulWidget {
  const _FileAttachmentCard({
    required this.attachment,
    required this.loadMedia,
    required this.mine,
  });

  final ChatAttachment attachment;
  final _MediaLoader loadMedia;
  final bool mine;

  @override
  State<_FileAttachmentCard> createState() => _FileAttachmentCardState();
}

class _FileAttachmentCardState extends State<_FileAttachmentCard> {
  int? _resolvedSize;

  @override
  void initState() {
    super.initState();
    _syncKnownSize();
  }

  @override
  void didUpdateWidget(covariant _FileAttachmentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.remoteUrl != widget.attachment.remoteUrl ||
        oldWidget.attachment.sizeBytes != widget.attachment.sizeBytes) {
      _syncKnownSize();
    }
  }

  void _syncKnownSize() {
    final att = widget.attachment;
    if (att.sizeBytes > 0) {
      _resolvedSize = att.sizeBytes;
      if (att.remoteUrl.isNotEmpty) {
        _rememberSessionFileSize(att.remoteUrl, att.sizeBytes);
      }
      return;
    }
    final localLen = att.bytes?.length ?? 0;
    if (localLen > 0) {
      _resolvedSize = localLen;
      return;
    }
    if (att.remoteUrl.isNotEmpty) {
      _resolvedSize = _sessionFileSizeCache[att.remoteUrl];
    } else {
      _resolvedSize = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.mine;
    final att = widget.attachment;
    final cardBg = mine ? Colors.white.withValues(alpha: .16) : C.surface;
    final fg = mine ? Colors.white : C.text;
    final sub = mine ? Colors.white.withValues(alpha: .78) : C.textSecondary;
    return Container(
      constraints: const BoxConstraints(maxWidth: 280),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(S.rSm),
        border: Border.all(
          color: mine ? Colors.white.withValues(alpha: .2) : C.border,
        ),
      ),
      child: Row(
        children: [
          Icon(_iconForFileName(att.name), size: 22, color: fg),
          const SizedBox(width: S.s2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  att.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.smallStrong.copyWith(color: fg),
                ),
                Text(
                  fileCardSubtitle(att, resolvedSizeBytes: _resolvedSize),
                  style: T.small.copyWith(fontSize: 11, color: sub),
                ),
              ],
            ),
          ),
          _RemoteDownloadIconBtn(
            attachment: att,
            loadMedia: widget.loadMedia,
            color: fg,
            size: 18,
            onDownloaded: (bytesLen) {
              if (bytesLen <= 0) return;
              if (att.remoteUrl.isNotEmpty) {
                _rememberSessionFileSize(att.remoteUrl, bytesLen);
              }
              if (mounted) setState(() => _resolvedSize = bytesLen);
            },
          ),
        ],
      ),
    );
  }
}

class _RemoteImageTile extends StatefulWidget {
  const _RemoteImageTile({
    required this.attachment,
    required this.loadMedia,
    required this.mine,
    required this.onOpen,
  });

  final ChatAttachment attachment;
  final _MediaLoader loadMedia;
  final bool mine;
  final void Function(Uint8List bytes, String mimeType) onOpen;

  @override
  State<_RemoteImageTile> createState() => _RemoteImageTileState();
}

class _RemoteImageTileState extends State<_RemoteImageTile> {
  Uint8List? _bytes;
  String? _mimeType;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(covariant _RemoteImageTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.remoteUrl != widget.attachment.remoteUrl) {
      _bytes = null;
      _mimeType = null;
      _fetch();
    }
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final res = await widget.loadMedia(widget.attachment.remoteUrl);
      if (!mounted) return;
      setState(() {
        _bytes = res.bytes;
        _mimeType = res.mimeType;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes != null) {
      return GestureDetector(
        onTap: () => widget.onOpen(
          bytes,
          _mimeType ?? widget.attachment.mimeType,
        ),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(S.rSm),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260, maxHeight: 240),
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _FileAttachmentCard(
                  attachment: widget.attachment,
                  loadMedia: widget.loadMedia,
                  mine: widget.mine,
                ),
              ),
            ),
          ),
        ),
      );
    }
    final fg = widget.mine ? Colors.white : C.textSecondary;
    return Container(
      width: 200,
      height: 120,
      decoration: BoxDecoration(
        color: widget.mine ? Colors.white.withValues(alpha: .14) : C.surface,
        borderRadius: BorderRadius.circular(S.rSm),
      ),
      alignment: Alignment.center,
      child: _loading
          ? SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.broken_image_outlined, size: 22, color: fg),
                const SizedBox(height: 4),
                Text(
                  _failed ? tr('Gagal memuat', 'Failed to load') : widget.attachment.name,
                  style: T.small.copyWith(color: fg, fontSize: 11.5),
                ),
                const SizedBox(height: 2),
                TextLink(
                  tr('Coba lagi', 'Retry'),
                  onTap: _fetch,
                ),
              ],
            ),
    );
  }
}

class _RemoteDownloadIconBtn extends StatefulWidget {
  const _RemoteDownloadIconBtn({
    required this.attachment,
    required this.loadMedia,
    required this.color,
    required this.size,
    this.onDownloaded,
  });

  final ChatAttachment attachment;
  final _MediaLoader loadMedia;
  final Color color;
  final double size;
  final void Function(int bytes)? onDownloaded;

  @override
  State<_RemoteDownloadIconBtn> createState() => _RemoteDownloadIconBtnState();
}

class _RemoteDownloadIconBtnState extends State<_RemoteDownloadIconBtn> {
  bool _busy = false;

  Future<void> _download() async {
    if (_busy) return;
    final att = widget.attachment;
    if (att.dataUrl.isNotEmpty) {
      downloadDataUrl(att.dataUrl, att.name);
      return;
    }
    if (att.bytes != null && att.bytes!.isNotEmpty) {
      widget.onDownloaded?.call(att.bytes!.length);
      downloadBytes(att.bytes!, att.mimeType, att.name);
      return;
    }
    if (att.remoteUrl.isEmpty) return;
    setState(() => _busy = true);
    try {
      final res = await widget.loadMedia(att.remoteUrl);
      widget.onDownloaded?.call(res.bytes.length);
      downloadBytes(res.bytes, res.mimeType, att.name);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr('Unduh file', 'Download file'),
    icon: _busy
        ? SizedBox.square(
            dimension: widget.size - 2,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: widget.color,
            ),
          )
        : Icon(Icons.download_rounded, size: widget.size, color: widget.color),
    onPressed: _download,
  );
}

class _ImageLightbox extends StatefulWidget {
  const _ImageLightbox({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
    required this.dataUrl,
    this.senderName,
    this.senderAvatar,
    this.caption = '',
  });

  final Uint8List bytes;
  final String fileName, mimeType, dataUrl, caption;
  final String? senderName, senderAvatar;

  @override
  State<_ImageLightbox> createState() => _ImageLightboxState();
}

class _ImageLightboxState extends State<_ImageLightbox> {
  final _tx = TransformationController();
  double _scale = 1.0;

  @override
  void initState() {
    super.initState();
    _tx.addListener(_onTransform);
  }

  void _onTransform() {
    final s = _tx.value.getMaxScaleOnAxis();
    if ((s - _scale).abs() > 0.02 && mounted) {
      setState(() => _scale = s);
    }
  }

  void _setZoom(double next) {
    final clamped = next.clamp(1.0, 4.0);
    _tx.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
    setState(() => _scale = clamped);
  }

  @override
  void dispose() {
    _tx
      ..removeListener(_onTransform)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caption = widget.caption.trim();
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              height: 58,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              color: Colors.black.withValues(alpha: .55),
              child: Row(
                children: [
                  if (widget.senderName != null &&
                      widget.senderName!.isNotEmpty) ...[
                    Avatar(
                      widget.senderName!,
                      size: 32,
                      url: widget.senderAvatar,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.senderName?.isNotEmpty == true
                              ? widget.senderName!
                              : widget.fileName,
                          style: T.bodyStrong.copyWith(color: Colors.white),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          widget.fileName,
                          style: T.small.copyWith(
                            color: Colors.white.withValues(alpha: .72),
                            fontSize: 11.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Perkecil', 'Zoom out'),
                    icon: const Icon(
                      Icons.zoom_out_rounded,
                      color: Colors.white,
                    ),
                    onPressed:
                        _scale > 1.05 ? () => _setZoom(_scale - 0.5) : null,
                  ),
                  InkWell(
                    onTap: () => _setZoom(1.0),
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        '${_scale.toStringAsFixed(1)}x',
                        style: T.smallStrong.copyWith(color: Colors.white),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Perbesar', 'Zoom in'),
                    icon: const Icon(
                      Icons.zoom_in_rounded,
                      color: Colors.white,
                    ),
                    onPressed:
                        _scale < 3.95 ? () => _setZoom(_scale + 0.5) : null,
                  ),
                  IconButton(
                    tooltip: tr('Unduh gambar', 'Download image'),
                    icon: const Icon(
                      Icons.download_rounded,
                      color: Colors.white,
                    ),
                    onPressed: () => widget.dataUrl.isNotEmpty
                        ? downloadDataUrl(widget.dataUrl, widget.fileName)
                        : downloadBytes(
                            widget.bytes,
                            widget.mimeType,
                            widget.fileName,
                          ),
                  ),
                  IconButton(
                    tooltip: tr('Tutup', 'Close'),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  if (_scale <= 1.05) Navigator.of(context).pop();
                },
                onDoubleTap: () => _setZoom(_scale > 1.2 ? 1.0 : 2.2),
                child: InteractiveViewer(
                  transformationController: _tx,
                  minScale: 0.8,
                  maxScale: 4.5,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Image.memory(
                        widget.bytes,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.broken_image_outlined,
                              size: 48,
                              color: Colors.white70,
                            ),
                            const SizedBox(height: S.s2),
                            Text(
                              widget.fileName,
                              style: T.body.copyWith(color: Colors.white),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (caption.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                color: Colors.black.withValues(alpha: .58),
                child: Text(
                  caption,
                  style: T.body.copyWith(color: Colors.white),
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _VoiceNotePlayer extends StatefulWidget {
  const _VoiceNotePlayer({
    required this.attachment,
    required this.loadMedia,
    required this.mine,
    this.senderName,
    this.senderAvatar,
  });

  final ChatAttachment attachment;
  final _MediaLoader loadMedia;
  final bool mine;
  final String? senderName;
  final String? senderAvatar;

  @override
  State<_VoiceNotePlayer> createState() => _VoiceNotePlayerState();
}

class _VoiceNotePlayerState extends State<_VoiceNotePlayer> {
  static const _kBarCount = 36;

  WebAudioClipController? _ctrl;
  String? _blobUrl;
  Uint8List? _cachedBytes;
  String? _cachedMime;
  bool _loadingAudio = false;
  late List<double> _bars;
  bool _playing = false;
  double _progress = 0;
  double _duration = 0;
  double _rate = 1.0;
  double? _pendingSeekRatio;
  int _waveGen = 0;

  @override
  void initState() {
    super.initState();
    _initWaveformAndSource();
  }

  String _cacheKeyFor(ChatAttachment att) {
    if (att.remoteUrl.isNotEmpty) return att.remoteUrl;
    if (att.dataUrl.isNotEmpty) return 'data:${att.dataUrl.length}:${att.name}';
    return 'mem:${att.name}:${att.sizeBytes}:${att.durationSeconds}';
  }

  void _initWaveformAndSource() {
    _waveGen++;
    final att = widget.attachment;
    final key = _cacheKeyFor(att);
    final cached = _sessionVoiceWaveCache[key];
    _duration = (cached != null && cached.durationSeconds > 0)
        ? cached.durationSeconds
        : att.durationSeconds.toDouble();
    if (cached != null && cached.peaks.isNotEmpty) {
      _bars = cached.peaks;
    } else if (att.waveformPeaks != null && att.waveformPeaks!.isNotEmpty) {
      _bars = att.waveformPeaks!;
      _rememberSessionVoiceWave(key, _bars, _duration);
    } else {
      _bars = fallbackWaveformBars(key, count: _kBarCount);
    }
    _initAudioSource();
    if (cached == null) {
      unawaited(_ensureDecodedWaveform(key, _waveGen));
    }
  }

  Future<void> _ensureDecodedWaveform(String key, int gen) async {
    try {
      var bytes = _cachedBytes ?? widget.attachment.bytes;
      if ((bytes == null || bytes.isEmpty) &&
          widget.attachment.remoteUrl.isNotEmpty) {
        final res = await widget.loadMedia(widget.attachment.remoteUrl);
        if (!mounted || gen != _waveGen) return;
        _cachedBytes = res.bytes;
        _cachedMime = res.mimeType;
        bytes = res.bytes;
      }
      if (bytes == null || bytes.isEmpty) return;
      final decoded = await decodeAudioWaveform(bytes, barCount: _kBarCount);
      if (decoded == null) return;
      final effectiveDur = decoded.durationSeconds > 0
          ? decoded.durationSeconds
          : _duration;
      _rememberSessionVoiceWave(key, decoded.peaks, effectiveDur);
      if (!mounted || gen != _waveGen) return;
      setState(() {
        _bars = decoded.peaks;
        if (effectiveDur > 0) _duration = effectiveDur;
      });
      if (effectiveDur > 0) {
        _ctrl?.setFallbackDuration(effectiveDur);
      }
    } catch (_) {}
  }

  void _releaseAudio() {
    _ctrl?.dispose();
    _ctrl = null;
    final blob = _blobUrl;
    _blobUrl = null;
    if (blob != null && blob.isNotEmpty) {
      revokeBlobUrl(blob);
    }
  }

  void _attachSource(String src) {
    _ctrl?.dispose();
    final fallbackDur = _duration > 0
        ? _duration
        : widget.attachment.durationSeconds.toDouble();
    _ctrl = WebAudioClipController(
      src: src,
      fallbackDurationSeconds: fallbackDur,
      onStateChanged: (playing, progress, dur) {
        if (!mounted) return;
        setState(() {
          _playing = playing;
          _progress = progress;
          if (dur > 0) _duration = dur;
        });
      },
      onError: () {
        if (!mounted) return;
        setState(() => _playing = false);
        toast(
          context,
          tr(
            'Audio tidak bisa diputar di browser ini, gunakan tombol unduh.',
            'Audio unavailable inline on this browser; use the download button.',
          ),
        );
      },
    )..setPlaybackRate(_rate);
    final pendingSeek = _pendingSeekRatio;
    _pendingSeekRatio = null;
    if (pendingSeek != null && pendingSeek > 0) {
      _ctrl?.seek(pendingSeek);
    }
  }

  void _initAudioSource() {
    if (widget.attachment.dataUrl.isNotEmpty) {
      _attachSource(widget.attachment.dataUrl);
    } else if (widget.attachment.bytes != null &&
        widget.attachment.bytes!.isNotEmpty) {
      _cachedBytes = widget.attachment.bytes;
      _cachedMime = widget.attachment.mimeType;
      final url = createBlobUrl(
        widget.attachment.bytes!,
        widget.attachment.mimeType,
      );
      if (url.isNotEmpty) {
        _blobUrl = url;
        _attachSource(url);
      }
    }
  }

  Future<void> _togglePlay() async {
    if (_ctrl != null) {
      await _ctrl!.toggle();
      return;
    }
    if (widget.attachment.remoteUrl.isEmpty || _loadingAudio) return;
    setState(() => _loadingAudio = true);
    try {
      var bytes = _cachedBytes;
      var mime = _cachedMime;
      if (bytes == null || bytes.isEmpty) {
        final res = await widget.loadMedia(widget.attachment.remoteUrl);
        if (!mounted) return;
        bytes = res.bytes;
        mime = res.mimeType;
        _cachedBytes = bytes;
        _cachedMime = mime;
      }
      final url = createBlobUrl(
        bytes,
        mime ?? widget.attachment.mimeType,
      );
      if (url.isEmpty) {
        toast(
          context,
          tr(
            'Audio tidak didukung di lingkungan ini.',
            'Audio playback unsupported in this environment.',
          ),
        );
        return;
      }
      _blobUrl = url;
      _attachSource(url);
      await _ctrl?.toggle();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loadingAudio = false);
    }
  }

  Future<void> _downloadVoice() async {
    if (widget.attachment.dataUrl.isNotEmpty) {
      downloadDataUrl(widget.attachment.dataUrl, widget.attachment.name);
      return;
    }
    final local = _cachedBytes ?? widget.attachment.bytes;
    if (local != null && local.isNotEmpty) {
      downloadBytes(
        local,
        _cachedMime ?? widget.attachment.mimeType,
        widget.attachment.name,
      );
      return;
    }
    if (widget.attachment.remoteUrl.isEmpty) return;
    try {
      final res = await widget.loadMedia(widget.attachment.remoteUrl);
      _cachedBytes = res.bytes;
      _cachedMime = res.mimeType;
      downloadBytes(res.bytes, res.mimeType, widget.attachment.name);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  void _cycleRate() {
    final next = _rate == 1.0 ? 1.5 : (_rate == 1.5 ? 2.0 : 1.0);
    setState(() => _rate = next);
    _ctrl?.setPlaybackRate(next);
  }

  @override
  void didUpdateWidget(covariant _VoiceNotePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.dataUrl != widget.attachment.dataUrl ||
        oldWidget.attachment.remoteUrl != widget.attachment.remoteUrl) {
      _releaseAudio();
      _cachedBytes = null;
      _cachedMime = null;
      _playing = false;
      _progress = 0;
      _pendingSeekRatio = null;
      _rate = 1.0;
      _initWaveformAndSource();
    }
  }

  @override
  void dispose() {
    _releaseAudio();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.mine;
    final activeBar = mine ? Colors.white : C.primary;
    final inactiveBar = mine
        ? Colors.white.withValues(alpha: .38)
        : C.textSecondary.withValues(alpha: .36);
    final sub = mine ? Colors.white.withValues(alpha: .84) : C.textSecondary;
    final totalSec = _duration > 0
        ? _duration.round()
        : widget.attachment.durationSeconds;
    final shownSec = (_playing || _progress > 0) && totalSec > 0
        ? (totalSec * _progress).round().clamp(0, totalSec)
        : totalSec;
    final clampedProgress = _progress.clamp(0.0, 1.0);
    final rateLabel = _rate == 1.5 ? '1.5x' : '${_rate.toInt()}x';
    final displayName =
        (widget.senderName != null && widget.senderName!.trim().isNotEmpty)
        ? widget.senderName!
        : 'User';

    return Container(
      constraints: const BoxConstraints(minWidth: 245, maxWidth: 312),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: mine ? Colors.white.withValues(alpha: .14) : C.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: _togglePlay,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: mine ? Colors.white : C.primary,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: _loadingAudio
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: mine ? C.primary : Colors.white,
                      ),
                    )
                  : Icon(
                      _playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 22,
                      color: mine ? C.primary : Colors.white,
                    ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                LayoutBuilder(
                  builder: (context, box) {
                    final width = box.maxWidth <= 0 ? 120.0 : box.maxWidth;
                    void seekAt(double dx) {
                      final ratio = (dx / width).clamp(0.0, 1.0);
                      if (_ctrl != null) {
                        _ctrl!.seek(ratio);
                      } else {
                        setState(() {
                          _progress = ratio;
                          _pendingSeekRatio = ratio;
                        });
                      }
                    }

                    return MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (d) => seekAt(d.localPosition.dx),
                        onTap: () {
                          if (_ctrl == null) unawaited(_togglePlay());
                        },
                        onHorizontalDragStart: (d) => seekAt(d.localPosition.dx),
                        onHorizontalDragUpdate: (d) =>
                            seekAt(d.localPosition.dx),
                        child: SizedBox(
                          height: 30,
                          child: CustomPaint(
                            size: Size(width, 30),
                            painter: _VoiceWaveformPainter(
                              bars: _bars,
                              progress: clampedProgress,
                              activeColor: activeBar,
                              inactiveColor: inactiveBar,
                              thumbColor: mine ? Colors.white : C.primary,
                              thumbRingColor: mine ? C.primary : C.surface,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      formatDurationSeconds(shownSec),
                      style: T.small.copyWith(
                        fontSize: 11,
                        color: sub,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: _cycleRate,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: mine
                              ? Colors.white.withValues(alpha: .18)
                              : C.subtle,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          rateLabel,
                          style: T.smallStrong.copyWith(
                            fontSize: 10.5,
                            color: mine ? Colors.white : C.text,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    InkWell(
                      onTap: _downloadVoice,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.download_rounded,
                          size: 15,
                          color: sub,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Stack(
            clipBehavior: Clip.none,
            children: [
              Avatar(
                displayName,
                size: 34,
                url: widget.senderAvatar,
              ),
              Positioned(
                left: -4,
                bottom: -2,
                child: Container(
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    color: mine ? C.primary : C.surface,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: mine ? Colors.white : C.border,
                      width: 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.mic_rounded,
                    size: 10,
                    color: mine ? Colors.white : C.primary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VoiceWaveformPainter extends CustomPainter {
  const _VoiceWaveformPainter({
    required this.bars,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    required this.thumbColor,
    required this.thumbRingColor,
  });

  final List<double> bars;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final Color thumbColor;
  final Color thumbRingColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty || size.width <= 0 || size.height <= 0) return;
    final n = bars.length;
    final barW = math.min(3.0, math.max(2.0, size.width / (n * 1.9)));
    final usableW = math.max(barW, size.width - 4.0);
    final startX = 2.0;
    final spacing = n > 1 ? (usableW - n * barW) / (n - 1) : 0.0;
    final centerY = size.height / 2;
    final maxH = size.height - 4.0;
    final thumbX =
        startX + ((usableW - 10.0) * progress).clamp(0.0, math.max(0.0, usableW - 10.0)) + 5.0;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.fill;
    final inactivePaint = Paint()
      ..color = inactiveColor
      ..style = PaintingStyle.fill;

    for (var i = 0; i < n; i++) {
      final amp = bars[i].clamp(0.12, 1.0);
      final h = (4.5 + (maxH - 4.5) * amp).clamp(4.5, maxH);
      final left = startX + (n == 1 ? (usableW - barW) / 2 : i * (barW + spacing));
      final barCenter = left + barW / 2;
      final isPlayed = progress > 0 && barCenter <= thumbX;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(barCenter, centerY),
          width: barW,
          height: h,
        ),
        const Radius.circular(2),
      );
      canvas.drawRRect(rect, isPlayed ? activePaint : inactivePaint);
    }

    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.22)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0);
    canvas.drawCircle(Offset(thumbX, centerY + 0.6), 5.6, shadowPaint);

    final ringPaint = Paint()
      ..color = thumbRingColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(thumbX, centerY), 6.2, ringPaint);

    final dotPaint = Paint()
      ..color = thumbColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(thumbX, centerY), 4.7, dotPaint);
  }

  @override
  bool shouldRepaint(covariant _VoiceWaveformPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor ||
      oldDelegate.thumbColor != thumbColor ||
      oldDelegate.bars != bars;
}

sealed class _ChatListItem {
  const _ChatListItem();
}

final class _ChatOlderItem extends _ChatListItem {
  const _ChatOlderItem();
}

final class _ChatDayItem extends _ChatListItem {
  const _ChatDayItem(this.day);
  final DateTime day;
}

final class _ChatMessageItem extends _ChatListItem {
  const _ChatMessageItem({
    required this.key,
    required this.m,
    required this.showName,
    required this.replyTarget,
  });
  final GlobalKey key;
  final ChatMessage m;
  final bool showName;
  final ChatMessage? replyTarget;
}

final class _ChatPendingItem extends _ChatListItem {
  const _ChatPendingItem({required this.p, required this.replyTarget});
  final _Pending p;
  final ChatMessage? replyTarget;
}
