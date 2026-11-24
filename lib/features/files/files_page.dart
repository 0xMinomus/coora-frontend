import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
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

/// F-20: file Google kelompok dengan editor tertanam.
class FilesPage extends StatelessWidget {
  const FilesPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => WorkspaceFrame(
    id: id,
    scroll: false,
    builder: (context, w, members, _) => _Files(w: w, members: members),
  );
}

class _Files extends StatefulWidget {
  const _Files({required this.w, required this.members});
  final Workspace w;
  final List<Member> members;
  @override
  State<_Files> createState() => _FilesState();
}

class _FilesState extends State<_Files> {
  List<GoogleFile> _files = const [];
  GoogleFile? _open;
  bool _loading = true, _google = false, _preview = false, _full = false;
  Object? _error;
  StreamSubscription<RealtimeEvent>? _sub;

  CooraApi get _api => AppScope.of(context).session.api;

  @override
  void initState() {
    super.initState();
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
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final files = await _api.googleFiles(widget.w.id);
      var google = false;
      try {
        google = await _api.googleConnected();
      } on ApiError {
        // Status Google opsional; daftar file tetap tampil.
      }
      if (!mounted) return;
      setState(() {
        _files = files;
        _google = google;
        final keep = files.where((f) => f.id == _open?.id);
        _open = keep.isNotEmpty ? keep.first : files.firstOrNull;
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

  Future<void> _create() async {
    if (!_google) {
      await connectGoogle(context);
      if (mounted) {
        toast(context, 'Selesaikan izin Google di tab baru, lalu coba lagi.');
      }
      await _load();
      return;
    }
    final f = await showCooraDialog<GoogleFile>(
      context,
      title: 'Buat file baru',
      builder: (_) => _CreateFile(workspaceId: widget.w.id),
    );
    if (f != null && mounted) {
      setState(() => _open = f);
      await _load();
    }
  }

  Future<void> _link() async {
    final f = await showCooraDialog<GoogleFile>(
      context,
      title: 'Tautkan file Google',
      builder: (_) => _LinkFile(workspaceId: widget.w.id),
    );
    if (f != null && mounted) {
      setState(() => _open = f);
      await _load();
    }
  }

  Future<void> _unlink(GoogleFile f) async {
    final ok = await showCooraDialog<bool>(
      context,
      title: 'Lepas tautan file?',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '"${f.title}" hilang dari Coora. File aslinya tetap ada di Google Drive.',
            style: T.body,
          ),
          const SizedBox(height: S.s5),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn('Batal', onPressed: () => Navigator.of(ctx).pop(false)),
              const SizedBox(width: S.s2),
              Btn(
                'Lepas tautan',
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
      await _api.unlinkGoogleFile(widget.w.id, f.id);
      if (mounted) {
        setState(() => _open = null);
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
    if (_error != null && _files.isEmpty) {
      return StateView(
        icon: Icons.cloud_off_outlined,
        title: 'Gagal memuat file',
        body: errorText(_error!),
        action: Btn('Coba lagi', onPressed: _load),
      );
    }
    final compact = MediaQuery.sizeOf(context).width < 1000;
    final actions = Wrap(
      spacing: S.s2,
      runSpacing: S.s2,
      children: [
        Btn('Tautkan file', kind: BtnKind.secondary, onPressed: _link),
        Btn(
          _google || demoMode ? 'Buat file baru' : 'Hubungkan Google',
          kind: BtnKind.primary,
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
          '${_files.length} file kelompok, isinya tetap di Google Drive pemiliknya',
          style: T.body.copyWith(color: C.textSecondary),
        ),
        actions,
      ],
    );
    if (_files.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          head,
          Expanded(
            child: StateView(
              icon: Icons.insert_drive_file_outlined,
              title: 'Belum ada file kelompok',
              body: 'Buat Docs, Sheets, atau Slides baru, atau tautkan file yang sudah ada di Google Drive.',
              action: Wrap(
                spacing: S.s2,
                runSpacing: S.s2,
                alignment: WrapAlignment.center,
                children: [
                  Btn(
                    'Buat file baru',
                    kind: BtnKind.primary,
                    onPressed: _create,
                  ),
                  Btn('Tautkan file', onPressed: _link),
                ],
              ),
            ),
          ),
        ],
      );
    }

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
            for (final f in _files)
              ListTile(
                selected: f.id == _open?.id,
                selectedTileColor: C.accentSubtle,
                selectedColor: C.text,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(S.rSm),
                ),
                leading: const Icon(
                  Icons.insert_drive_file_outlined,
                  color: C.icon,
                ),
                title: Text(
                  f.title,
                  style: T.bodyStrong,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(f.typeLabel, style: T.small),
                onTap: () {
                  if (compact) {
                    web.window.open(f.webViewUrl, '_blank');
                  } else {
                    setState(() {
                      _open = f;
                      _preview = false;
                    });
                  }
                },
                trailing: IconBtn(
                  Icons.link_off,
                  label: 'Lepas tautan ${f.title}',
                  onTap: () => _unlink(f),
                ),
              ),
          ],
        ),
      ),
    );

    if (compact) {
      return ListView(
        children: [
          head,
          const SizedBox(height: S.s3),
          list,
        ],
      );
    }

    final f = _open;
    final viewer = f == null
        ? const SizedBox.shrink()
        : Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: C.surface,
              borderRadius: BorderRadius.circular(S.rMd),
              border: Border.all(color: C.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(S.s4, S.s2, S.s2, S.s2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f.title,
                              style: T.bodyStrong,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              _full
                                  ? '${f.typeLabel}. Tekan Esc untuk keluar dari layar penuh.'
                                  : f.typeLabel,
                              style: T.small,
                            ),
                          ],
                        ),
                      ),
                      if (f.embedUrl.isNotEmpty && f.previewUrl.isNotEmpty)
                        TextLink(
                          _preview ? 'Mode edit' : 'Baca saja',
                          onTap: () => setState(() => _preview = !_preview),
                        ),
                      if (f.webViewUrl.isNotEmpty) ...[
                        const SizedBox(width: S.s2),
                        Btn(
                          'Buka di Google',
                          onPressed: () =>
                              web.window.open(f.webViewUrl, '_blank'),
                        ),
                      ],
                      IconBtn(
                        _full ? Icons.fullscreen_exit : Icons.fullscreen,
                        label: _full ? 'Kecilkan' : 'Layar penuh',
                        onTap: () => setState(() => _full = !_full),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: _Embed(
                    key: ValueKey('${f.id}-$_preview'),
                    file: f,
                    url: _preview || f.embedUrl.isEmpty
                        ? f.previewUrl
                        : f.embedUrl,
                  ),
                ),
                Container(
                  color: C.canvas,
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.s4,
                    vertical: 6,
                  ),
                  child: Text(
                    'Editor tidak muncul? Pakai Chrome atau Buka di Google. Isinya tetap tersimpan di Drive.',
                    style: T.small,
                  ),
                ),
              ],
            ),
          );

    if (_full) {
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              setState(() => _full = false),
        },
        child: Focus(autofocus: true, child: viewer),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        const SizedBox(height: S.s3),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 240, child: list),
              const SizedBox(width: S.s3),
              Expanded(child: viewer),
            ],
          ),
        ),
      ],
    );
  }
}

class _Embed extends StatelessWidget {
  const _Embed({super.key, required this.file, required this.url});
  final GoogleFile file;
  final String url;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return StateView(
        icon: Icons.description_outlined,
        title: demoMode ? file.title : 'Pratinjau tidak tersedia',
        body: demoMode
            ? '${file.typeLabel} (mode simulasi). Saat terhubung ke Google Workspace, editor Docs/Sheets/Slides tampil langsung di sini.'
            : 'Buka file ini langsung di Google.',
        action: file.webViewUrl.isNotEmpty
            ? Btn(
                'Buka di Google',
                onPressed: () => web.window.open(file.webViewUrl, '_blank'),
              )
            : null,
      );
    }
    return HtmlElementView.fromTagName(
      tagName: 'iframe',
      onElementCreated: (e) {
        final f = e as web.HTMLIFrameElement;
        f.src = url;
        f.title = 'Editor file Google';
        f.style
          ..border = '0'
          ..width = '100%'
          ..height = '100%';
        f.setAttribute('allow', 'clipboard-read; clipboard-write');
      },
    );
  }
}

class _CreateFile extends StatefulWidget {
  const _CreateFile({required this.workspaceId});
  final String workspaceId;
  @override
  State<_CreateFile> createState() => _CreateFileState();
}

class _CreateFileState extends State<_CreateFile> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  String _type = 'doc';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final api = AppScope.of(context).session.api;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final f = await api.createGoogleFile(
        widget.workspaceId,
        _title.text.trim(),
        _type,
      );
      if (mounted) Navigator.of(context).pop(f);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is ApiError && e.code == 'google_not_connected'
              ? 'Hubungkan akun Google dulu.'
              : errorText(e);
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
        const FieldLabel('Nama file'),
        TextFormField(
          controller: _title,
          autofocus: true,
          style: T.body,
          decoration: const InputDecoration(hintText: 'Contoh: Laporan akhir'),
          validator: (v) =>
              (v ?? '').trim().isEmpty ? 'Nama file wajib diisi.' : null,
        ),
        const SizedBox(height: S.s4),
        const FieldLabel('Jenis'),
        DropdownButtonFormField<String>(
          initialValue: _type,
          style: T.body,
          dropdownColor: C.surface,
          borderRadius: BorderRadius.circular(S.rMd),
          elevation: 2,
          menuMaxHeight: 320,
          icon: const Icon(Icons.expand_more, size: 20, color: C.icon),
          items: const [
            DropdownMenuItem(value: 'doc', child: Text('Google Docs')),
            DropdownMenuItem(value: 'sheet', child: Text('Google Sheets')),
            DropdownMenuItem(value: 'slide', child: Text('Google Slides')),
          ],
          onChanged: (v) => setState(() => _type = v ?? 'doc'),
        ),
        if (_error != null) ...[
          const SizedBox(height: S.s3),
          Text(_error!, style: T.small.copyWith(color: C.danger)),
        ],
        const SizedBox(height: S.s5),
        Align(
          alignment: Alignment.centerRight,
          child: Btn(
            'Buat file',
            kind: BtnKind.primary,
            busy: _busy,
            onPressed: _submit,
          ),
        ),
      ],
    ),
  );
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
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final api = AppScope.of(context).session.api;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final f = await api.linkGoogleFile(widget.workspaceId, _url.text.trim());
      if (mounted) Navigator.of(context).pop(f);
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
        const FieldLabel('Link Docs, Sheets, atau Slides'),
        TextFormField(
          controller: _url,
          autofocus: true,
          style: T.body,
          decoration: const InputDecoration(
            hintText: 'https://docs.google.com/...',
          ),
          validator: (v) =>
              (v ?? '').trim().isEmpty ? 'Tempel link file.' : null,
          onFieldSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: S.s2),
        Text(
          'Anggota lain tetap butuh izin dari pemilik file di Google.',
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
            'Tautkan',
            kind: BtnKind.primary,
            busy: _busy,
            onPressed: _submit,
          ),
        ),
      ],
    ),
  );
}
