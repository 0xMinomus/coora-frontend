import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'demo_api.dart';
import 'i18n.dart';
import 'models.dart';
import 'page_cache.dart';
import 'web_media.dart';

const compileTimeDemoMode = bool.fromEnvironment('COORA_DEMO');
bool _runtimeDemoMode = false;

/// Aktif bila aplikasi dibangun dengan `COORA_DEMO=true` atau pengguna masuk
/// lewat jalur interaktif "Continue as Demo" di browser.
bool get demoMode => compileTimeDemoMode || _runtimeDemoMode;

/// Sesi login, satu-satunya pemilik token.
class Session extends ChangeNotifier {
  Session(this._prefs, {CooraApi? api}) : _overrideApi = api {
    _liveApi = HttpApi(token: () => _access, onRefresh: _refresh);
  }

  static const _kAccess = 'coora.access';
  static const _kRefresh = 'coora.refresh';
  static const _kUser = 'coora.user';
  static const _kDemoActive = 'coora.demo_active';
  static const _kInvite = 'coora.pending_invite';
  static const _kUsernamePrefix = 'coora.username.';
  static const _kAvatarPrefix = 'coora.avatar.';
  static const _kAvatarRemovedPrefix = 'coora.avatar_removed.';
  static const _kUsernameChangedPrefix = 'coora.username_changed_at.';
  static const _kProfileDonePrefix = 'coora.profile_done.';
  static const _kNeedsProfilePrefix = 'coora.needs_profile.';

  /// Akun ini sudah melewati langkah profil di browser ini. Kunci baru
  /// (bukan `profile_done`) supaya penanda dari alur lama yang hanya
  /// menyimpan username di browser tidak ikut melewatkan langkahnya.
  static const _kProfileConfirmedPrefix = 'coora.profile_confirmed.';

  final SharedPreferences _prefs;
  final CooraApi? _overrideApi;
  late final CooraApi _liveApi;
  DemoApi? _demoApi;

  bool get isDemo => _overrideApi is DemoApi || demoMode;

  CooraApi get api =>
      _overrideApi ?? (demoMode ? (_demoApi ??= DemoApi(_prefs)) : _liveApi);

  String? _access;
  String? _refreshToken;
  User? user;
  bool expired = false;
  Future<String?>? _refreshing;

  bool get isSignedIn => user != null;

  /// Per akun (permintaan Anggra 26 Nov 2026). Sejak backend 4ee4e13 setiap
  /// akun mendapat username otomatis dari email, dengan
  /// `username_changed_at` kosong; kolom itu baru terisi saat pemilik akun
  /// memilih username sendiri. Jadi langkah profil muncul selama username
  /// belum pernah dipilih. Bila pemilik menyimpan username otomatis apa
  /// adanya, backend tidak mengisi `username_changed_at`, sehingga penanda
  /// lokal [_kProfileConfirmedPrefix] mencegah langkah ini berulang.
  bool get needsProfileSetup {
    final u = user;
    if (u == null || demoMode) return false;
    if (u.username.trim().isEmpty) return true;
    if (u.usernameChangedAt != null) return false;
    return !(_prefs.getBool('$_kProfileConfirmedPrefix${u.id}') ?? false);
  }

  String? get pendingInvite => _prefs.getString(_kInvite);
  Future<void> setPendingInvite(String? token) async {
    if (token == null) {
      await _prefs.remove(_kInvite);
    } else {
      await _prefs.setString(_kInvite, token);
    }
  }

  static bool _isHttpUrl(String v) =>
      v.startsWith('https://') || v.startsWith('http://');

  DateTime? get usernameChangedAt {
    final u = user;
    if (u == null) return null;
    if (u.usernameChangedAt != null) return u.usernameChangedAt;
    final raw = _prefs.getString('$_kUsernameChangedPrefix${u.id}');
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  Duration? get usernameCooldownLeft =>
      usernameCooldownRemaining(usernameChangedAt);

  User _hydrate(User u) {
    var out = u;
    if (out.username.trim().isEmpty) {
      final saved = _prefs.getString('$_kUsernamePrefix${out.id}') ?? '';
      if (saved.trim().isNotEmpty) {
        out = out.copyWith(username: saved.trim());
      }
    }
    final removedAvatar =
        _prefs.getBool('$_kAvatarRemovedPrefix${out.id}') ?? false;
    if (removedAvatar) {
      out = out.copyWith(avatarUrl: '');
    } else {
      final savedAvatar = _prefs.getString('$_kAvatarPrefix${out.id}') ?? '';
      if (savedAvatar.trim().isNotEmpty) {
        out = out.copyWith(avatarUrl: savedAvatar.trim());
      }
    }
    // Waktu ganti username lokal hanya untuk akun yang username-nya belum
    // dari backend; kalau backend sudah mengirim username, `null` dari
    // backend berarti username masih otomatis dan tidak boleh ditimpa.
    if (out.usernameChangedAt == null && u.username.trim().isEmpty) {
      final rawChanged =
          _prefs.getString('$_kUsernameChangedPrefix${out.id}') ?? '';
      final parsed = rawChanged.isEmpty ? null : DateTime.tryParse(rawChanged);
      if (parsed != null) {
        out = out.copyWith(usernameChangedAt: parsed.toLocal());
      }
    }
    return out;
  }

  static Future<Session> load({CooraApi? api}) async {
    final prefs = await SharedPreferences.getInstance();
    if (api == null) {
      _runtimeDemoMode = prefs.getBool(_kDemoActive) ?? false;
    } else {
      _runtimeDemoMode = false;
    }
    final s = Session(prefs, api: api);
    s._access = s._prefs.getString(_kAccess);
    s._refreshToken = s._prefs.getString(_kRefresh);
    if (!demoMode &&
        (s._access == 'demo-access' || s._refreshToken == 'demo-refresh')) {
      await s._prefs.remove(_kAccess);
      await s._prefs.remove(_kRefresh);
      await s._prefs.remove(_kUser);
      s._access = null;
      s._refreshToken = null;
      return s;
    }
    final raw = s._prefs.getString(_kUser);
    if (raw != null && s._access != null) {
      try {
        s.user = s._hydrate(
          User.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map)),
        );
      } on Object {
        await s._prefs.remove(_kAccess);
        await s._prefs.remove(_kRefresh);
        await s._prefs.remove(_kUser);
        s._access = null;
        s._refreshToken = null;
      }
    }
    setAuthCookie(s.isSignedIn);
    return s;
  }

  Future<void> refreshProfile() async {
    if (!isSignedIn || demoMode) return;
    try {
      final fresh = _hydrate(await api.me());
      if (!isSignedIn) return;
      user = fresh;
      await _prefs.setString(_kUser, jsonEncode(fresh.toJson()));
      notifyListeners();
    } on Object {
      // Tetap gunakan profil cache bila sedang offline; error 401 ditangani HttpApi.
    }
  }

  String? get accessToken => _access;

  /// Backend mengenal akun lewat email, jadi username dipetakan ke alamat
  /// di domain `.invalid` (RFC 2606) yang tidak pernah menerima surat.
  static String emailFor(String username) =>
      '${username.trim().toLowerCase()}@$usernameDomain';

  Future<void> signInWithCode(String code, {String? codeVerifier}) async =>
      _store(await api.exchange(code, codeVerifier: codeVerifier));

  /// Masuk ke mode demo frontend penuh dengan data workspace contoh lokal.
  Future<void> enterDemo() async {
    _runtimeDemoMode = true;
    await _prefs.setBool(_kDemoActive, true);
    pageCache.clear();
    _demoApi ??= DemoApi(_prefs);
    await _store(await api.exchange('demo'));
  }

  Future<void> signIn(String username, String password) async =>
      _store(await api.login(emailFor(username), password));

  Future<void> signUp(String username, String password, String name) async =>
      _store(await api.register(emailFor(username), password, name));

  Future<void> rename(String name) async {
    final u = _hydrate(await api.updateMe(displayName: name));
    user = u;
    pageCache.clear();
    await _prefs.setString(_kUser, jsonEncode(u.toJson()));
    notifyListeners();
  }

  /// Memperbarui foto profil user; mengembalikan `true` bila tersimpan di server,
  /// atau `false` bila disimpan lokal karena server hanya menerima URL `http(s)`.
  Future<bool> updateAvatar(String avatarUrl) async {
    final uid = user?.id;
    final clean = avatarUrl.trim();
    final currentName = user?.displayName;
    final safeName = (currentName != null && currentName.trim().isNotEmpty)
        ? currentName
        : null;

    if (clean.isEmpty) {
      if (uid != null) {
        await _prefs.remove('$_kAvatarPrefix$uid');
        await _prefs.setBool('$_kAvatarRemovedPrefix$uid', true);
      }
      var synced = true;
      try {
        final u = await api.updateMe(displayName: safeName, avatarUrl: '');
        user = _hydrate(u.copyWith(avatarUrl: ''));
      } on ApiError catch (e) {
        if (e.status != 400 || user == null) rethrow;
        synced = false;
        user = user!.copyWith(avatarUrl: '');
      }
      if (user != null) {
        await _prefs.setString(_kUser, jsonEncode(user!.toJson()));
      }
      pageCache.clear();
      notifyListeners();
      return synced;
    }

    if (uid != null) {
      await _prefs.remove('$_kAvatarRemovedPrefix$uid');
    }

    if (_isHttpUrl(clean)) {
      final u = await api.updateMe(displayName: safeName, avatarUrl: clean);
      if (uid != null) await _prefs.remove('$_kAvatarPrefix$uid');
      user = _hydrate(
        u.avatarUrl.trim().isEmpty ? u.copyWith(avatarUrl: clean) : u,
      );
      await _prefs.setString(_kUser, jsonEncode(user!.toJson()));
      pageCache.clear();
      notifyListeners();
      return true;
    }

    try {
      final u = await api.updateMe(displayName: safeName, avatarUrl: clean);
      if (uid != null) await _prefs.remove('$_kAvatarPrefix$uid');
      user = _hydrate(
        u.avatarUrl.trim().isEmpty ? u.copyWith(avatarUrl: clean) : u,
      );
      await _prefs.setString(_kUser, jsonEncode(user!.toJson()));
      pageCache.clear();
      notifyListeners();
      return true;
    } on ApiError catch (e) {
      if (e.status != 400 || uid == null || user == null) rethrow;
      await _prefs.setString('$_kAvatarPrefix$uid', clean);
      user = user!.copyWith(avatarUrl: clean);
      await _prefs.setString(_kUser, jsonEncode(user!.toJson()));
      pageCache.clear();
      notifyListeners();
      return false;
    }
  }

  Future<void> completeProfile({
    required String displayName,
    required String username,
  }) async {
    final cleanName = displayName.trim();
    final cleanUsername = username.trim().toLowerCase();
    final currentUsername = user?.username.trim().toLowerCase() ?? '';
    if (cleanUsername != currentUsername && currentUsername.isNotEmpty) {
      final rem = usernameCooldownLeft;
      if (rem != null) {
        final wait = formatUsernameCooldown(rem);
        throw ApiError(
          429,
          'username_cooldown',
          tr(
            'Username hanya bisa diubah 7 hari sekali. Coba lagi dalam $wait.',
            'Username can only be changed once every 7 days. Try again in $wait.',
          ),
        );
      }
    }
    final updated = await api.updateMe(
      displayName: cleanName,
      username: cleanUsername,
    );
    final finalUsername = updated.username.trim().isNotEmpty
        ? updated.username.trim().toLowerCase()
        : cleanUsername;
    final changedUsername =
        finalUsername.isNotEmpty && finalUsername != currentUsername;
    final nextChangedAt = updated.usernameChangedAt ??
        (changedUsername ? DateTime.now().toUtc() : usernameChangedAt);
    if (changedUsername && nextChangedAt != null) {
      await _prefs.setString(
        '$_kUsernameChangedPrefix${updated.id}',
        nextChangedAt.toUtc().toIso8601String(),
      );
    }
    final merged = _hydrate(
      updated.copyWith(
        displayName: updated.displayName.trim().isNotEmpty
            ? updated.displayName
            : cleanName,
        username: finalUsername,
        usernameChangedAt: nextChangedAt,
      ),
    );
    await _prefs.setString('$_kUsernamePrefix${merged.id}', finalUsername);
    await _prefs.setBool('$_kProfileDonePrefix${merged.id}', true);
    await _prefs.setBool('$_kProfileConfirmedPrefix${merged.id}', true);
    await _prefs.remove('$_kNeedsProfilePrefix${merged.id}');
    user = merged;
    pageCache.clear();
    await _prefs.setString(_kUser, jsonEncode(merged.toJson()));
    notifyListeners();
  }

  Future<void> _store(AuthResult r) async {
    final hydrated = _hydrate(r.user);
    _access = r.accessToken;
    _refreshToken = r.refreshToken;
    user = hydrated;
    expired = false;
    setAuthCookie(true);
    await _prefs.setString(_kAccess, r.accessToken);
    await _prefs.setString(_kRefresh, r.refreshToken);
    await _prefs.setString(_kUser, jsonEncode(hydrated.toJson()));
    notifyListeners();
  }

  // Refresh token sekali pakai: permintaan paralel harus berbagi satu rotasi.
  Future<String?> _refresh() => _refreshing ??= _rotate().whenComplete(() {
    _refreshing = null;
  });

  Future<String?> _rotate() async {
    final t = _refreshToken;
    if (t == null) {
      await _clear(expired: true);
      return null;
    }
    try {
      await _store(await api.refresh(t));
      return _access;
    } on ApiError catch (e) {
      if (!e.isOffline) await _clear(expired: true);
      return null;
    }
  }

  Future<void> signOut() async {
    final t = _refreshToken;
    if (t != null) {
      try {
        await api.logout(t);
      } on ApiError {
        // Sesi lokal tetap dihapus walau server tak terjangkau.
      }
    }
    await _clear();
  }

  Future<void> deleteAccount({String? confirmEmail}) async {
    final email = (confirmEmail ?? user?.email ?? '').trim();
    await api.deleteAccount(confirmEmail: email.isEmpty ? null : email);
    final keys = _prefs.getKeys().where((k) => k.startsWith('coora.')).toList();
    for (final k in keys) {
      await _prefs.remove(k);
    }
    await _clear();
  }

  Future<void> _clear({bool expired = false}) async {
    final uid = user?.id;
    _access = null;
    _refreshToken = null;
    user = null;
    this.expired = expired;
    _runtimeDemoMode = false;
    _demoApi = null;
    setAuthCookie(false);
    pageCache.clear();
    if (uid != null) await _prefs.remove('$_kNeedsProfilePrefix$uid');
    await _prefs.remove(_kDemoActive);
    await _prefs.remove(_kInvite);
    await _prefs.remove(_kAccess);
    await _prefs.remove(_kRefresh);
    await _prefs.remove(_kUser);
    notifyListeners();
  }
}
