import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'web_push_types.dart';

bool isWebPushSupported() {
  try {
    if (!web.window.isSecureContext) return false;
    final hasSw = web.window.navigator.has('serviceWorker');
    final hasPush = web.window.has('PushManager');
    final hasNotif = web.window.has('Notification');
    return hasSw && hasPush && hasNotif;
  } catch (_) {
    return false;
  }
}

String webPushPermissionState() {
  try {
    if (!web.window.isSecureContext || !web.window.has('Notification')) {
      return 'unsupported';
    }
    final notif = web.window.getProperty<JSObject?>('Notification'.toJS);
    final raw = notif?.getProperty<JSAny?>('permission'.toJS)?.dartify();
    return raw is String && raw.isNotEmpty ? raw : 'default';
  } catch (_) {
    return 'unsupported';
  }
}

Uint8List _decodeBase64Url(String input) {
  var normalized = input
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('-', '+')
      .replaceAll('_', '/');
  while (normalized.length % 4 != 0) {
    normalized += '=';
  }
  return base64Decode(normalized);
}

class _JsPushError implements Exception {
  const _JsPushError({required this.name, required this.message});
  final String name;
  final String message;

  @override
  String toString() => name.isEmpty ? message : '$name: $message';
}

Future<JSAny?> _awaitPromiseSafe(JSPromise<JSAny?> promise) {
  final c = Completer<JSAny?>();
  final onFulfilled = ((JSAny? v) {
    if (!c.isCompleted) c.complete(v);
  }).toJS;
  final onRejected = ((JSAny? reason) {
    if (c.isCompleted) return;
    var name = '';
    var message = reason?.toString() ?? 'push_error';
    try {
      if (reason != null && reason.isA<JSObject>()) {
        final obj = reason as JSObject;
        final n = obj.getProperty<JSAny?>('name'.toJS)?.dartify();
        final m = obj.getProperty<JSAny?>('message'.toJS)?.dartify();
        if (n is String && n.isNotEmpty) name = n;
        if (m is String && m.isNotEmpty) message = m;
      }
    } catch (_) {}
    c.completeError(_JsPushError(name: name, message: message));
  }).toJS;
  (promise as JSObject).callMethod<JSAny?>(
    'then'.toJS,
    onFulfilled,
    onRejected,
  );
  return c.future;
}

PushSubscriptionData? _parseSubscription(JSObject? sub) {
  if (sub == null) return null;
  final json = sub.callMethod<JSObject?>('toJSON'.toJS);
  if (json == null) return null;
  final rawEndpoint = json.getProperty<JSAny?>('endpoint'.toJS)?.dartify();
  final keys = json.getProperty<JSObject?>('keys'.toJS);
  final rawP256dh = keys?.getProperty<JSAny?>('p256dh'.toJS)?.dartify();
  final rawAuth = keys?.getProperty<JSAny?>('auth'.toJS)?.dartify();
  final data = PushSubscriptionData(
    endpoint: rawEndpoint is String ? rawEndpoint.trim() : '',
    p256dh: rawP256dh is String ? rawP256dh.trim() : '',
    auth: rawAuth is String ? rawAuth.trim() : '',
  );
  return data.isValid ? data : null;
}

Future<JSObject?> _ensureServiceWorkerReady() async {
  if (!isWebPushSupported()) return null;
  final sw = web.window.navigator.getProperty<JSObject?>('serviceWorker'.toJS);
  if (sw == null) return null;
  final regAny = await sw
      .callMethod<JSPromise<JSAny?>>('register'.toJS, '/sw.js'.toJS)
      .toDart;
  try {
    final reg = await sw
        .getProperty<JSPromise<JSAny?>>('ready'.toJS)
        .toDart
        .timeout(const Duration(seconds: 6));
    return (reg as JSObject?) ?? (regAny as JSObject?);
  } catch (_) {
    return regAny as JSObject?;
  }
}

Future<JSObject?> _findExistingRegistration() async {
  if (!isWebPushSupported()) return null;
  final sw = web.window.navigator.getProperty<JSObject?>('serviceWorker'.toJS);
  if (sw == null) return null;
  for (final scope in <JSAny?>['/'.toJS, '/sw.js'.toJS, null]) {
    try {
      final prom = scope == null
          ? sw.callMethod<JSPromise<JSAny?>>('getRegistration'.toJS)
          : sw.callMethod<JSPromise<JSAny?>>('getRegistration'.toJS, scope);
      final reg = await prom.toDart;
      if (reg != null) return reg as JSObject?;
    } catch (_) {}
  }
  return null;
}

Future<PushSubscriptionData?> getExistingPushSubscription() async {
  if (!isWebPushSupported()) return null;
  try {
    final reg = await _findExistingRegistration();
    if (reg == null) return null;
    final pm = reg.getProperty<JSObject?>('pushManager'.toJS);
    if (pm == null) return null;
    final sub = await pm.callMethod<JSPromise<JSAny?>>('getSubscription'.toJS).toDart;
    return _parseSubscription(sub as JSObject?);
  } catch (_) {
    return null;
  }
}

Future<PushSubscriptionData> _subscribeWithReadySw(String vapidPublicKey) async {
  final JSObject? reg;
  try {
    reg = await _ensureServiceWorkerReady();
  } catch (_) {
    throw StateError('push_service_unavailable');
  }
  final pm = reg?.getProperty<JSObject?>('pushManager'.toJS);
  if (pm == null) throw StateError('push_unsupported');

  JSObject? existingObj;
  try {
    final existingAny = await pm
        .callMethod<JSPromise<JSAny?>>('getSubscription'.toJS)
        .toDart;
    existingObj = existingAny as JSObject?;
    final existing = _parseSubscription(existingObj);
    if (existing != null) return existing;
    if (existingObj != null) {
      await existingObj
          .callMethod<JSPromise<JSBoolean>>('unsubscribe'.toJS)
          .toDart;
    }
  } catch (_) {}

  final keyClean = vapidPublicKey.replaceAll(RegExp(r'\s+'), '');
  if (keyClean.isEmpty) throw StateError('push_subscribe_failed');

  Future<PushSubscriptionData> attempt(JSAny keyVal) async {
    final opts = JSObject()
      ..setProperty('userVisibleOnly'.toJS, true.toJS)
      ..setProperty('applicationServerKey'.toJS, keyVal);
    final subAny = await _awaitPromiseSafe(
      pm.callMethod<JSPromise<JSAny?>>('subscribe'.toJS, opts),
    ).timeout(const Duration(seconds: 10));
    final parsed = _parseSubscription(subAny as JSObject?);
    if (parsed == null) throw StateError('push_subscribe_failed');
    return parsed;
  }

  JSAny primaryKey;
  var triedStringKey = false;
  try {
    primaryKey = _decodeBase64Url(keyClean).toJS;
  } catch (_) {
    primaryKey = keyClean.toJS;
    triedStringKey = true;
  }

  try {
    return await attempt(primaryKey);
  } catch (err) {
    if (err is StateError) rethrow;
    if (err is TimeoutException) throw StateError('push_service_unavailable');
    final info = err is _JsPushError
        ? err
        : _JsPushError(name: '', message: err.toString());
    final lowerMsg = info.message.toLowerCase();

    // Retry once when VAPID key type rejected or stale key subscription conflicts.
    if (!triedStringKey &&
        (info.name == 'InvalidAccessError' || info.name == 'TypeError')) {
      try {
        return await attempt(keyClean.toJS);
      } catch (retryErr) {
        if (retryErr is StateError) rethrow;
        if (retryErr is TimeoutException) {
          throw StateError('push_service_unavailable');
        }
      }
    }
    if (info.name == 'InvalidStateError') {
      try {
        final curAny = await pm
            .callMethod<JSPromise<JSAny?>>('getSubscription'.toJS)
            .toDart;
        final curObj = curAny as JSObject?;
        if (curObj != null) {
          await curObj
              .callMethod<JSPromise<JSBoolean>>('unsubscribe'.toJS)
              .toDart;
          await Future<void>.delayed(const Duration(milliseconds: 100));
          return await attempt(primaryKey);
        }
      } catch (retryErr) {
        if (retryErr is StateError) rethrow;
        if (retryErr is TimeoutException) {
          throw StateError('push_service_unavailable');
        }
      }
    }

    if (info.name == 'NotAllowedError') {
      throw StateError('push_permission_denied');
    }
    if (info.name == 'AbortError' ||
        lowerMsg.contains('push service') ||
        lowerMsg.contains('registration failed') ||
        lowerMsg.contains('fcm') ||
        lowerMsg.contains('gcm')) {
      throw StateError('push_service_unavailable');
    }
    throw StateError(
      info.name.isEmpty
          ? 'push_subscribe_failed'
          : 'push_subscribe_failed:${info.name}',
    );
  }
}

Future<PushSubscriptionData> subscribeWebPush(String vapidPublicKey) async {
  if (!isWebPushSupported()) {
    throw StateError('push_unsupported');
  }
  final curPerm = webPushPermissionState();
  if (curPerm != 'granted') {
    final perm = await requestOsNotificationPermission();
    if (perm != 'granted') {
      throw StateError('push_permission_$perm');
    }
  }
  return _subscribeWithReadySw(vapidPublicKey);
}

Future<PushSubscriptionData?> syncWebPushIfGranted(String vapidPublicKey) async {
  if (!isWebPushSupported() ||
      webPushPermissionState() != 'granted' ||
      vapidPublicKey.trim().isEmpty) {
    return null;
  }
  try {
    return await _subscribeWithReadySw(vapidPublicKey);
  } catch (_) {
    return null;
  }
}

Future<String> requestOsNotificationPermission() async {
  try {
    if (!web.window.isSecureContext || !web.window.has('Notification')) {
      return 'unsupported';
    }
    final existing = webPushPermissionState();
    if (existing == 'granted') {
      if (isWebPushSupported()) {
        unawaited(_ensureServiceWorkerReady().catchError((_) => null));
      }
      return 'granted';
    }
    final notif = web.window.getProperty<JSObject>('Notification'.toJS);
    final permJs = await notif
        .callMethod<JSPromise<JSString>>('requestPermission'.toJS)
        .toDart;
    final perm = permJs.toDart;
    if (perm == 'granted' && isWebPushSupported()) {
      await _ensureServiceWorkerReady().catchError((_) => null);
    }
    return perm;
  } catch (_) {
    final after = webPushPermissionState();
    return after == 'unsupported' ? 'denied' : after;
  }
}

Future<bool> showOsNotification({
  required String title,
  required String body,
  String tag = '',
  String url = '/',
}) async {
  try {
    if (!web.window.isSecureContext || !web.window.has('Notification')) {
      return false;
    }
    if (webPushPermissionState() != 'granted') return false;
    final effectiveTag =
        tag.trim().isNotEmpty ? tag.trim() : 'coora-notification';
    final effectiveUrl = url.trim().isNotEmpty ? url.trim() : '/';
    if (isWebPushSupported()) {
      try {
        final reg = await _ensureServiceWorkerReady();
        if (reg != null) {
          final data = JSObject()..setProperty('url'.toJS, effectiveUrl.toJS);
          final opts = JSObject()
            ..setProperty('body'.toJS, body.toJS)
            ..setProperty('tag'.toJS, effectiveTag.toJS)
            ..setProperty('icon'.toJS, '/icons/Icon-192.png'.toJS)
            ..setProperty('badge'.toJS, '/icons/Icon-192.png'.toJS)
            ..setProperty('data'.toJS, data);
          await reg
              .callMethod<JSPromise<JSAny?>>(
                'showNotification'.toJS,
                title.toJS,
                opts,
              )
              .toDart;
          return true;
        }
      } catch (_) {}
    }
    web.Notification(
      title,
      web.NotificationOptions(
        body: body,
        tag: effectiveTag,
        icon: '/icons/Icon-192.png',
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}

Future<String?> unsubscribeWebPush() async {
  if (!isWebPushSupported()) return null;
  try {
    final reg = await _findExistingRegistration();
    final pm = reg?.getProperty<JSObject?>('pushManager'.toJS);
    if (pm == null) return null;
    final subAny = await pm
        .callMethod<JSPromise<JSAny?>>('getSubscription'.toJS)
        .toDart;
    final sub = subAny as JSObject?;
    if (sub == null) return null;
    final parsed = _parseSubscription(sub);
    await sub.callMethod<JSPromise<JSBoolean>>('unsubscribe'.toJS).toDart;
    return parsed?.endpoint;
  } catch (_) {
    return null;
  }
}
