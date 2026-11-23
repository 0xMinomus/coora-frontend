import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'demo_api.dart';
import 'models.dart';
import 'page_cache.dart';

const demoMode = bool.fromEnvironment('COORA_DEMO');

/// Sesi login, satu-satunya pemilik token.
class Session extends ChangeNotifier {
  Session(this._prefs) {
    api = demoMode
        ? DemoApi(_prefs)
        : HttpApi(token: () => _access, onRefresh: _refresh);
  }

  static const _kAccess = 'coora.access';
  static const _kRefresh = 'coora.refresh';
  static const _kUser = 'coora.user';
  static const _kInvite = 'coora.pending_invite';

  final SharedPreferences _prefs;
  late final CooraApi api;

  String? _access;
  String? _refreshToken;
  User? user;
  bool expired = false;
  Future<String?>? _refreshing;

  bool get isSignedIn => user != null;

  String? get pendingInvite => _prefs.getString(_kInvite);
  Future<void> setPendingInvite(String? token) async {
    if (token == null) {
      await _prefs.remove(_kInvite);
    } else {
      await _prefs.setString(_kInvite, token);
    }
  }

  static Future<Session> load() async {
    final s = Session(await SharedPreferences.getInstance());
    s._access = s._prefs.getString(_kAccess);
    s._refreshToken = s._prefs.getString(_kRefresh);
    final raw = s._prefs.getString(_kUser);
    if (raw != null && s._access != null) {
      s.user = User.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    }
    return s;
  }

  String? get accessToken => _access;

  /// Backend mengenal akun lewat email, jadi username dipetakan ke alamat
  /// di domain `.invalid` (RFC 2606) yang tidak pernah menerima surat.
  static String emailFor(String username) =>
      '${username.trim().toLowerCase()}@$usernameDomain';

  Future<void> signIn(String username, String password) async =>
      _store(await api.login(emailFor(username), password));

  Future<void> signUp(String username, String password, String name) async =>
      _store(await api.register(emailFor(username), password, name));

  Future<void> rename(String name) async {
    final u = await api.updateMe(displayName: name);
    user = u;
    await _prefs.setString(_kUser, jsonEncode(u.toJson()));
    notifyListeners();
  }

  Future<void> _store(AuthResult r) async {
    _access = r.accessToken;
    _refreshToken = r.refreshToken;
    user = r.user;
    expired = false;
    await _prefs.setString(_kAccess, r.accessToken);
    await _prefs.setString(_kRefresh, r.refreshToken);
    await _prefs.setString(_kUser, jsonEncode(r.user.toJson()));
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

  Future<void> _clear({bool expired = false}) async {
    _access = null;
    _refreshToken = null;
    user = null;
    this.expired = expired;
    pageCache.clear();
    await _prefs.remove(_kAccess);
    await _prefs.remove(_kRefresh);
    await _prefs.remove(_kUser);
    notifyListeners();
  }
}
