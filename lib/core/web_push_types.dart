class PushSubscriptionData {
  const PushSubscriptionData({
    required this.endpoint,
    required this.p256dh,
    required this.auth,
  });

  final String endpoint;
  final String p256dh;
  final String auth;

  bool get isValid =>
      endpoint.isNotEmpty && p256dh.isNotEmpty && auth.isNotEmpty;
}

/// Memetakan tautan notifikasi `/workspaces/:id/...` ke rute aplikasi `/w/:id/...`.
String normalizeWorkspaceRouteTarget(String id, {String? section, String query = ''}) {
  final sec = (section ?? '').trim();
  final base = sec.isEmpty ? '/w/$id' : '/w/$id/$sec';
  return query.isEmpty ? base : '$base?$query';
}
