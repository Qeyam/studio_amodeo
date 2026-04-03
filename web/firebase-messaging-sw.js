importScripts("https://www.gstatic.com/firebasejs/10.7.0/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/10.7.0/firebase-messaging-compat.js");

firebase.initializeApp({
  apiKey: "AIzaSyDY3nkYBo6K6WP8rKCZp2fZssIWskHhpmw",
  authDomain: "studio-amodeo-5e852.firebaseapp.com",
  projectId: "studio-amodeo-5e852",
  storageBucket: "studio-amodeo-5e852.firebasestorage.app",
  messagingSenderId: "125632917620",
  appId: "1:125632917620:web:740b47ec709da88d2e2121"
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage(function(payload) {
  console.log("Notifica background:", payload);

  self.registration.showNotification(payload.notification.title, {
    body: payload.notification.body,
  });
});