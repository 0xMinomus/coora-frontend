self.addEventListener('install', function (event) {
  event.waitUntil(self.skipWaiting());
});

self.addEventListener('activate', function (event) {
  event.waitUntil(self.clients.claim());
});

function normalizeAppPath(path) {
  return path.replace(/^\/workspaces\/([^/?#]+)(\/[^?#]*)?/, function (_, id, rest) {
    return '/w/' + id + (rest || '');
  });
}

function resolveSafeUrl(rawUrl) {
  if (typeof rawUrl !== 'string' || !rawUrl) return '/';
  if (rawUrl.startsWith('/') && !rawUrl.startsWith('//')) {
    return normalizeAppPath(rawUrl);
  }
  try {
    var parsed = new URL(rawUrl, self.location.origin);
    if (parsed.origin === self.location.origin) {
      return normalizeAppPath(parsed.pathname + parsed.search + parsed.hash);
    }
  } catch (e) {}
  return '/';
}

self.addEventListener('push', function (event) {
  var data = {};
  if (event.data) {
    try {
      data = event.data.json();
    } catch (e) {
      try {
        data = { body: event.data.text() };
      } catch (e2) {
        data = {};
      }
    }
  }
  var title = (data && typeof data.title === 'string' && data.title.trim())
    ? data.title.trim()
    : 'Coora';
  var body = (data && typeof data.body === 'string') ? data.body : '';
  var tag = (data && typeof data.tag === 'string' && data.tag) ? data.tag : 'coora-notification';
  var rawUrl = (data && typeof data.url === 'string' && data.url) ? data.url : '/';

  event.waitUntil(
    self.registration.showNotification(title, {
      body: body,
      tag: tag,
      icon: '/icons/Icon-192.png',
      badge: '/icons/Icon-192.png',
      vibrate: [120, 60, 120],
      data: { url: resolveSafeUrl(rawUrl) }
    })
  );
});

self.addEventListener('notificationclick', function (event) {
  event.notification.close();
  var targetPath = resolveSafeUrl(event.notification && event.notification.data ? event.notification.data.url : '/');
  var fullTarget = new URL(targetPath, self.location.origin).href;

  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (clientList) {
      for (var i = 0; i < clientList.length; i++) {
        var client = clientList[i];
        try {
          if (new URL(client.url).origin === self.location.origin) {
            if ('navigate' in client) {
              return client.navigate(fullTarget).then(function (navigated) {
                return (navigated || client).focus();
              });
            }
            if ('focus' in client) {
              return client.focus();
            }
          }
        } catch (e) {}
      }
      if (self.clients.openWindow) {
        return self.clients.openWindow(fullTarget);
      }
    })
  );
});
