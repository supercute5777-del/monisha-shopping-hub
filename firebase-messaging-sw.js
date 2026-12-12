/* Firebase Cloud Messaging service worker for Monisha Shopping Hub.
 * Firebase web app config must be filled after Firebase project setup.
 * Never place service-account private keys in this file.
 */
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
