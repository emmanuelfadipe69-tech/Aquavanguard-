"use strict";

var CACHE_NAME = "AquaVanguard-pwa-v17";
var APP_SHELL = [
  "./",
  "./index.html",
  "./map.html",
  "./community-reports.html",
  "./report.html",
  "./diagnose.html",
  "./blueprints.html",
  "./community.html",
  "./impact.html",
  "./offline-guides.html",
  "./offline-guide.html",
  "./offline.html",
  "./blueprint.html",
  "./tools/export-icons.html",
  "./style.css",
  "./i18n.js",
  "./app.js",
  "./act.js",
  "./data.js",
  "./risk.js",
  "./diagnose.js",
  "./map.js",
  "./google-maps-config.js",
  "./offline-directory.js",
  "./offline-guide-data.js",
  "./offline-guide.js",
  "./report.js",
  "./service-worker.js",
  "./verify.js",
  "./supabase-config.js",
  "./supabase-client.js",
  "./supabase-store.js",
  "./community-reports.js",
  "./video-library.js",
  "./water-data.js",
  "./sw.js",
  "./manifest.json",
  "./icons/icon.svg",
  "./icons/icon-maskable.svg",
  "./icons/logo-a.svg",
  "./assets/offline-guides/water-jerrycans.jpg",
  "./assets/offline-guides/flooded-street.jpg",
  "./assets/offline-guides/muddy-water.jpg",
  "./assets/offline-guides/chemical-spill.jpg",
  "./assets/offline-guides/water-scarcity.jpg"
];

function sendMessageResponse(event, response) {
  if (event.ports && event.ports[0]) {
    event.ports[0].postMessage(response);
  }
}

function appShellIsCached(cache) {
  return Promise.all(APP_SHELL.map(function (path) {
    return cache.match(new URL(path, self.registration.scope).href);
  })).then(function (responses) {
    return responses.every(Boolean);
  });
}

function cacheAppShell(cache) {
  var requests = APP_SHELL.map(function (path) {
    return new Request(new URL(path, self.registration.scope).href, { cache: "reload" });
  });
  return cache.addAll(requests);
}

function getOfflineResponse(request, cache) {
  return cache.match(request).then(function (exactResponse) {
    if (exactResponse) return exactResponse;
    return cache.match(request, { ignoreSearch: true }).then(function (cachedResponse) {
      if (cachedResponse) return cachedResponse;
      return cache.match(new URL("./index.html", self.registration.scope).href);
    });
  });
}

self.addEventListener("install", function (event) {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then(function (cache) {
        return cacheAppShell(cache);
      })
      .then(function () {
        return self.skipWaiting();
      })
  );
});

self.addEventListener("message", function (event) {
  if (!event.data || !event.data.type) return;

  if (event.data.type === "CACHE_APP_SHELL") {
    event.waitUntil(
      caches.open(CACHE_NAME)
        .then(function (cache) {
          return appShellIsCached(cache).then(function (isCached) {
            return isCached ? true : cacheAppShell(cache);
          });
        })
        .then(function () {
          sendMessageResponse(event, { saved: true });
        })
        .catch(function (error) {
          console.error("AquaVanguard offline files could not be saved:", error);
          sendMessageResponse(event, {
            saved: false,
            message: "Some app files could not be saved. Reconnect and try again."
          });
        })
    );
    return;
  }

  if (event.data.type === "CHECK_APP_SHELL") {
    event.waitUntil(
      caches.open(CACHE_NAME)
        .then(appShellIsCached)
        .then(function (saved) {
          sendMessageResponse(event, { saved: saved });
        })
        .catch(function (error) {
          console.error("AquaVanguard offline cache could not be checked:", error);
          sendMessageResponse(event, { saved: false });
        })
    );
  }
});

self.addEventListener("activate", function (event) {
  event.waitUntil(
    caches.keys().then(function (cacheNames) {
      return Promise.all(cacheNames.map(function (cacheName) {
        if (cacheName.indexOf("AquaVanguard-pwa-") === 0 && cacheName !== CACHE_NAME) {
          return caches.delete(cacheName);
        }
      }));
    }).then(function () {
      return self.clients.claim();
    })
  );
});

self.addEventListener("fetch", function (event) {
  var request = event.request;
  if (request.method !== "GET") return;

  var requestUrl = new URL(request.url);
  if (requestUrl.origin !== self.location.origin) return;
  if (requestUrl.pathname === new URL("./google-maps-runtime-config.js", self.location).pathname) return;

  event.respondWith(
    caches.open(CACHE_NAME).then(function (cache) {
      if (request.mode === "navigate") {
        return fetch(request).then(function (response) {
          if (!response.ok) return getOfflineResponse(request, cache);

          var pageUrl = new URL(request.url);
          pageUrl.hash = "";
          return cache.put(pageUrl.href, response.clone()).then(function () {
            return response;
          });
        }).catch(function () {
          return getOfflineResponse(request, cache);
        });
      }

      return cache.match(request).then(function (cachedResponse) {
        if (cachedResponse) return cachedResponse;

        return fetch(request).then(function (response) {
          if (!response.ok) return response;
          return cache.put(request, response.clone()).then(function () {
            return response;
          });
        });
      });
    })
  );
});





