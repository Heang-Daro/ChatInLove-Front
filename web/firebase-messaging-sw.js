// Unified Firebase Cloud Messaging & PWA Service Worker for In Love.
importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyA8MxwZVnnMQb3LYokz1RvipW_GR8jx06w',
  authDomain: 'chat-in-love.firebaseapp.com',
  projectId: 'chat-in-love',
  storageBucket: 'chat-in-love.firebasestorage.app',
  messagingSenderId: '17738791511',
  appId: '1:17738791511:web:8e33ebce6cb43183330112',
  measurementId: 'G-JQDMPHS50J',
});

const messaging = firebase.messaging();

self.addEventListener('install', (event) => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

function stripMarkdownPreview(raw) {
  if (!raw || typeof raw !== 'string') return '';
  return raw
    .replace(/```([\s\S]*?)```/g, (_, code) => (code || '').trim())
    .replace(/\*\*\*([\s\S]+?)\*\*\*|\*\*([\s\S]+?)\*\*|\*([\s\S]+?)\*|~~([\s\S]+?)~~|`([\s\S]+?)`/g, (_, a, b, c, d, e) => a || b || c || d || e || '')
    .trim();
}

// Handles data-only FCM payloads when the PWA is closed or in the background.
// (Payloads containing a `notification` block are shown automatically by Firebase SDK.)
messaging.onBackgroundMessage((payload) => {
  const data = payload.data || {};
  const payloadType = (
    data.type ||
    data.eventType ||
    data.notificationType ||
    ''
  ).toUpperCase().trim();

  const callTag = data.callSessionId || data.callId || data.conversationId || 'in-love-chat';

  if (
    payloadType === 'CALL_CANCELLED' ||
    payloadType === 'CALL_CANCEL' ||
    payloadType === 'CANCEL_RINGING' ||
    payloadType === 'CALL_ENDED' ||
    payloadType === 'CALL_REJECT'
  ) {
    return self.registration.getNotifications({ tag: callTag }).then((notifications) => {
      notifications.forEach((n) => n.close());
    });
  }

  const isCall =
    payloadType === 'INCOMING_CALL' ||
    payloadType === 'CALL_OFFER' ||
    payloadType === 'GROUP_CALL_STARTED';

  if (isCall) {
    const callerName =
      data.callerName ||
      data.fromUsername ||
      data.callerUsername ||
      'Someone';
    const isVideo =
      (data.callType || '').toUpperCase() === 'VIDEO' ||
      data.isVideo === true ||
      data.isVideo === 'true';
    const isGroup =
      payloadType === 'GROUP_CALL_STARTED' ||
      data.isGroup === true ||
      data.isGroup === 'true';
    const title = isGroup
      ? (data.groupName || data.chatName || 'Incoming Group Call')
      : callerName;
    const body = isGroup
      ? `${callerName} started a ${isVideo ? 'video' : 'voice'} call`
      : `Incoming ${isVideo ? 'video' : 'voice'} call...`;

    return self.registration.showNotification(title, {
      body,
      icon: '/icons/Icon-192.png',
      badge: '/icons/Icon-192.png',
      tag: callTag,
      renotify: true,
      silent: false,
      vibrate: [500, 250, 500, 250, 500, 250, 500],
      requireInteraction: true,
      data,
      actions: [
        { action: 'open', title: 'Answer / View' },
        { action: 'dismiss', title: 'Decline' },
      ],
    });
  }

  // Standard data-only chat message notification
  const title =
    data.senderName ||
    data.senderUsername ||
    data.chatName ||
    data.title ||
    'In Love';
  const isEncrypted = data.isEncrypted === true || data.isEncrypted === 'true';
  const rawBody =
    data.body ||
    data.previewText ||
    (!isEncrypted ? (data.content || data.message) : '') ||
    (isEncrypted ? '🔒 New encrypted message' : 'Sent you a message');
  const body = stripMarkdownPreview(rawBody) || rawBody;

  return self.registration.showNotification(title, {
    body,
    icon: '/icons/Icon-192.png',
    badge: '/icons/Icon-192.png',
    tag: data.conversationId || 'in-love-chat',
    renotify: true,
    silent: false,
    vibrate: [200, 100, 200],
    data,
  });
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
            client.postMessage({
              type: 'NOTIFICATION_CLICKED',
              payload: event.notification.data || {},
            });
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
