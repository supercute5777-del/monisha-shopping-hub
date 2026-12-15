/* Firebase Cloud Messaging service worker for Monisha Shopping Hub.
 * Public Firebase web config only. Never place service-account secrets here.
 */

// Register click handling before importing Firebase Messaging, as recommended by Firebase.
self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const notificationData = event.notification.data || {};
  const messageData = notificationData.FCM_MSG?.data || notificationData.data || notificationData;
  const target = new URL(messageData.url || notificationData.url || "/?tab=orders", self.location.origin).href;
  event.waitUntil((async () => {
    const windows = await clients.matchAll({ type: "window", includeUncontrolled: true });
    for (const client of windows) {
      if ("focus" in client) {
        await client.focus();
        if ("navigate" in client) await client.navigate(target);
        return;
      }
    }
    if (clients.openWindow) await clients.openWindow(target);
  })());
});

importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js");

firebase.initializeApp({
  "apiKey": "AIzaSyBuAWtuIvrn6pmPVbmR6vjMnbnsdhnSHnw",
  "authDomain": "monisha-shopping-hub.firebaseapp.com",
  "projectId": "monisha-shopping-hub",
  "storageBucket": "monisha-shopping-hub.firebasestorage.app",
  "messagingSenderId": "931076129636",
  "appId": "1:931076129636:web:2364c9042956776602b071"
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage(async (payload) => {
  // FCM automatically displays messages containing a notification payload in the background.
  // Only create a notification manually for data-only messages to avoid duplicate notifications.
  if (payload.notification) return;

  const data = payload.data || {};
  const title = data.title || "Monisha Shopping Hub";
  const options = {
    body: data.body || "আপনার অর্ডারের অবস্থা আপডেট হয়েছে।",
    icon: "/icons/icon-192.svg",
    badge: "/icons/icon-192.svg",
    data: { url: data.url || "/?tab=orders" },
    tag: data.order_id ? "msh-order-" + data.order_id : "msh-order-update",
    renotify: false
  };
  await self.registration.showNotification(title, options);
});
