import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/realtime.dart';
import '../../core/session.dart';
import '../../shared/ui.dart';
import '../workspace/dialogs.dart';
import '../workspace/workspace_frame.dart';
import 'file_widgets.dart';
import 'files_keepalive.dart';

/// F-20: file Google Workspace kelompok dengan editor tertanam.
class FilesPage extends StatefulWidget {
  const FilesPage({super.key, required this.id, this.active = true});
  final String id;
  final bool active;

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  bool _full = false;

  void _setFull(bool next) {
    if (_full != next) setState(() => _full = next);
  }

  @override
  Widget build(BuildContext context) => WorkspaceFrame(
    id: widget.id,
    scroll: false,
    fullBleed: _full,
    builder: (context, w, members, _) => _Files(
      w: w,
      members: members,
      active: widget.active,
      full: _full,
      onFullChanged: _setFull,
    ),
  );
}

class _Files extends StatefulWidget {
  const _Files({
    required this.w,
    required this.members,
    required this.active,
    required this.full,
    required this.onFullChanged,
  });
  final Workspace w;
  final List<Member> members;
  final bool active;
  final bool full;
  final ValueChanged<bool> onFullChanged;
  @override
  State<_Files> createState() => _FilesState();
}

class _FilesState extends State<_Files> with WidgetsBindingObserver {
  final _embedKeys = <String, GlobalKey>{};
  final _embedStore = FileEmbedStore();
  List<GoogleFile> _serverFiles = const [];
  List<GoogleFile> _localFiles = [];
  Map<String, String> _renames = {};
  Set<String> _pinnedIds = {};
  GoogleFile? _open;
  bool _loading = true, _google = false, _preview = false;
  Object? _error;
  StreamSubscription<RealtimeEvent>? _sub;

  String get _pinPrefKey => 'coora.files.pinned.${widget.w.id}';
  String get _renamePrefKey => 'coora.files.renames.${widget.w.id}';
  String get _extraPrefKey => 'coora.files.extra.${widget.w.id}';

  GlobalKey _embedKey(String id) =>
      _embedKeys.putIfAbsent(id, () => GlobalKey());

  CooraApi get _api => AppScope.of(context).session.api;

  List<GoogleFile> get _files {
    final merged = [
      for (final f in [..._serverFiles, ..._localFiles])
        if (isHiddenFileType(f.type))
          ...const <GoogleFile>[]
        else if (_renames.containsKey(f.id) && _renames[f.id]!.trim().isNotEmpty)
          f.copyWith(title: _renames[f.id]!.trim())
        else
          f,
    ];
    return sortWorkspaceFiles(merged, _pinnedIds);
  }

  bool get _isMobilePlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  bool _defaultPreviewFor(GoogleFile f) =>
      (f.type == 'form' || _isMobilePlatform) && f.previewUrl.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
      _sub = AppScope.of(context).realtime.watch(widget.w.id).listen((e) {
        if (e.type.startsWith('google.') ||
            e.type == RealtimeEvent.reconnected) {
          _load();
        }
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_google && mounted) {
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _loadLocalPrefs() async {
    final p = await SharedPreferences.getInstance();
    final pinned = (p.getStringList(_pinPrefKey) ?? const []).toSet();

    final renamesRaw = p.getString(_renamePrefKey);
    final renames = <String, String>{};
    if (renamesRaw != null && renamesRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(renamesRaw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (k is String && v is String && v.trim().isNotEmpty) {
              renames[k] = v.trim();
            }
          });
        }
      } catch (_) {}
    }

    final extraRaw = p.getString(_extraPrefKey);
    final extras = <GoogleFile>[];
    if (extraRaw != null && extraRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(extraRaw);
        if (decoded is List) {
          for (final item in decoded.whereType<Map>()) {
            extras.add(
              GoogleFile.fromJson({
                ...Map<String, dynamic>.from(item),
                'is_local': true,
              }),
            );
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;
    _pinnedIds = pinned;
    _renames = renames;
    _localFiles = extras;
  }

  Future<void> _savePinned() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_pinPrefKey, _pinnedIds.toList());
  }

  Future<void> _saveRenames() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_renamePrefKey, jsonEncode(_renames));
  }

  Future<void> _saveLocals() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _extraPrefKey,
      jsonEncode([for (final f in _localFiles) f.toJson()]),
    );
  }

  Future<void> _load() async {
    try {
      await _loadLocalPrefs();
      final serverFiles = await _api.googleFiles(widget.w.id);
      var google = false;
      try {
        google = await _api.googleConnected();
      } on ApiError {
        // Status Google opsional; daftar file tetap tampil.
      }
      if (!mounted) return;
      final compact = MediaQuery.sizeOf(context).width < 1000;
      setState(() {
        _serverFiles = serverFiles;
        _google = google;
        final all = _files;
        final keep = all.where((f) => f.id == _open?.id);
        _open = keep.isNotEmpty
            ? keep.first
            : (compact ? null : all.firstOrNull);
        if (_open != null && keep.isEmpty) {
          _preview = _defaultPreviewFor(_open!);
        }
        _embedStore.syncFiles(all);
        if (_open != null) {
          _embedStore.open(_open!, preview: _preview);
        }
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  void _selectFile(GoogleFile f) {
    final nextPreview = _defaultPreviewFor(f);
    setState(() {
      _open = f;
      _preview = nextPreview;
      _embedStore.open(f, preview: nextPreview);
    });
  }

  Future<void> _create() async {
    final f = await showCooraDialog<GoogleFile>(
      context,
      title: tr('Buat file baru', 'Create new file'),
      builder: (_) => _CreateFile(
        workspaceId: widget.w.id,
        googleConnected: _google || demoMode,
        onConnectedGoogle: _load,
      ),
    );
    if (f == null || !mounted) return;

    if (f.isLocal) {
      setState(() {
        _localFiles.removeWhere((x) => x.id == f.id);
        _localFiles.insert(0, f);
      });
      await _saveLocals();
      if (!mounted) return;
      _selectFile(f);
      _embedStore.syncFiles(_files);
      if (f.webViewUrl.isNotEmpty &&
          (f.type == 'keep' ||
              f.type == 'note' ||
              (f.type == 'form' && f.webViewUrl.endsWith('/create')))) {
        openExternalTab(f.webViewUrl);
      }
      return;
    }

    if (f.shareError.isNotEmpty) {
      toast(
        context,
        tr(
          'File dibuat, tapi izin berbagi otomatis gagal. Pastikan aksesnya di Google Workspace atau buka di tab baru.',
          'File created, but auto-sharing failed. Check access in Google Workspace or open in a new tab.',
        ),
      );
    }
    _selectFile(f);
    await _load();
  }

  Future<void> _link() async {
    final res = await showCooraDialog<({GoogleFile file, String customTitle})>(
      context,
      title: tr('Tautkan file Google', 'Link Google file'),
      builder: (_) => _LinkFile(workspaceId: widget.w.id),
    );
    if (res == null || !mounted) return;
    final f = res.file;

    if (f.isLocal) {
      setState(() {
        _localFiles.removeWhere((x) => x.id == f.id);
        _localFiles.insert(0, f);
      });
      await _saveLocals();
      if (!mounted) return;
      _selectFile(f);
      _embedStore.syncFiles(_files);
      return;
    }

    final custom = res.customTitle.trim();
    if (custom.isNotEmpty) {
      setState(() => _renames[f.id] = custom);
      await _saveRenames();
    }
    if (!mounted) return;
    _selectFile(custom.isNotEmpty ? f.copyWith(title: custom) : f);
    await _load();
  }

  Future<void> _rename(GoogleFile f) async {
    final c = TextEditingController(text: f.title);
    final next = await showCooraDialog<String>(
      context,
      title: tr('Ubah nama file', 'Rename file'),
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldLabel(tr('Nama file baru', 'New file name')),
          TextField(
            controller: c,
            autofocus: allowAutofocus,
            style: T.body,
            maxLength: 100,
            decoration: const InputDecoration(counterText: ''),
            onSubmitted: (v) {
              if (v.trim().isNotEmpty) Navigator.of(ctx).pop(v.trim());
            },
          ),
          const SizedBox(height: S.s4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn(
                tr('Batal', 'Cancel'),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
              const SizedBox(width: S.s2),
              Btn(
                tr('Simpan', 'Save'),
                kind: BtnKind.primary,
                onPressed: () {
                  final trimmed = c.text.trim();
                  if (trimmed.isNotEmpty) Navigator.of(ctx).pop(trimmed);
                },
              ),
            ],
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 300), c.dispose);
    if (next == null || next.isEmpty || next == f.title || !mounted) return;

    if (f.isLocal) {
      final idx = _localFiles.indexWhere((x) => x.id == f.id);
      if (idx >= 0) {
        setState(() {
          _localFiles[idx] = _localFiles[idx].copyWith(title: next);
        });
        await _saveLocals();
      }
    }
    setState(() {
      _renames[f.id] = next;
      if (_open?.id == f.id) {
        _open = _open!.copyWith(title: next);
      }
    });
    await _saveRenames();
    if (mounted) {
      toast(context, tr('Nama file diperbarui.', 'File renamed.'));
    }
  }

  Future<void> _togglePin(GoogleFile f) async {
    final wasPinned = _pinnedIds.contains(f.id);
    setState(() {
      if (wasPinned) {
        _pinnedIds.remove(f.id);
      } else {
        _pinnedIds.add(f.id);
      }
    });
    await _savePinned();
    if (mounted) {
      toast(
        context,
        wasPinned
            ? tr('Sematan file dilepas.', 'File unpinned.')
            : tr('File disematkan di atas.', 'File pinned to top.'),
      );
    }
  }

  Future<void> _delete(GoogleFile f) async {
    final ok = await showCooraDialog<bool>(
      context,
      title: tr('Hapus file dari workspace?', 'Remove file from workspace?'),
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            f.isLocal
                ? tr(
                    '"${f.title}" akan dihapus dari daftar workspace ini. Catatan/form asli di akun Google milikmu tetap aman.',
                    '"${f.title}" will be removed from this workspace list. The original file in Google remains intact.',
                  )
                : tr(
                    '"${f.title}" hilang dari Coora. File aslinya tetap ada di Google Workspace.',
                    '"${f.title}" will be removed from Coora. The file itself remains in Google Workspace.',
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
                tr('Hapus', 'Delete'),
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
      if (f.isLocal) {
        final compact = MediaQuery.sizeOf(context).width < 1000;
        setState(() {
          _localFiles.removeWhere((x) => x.id == f.id);
          _pinnedIds.remove(f.id);
          _renames.remove(f.id);
          _embedStore.removeFile(f.id);
          if (_open?.id == f.id) {
            _open = compact ? null : _files.firstOrNull;
          }
        });
        await _saveLocals();
        await _savePinned();
        await _saveRenames();
        if (mounted && _files.isEmpty && widget.full) {
          widget.onFullChanged(false);
        }
        return;
      }

      await _api.unlinkGoogleFile(widget.w.id, f.id);
      if (mounted) {
        final remaining = _files.where((x) => x.id != f.id).toList();
        if (remaining.isEmpty && widget.full) widget.onFullChanged(false);
        setState(() {
          _pinnedIds.remove(f.id);
          _renames.remove(f.id);
          _embedStore.removeFile(f.id);
          if (_open?.id == f.id) _open = null;
        });
        await _savePinned();
        await _saveRenames();
        await _load();
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) =>
      _loading ? const DelayedSpinner() : PageEnter(child: _content(context));

  Widget _content(BuildContext context) {
    final files = _files;
    if (_error != null && files.isEmpty) {
      return StateView(
        icon: Icons.cloud_off_outlined,
        title: tr('Gagal memuat file', 'Failed to load files'),
        body: errorText(_error!),
        action: Btn(tr('Coba lagi', 'Try again'), onPressed: _load),
      );
    }
    final compact = MediaQuery.sizeOf(context).width < 1000;
    final actions = Wrap(
      spacing: S.s2,
      runSpacing: S.s2,
      children: [
        Btn(tr('Tautkan file', 'Link file'), kind: BtnKind.secondary, onPressed: _link),
        Btn(
          tr('Buat file baru', 'Create new file'),
          kind: BtnKind.primary,
          icon: Icons.add,
          onPressed: _create,
        ),
      ],
    );
    final head = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: S.s3,
      runSpacing: S.s2,
      children: [
        Text(
          tr(
            '${files.length} file kelompok di Google Workspace (Docs, Sheets, Slides)',
            '${enCount(files.length, 'group file')} on Google Workspace (Docs, Sheets, Slides)',
          ),
          style: T.body.copyWith(color: C.textSecondary),
        ),
        actions,
      ],
    );
    if (files.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          head,
          Expanded(
            child: StateView(
              icon: Icons.insert_drive_file_outlined,
              title: tr('Belum ada file kelompok', 'No group files yet'),
              body: tr(
                'Buat Docs, Sheets, atau Slides baru, atau tautkan file Google Workspace yang sudah ada.',
                'Create a new Doc, Sheet, or Slide, or link an existing Google Workspace file.',
              ),
              action: Wrap(
                spacing: S.s2,
                runSpacing: S.s2,
                alignment: WrapAlignment.center,
                children: [
                  Btn(
                    tr('Buat file baru', 'Create new file'),
                    kind: BtnKind.primary,
                    icon: Icons.add,
                    onPressed: _create,
                  ),
                  Btn(tr('Tautkan file', 'Link file'), onPressed: _link),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final desktopOpen = compact ? null : (_open ?? files.firstOrNull);
    final list = Container(
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rMd),
        border: Border.all(color: C.border),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListView(
          shrinkWrap: compact,
          physics: compact ? const NeverScrollableScrollPhysics() : null,
          padding: const EdgeInsets.all(S.s2),
          children: [
            for (final f in files)
              ListTile(
                selected: !compact && f.id == desktopOpen?.id,
                selectedTileColor: C.accentSubtle,
                selectedColor: C.text,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: S.s2,
                  vertical: 2,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(S.rSm),
                ),
                leading: GoogleFileLogo(type: f.type, size: 28),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        f.title,
                        style: T.bodyStrong,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_pinnedIds.contains(f.id)) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.push_pin, size: 12, color: C.primary),
                    ],
                  ],
                ),
                subtitle: Text(f.typeLabel, style: T.small),
                onTap: () => _selectFile(f),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (compact && f.webViewUrl.isNotEmpty)
                      IconBtn(
                        Icons.open_in_new,
                        label: tr('Buka di Google', 'Open in Google'),
                        onTap: () => openExternalTab(f.webViewUrl),
                      ),
                      PopupMenuButton<String>(
                      tooltip: tr('Opsi file', 'File options'),
                      padding: EdgeInsets.zero,
                      color: C.surface,
                      elevation: 6,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(S.rMd),
                        side: BorderSide(color: C.border),
                      ),
                      icon: Icon(Icons.more_horiz, size: 18, color: C.icon),
                      onOpened: pushModalOverlay,
                      onCanceled: popModalOverlay,
                      onSelected: (v) {
                        popModalOverlay();
                        switch (v) {
                          case 'rename':
                            _rename(f);
                          case 'pin':
                            _togglePin(f);
                          case 'delete':
                            _delete(f);
                        }
                      },
                      itemBuilder: (_) {
                        final pinned = _pinnedIds.contains(f.id);
                        return [
                          PopupMenuItem<String>(
                            value: 'rename',
                            height: 36,
                            child: Row(
                              children: [
                                Icon(Icons.edit_outlined, size: 16, color: C.icon),
                                const SizedBox(width: 10),
                                Text(tr('Ubah nama', 'Rename'), style: T.body),
                              ],
                            ),
                          ),
                          PopupMenuItem<String>(
                            value: 'pin',
                            height: 36,
                            child: Row(
                              children: [
                                Icon(
                                  pinned
                                      ? Icons.push_pin_outlined
                                      : Icons.push_pin,
                                  size: 16,
                                  color: pinned ? C.icon : C.primary,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  pinned
                                      ? tr('Lepas sematan', 'Unpin')
                                      : tr('Sematkan', 'Pin'),
                                  style: T.body,
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(height: 6),
                          PopupMenuItem<String>(
                            value: 'delete',
                            height: 36,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.delete_outline,
                                  size: 16,
                                  color: C.danger,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  tr('Hapus', 'Delete'),
                                  style: T.body.copyWith(color: C.danger),
                                ),
                              ],
                            ),
                          ),
                        ];
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );

    if (compact) {
      if (widget.full) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.full) widget.onFullChanged(false);
        });
      }
      final selected = _open;
      if (selected != null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              key: const ValueKey('files-viewer'),
              child: _buildViewer(selected, compact: true),
            ),
          ],
        );
      }
      return ListView(
        children: [
          head,
          const SizedBox(height: S.s3),
          list,
        ],
      );
    }

    final f = desktopOpen;
    if (f == null && widget.full) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.full) widget.onFullChanged(false);
      });
    }
    final viewer = f == null
        ? const SizedBox.shrink()
        : _buildViewer(f, compact: false);

    return CallbackShortcuts(
      bindings: widget.active && widget.full
          ? {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  widget.onFullChanged(false),
            }
          : const {},
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.full) ...[
            head,
            const SizedBox(height: S.s3),
          ],
          Expanded(
            key: const ValueKey('files-main'),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!widget.full) ...[
                  SizedBox(width: 264, child: list),
                  const SizedBox(width: S.s3),
                ],
                Expanded(
                  key: const ValueKey('files-viewer'),
                  child: viewer,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildViewer(GoogleFile f, {required bool compact}) {
    final activeKey = _embedStore.open(f, preview: _preview);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: widget.full && !compact
          ? BoxDecoration(color: C.surface)
          : BoxDecoration(
              color: C.surface,
              borderRadius: BorderRadius.circular(S.rMd),
              border: Border.all(color: C.border),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              compact ? S.s1 : S.s4,
              S.s2,
              S.s2,
              S.s2,
            ),
            child: Row(
              children: [
                if (compact) ...[
                  IconBtn(
                    Icons.arrow_back,
                    label: tr('Kembali ke daftar file', 'Back to file list'),
                    onTap: () => setState(() => _open = null),
                  ),
                  const SizedBox(width: S.s1),
                ],
                GoogleFileLogo(type: f.type, size: compact ? 22 : 24),
                const SizedBox(width: S.s2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.title,
                        style: T.bodyStrong,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        !compact && widget.full
                            ? tr(
                                '${f.typeLabel}. Tekan Esc untuk keluar dari layar penuh.',
                                '${f.typeLabel}. Press Esc to exit fullscreen.',
                              )
                            : f.typeLabel,
                        style: T.small,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (f.embedUrl.isNotEmpty && f.previewUrl.isNotEmpty)
                  TextLink(
                    _preview
                        ? tr('Mode edit', 'Edit mode')
                        : tr('Baca saja', 'Read only'),
                    onTap: () => setState(() {
                      _preview = !_preview;
                      _embedStore.open(f, preview: _preview);
                    }),
                  ),
                if (f.webViewUrl.isNotEmpty) ...[
                  const SizedBox(width: S.s1),
                  if (compact)
                    IconBtn(
                      Icons.open_in_new,
                      label: tr('Buka di Google', 'Open in Google'),
                      onTap: () => openExternalTab(f.webViewUrl),
                    )
                  else
                    Btn(
                      tr('Buka di Google', 'Open in Google'),
                      onPressed: () => openExternalTab(f.webViewUrl),
                    ),
                ],
                if (!compact)
                  IconBtn(
                    widget.full ? Icons.fullscreen_exit : Icons.fullscreen,
                    label: widget.full
                        ? tr('Kecilkan', 'Exit fullscreen')
                        : tr('Layar penuh', 'Fullscreen'),
                    onTap: () => widget.onFullChanged(!widget.full),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (f.shareError.isNotEmpty)
            Container(
              color: C.warningBg,
              padding: const EdgeInsets.symmetric(
                horizontal: S.s4,
                vertical: S.s2,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: C.warning,
                  ),
                  const SizedBox(width: S.s2),
                  Expanded(
                    child: Text(
                      tr(
                        'Izin berbagi otomatis gagal diatur. Pastikan akses file di Google Workspace atau klik "Buka di Google".',
                        'Could not set automatic share permissions. Check Google Workspace sharing or click "Open in Google".',
                      ),
                      style: T.small.copyWith(color: C.warning),
                    ),
                  ),
                ],
              ),
            )
          else if (!f.sharedAnyone)
            Container(
              color: C.subtle,
              padding: const EdgeInsets.symmetric(
                horizontal: S.s4,
                vertical: S.s2,
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: C.icon),
                  const SizedBox(width: S.s2),
                  Expanded(
                    child: Text(
                      tr(
                        'Jika dokumen tampak kosong atau meminta izin, minta pemilik file membagikannya atau klik "Buka di Google".',
                        'If the document looks empty or asks for permission, the file owner can share it or you can click "Open in Google".',
                      ),
                      style: T.small.copyWith(color: C.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            key: const ValueKey('files-embed-area'),
            child: FileEmbedKeepAliveStack(
              slots: _embedStore.slots.toList(growable: false),
              activeKey: activeKey,
              itemBuilder: (_, slot) => _Embed(
                key: _embedKey(slot.key),
                file: slot.file,
                url: slot.url,
                onTryPreview:
                    slot.key.endsWith(':edit') &&
                        slot.file.previewUrl.isNotEmpty
                    ? () => setState(() {
                        _preview = true;
                        _embedStore.open(slot.file, preview: true);
                      })
                    : null,
              ),
            ),
          ),
          if (!widget.full && !compact)
            Container(
              color: C.canvas,
              padding: const EdgeInsets.symmetric(
                horizontal: S.s4,
                vertical: 6,
              ),
              child: Text(
                tr(
                  'Editor tidak muncul? Pakai Chrome atau Buka di Google. Isinya tetap tersimpan di Google Workspace.',
                  'Editor not loading? Try Chrome or Open in Google. Content stays saved on Google Workspace.',
                ),
                style: T.small,
              ),
            ),
        ],
      ),
    );
  }
}

class _Embed extends StatefulWidget {
  const _Embed({
    super.key,
    required this.file,
    required this.url,
    this.onTryPreview,
  });
  final GoogleFile file;
  final String url;
  final VoidCallback? onTryPreview;

  @override
  State<_Embed> createState() => _EmbedState();
}

class _EmbedState extends State<_Embed> {
  web.HTMLIFrameElement? _frame;
  StreamSubscription<web.Event>? _loadSub;
  Timer? _bootTimer;
  bool _loaded = false;
  bool _timedOut = false;

  @override
  void initState() {
    super.initState();
    modalOverlayCount.addListener(_syncFramePointerEvents);
    _startBootTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFramePointerEvents();
  }

  void _syncFramePointerEvents() {
    final frame = _frame;
    if (frame == null || !mounted) return;
    final routeHidden = ModalRoute.of(context)?.isCurrent == false;
    final blocked = modalOverlayCount.value > 0 || routeHidden;
    frame.style.pointerEvents = blocked ? 'none' : 'auto';
  }

  @override
  void didUpdateWidget(_Embed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _bootTimer?.cancel();
      _loaded = false;
      _timedOut = false;
      if (isAllowedGoogleEmbedUrl(widget.url)) {
        _frame?.src = widget.url;
        _startBootTimer();
      }
    }
  }

  @override
  void dispose() {
    modalOverlayCount.removeListener(_syncFramePointerEvents);
    _bootTimer?.cancel();
    _loadSub?.cancel();
    super.dispose();
  }

  void _startBootTimer() {
    _bootTimer?.cancel();
    if (!isAllowedGoogleEmbedUrl(widget.url)) return;
    _bootTimer = Timer(const Duration(seconds: 8), () {
      if (mounted && !_loaded) {
        setState(() => _timedOut = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final url = widget.url;
    final embedAllowed = url.isNotEmpty && isAllowedGoogleEmbedUrl(url);
    if (!embedAllowed) {
      if (file.type == 'keep' || file.type == 'note') {
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(S.s5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GoogleFileLogo(type: file.type, size: 52),
                  const SizedBox(height: S.s4),
                  Text(file.title, style: T.heading, textAlign: TextAlign.center),
                  const SizedBox(height: S.s2),
                  Text(
                    tr(
                      'Google Keep / Notes mungkin membatasi pratinjau di dalam frame browser lain. Buka catatan ini langsung di Google.',
                      'Google Keep / Notes may restrict embedded previews in other apps. Open this note directly in Google.',
                    ),
                    style: T.body.copyWith(color: C.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: S.s5),
                  Btn(
                    tr('Buka di Google', 'Open in Google'),
                    kind: BtnKind.primary,
                    icon: Icons.open_in_new,
                    onPressed: () => openExternalTab(
                      file.webViewUrl.isNotEmpty
                          ? file.webViewUrl
                          : 'https://keep.google.com/',
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      if (file.type == 'form') {
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(S.s5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GoogleFileLogo(type: 'form', size: 52),
                  const SizedBox(height: S.s4),
                  Text(file.title, style: T.heading, textAlign: TextAlign.center),
                  const SizedBox(height: S.s2),
                  Text(
                    tr(
                      'Buka Google Forms ini di tab baru, atau tautkan URL lengkap docs.google.com/forms untuk pratinjau langsung di sini.',
                      'Open this Google Form in a new tab, or link a full docs.google.com/forms URL to embed it directly here.',
                    ),
                    style: T.body.copyWith(color: C.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: S.s5),
                  Btn(
                    tr('Buka di Google Forms', 'Open in Google Forms'),
                    kind: BtnKind.primary,
                    icon: Icons.open_in_new,
                    onPressed: () => openExternalTab(
                      file.webViewUrl.isNotEmpty
                          ? file.webViewUrl
                          : 'https://docs.google.com/forms/create',
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      final rejectedByOrigin = url.isNotEmpty;
      return StateView(
        icon: rejectedByOrigin ? Icons.shield_outlined : Icons.description_outlined,
        title: demoMode && !rejectedByOrigin
            ? file.title
            : tr('Pratinjau tidak tersedia', 'Preview unavailable'),
        body: rejectedByOrigin
            ? tr(
                'Domain pratinjau file tidak masuk daftar aman Google Docs/Drive. Buka file ini di tab baru.',
                'Preview URL domain is outside allowed Google Docs/Drive hosts. Open this file in a new tab.',
              )
            : (demoMode
                  ? tr(
                      '${file.typeLabel} (mode simulasi). Saat terhubung ke Google Workspace, editor tampil langsung di sini.',
                      '${file.typeLabel} (demo mode). When connected to Google Workspace, the editor opens directly here.',
                    )
                  : tr(
                      'Buka file ini langsung di Google.',
                      'Open this file directly in Google.',
                    )),
        action: file.webViewUrl.isNotEmpty
            ? Btn(
                tr('Buka di Google', 'Open in Google'),
                onPressed: () => openExternalTab(file.webViewUrl),
              )
            : null,
      );
    }
    return ColoredBox(
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_loaded && _timedOut)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: S.s4,
                vertical: S.s2,
              ),
              decoration: BoxDecoration(
                color: C.subtle,
                border: Border(bottom: BorderSide(color: C.border)),
              ),
              child: Wrap(
                spacing: S.s2,
                runSpacing: S.s2,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 16,
                    color: C.textSecondary,
                  ),
                  Text(
                    tr(
                      'Dokumen belum tampil di frame?',
                      'Document not showing in frame?',
                    ),
                    style: T.smallStrong,
                  ),
                  if (widget.onTryPreview != null)
                    Btn(
                      tr('Coba mode Baca saja', 'Try Read-only mode'),
                      kind: BtnKind.secondary,
                      onPressed: widget.onTryPreview,
                    ),
                  if (file.webViewUrl.isNotEmpty)
                    Btn(
                      tr('Buka di Google', 'Open in Google'),
                      kind: BtnKind.primary,
                      icon: Icons.open_in_new,
                      onPressed: () => openExternalTab(file.webViewUrl),
                    ),
                ],
              ),
            ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                HtmlElementView.fromTagName(
                  tagName: 'iframe',
                  onElementCreated: (e) {
                    final f = e as web.HTMLIFrameElement;
                    _frame = f;
                    _loadSub?.cancel();
                    _loadSub = f.onLoad.listen((_) {
                      _bootTimer?.cancel();
                      if (mounted && (!_loaded || _timedOut)) {
                        setState(() {
                          _loaded = true;
                          _timedOut = false;
                        });
                      }
                    });
                    f.src = url;
                    f.title = tr('Editor file Google', 'Google file editor');
                    f.style
                      ..border = '0'
                      ..width = '100%'
                      ..height = '100%'
                      ..backgroundColor = '#ffffff'
                      ..colorScheme = 'light';
                    f.setAttribute('allow', 'clipboard-read; clipboard-write');
                    _syncFramePointerEvents();
                  },
                ),
                if (!_loaded && !_timedOut)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LinearProgressIndicator(
                            minHeight: 2,
                            color: C.primary,
                            backgroundColor: C.subtle,
                          ),
                          const SizedBox(height: S.s2),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: S.s3,
                              vertical: S.s1,
                            ),
                            decoration: BoxDecoration(
                              color: C.surface.withValues(alpha: .94),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: C.border),
                            ),
                            child: Text(
                              tr('Memuat dokumen…', 'Loading document…'),
                              style: T.small.copyWith(color: C.textSecondary),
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
      ),
    );
  }
}

class _CreateFile extends StatefulWidget {
  const _CreateFile({
    required this.workspaceId,
    required this.googleConnected,
    required this.onConnectedGoogle,
  });
  final String workspaceId;
  final bool googleConnected;
  final Future<void> Function() onConnectedGoogle;
  @override
  State<_CreateFile> createState() => _CreateFileState();
}

class _CreateFileState extends State<_CreateFile> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _customUrl = TextEditingController();
  String _type = 'doc';
  bool _busy = false;
  String? _error;

  bool get _isExtraType => _type == 'form' || _type == 'note';

  @override
  void dispose() {
    _title.dispose();
    _customUrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final cleanTitle = _title.text.trim();
    final rawUrl = _customUrl.text.trim();
    final api = AppScope.of(context).session.api;

    if (_isExtraType && rawUrl.isNotEmpty) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        final f = await api.linkGoogleFile(
          widget.workspaceId,
          rawUrl,
          type: _type,
          title: cleanTitle,
        );
        if (mounted) Navigator.of(context).pop(f);
      } catch (e) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = errorText(e);
          });
        }
      }
      return;
    }

    if (!widget.googleConnected) {
      await connectGoogle(context);
      await widget.onConnectedGoogle();
      if (mounted) {
        toast(
          context,
          tr(
            'Selesaikan izin Google di tab baru, lalu coba lagi.',
            'Finish Google permissions in the new tab, then try again.',
          ),
        );
      }
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final f = await api.createGoogleFile(
        widget.workspaceId,
        cleanTitle,
        _type,
      );
      if (mounted) Navigator.of(context).pop(f);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = switch (e) {
            ApiError(code: 'google_not_connected') => tr(
              'Hubungkan akun Google dulu.',
              'Connect your Google account first.',
            ),
            ApiError(code: 'insufficient_scope') => tr(
              'Izin Google Workspace belum lengkap. Hubungkan ulang akun Google dulu.',
              'Incomplete Google Workspace permissions. Reconnect your Google account first.',
            ),
            _ => errorText(e),
          };
        });
      }
    }
  }

  DropdownMenuItem<String> _typeOption(String value, String label) =>
      DropdownMenuItem(
        value: value,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GoogleFileLogo(type: value, size: 20),
            const SizedBox(width: S.s2),
            Text(label),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final hasCustomUrl = _customUrl.text.trim().isNotEmpty;
    final needsGoogle = !(_isExtraType && hasCustomUrl) && !widget.googleConnected;
    return PopScope(
      canPop: !_busy,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FieldLabel(tr('Jenis layanan Google Workspace', 'Google Workspace type')),
            DropdownButtonFormField<String>(
              initialValue: _type,
              style: T.body,
              dropdownColor: C.surface,
              borderRadius: BorderRadius.circular(S.rMd),
              elevation: 2,
              menuMaxHeight: 340,
              icon: Icon(Icons.expand_more, size: 20, color: C.icon),
              items: [
                _typeOption('doc', 'Google Docs'),
                _typeOption('sheet', 'Google Sheets'),
                _typeOption('slide', 'Google Slides'),
                if (kShowFormsAndNotes) ...[
                  _typeOption('form', 'Google Forms'),
                  _typeOption('note', 'Google Notes'),
                ],
              ],
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _type = v ?? 'doc';
                      _error = null;
                    }),
            ),
            const SizedBox(height: S.s4),
            FieldLabel(tr('Nama file', 'File name')),
            TextFormField(
              controller: _title,
              enabled: !_busy,
              autofocus: allowAutofocus,
              style: T.body,
              decoration: InputDecoration(
                hintText: _type == 'form'
                    ? tr('Contoh: Kuesioner pengguna', 'Example: User survey')
                    : (_type == 'note'
                          ? tr('Contoh: Catatan brainstorming', 'Example: Brainstorming notes')
                          : tr('Contoh: Laporan akhir', 'Example: Final report')),
              ),
              validator: (v) => (v ?? '').trim().isEmpty
                  ? tr('Nama file wajib diisi.', 'File name is required.')
                  : null,
            ),
            if (_isExtraType) ...[
              const SizedBox(height: S.s4),
              FieldLabel(
                _type == 'form'
                    ? tr('Link Form (opsional)', 'Form link (optional)')
                    : tr('Link Keep / Catatan (opsional)', 'Keep / Note link (optional)'),
              ),
              TextFormField(
                controller: _customUrl,
                enabled: !_busy,
                style: T.body,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: _type == 'form'
                      ? 'https://docs.google.com/forms/d/...'
                      : 'https://keep.google.com/...',
                ),
              ),
              const SizedBox(height: S.s2),
              Text(
                _type == 'form'
                    ? tr(
                        'Kosongkan link untuk membuat Google Form baru di Drive.',
                        'Leave link blank to create a new Google Form in Drive.',
                      )
                    : tr(
                        'Kosongkan link untuk membuat catatan Google ringkas di workspace.',
                        'Leave link blank to create a shared workspace Google Note.',
                      ),
                style: T.small,
              ),
            ],
            if (needsGoogle) ...[
              const SizedBox(height: S.s3),
              Container(
                padding: const EdgeInsets.all(S.s3),
                decoration: BoxDecoration(
                  color: C.warningBg,
                  borderRadius: BorderRadius.circular(S.rSm),
                ),
                child: Text(
                  tr(
                    'Akun Google Workspace belum terhubung. Klik tombol di bawah untuk menghubungkan.',
                    'Google Workspace is not connected yet. Click below to connect.',
                  ),
                  style: T.small.copyWith(color: C.warning),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: S.s3),
              Text(_error!, style: T.small.copyWith(color: C.danger)),
            ],
            const SizedBox(height: S.s5),
            Align(
              alignment: Alignment.centerRight,
              child: Btn(
                needsGoogle
                    ? tr('Hubungkan Google Workspace', 'Connect Google Workspace')
                    : tr('Buat file', 'Create file'),
                kind: BtnKind.primary,
                icon: needsGoogle ? null : Icons.add,
                busy: _busy,
                onPressed: _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinkFile extends StatefulWidget {
  const _LinkFile({required this.workspaceId});
  final String workspaceId;
  @override
  State<_LinkFile> createState() => _LinkFileState();
}

class _LinkFileState extends State<_LinkFile> {
  final _form = GlobalKey<FormState>();
  final _url = TextEditingController();
  final _title = TextEditingController();
  String _driveType = 'doc';
  bool _busy = false;
  String? _error;

  bool get _needsTypePicker {
    final raw = _url.text.trim();
    if (raw.isEmpty) return false;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme) return true;
    final host = uri.host.toLowerCase();
    return host == 'drive.google.com';
  }

  @override
  void dispose() {
    _url.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final rawUrl = _url.text.trim();
    final customTitle = _title.text.trim();

    final api = AppScope.of(context).session.api;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final f = await api.linkGoogleFile(
        widget.workspaceId,
        rawUrl,
        type: _needsTypePicker ? _driveType : null,
        title: customTitle.isNotEmpty ? customTitle : null,
      );
      if (mounted) {
        Navigator.of(context).pop((file: f, customTitle: customTitle));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(
          tr(
            kShowFormsAndNotes
                ? 'Link Docs, Sheets, Slides, Forms, Keep, atau Drive ID'
                : 'Link Docs, Sheets, Slides, atau Drive ID',
            kShowFormsAndNotes
                ? 'Docs, Sheets, Slides, Forms, Keep link, or Drive ID'
                : 'Docs, Sheets, Slides link, or Drive ID',
          ),
        ),
        TextFormField(
          controller: _url,
          autofocus: allowAutofocus,
          style: T.body,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'https://docs.google.com/...',
          ),
          validator: (v) => validateGoogleFileRefInput(
            v ?? '',
            allowFormsAndKeep: kShowFormsAndNotes,
          ),
          onFieldSubmitted: (_) => _submit(),
        ),
        if (_needsTypePicker) ...[
          const SizedBox(height: S.s3),
          FieldLabel(tr('Jenis file Drive', 'Drive file type')),
          DropdownButtonFormField<String>(
            initialValue: _driveType,
            style: T.body,
            dropdownColor: C.surface,
            borderRadius: BorderRadius.circular(S.rMd),
            elevation: 2,
            items: [
              const DropdownMenuItem(value: 'doc', child: Text('Google Docs')),
              const DropdownMenuItem(value: 'sheet', child: Text('Google Sheets')),
              const DropdownMenuItem(value: 'slide', child: Text('Google Slides')),
              if (kShowFormsAndNotes) ...const [
                DropdownMenuItem(value: 'form', child: Text('Google Forms')),
                DropdownMenuItem(value: 'note', child: Text('Google Notes')),
              ],
            ],
            onChanged: (v) => setState(() => _driveType = v ?? 'doc'),
          ),
        ],
        const SizedBox(height: S.s3),
        FieldLabel(tr('Nama tampilan (opsional)', 'Display name (optional)')),
        TextFormField(
          controller: _title,
          style: T.body,
          maxLength: 100,
          decoration: InputDecoration(
            counterText: '',
            hintText: tr(
              'Contoh: Form evaluasi minggu 3',
              'Example: Week 3 feedback form',
            ),
          ),
        ),
        const SizedBox(height: S.s2),
        Text(
          tr(
            'Anggota lain tetap butuh izin dari pemilik file di Google Workspace.',
            'Other members still need permission from the file owner in Google Workspace.',
          ),
          style: T.small,
        ),
        if (_error != null) ...[
          const SizedBox(height: S.s3),
          Text(_error!, style: T.small.copyWith(color: C.danger)),
        ],
        const SizedBox(height: S.s5),
        Align(
          alignment: Alignment.centerRight,
          child: Btn(
            tr('Tautkan', 'Link'),
            kind: BtnKind.primary,
            busy: _busy,
            onPressed: _submit,
          ),
        ),
      ],
    ),
  );
}
