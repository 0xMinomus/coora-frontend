import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/demo_api.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../core/session.dart';
import '../../core/web_media.dart';
import '../../core/web_push.dart';
import '../../shared/blocks.dart';
import '../../shared/image_crop_dialog.dart';
import '../../shared/ui.dart';
import '../workspace/dialogs.dart';

/// F-23: profil, tampilan, notifikasi, koneksi Google, dan keluar dari akun.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  static const _kNotifDeadline = 'coora.pref.notif_deadline';
  static const _kNotifBlocker = 'coora.pref.notif_blocker';
  static const _kPushEndpoint = 'coora.push.endpoint';
  static const _kPushLocalOnly = 'coora.push.local_only';

  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _username;
  bool _saving = false, _googleBusy = false, _photoBusy = false;
  bool _pushBusy = false,
      _pushSupported = false,
      _pushEnabled = false,
      _pushLocalOnly = false;
  bool _pushTestBusy = false;
  String _pushPermission = 'default';
  GoogleOAuthStatus? _googleStatus;
  bool _notifDeadline = true, _notifBlocker = true;

  @override
  void initState() {
    super.initState();
    final u = AppScope.of(context).session.user;
    _name = TextEditingController(text: u?.displayName);
    _username = TextEditingController(
      text: (u?.username.isNotEmpty ?? false)
          ? u!.username
          : suggestUsername(u?.email ?? '', u?.displayName ?? ''),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadGoogle();
      _loadPrefs();
      _loadPushState();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  bool get _profileChanged {
    final u = AppScope.of(context).session.user;
    final currentName = u?.displayName ?? '';
    final currentUsername = u?.username ?? '';
    final nextName = _name.text.trim();
    final nextUsername = _username.text.trim().toLowerCase();
    return (nextName.isNotEmpty && nextName != currentName) ||
        (nextUsername.isNotEmpty && nextUsername != currentUsername);
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _notifDeadline = p.getBool(_kNotifDeadline) ?? true;
      _notifBlocker = p.getBool(_kNotifBlocker) ?? true;
    });
  }

  Future<void> _setPref(String key, bool val) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(key, val);
  }

  Future<void> _loadPushState() async {
    final supported = isWebPushSupported();
    final perm = webPushPermissionState();
    final p = await SharedPreferences.getInstance();
    var existing = await getExistingPushSubscription();
    if (!demoMode && supported && perm == 'granted' && existing == null && mounted) {
      try {
        final scope = AppScope.of(context);
        final key = await scope.session.api.pushVapidPublicKey();
        if (key.isNotEmpty) {
          final synced = await syncWebPushIfGranted(key);
          if (synced != null) {
            await scope.session.api.subscribePush(
              endpoint: synced.endpoint,
              p256dh: synced.p256dh,
              auth: synced.auth,
            );
            existing = synced;
          }
        }
      } catch (_) {}
    }
    if (existing != null) {
      await p.setString(_kPushEndpoint, existing.endpoint);
      await p.remove(_kPushLocalOnly);
    }
    final localOnly = existing == null && (p.getBool(_kPushLocalOnly) ?? false);
    if (!mounted) return;
    setState(() {
      _pushSupported = supported || perm != 'unsupported';
      _pushPermission = perm;
      _pushLocalOnly = perm == 'granted' && localOnly;
      _pushEnabled = perm == 'granted' && (existing != null || localOnly);
    });
  }

  Future<void> _togglePush(bool enable) async {
    if (_pushBusy) return;
    final scope = AppScope.of(context);
    if (demoMode) {
      setState(() {
        _pushEnabled = enable;
        _pushLocalOnly = false;
      });
      toast(
        context,
        enable
            ? tr(
                'Notifikasi push aktif (mode uji).',
                'Push notifications enabled (demo).',
              )
            : tr(
                'Notifikasi push dimatikan (mode uji).',
                'Push notifications disabled (demo).',
              ),
      );
      return;
    }
    if (!_pushSupported) {
      toast(
        context,
        tr(
          'Browser atau konteks ini belum mendukung notifikasi OS.',
          'This browser context does not support OS notifications.',
        ),
      );
      return;
    }
    final permFuture = enable ? requestOsNotificationPermission() : null;
    setState(() => _pushBusy = true);
    try {
      final p = await SharedPreferences.getInstance();
      if (enable) {
        final perm = await permFuture!;
        if (!mounted) return;
        setState(() => _pushPermission = perm);
        if (perm == 'denied') {
          toast(
            context,
            tr(
              'Izin notifikasi browser ditolak. Aktifkan di pengaturan situs browser.',
              'Browser notification permission denied. Enable it in browser site settings.',
            ),
          );
          return;
        }
        if (perm != 'granted') {
          toast(
            context,
            tr(
              'Izin notifikasi belum diberikan di browser.',
              'Browser notification permission was not granted.',
            ),
          );
          return;
        }

        var vapidKey = '';
        try {
          vapidKey = await scope.session.api.pushVapidPublicKey();
        } catch (_) {}

        if (vapidKey.isNotEmpty && isWebPushSupported()) {
          try {
            final sub = await subscribeWebPush(vapidKey);
            await scope.session.api.subscribePush(
              endpoint: sub.endpoint,
              p256dh: sub.p256dh,
              auth: sub.auth,
            );
            await p.setString(_kPushEndpoint, sub.endpoint);
            await p.remove(_kPushLocalOnly);
            if (mounted) {
              setState(() {
                _pushEnabled = true;
                _pushLocalOnly = false;
                _pushPermission = webPushPermissionState();
              });
              toast(
                context,
                tr(
                  'Notifikasi taskbar OS diaktifkan untuk perangkat ini.',
                  'OS taskbar notifications enabled for this device.',
                ),
              );
            }
            return;
          } on ApiError {
            rethrow;
          } on StateError catch (e) {
            if (e.message.startsWith('push_permission_')) rethrow;
          } catch (_) {}
        }

        await p.setBool(_kPushLocalOnly, true);
        if (mounted) {
          setState(() {
            _pushEnabled = true;
            _pushLocalOnly = true;
            _pushPermission = webPushPermissionState();
          });
          toast(
            context,
            tr(
              'Notifikasi OS diaktifkan saat tab Coora terbuka (layanan push latar belakang browser ini tidak tersedia).',
              'OS notifications enabled while Coora is open (background push service unavailable in this browser).',
            ),
          );
        }
      } else {
        final ep = await unsubscribeWebPush();
        final saved = (ep ?? p.getString(_kPushEndpoint) ?? '').trim();
        if (saved.isNotEmpty) {
          try {
            await scope.session.api.unsubscribePush(saved);
          } catch (_) {}
        }
        await p.remove(_kPushEndpoint);
        await p.remove(_kPushLocalOnly);
        if (mounted) {
          setState(() {
            _pushEnabled = false;
            _pushLocalOnly = false;
            _pushPermission = webPushPermissionState();
          });
          toast(
            context,
            tr(
              'Notifikasi taskbar OS dimatikan untuk perangkat ini.',
              'OS taskbar notifications disabled for this device.',
            ),
          );
        }
      }
    } on ApiError catch (e) {
      if (mounted) toast(context, errorText(e));
    } on StateError catch (e) {
      if (mounted) {
        setState(() => _pushPermission = webPushPermissionState());
        toast(
          context,
          e.message.startsWith('push_permission_')
              ? tr(
                  'Izin notifikasi browser ditolak. Aktifkan di pengaturan situs browser.',
                  'Browser notification permission denied. Enable it in browser site settings.',
                )
              : tr(
                  'Gagal mengaktifkan Web Push di browser ini.',
                  'Could not enable Web Push in this browser.',
                ),
        );
      }
    } catch (_) {
      if (mounted) {
        toast(
          context,
          tr(
            'Gagal mengaktifkan Web Push di browser ini.',
            'Could not enable Web Push in this browser.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pushBusy = false);
    }
  }

  Future<void> _sendTestPush() async {
    if (_pushTestBusy) return;
    final api = AppScope.of(context).session.api;
    setState(() => _pushTestBusy = true);
    try {
      var sentServer = false;
      if (!demoMode && !_pushLocalOnly) {
        try {
          await api.testPush();
          sentServer = true;
        } catch (_) {}
      }
      var shownLocal = false;
      if (!sentServer) {
        shownLocal = await showOsNotification(
          title: 'Coora',
          body: tr(
            'Push notifikasi aktif di perangkat ini.',
            'Push notifications are active on this device.',
          ),
          tag: 'coora-test',
          url: '/notifications',
        );
      }
      if (mounted) {
        toast(
          context,
          (sentServer || shownLocal)
              ? tr(
                  'Notifikasi uji dikirim ke perangkat ini.',
                  'Test notification sent to this device.',
                )
              : tr(
                  'Izin notifikasi OS belum aktif di browser atau pengaturan sistem.',
                  'OS notification permission is not active in browser or system settings.',
                ),
        );
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _pushTestBusy = false);
    }
  }

  Future<void> _resetDemo({required bool empty}) async {
    final api = AppScope.of(context).session.api;
    if (api is! DemoApi) return;
    await api.resetDemo(empty: empty);
    if (!mounted) return;
    await AppScope.of(context).home.refresh();
    if (mounted) {
      toast(
        context,
        empty
            ? tr('Data uji dikosongkan.', 'Demo data cleared.')
            : tr('Data uji dikembalikan.', 'Demo data restored.'),
      );
      context.go('/');
    }
  }

  Future<void> _loadGoogle() async {
    try {
      final st = await AppScope.of(context).session.api.googleStatus();
      if (mounted) setState(() => _googleStatus = st);
    } catch (_) {
      if (mounted) {
        setState(() => _googleStatus = const GoogleOAuthStatus(connected: false));
      }
    }
  }

  Future<void> _pickPhoto() async {
    if (_photoBusy) return;
    final scope = AppScope.of(context);
    final session = scope.session;
    setState(() => _photoBusy = true);
    try {
      final raw = await pickRawImageData();
      if (raw == null || !mounted) return;
      final cropped = await showImageCropDialog(
        context,
        image: raw,
        circular: true,
        outputSize: 256,
        quality: 0.84,
      );
      if (cropped == null || !mounted) return;
      await session.updateAvatar(cropped);
      scope.home.refresh().ignore();
      if (mounted) {
        toast(
          context,
          tr('Foto profil diperbarui.', 'Profile photo updated.'),
        );
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _removePhoto() async {
    if (_photoBusy) return;
    final scope = AppScope.of(context);
    setState(() => _photoBusy = true);
    try {
      await scope.session.updateAvatar('');
      scope.home.refresh().ignore();
      if (mounted) {
        toast(context, tr('Foto profil dihapus.', 'Profile photo removed.'));
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<bool> _isUsernameUsedByMember(
    AppScope scope,
    String myId,
    String candidate,
  ) async {
    final collected = <Member>[];
    final workspaces = scope.home.data?.workspaces ?? const <WorkspaceSummary>[];
    final missingIds = <String>[];
    for (final w in workspaces) {
      final cached = pageCache['frame-${w.id}'];
      if (cached is (Workspace, List<Member>)) {
        collected.addAll(cached.$2);
      } else {
        missingIds.add(w.id);
      }
    }
    if (isUsernameTakenByOther(candidate, myUserId: myId, members: collected)) {
      return true;
    }
    if (missingIds.isNotEmpty) {
      final fetched = await Future.wait([
        for (final id in missingIds.take(10))
          scope.session.api.members(id).catchError((_) => const <Member>[]),
      ]);
      for (final list in fetched) {
        if (isUsernameTakenByOther(candidate, myUserId: myId, members: list)) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final scope = AppScope.of(context);
    final session = scope.session;
    final u = session.user;
    final nextUsername = _username.text.trim().toLowerCase();
    final currentUsername = u?.username.trim().toLowerCase() ?? '';
    final usernameChanged =
        nextUsername.isNotEmpty && nextUsername != currentUsername;

    if (usernameChanged && session.usernameCooldownLeft != null) {
      final wait = formatUsernameCooldown(session.usernameCooldownLeft!);
      toast(
        context,
        tr(
          'Username hanya bisa diubah lagi dalam $wait.',
          'Username can only be changed again in $wait.',
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      if (usernameChanged && u != null) {
        final taken = await _isUsernameUsedByMember(scope, u.id, nextUsername);
        if (!mounted) return;
        if (taken) {
          setState(() => _saving = false);
          toast(
            context,
            tr(
              'Username @$nextUsername sudah dipakai pengguna lain.',
              'Username @$nextUsername is already taken.',
            ),
          );
          return;
        }
      }
      await session.completeProfile(
        displayName: _name.text,
        username: usernameChanged || currentUsername.isEmpty
            ? nextUsername
            : currentUsername,
      );
      scope.home.refresh().ignore();
      if (mounted) toast(context, tr('Profil diperbarui.', 'Profile updated.'));
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _toggleGoogle() async {
    final api = AppScope.of(context).session.api;
    final connected = _googleStatus?.connected == true;
    setState(() => _googleBusy = true);
    try {
      if (connected) {
        await api.disconnectGoogle();
      } else {
        await connectGoogle(context);
      }
      await _loadGoogle();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
    if (mounted) setState(() => _googleBusy = false);
  }

  Future<void> _signOut() async {
    final scope = AppScope.of(context);
    if (scope.voice.inCall) {
      await scope.voice.leave();
    }
    try {
      final endpoint = await unsubscribeWebPush();
      final p = await SharedPreferences.getInstance();
      final saved = (endpoint ?? p.getString(_kPushEndpoint) ?? '').trim();
      if (saved.isNotEmpty && !demoMode) {
        await scope.session.api.unsubscribePush(saved);
      }
      await p.remove(_kPushEndpoint);
      await p.remove(_kPushLocalOnly);
    } catch (_) {
      // Tetap lanjutkan proses logout walau cleanup push gagal.
    }
    scope.home.clear();
    scope.mentions.clear();
    scope.onlinePresence.clear();
    scope.voicePresence.clear();
    await scope.session.signOut();
  }

  Future<void> _deleteAccount() async {
    final scope = AppScope.of(context);
    final email = (scope.session.user?.email ?? '').trim();
    final requireEmail =
        email.isNotEmpty && !email.endsWith('@$usernameDomain');
    final typed = TextEditingController();
    final confirmKeyword = tr('HAPUS', 'DELETE');
    bool matches(String raw) {
      if (requireEmail) {
        return raw.trim().toLowerCase() == email.toLowerCase();
      }
      final v = raw.trim().toUpperCase();
      return v == 'DELETE' || v == 'HAPUS';
    }

    final ok = await showCooraDialog<bool>(
      context,
      title: tr('Hapus akun permanen?', 'Delete account permanently?'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                'Akun, sesi login, dan tautan Google Workspace milikmu akan dihapus permanen. Jika kamu menjadi Owner suatu workspace, pastikan kepemilikan sudah dipindahkan atau workspace sudah dihapus lebih dulu.',
                'Your account, login session, and Google Workspace connection will be permanently deleted. If you own any workspaces, transfer ownership or delete them first.',
              ),
              style: T.body,
            ),
            const SizedBox(height: S.s4),
            FieldLabel(
              requireEmail
                  ? tr(
                      'Ketik "$email" untuk konfirmasi',
                      'Type "$email" to confirm',
                    )
                  : tr(
                      'Ketik "HAPUS" untuk konfirmasi',
                      'Type "$confirmKeyword" to confirm',
                    ),
            ),
            TextField(
              controller: typed,
              style: T.body,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => set(() {}),
            ),
            if (matches(typed.text)) ...[
              const SizedBox(height: S.s2),
              Text(
                tr(
                  'Konfirmasi cocok. Tombol hapus sekarang aktif.',
                  'Confirmation matches. Delete button is now enabled.',
                ),
                style: T.smallStrong.copyWith(color: C.success),
              ),
            ],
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
                  tr('Hapus permanen', 'Delete permanently'),
                  kind: BtnKind.danger,
                  onPressed: matches(typed.text)
                      ? () => Navigator.of(ctx).pop(true)
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 300), typed.dispose);
    if (ok != true || !mounted) return;
    try {
      try {
        final endpoint = await unsubscribeWebPush();
        final p = await SharedPreferences.getInstance();
        final saved = (endpoint ?? p.getString(_kPushEndpoint) ?? '').trim();
        if (saved.isNotEmpty && !demoMode) {
          await scope.session.api.unsubscribePush(saved);
        }
      } catch (_) {}
      if (scope.voice.inCall) {
        await scope.voice.leave();
      }
      await scope.session.deleteAccount(confirmEmail: email);
      scope.home.clear();
      scope.mentions.clear();
      scope.onlinePresence.clear();
      scope.voicePresence.clear();
      if (mounted) {
        toast(context, tr('Akun berhasil dihapus.', 'Account deleted.'));
        context.go('/login');
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.status == 404 || e.status == 405) {
        toast(
          context,
          tr(
            'Hapus akun belum aktif di server backend (DELETE /api/v1/auth/me belum tersedia).',
            'Account deletion is not active on the backend server yet (DELETE /api/v1/auth/me unavailable).',
          ),
        );
      } else {
        toast(context, errorText(e));
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Widget _switch({
    required String title,
    required String body,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => SwitchListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: S.s4 + 4),
    title: Text(title, style: T.bodyStrong),
    subtitle: Text(body, style: T.small),
    value: value,
    onChanged: onChanged,
  );

  Widget _info(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(width: 120, child: Text(label, style: T.small)),
        Expanded(
          child: Text(
            value,
            style: T.bodyStrong,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final u = session.user;
        final handle = u?.handle ?? accountHandle(u?.email ?? '');
        final cooldown = session.usernameCooldownLeft;
        final usernameLocked = cooldown != null;
        final nextChangeAt = session.usernameChangedAt?.add(kUsernameCooldown);
        return SingleChildScrollView(
          padding: pagePadding(context),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(tr('Pengaturan', 'Settings'), style: T.title),
                  ),
                  const SizedBox(height: S.s2),
                  Text(
                    tr(
                      'Atur profil, tampilan, dan pemberitahuan untuk akunmu.',
                      'Manage your profile, appearance, and notifications.',
                    ),
                    style: T.body.copyWith(color: C.textSecondary, fontSize: 16),
                  ),
                  const SizedBox(height: S.s5),
                  SectionCard(
                    title: tr('Profil', 'Profile'),
                    child: Padding(
                      padding: const EdgeInsets.all(S.s4 + 4),
                      child: Form(
                        key: _form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Avatar(
                                  u?.displayName ?? '',
                                  size: 56,
                                  url: u?.avatarUrl,
                                  online: session.isSignedIn,
                                ),
                                const SizedBox(width: S.s3),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        u?.displayName ?? '',
                                        style: T.section,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Wrap(
                                        spacing: S.s2,
                                        runSpacing: 2,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(handle, style: T.small),
                                          OnlineStatusText(
                                            online: session.isSignedIn,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: S.s2),
                                      Wrap(
                                        spacing: S.s2,
                                        runSpacing: S.s2,
                                        children: [
                                          Btn(
                                            (u?.avatarUrl.trim().isNotEmpty ??
                                                    false)
                                                ? tr(
                                                    'Ganti foto',
                                                    'Change photo',
                                                  )
                                                : tr(
                                                    'Upload foto',
                                                    'Upload photo',
                                                  ),
                                            icon: Icons.photo_camera_outlined,
                                            busy: _photoBusy,
                                            onPressed:
                                                _photoBusy ? null : _pickPhoto,
                                          ),
                                          Btn(
                                            tr('Hapus foto', 'Remove photo'),
                                            kind: BtnKind.danger,
                                            icon: Icons.delete_outline,
                                            onPressed: (!_photoBusy &&
                                                    (u?.avatarUrl
                                                            .trim()
                                                            .isNotEmpty ??
                                                        false))
                                                ? _removePhoto
                                                : null,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: S.s4),
                            FieldLabel(tr('Nama tampilan', 'Display name')),
                            TextFormField(
                              controller: _name,
                              style: T.body,
                              maxLength: 60,
                              decoration: const InputDecoration(counterText: ''),
                              validator: (v) => (v ?? '').trim().isEmpty
                                  ? tr('Nama wajib diisi.', 'Name is required.')
                                  : null,
                            ),
                            const SizedBox(height: S.s4),
                            const FieldLabel('Username'),
                            TextFormField(
                              controller: _username,
                              enabled: !usernameLocked,
                              style: T.body,
                              autocorrect: false,
                              enableSuggestions: false,
                              maxLength: 20,
                              decoration: InputDecoration(
                                prefixText: '@',
                                hintText: tr('contoh: anggra.k', 'e.g. anggra.k'),
                                counterText: '',
                              ),
                              validator: validateUsername,
                            ),
                            const SizedBox(height: S.s2),
                            Text(
                              usernameLocked
                                  ? tr(
                                      'Username terkunci (${formatUsernameCooldown(cooldown)} lagi${nextChangeAt != null ? ', bisa diubah ${longDate(nextChangeAt)}' : ''}). Nama tampilan tetap bisa diubah.',
                                      'Username locked (${formatUsernameCooldown(cooldown)} remaining${nextChangeAt != null ? ', available ${longDate(nextChangeAt)}' : ''}). Display name can still be edited.',
                                    )
                                  : tr(
                                      'Username unik per pengguna dan hanya bisa diubah 7 hari sekali.',
                                      'Usernames are unique and can be changed once every 7 days.',
                                    ),
                              style: T.small,
                            ),
                            const SizedBox(height: S.s3),
                            _info(
                              tr('Zona waktu', 'Time zone'),
                              DateTime.now().timeZoneName,
                            ),
                            const SizedBox(height: S.s3),
                            ListenableBuilder(
                              listenable: Listenable.merge([_name, _username]),
                              builder: (context, _) => Align(
                                alignment: Alignment.centerRight,
                                child: Btn(
                                  tr('Simpan perubahan', 'Save changes'),
                                  kind: BtnKind.primary,
                                  busy: _saving,
                                  onPressed: _profileChanged ? _save : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              const SizedBox(height: S.s4),
              SectionCard(
                title: tr('Tampilan', 'Appearance'),
                child: Column(
                  children: [
                    ValueListenableBuilder(
                      valueListenable: Prefs.reduceMotion,
                      builder: (context, v, _) => _switch(
                        title: tr('Kurangi animasi', 'Reduce motion'),
                        body: tr(
                          'Matikan gerakan transisi dan efek masuk di seluruh aplikasi.',
                          'Turn off transition animations and entrance effects across the app.',
                        ),
                        value: v,
                        onChanged: Prefs.setReduceMotion,
                      ),
                    ),
                    const Divider(height: 1),
                    ValueListenableBuilder(
                      valueListenable: Prefs.darkMode,
                      builder: (context, v, _) => _switch(
                        title: tr('Mode gelap', 'Dark mode'),
                        body: tr(
                          'Gunakan tampilan gelap untuk seluruh ruang kerja.',
                          'Use dark appearance across the entire workspace.',
                        ),
                        value: v,
                        onChanged: Prefs.setDarkMode,
                      ),
                    ),
                    const Divider(height: 1),
                    ValueListenableBuilder<String>(
                      valueListenable: Prefs.language,
                      builder: (context, lang, _) => Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: S.s4 + 4,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('Bahasa', 'Language'),
                                    style: T.bodyStrong,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    tr(
                                      'Pilih bahasa antarmuka aplikasi.',
                                      'Choose the app interface language.',
                                    ),
                                    style: T.small,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: S.s3),
                            Wrap(
                              spacing: S.s2,
                              runSpacing: S.s2,
                              children: [
                                ChoicePill(
                                  label: 'English',
                                  selected: lang == 'en',
                                  onTap: () => Prefs.setLanguage('en'),
                                ),
                                ChoicePill(
                                  label: 'Bahasa Indonesia',
                                  selected: lang == 'id',
                                  onTap: () => Prefs.setLanguage('id'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: S.s4),
              SectionCard(
                title: tr('Notifikasi', 'Notifications'),
                child: Column(
                  children: [
                    _switch(
                      title: tr('Pengingat tenggat', 'Deadline reminders'),
                      body: tr(
                        'Untuk tugas yang kamu pegang, sebelum jatuh tempo.',
                        'For tasks assigned to you, before the deadline.',
                      ),
                      value: _notifDeadline,
                      onChanged: (v) {
                        setState(() => _notifDeadline = v);
                        _setPref(_kNotifDeadline, v);
                      },
                    ),
                    const Divider(height: 1),
                    _switch(
                      title: tr('Progress dan masalah', 'Progress and problems'),
                      body: tr(
                        'Saat anggota menandai masalah di tugas yang kamu koordinasi.',
                        'When a member flags a problem in a task you coordinate.',
                      ),
                      value: _notifBlocker,
                      onChanged: (v) {
                        setState(() => _notifBlocker = v);
                        _setPref(_kNotifBlocker, v);
                      },
                    ),
                    const Divider(height: 1),
                    ValueListenableBuilder<bool>(
                      valueListenable: Prefs.notifChat,
                      builder: (context, notifChat, _) => _switch(
                        title: tr('Pesan chat baru', 'New chat messages'),
                        body: tr(
                          'Tampilkan notifikasi saat ada pesan baru di chat lain.',
                          'Show alerts when new messages arrive in another chat.',
                        ),
                        value: notifChat,
                        onChanged: Prefs.setNotifChat,
                      ),
                    ),
                    const Divider(height: 1),
                    ValueListenableBuilder<bool>(
                      valueListenable: Prefs.notifSound,
                      builder: (context, notifSound, _) => Column(
                        children: [
                          _switch(
                            title: tr('Suara notifikasi', 'Notification sound'),
                            body: tr(
                              'Putar bunyi ringan saat notifikasi baru masuk.',
                              'Play a short chime when a new notification arrives.',
                            ),
                            value: notifSound,
                            onChanged: (v) {
                              Prefs.setNotifSound(v);
                              if (v) playNotificationSound(force: true);
                            },
                          ),
                          if (notifSound)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                S.s4 + 4,
                                0,
                                S.s4 + 4,
                                S.s3,
                              ),
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Btn(
                                  tr('Tes suara', 'Test sound'),
                                  icon: Icons.volume_up_outlined,
                                  onPressed: () =>
                                      playNotificationSound(force: true),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: S.s4 + 4,
                      ),
                      title: Text(
                        tr('Notifikasi taskbar OS (Web Push)', 'OS taskbar notifications (Web Push)'),
                        style: T.bodyStrong,
                      ),
                      subtitle: Text(
                        !_pushSupported && !demoMode
                            ? tr(
                                'Belum didukung oleh browser atau mode non-HTTPS ini.',
                                'Not supported in this browser or non-HTTPS context.',
                              )
                            : (_pushPermission == 'denied'
                                  ? tr(
                                      'Izin notifikasi diblokir di pengaturan browser.',
                                      'Notification permission is blocked in browser settings.',
                                    )
                                  : (_pushLocalOnly
                                        ? tr(
                                            'Notifikasi OS aktif saat tab Coora terbuka (layanan push latar belakang browser tidak tersedia).',
                                            'OS notifications active while Coora is open (background push service unavailable in this browser).',
                                          )
                                        : tr(
                                            'Terima notifikasi chat, tugas, dan rapat langsung di taskbar saat tab Coora di latar belakang.',
                                            'Receive chat, task, and schedule alerts directly on your OS taskbar when Coora is in the background.',
                                          ))),
                        style: T.small,
                      ),
                      value: _pushEnabled,
                      onChanged: (_pushBusy || (!_pushSupported && !demoMode))
                          ? null
                          : _togglePush,
                    ),
                    if (_pushEnabled && !demoMode) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          S.s4 + 4,
                          0,
                          S.s4 + 4,
                          S.s3,
                        ),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Btn(
                            tr('Kirim notifikasi uji', 'Send test notification'),
                            icon: Icons.notifications_active_outlined,
                            busy: _pushTestBusy,
                            onPressed: _pushTestBusy ? null : _sendTestPush,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!demoMode) ...[
                const SizedBox(height: S.s4),
                Builder(
                  builder: (context) {
                    final st = _googleStatus;
                    final connected = st?.connected == true;
                    final userEmail = u?.email.trim() ?? '';
                    final fallbackEmail =
                        (userEmail.isNotEmpty &&
                            !userEmail.endsWith('@$usernameDomain'))
                        ? userEmail
                        : '';
                    final connectedEmail = (st?.googleEmail ?? '').isNotEmpty
                        ? st!.googleEmail
                        : fallbackEmail;
                    return SectionCard(
                      title: 'Google Workspace',
                      child: Padding(
                        padding: const EdgeInsets.all(S.s4 + 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (st == null)
                                    Text(
                                      tr(
                                        'Memeriksa koneksi...',
                                        'Checking connection...',
                                      ),
                                      style: T.body.copyWith(
                                        color: C.textSecondary,
                                      ),
                                    )
                                  else if (connected) ...[
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: C.success,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            tr(
                                              'Terhubung untuk file kelompok.',
                                              'Connected for group files.',
                                            ),
                                            style: T.bodyStrong,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (connectedEmail.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        tr(
                                          'Akun terhubung: $connectedEmail',
                                          'Connected account: $connectedEmail',
                                        ),
                                        style: T.small.copyWith(
                                          color: C.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ] else
                                    Text(
                                      tr(
                                        'Opsional, untuk Google Docs, Sheets, Slides, Forms, dan Keep.',
                                        'Optional, for Google Docs, Sheets, Slides, Forms, and Keep.',
                                      ),
                                      style: T.body.copyWith(
                                        color: C.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: S.s3),
                            Btn(
                              connected
                                  ? tr('Putuskan', 'Disconnect')
                                  : tr('Hubungkan', 'Connect'),
                              kind: connected
                                  ? BtnKind.danger
                                  : BtnKind.secondary,
                              busy: _googleBusy,
                              onPressed: st == null ? null : _toggleGoogle,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
              if (demoMode) ...[
                const SizedBox(height: S.s4),
                SectionCard(
                  title: tr('Mode uji lokal', 'Local demo mode'),
                  child: Padding(
                    padding: const EdgeInsets.all(S.s4 + 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(
                            'Coba tampilan saat data masih kosong, atau kembalikan data contoh.',
                            'Try the empty state view or restore sample data.',
                          ),
                          style: T.body.copyWith(color: C.textSecondary),
                        ),
                        const SizedBox(height: S.s3),
                        Wrap(
                          spacing: S.s2,
                          runSpacing: S.s2,
                          children: [
                            Btn(
                              tr('Kosongkan data uji', 'Clear demo data'),
                              onPressed: () => _resetDemo(empty: true),
                            ),
                            Btn(
                              tr('Reset ke data contoh', 'Reset to sample data'),
                              onPressed: () => _resetDemo(empty: false),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: S.s4),
              SectionCard(
                title: tr('Akun', 'Account'),
                child: Padding(
                  padding: const EdgeInsets.all(S.s4 + 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(
                            'Keluar dari Coora di perangkat ini. Data workspace tetap tersimpan.',
                            'Sign out of Coora on this device. Workspace data remains saved.',
                          ),
                          style: T.body.copyWith(color: C.textSecondary),
                        ),
                      ),
                      const SizedBox(width: S.s3),
                      Btn(
                        tr('Keluar', 'Sign out'),
                        kind: BtnKind.danger,
                        icon: Icons.logout,
                        onPressed: _signOut,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: S.s4),
              Panel(
                color: C.dangerBg,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Hapus akun', 'Delete account'), style: T.heading),
                    const SizedBox(height: S.s2),
                    Text(
                      tr(
                        'Hapus akun Coora beserta preferensi lokalmu secara permanen. Pindahkan peran Owner atau hapus workspace yang kamu buat sebelum menghapus akun.',
                        'Permanently delete your Coora account and local preferences. Transfer ownership or delete workspaces you own first.',
                      ),
                      style: T.body.copyWith(color: C.textSecondary),
                    ),
                    const SizedBox(height: S.s3),
                    Btn(
                      tr('Hapus akun', 'Delete account'),
                      kind: BtnKind.danger,
                      icon: Icons.delete_outline,
                      onPressed: _deleteAccount,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
      },
    );
  }
}
