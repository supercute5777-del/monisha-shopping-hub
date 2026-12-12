/* Firebase Cloud Messaging service worker for Monisha Shopping Hub.
 * Firebase web app config must be filled after Firebase project setup.
 * Never place service-account private keys in this file.
 */
importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js");

firebase.initializeApp({
  apiKey: "REPLACE_WITH_FIREBASE_WEB_API_KEY",
  authDomain: "REPLACE_WITH_PROJECT_ID.firebaseapp.com",
  projectId: "REPLACE_WITH_PROJECT_ID",
  storageBucket: "REPLACE_WITH_PROJECT_ID.appspot.com",
  messagingSenderId: "REPLACE_WITH_SENDER_ID",
  appId: "REPLACE_WITH_WEB_APP_ID"
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  const title = payload.data?.title || payload.notification?.title || "Monisha Shopping Hub";
  const options = {
    body: payload.data?.body || payload.notification?.body || "আপনার অর্ডারের অবস্থা আপডেট হয়েছে।",
    icon: "/icons/icon-192.svg",
    badge: "/icons/icon-192.svg",
    data: payload.data || { url: "/?tab=orders" },
    tag: payload.data?.order_id ? "msh-order-" + payload.data.order_id : "msh-order-update",
    renotify: false
  };
  self.registration.showNotification(title, options);
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const target = event.notification.data?.url || "/?tab=orders";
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
