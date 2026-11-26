import 'web_push_types.dart';

bool isWebPushSupported() => false;

String webPushPermissionState() => 'unsupported';

Future<PushSubscriptionData?> getExistingPushSubscription() async => null;

Future<PushSubscriptionData> subscribeWebPush(String vapidPublicKey) async {
  throw UnsupportedError('Web Push is only supported in secure browser contexts.');
}

Future<String?> unsubscribeWebPush() async => null;
