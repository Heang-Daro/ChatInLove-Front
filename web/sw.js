// Service Worker for ChatInLove PWA & FCM Web Push Notifications

self.addEventListener('install', (event) => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('push', (event) => {
  const fallbackTitle = 'In Love';
  const fallbackBody = 'You have an incoming notification';

  let data = { title: fallbackTitle, body: fallbackBody };
  try {
    if (event.data) {
      data = event.data.json();
    }
  } catch (_) {
    // Fallback if data is raw text or not valid JSON
    if (event.data) {
      data.body = event.data.text();
    }
  }

  const payloadType = (data.type || (data.data && data.data.type) || '').toUpperCase();
  const sessionId = data.callSessionId || (data.data && data.data.callSessionId) || 'in-love-chat';

  // If call is cancelled or ended, close notification tag
  if (payloadType === 'CALL_CANCELLED' || payloadType === 'CALL_CANCEL' || payloadType === 'CANCEL_RINGING' || payloadType === 'CALL_ENDED' || payloadType === 'CALL_REJECT') {
    event.waitUntil(
      self.registration.getNotifications({ tag: sessionId }).then((notifications) => {
        notifications.forEach((n) => n.close());
      })
    );
    return;
  }

  const isCall = payloadType === 'INCOMING_CALL' || payloadType === 'CALL_OFFER' || payloadType === 'GROUP_CALL_STARTED';
  const title = data.title || (isCall ? 'Incoming Call' : fallbackTitle);
  const body = data.body || (isCall ? `${data.callerName || 'Someone'} is calling you...` : fallbackBody);

  const options = {
    body: body,
    icon: '/icons/Icon-192.png',
    badge: '/icons/Icon-192.png',
    tag: sessionId,
    renotify: true,
    requireInteraction: isCall,
    data: data,
    actions: isCall
      ? [
          { action: 'open', title: 'View Call' },
          { action: 'dismiss', title: 'Dismiss' }
        ]
      : []
  };

  event.waitUntil(
    self.registration.showNotification(title, options)
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();

  if (event.action === 'dismiss') {
    return;
  }

  const url = '/';

  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clientList) => {
      for (const client of clientList) {
        if (client.url.includes(location.origin) && 'focus' in client) {
          if ('postMessage' in client) {
            client.postMessage({ type: 'NOTIFICATION_CLICKED', payload: event.notification.data });
          }
          return client.focus();
        }
      }
      if (clients.openWindow) {
        return clients.openWindow(url);
      }
    })
  );
});
