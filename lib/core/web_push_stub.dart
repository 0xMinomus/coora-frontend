import 'web_push_types.dart';

bool isWebPushSupported() => false;

String webPushPermissionState() => 'unsupported';

Future<PushSubscriptionData?> getExistingPushSubscription() async => null;

Future<PushSubscriptionData> subscribeWebPush(String vapidPublicKey) async {
  throw UnsupportedError('Web Push is only supported in secure browser contexts.');
}

Future<PushSubscriptionData?> syncWebPushIfGranted(String vapidPublicKey) async =>
    null;

Future<String> requestOsNotificationPermission() async => 'unsupported';

Future<bool> showOsNotification({
  required String title,
  required String body,
  String tag = '',
  String url = '/',
}) async => false;

Future<String?> unsubscribeWebPush() async => null;
