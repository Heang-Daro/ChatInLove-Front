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
const CALL_CACHE_NAME = 'inlove-pending-call-v1';
const PENDING_CALL_URL = '/__pending_call.json';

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

async function savePendingCallAction(action, payload) {
  try {
    const cache = await caches.open(CALL_CACHE_NAME);
    await cache.put(
      PENDING_CALL_URL,
      new Response(
        JSON.stringify({ action, payload, savedAt: Date.now() }),
        { headers: { 'Content-Type': 'application/json' } }
      )
    );
  } catch (_) {}
}

async function consumePendingCallAction() {
  try {
    const cache = await caches.open(CALL_CACHE_NAME);
    const match = await cache.match(PENDING_CALL_URL);
    if (!match) return null;
    await cache.delete(PENDING_CALL_URL);
    const parsed = await match.json();
    // Ignore stale calls older than 60s
    if (!parsed || !parsed.savedAt || Date.now() - parsed.savedAt > 60000) {
      return null;
    }
    return parsed;
  } catch (_) {
    return null;
  }
}

async function clearPendingCallAction() {
  try {
    const cache = await caches.open(CALL_CACHE_NAME);
    await cache.delete(PENDING_CALL_URL);
  } catch (_) {}
}

async function showCallNotificationWithActions(title, body, callTag, data) {
  const baseOptions = {
    body,
    icon: '/icons/Icon-192.png',
    badge: '/icons/Icon-192.png',
    tag: callTag || 'in-love-call',
    renotify: true,
    silent: false,
    vibrate: [500, 250, 500, 250, 500, 250, 500],
    requireInteraction: true,
    data: data || {},
  };

  try {
    return await self.registration.showNotification(title, {
      ...baseOptions,
      actions: [
        { action: 'accept', title: 'Accept' },
        { action: 'decline', title: 'Decline' },
      ],
    });
  } catch (_) {
    // Fallback for browsers (e.g., strict iOS WebKit variants) that reject `actions`
    return self.registration.showNotification(title, baseOptions);
  }
}

async function closeCallNotifications(tag) {
  await clearPendingCallAction();
  try {
    const list = await self.registration.getNotifications();
    list.forEach((n) => {
      const d = n.data || {};
      const isCallNotification = Boolean(
        d.callSessionId || d.callId || (n.tag && n.tag.indexOf('call') !== -1)
      );
      if (tag) {
        if (
          n.tag === tag ||
          d.callSessionId === tag ||
          d.callId === tag ||
          d.conversationId === tag
        ) {
          n.close();
        }
      } else if (isCallNotification) {
        n.close();
      }
    });
  } catch (_) {}
}

// Handles messages sent from Flutter Web client (foreground call banner or cold-start query)
self.addEventListener('message', (event) => {
  const msg = event.data || {};
  if (msg.type === 'SHOW_INCOMING_CALL_NOTIFICATION') {
    event.waitUntil(
      showCallNotificationWithActions(
        msg.title || 'Incoming Call',
        msg.body || 'Incoming call...',
        msg.tag || 'in-love-call',
        msg.payload || {}
      )
    );
  } else if (msg.type === 'CLOSE_CALL_NOTIFICATIONS') {
    event.waitUntil(closeCallNotifications(msg.tag || null));
  } else if (msg.type === 'CONSUME_PENDING_CALL') {
    event.waitUntil(
      consumePendingCallAction().then((pending) => {
        if (pending && event.source && 'postMessage' in event.source) {
          event.source.postMessage({
            type: 'PENDING_CALL_RESULT',
            action: pending.action,
            payload: pending.payload,
          });
        }
      })
    );
  }
});

// Handles data-only FCM payloads when the PWA is closed or in the background.
messaging.onBackgroundMessage((payload) => {
  const data = payload.data || {};
  const payloadType = (
    data.type ||
    data.eventType ||
    data.notificationType ||
    ''
  ).toUpperCase().trim();

  const callTag = data.callSessionId || data.callId || data.conversationId || 'in-love-call';

  if (
    payloadType === 'CALL_CANCELLED' ||
    payloadType === 'CALL_CANCEL' ||
    payloadType === 'CANCEL_RINGING' ||
    payloadType === 'CALL_ENDED' ||
    payloadType === 'CALL-ENDED' ||
    payloadType === 'CALL_HANGUP' ||
    payloadType === 'CALL_TIMEOUT' ||
    payloadType === 'MISSED_CALL' ||
    payloadType === 'END_CALL' ||
    payloadType === 'CALL_REJECT'
  ) {
    return closeCallNotifications(callTag);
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

    return showCallNotificationWithActions(title, body, callTag, data);
  }

  // Standard data-only chat message notification
  const title =
    data.senderName ||
    data.senderUsername ||
    data.chatName ||
    data.title ||
    'In Love';
  const isEncrypted = data.isEncrypted === true || data.isEncrypted === 'true';
  const msgType = String(data.messageType || data.type || '').toUpperCase();
  const encryptedFallback =
    msgType === 'IMAGE'
      ? '🔒 New encrypted photo'
      : msgType === 'VIDEO'
        ? '🔒 New encrypted video'
        : '🔒 New encrypted message';
  const rawBody =
    data.body ||
    data.preview ||
    data.previewText ||
    (!isEncrypted ? (data.content || data.message) : '') ||
    (isEncrypted ? encryptedFallback : 'Sent you a message');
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

  const data = event.notification.data || {};
  const action = (event.action || '').toLowerCase();

  if (action === 'decline' || action === 'dismiss') {
    event.waitUntil(
      (async () => {
        await clearPendingCallAction();
        const clientList = await clients.matchAll({
          type: 'window',
          includeUncontrolled: true,
        });
        for (const client of clientList) {
          if (client.url.includes(location.origin) && 'postMessage' in client) {
            client.postMessage({
              type: 'CALL_NOTIFICATION_ACTION',
              action: 'decline',
              payload: data,
            });
          }
        }
      })()
    );
    return;
  }

  const normalizedAction = action === 'accept' ? 'accept' : 'open';

  event.waitUntil(
    (async () => {
      const clientList = await clients.matchAll({
        type: 'window',
        includeUncontrolled: true,
      });
      for (const client of clientList) {
        if (client.url.includes(location.origin) && 'focus' in client) {
          if ('postMessage' in client) {
            client.postMessage({
              type: 'CALL_NOTIFICATION_ACTION',
              action: normalizedAction,
              payload: data,
            });
          }
          return client.focus();
        }
      }

      // Cold-start launch (common on iOS Home Screen PWA): store payload in Cache
      // Storage so Flutter consumes it immediately on startup.
      await savePendingCallAction(normalizedAction, data);
      if (clients.openWindow) {
        return clients.openWindow('/?callAction=' + encodeURIComponent(normalizedAction));
      }
    })()
  );
});
