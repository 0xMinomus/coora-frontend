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
  var normalized = input.trim().replaceAll('-', '+').replaceAll('_', '/');
  while (normalized.length % 4 != 0) {
    normalized += '=';
  }
  return base64Decode(normalized);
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
  await sw
      .callMethod<JSPromise<JSAny?>>('register'.toJS, '/sw.js'.toJS)
      .toDart;
  final reg = await sw.getProperty<JSPromise<JSAny?>>('ready'.toJS).toDart;
  return reg as JSObject?;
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
  final reg = await _ensureServiceWorkerReady();
  final pm = reg?.getProperty<JSObject?>('pushManager'.toJS);
  if (pm == null) throw StateError('push_unsupported');

  final existingAny = await pm
      .callMethod<JSPromise<JSAny?>>('getSubscription'.toJS)
      .toDart;
  final existing = _parseSubscription(existingAny as JSObject?);
  if (existing != null) return existing;

  final keyBytes = _decodeBase64Url(vapidPublicKey);
  final opts = JSObject()
    ..setProperty('userVisibleOnly'.toJS, true.toJS)
    ..setProperty('applicationServerKey'.toJS, keyBytes.toJS);

  final subAny = await pm
      .callMethod<JSPromise<JSAny?>>('subscribe'.toJS, opts)
      .toDart;
  final parsed = _parseSubscription(subAny as JSObject?);
  if (parsed == null) throw StateError('push_subscribe_failed');
  return parsed;
}

Future<PushSubscriptionData> subscribeWebPush(String vapidPublicKey) async {
  if (!isWebPushSupported()) {
    throw StateError('push_unsupported');
  }
  final notif = web.window.getProperty<JSObject>('Notification'.toJS);
  final permJs = await notif
      .callMethod<JSPromise<JSString>>('requestPermission'.toJS)
      .toDart;
  final perm = permJs.toDart;
  if (perm != 'granted') {
    throw StateError('push_permission_$perm');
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
    return 'unsupported';
  }
}

Future<void> showOsNotification({
  required String title,
  required String body,
  String tag = '',
  String url = '/',
}) async {
  try {
    if (!web.window.isSecureContext || !web.window.has('Notification')) return;
    if (webPushPermissionState() != 'granted') return;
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
          return;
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
  } catch (_) {}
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
