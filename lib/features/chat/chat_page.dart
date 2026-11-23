import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/realtime.dart';
import '../../shared/blocks.dart';
import '../../shared/ui.dart';
import '../workspace/workspace_frame.dart';

/// F-15: chat kelompok realtime.
class ChatPage extends StatelessWidget {
  const ChatPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => WorkspaceFrame(
    id: id,
    scroll: false,
    builder: (context, w, members, _) => _Chat(w: w, members: members),
  );
}

class _Pending {
  _Pending(this.key, this.content);
  final String key, content;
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
  StreamSubscription<RealtimeEvent>? _sub;
  bool _loading = true, _older = false, _hasMore = true;
  Object? _error;
  int _seq = 0;

  CooraApi get _api => AppScope.of(context).session.api;
  String? get _me => AppScope.of(context).session.user?.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
      _sub = AppScope.of(context).realtime.watch(widget.w.id).listen(_onEvent);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onEvent(RealtimeEvent e) {
    if (e.type == 'chat.message_created' && e.payload is Map) {
      final m = ChatMessage.fromJson(
        Map<String, dynamic>.from(e.payload as Map),
      );
      setState(() => _byId[m.id] = m);
      _toBottom();
    } else if (e.type.startsWith('chat.') ||
        e.type == RealtimeEvent.reconnected) {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final list = await _api.messages(widget.w.id);
      if (!mounted) return;
      setState(() {
        final keepOlder = _byId.values.where(
          (m) => list.isNotEmpty && m.createdAt.isBefore(_oldest(list)),
        );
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
      _toBottom();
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
    if (_byId.isEmpty) return;
    setState(() => _older = true);
    try {
      final list = await _api.messages(
        widget.w.id,
        before: _oldest(_byId.values.toList()),
      );
      if (mounted) {
        setState(() {
          for (final m in list) {
            _byId[m.id] = m;
          }
          _hasMore = list.length >= 50;
        });
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
    if (mounted) setState(() => _older = false);
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send([_Pending? retry]) async {
    final text = retry?.content ?? _input.text.trim();
    if (text.isEmpty) return;
    final p = retry ?? _Pending('p${_seq++}', text);
    setState(() {
      p.failed = false;
      if (retry == null) {
        _pending.add(p);
        _input.clear();
      }
    });
    _toBottom();
    _focus.requestFocus();
    try {
      final m = await _api.sendMessage(widget.w.id, text);
      if (mounted) {
        setState(() {
          _pending.remove(p);
          _byId[m.id] = m;
        });
        _toBottom();
      }
    } catch (_) {
      if (mounted) setState(() => p.failed = true);
    }
  }

  Future<void> _edit(ChatMessage m) async {
    final c = TextEditingController(text: m.content);
    final next = await showCooraDialog<String>(
      context,
      title: 'Edit pesan',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('Isi pesan'),
          TextField(
            controller: c,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            style: T.body,
          ),
          const SizedBox(height: S.s4),
          Align(
            alignment: Alignment.centerRight,
            child: Btn(
              'Simpan',
              kind: BtnKind.primary,
              onPressed: () => Navigator.of(ctx).pop(c.text.trim()),
            ),
          ),
        ],
      ),
    );
    c.dispose();
    if (next == null || next.isEmpty || next == m.content || !mounted) return;
    try {
      final u = await _api.editMessage(widget.w.id, m.id, next);
      if (mounted) setState(() => _byId[u.id] = u);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _delete(ChatMessage m) async {
    final ok = await showCooraDialog<bool>(
      context,
      title: 'Hapus pesan ini?',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Pesan hilang untuk semua anggota.', style: T.body),
          const SizedBox(height: S.s5),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn('Batal', onPressed: () => Navigator.of(ctx).pop(false)),
              const SizedBox(width: S.s2),
              Btn(
                'Hapus pesan',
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
      if (mounted) setState(() => _byId.remove(m.id));
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final msgs = _byId.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final children = <Widget>[];
    if (_hasMore && msgs.isNotEmpty) {
      children.add(
        Center(
          child: Btn(
            'Muat pesan lama',
            kind: BtnKind.ghost,
            busy: _older,
            onPressed: _loadOlder,
          ),
        ),
      );
    }
    DateTime? day;
    String? lastSender;
    for (final m in msgs) {
      final d = DateTime(m.createdAt.year, m.createdAt.month, m.createdAt.day);
      if (d != day) {
        children.add(_DayChip(d));
        day = d;
        lastSender = null;
      }
      children.add(
        _Bubble(
          m: m,
          mine: m.senderId == _me,
          showName: m.senderId != lastSender,
          onEdit: () => _edit(m),
          onDelete: () => _delete(m),
        ),
      );
      lastSender = m.senderId;
    }
    for (final p in _pending) {
      children.add(_PendingBubble(p: p, onRetry: () => _send(p)));
    }

    final Widget list;
    if (_loading) {
      list = const DelayedSpinner();
    } else if (_error != null && msgs.isEmpty) {
      list = StateView(
        icon: Icons.cloud_off_outlined,
        title: 'Gagal memuat chat',
        body: errorText(_error!),
        action: Btn('Coba lagi', onPressed: _load),
      );
    } else if (children.isEmpty) {
      const starters = [
        'Halo tim, yuk mulai bagi tugas!',
        'Kapan kita rapat minggu ini?',
        'Aku sudah update progres di papan tugas.',
      ];
      list = StateView(
        icon: Icons.chat_bubble_outline,
        title: 'Belum ada pesan',
        body:
            'Sapa kelompokmu. Pesan hanya terlihat oleh anggota ${widget.w.name}.',
        action: Wrap(
          spacing: S.s2,
          runSpacing: S.s2,
          alignment: WrapAlignment.center,
          children: [
            for (final s in starters)
              ActionChip(
                label: Text(s, style: T.smallStrong),
                backgroundColor: C.subtle,
                side: const BorderSide(color: C.border),
                onPressed: () {
                  _input.text = s;
                  _focus.requestFocus();
                },
              ),
          ],
        ),
      );
    } else {
      list = ListView(
        controller: _scroll,
        padding: const EdgeInsets.all(S.s4),
        children: children,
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
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: S.s4),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: C.border)),
            ),
            child: Row(
              children: [
                WorkspaceMark(widget.w.name, size: 28),
                const SizedBox(width: S.s2),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Chat kelompok',
                      style: T.section,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                Text('${widget.members.length} anggota', style: T.small),
              ],
            ),
          ),
          Expanded(child: _loading ? list : PageEnter(child: list)),
          Container(
            padding: const EdgeInsets.all(S.s3),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: C.border)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Focus(
                    onKeyEvent: (_, e) {
                      final enter =
                          e is KeyDownEvent &&
                          e.logicalKey == LogicalKeyboardKey.enter;
                      if (enter && !HardwareKeyboard.instance.isShiftPressed) {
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
                        hintText: 'Tulis pesan untuk ${widget.w.name}',
                        hintMaxLines: 1,
                        fillColor: C.canvas,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(S.rMd),
                          borderSide: const BorderSide(color: C.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(S.rMd),
                          borderSide: const BorderSide(
                            color: C.primary,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: S.s2),
                Btn(
                  'Kirim',
                  kind: BtnKind.primary,
                  icon: Icons.send_rounded,
                  onPressed: _send,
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
                        'Diskusi cepat tanpa merekam audio.',
                        style: T.small,
                      ),
                      const SizedBox(height: S.s3),
                      Btn(
                        'Gabung voice',
                        icon: Icons.mic_none,
                        onPressed: () => context.go('/w/${widget.w.id}/voice'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: S.s3),
              SectionCard(
                title: 'Anggota',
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
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Avatar(m.displayName, size: 30),
                              const SizedBox(width: S.s2),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      m.userId == _me
                                          ? '${m.displayName} (kamu)'
                                          : m.displayName,
                                      style: T.smallStrong,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      m.role == 'owner'
                                          ? 'Koordinator'
                                          : 'Anggota',
                                      style: T.small.copyWith(fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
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

class _DayChip extends StatelessWidget {
  const _DayChip(this.d);
  final DateTime d;

  @override
  Widget build(BuildContext context) {
    final n = daysFromToday(d);
    final label = n == 0 ? 'Hari ini' : (n == -1 ? 'Kemarin' : longDate(d));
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

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.m,
    required this.mine,
    required this.showName,
    required this.onEdit,
    required this.onDelete,
  });
  final ChatMessage m;
  final bool mine, showName;
  final VoidCallback onEdit, onDelete;

  @override
  Widget build(BuildContext context) {
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 460),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: mine ? C.primary : C.subtle,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(S.rMd),
          topRight: const Radius.circular(S.rMd),
          bottomLeft: Radius.circular(mine ? S.rMd : 4),
          bottomRight: Radius.circular(mine ? 4 : S.rMd),
        ),
      ),
      child: SelectableText(
        m.content,
        style: T.body.copyWith(color: mine ? Colors.white : C.text),
      ),
    );
    final meta = '${hhmm(m.createdAt)}${m.editedAt != null ? ' · diedit' : ''}';
    return Padding(
      padding: EdgeInsets.only(top: showName ? S.s3 : S.s1),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!mine) ...[
            SizedBox(
              width: 32,
              child: showName ? Avatar(m.senderName, size: 30) : null,
            ),
            const SizedBox(width: S.s2),
          ],
          if (mine)
            MenuAnchor(
              menuChildren: [
                MenuItemButton(onPressed: onEdit, child: const Text('Edit')),
                MenuItemButton(onPressed: onDelete, child: const Text('Hapus')),
              ],
              builder: (context, c, _) => IconBtn(
                Icons.more_horiz,
                label: 'Aksi pesan',
                onTap: () => c.isOpen ? c.close() : c.open(),
              ),
            ),
          Flexible(
            child: Column(
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (showName || mine)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      mine ? meta : '${m.senderName}  $meta',
                      style: T.small,
                    ),
                  ),
                bubble,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingBubble extends StatelessWidget {
  const _PendingBubble({required this.p, required this.onRetry});
  final _Pending p;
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
          child: Text(p.content, style: T.body),
        ),
        if (p.failed)
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text('Belum terkirim.', style: T.small.copyWith(color: C.danger)),
              TextLink('Coba lagi', onTap: onRetry),
            ],
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Mengirim...', style: T.small),
          ),
      ],
    ),
  );
}
