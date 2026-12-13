(function () {
  "use strict";

  var loadingKey = "__AQUAVANGUARD_GOOGLE_MAPS_LOAD__";
  var callbackName = "__AQUAVANGUARD_GOOGLE_MAPS_READY__";
  var loading = window[loadingKey] || null;

  function getApiKey() {
    var config = window.__AQUAVANGUARD_GOOGLE_MAPS_CONFIG__;
    return config && config.apiKey ? String(config.apiKey).trim() : "";
  }

  function loadLibraries() {
    if (!window.google || !window.google.maps ||
        typeof window.google.maps.importLibrary !== "function") {
      return Promise.reject(new Error(
        "The Maps JavaScript API loaded without dynamic library support. Use the current weekly Maps JavaScript API."
      ));
    }
    return Promise.all([
      window.google.maps.importLibrary("maps"),
      window.google.maps.importLibrary("places")
    ]).then(function () {
      if (!window.google.maps.places ||
          !window.google.maps.places.PlaceAutocompleteElement) {
        throw new Error("Google Places API (New) is unavailable. Enable the Places API in Google Cloud.");
      }
      return window.google.maps;
    });
  }

  function load() {
    if (window.google && window.google.maps) return loadLibraries();
    if (loading) return loading;

    var key = getApiKey();
    if (!key) {
      return Promise.reject(new Error(
        "Google Maps is not configured. Set GOOGLE_MAPS_API_KEY in the root .env file locally or in the hosting provider's environment variables."
      ));
    }

    loading = new Promise(function (resolve, reject) {
      var script = document.createElement("script");
      var settled = false;
      var timeout = window.setTimeout(function () {
        fail(new Error(
          "Google Maps timed out while loading. Check the API key, enabled APIs, billing, and network connection."
        ));
      }, 20000);

      function cleanUp() {
        window.clearTimeout(timeout);
        window[callbackName] = null;
        if (script.parentNode) script.parentNode.removeChild(script);
      }

      function fail(error) {
        if (settled) return;
        settled = true;
        cleanUp();
        reject(error);
      }

      window[callbackName] = function () {
        loadLibraries().then(function (maps) {
          if (settled) return;
          settled = true;
          window.clearTimeout(timeout);
          window[callbackName] = null;
          resolve(maps);
        }).catch(function () {
          fail(new Error(
            "Google Maps or Places API (New) could not initialize. Enable the Maps JavaScript API and Places API, and check billing."
          ));
        });
      };

      window.gm_authFailure = function () {
        fail(new Error(
          "Google rejected the Maps API key. Check HTTP-referrer restrictions, API restrictions, and billing."
        ));
      };

      script.async = true;
      script.defer = true;
      script.dataset.aquavanguardGoogleMaps = "true";
      script.src = "https://maps.googleapis.com/maps/api/js?key=" +
        encodeURIComponent(key) + "&v=weekly&libraries=places&loading=async&callback=" +
        encodeURIComponent(callbackName);
      script.onerror = function () {
        fail(new Error(
          "Google Maps could not be downloaded. Check your internet connection and Google Maps configuration."
        ));
      };
      document.head.appendChild(script);
    }).catch(function (error) {
      loading = null;
      window[loadingKey] = null;
      throw error;
    });
    window[loadingKey] = loading;
    return loading;
  }

  function createMap(element, options) {
    if (!window.google || !window.google.maps) {
      throw new Error("Google Maps has not loaded.");
    }
    return new window.google.maps.Map(element, Object.assign({
      center: { lat: 6.5244, lng: 3.3792 },
      zoom: 6,
      mapTypeControl: false,
      streetViewControl: false,
      fullscreenControl: true,
      gestureHandling: "greedy"
    }, options || {}));
  }

  function createMarker(map, position, color, title) {
    return new window.google.maps.Marker({
      map: map,
      position: position,
      title: title || "",
      icon: {
        path: window.google.maps.SymbolPath.CIRCLE,
        scale: 8,
        fillColor: color,
        fillOpacity: 1,
        strokeColor: "#ffffff",
        strokeWeight: 2
      }
    });
  }

  function attachPlaceAutocomplete(input, map, onSelected) {
    var autocomplete = new window.google.maps.places.PlaceAutocompleteElement({
      includedRegionCodes: ["ng"]
    });
    autocomplete.id = input.id;
    autocomplete.className = input.className;
    autocomplete.setAttribute("aria-label", input.getAttribute("aria-label") || input.placeholder);
    autocomplete.placeholder = input.placeholder;
    autocomplete.style.cssText = input.style.cssText;
    input.replaceWith(autocomplete);

    autocomplete.addEventListener("gmp-select", function (event) {
      var prediction = event.placePrediction;
      if (!prediction) {
        onSelected(null, new Error("Choose a suggested place with a map location."));
        return;
      }

      var place = prediction.toPlace();
      place.fetchFields({
        fields: ["location", "displayName", "formattedAddress", "addressComponents"]
      }).then(function () {
        if (!place.location) {
          onSelected(null, new Error("Choose a suggested place with a map location."));
          return;
        }
        var selected = {
          lat: place.location.lat(),
          lng: place.location.lng(),
          name: place.displayName || "",
          address: place.formattedAddress || place.displayName || "",
          addressComponents: place.addressComponents || []
        };
        map.panTo({ lat: selected.lat, lng: selected.lng });
        map.setZoom(Math.max(map.getZoom() || 0, 15));
        onSelected(selected, null);
      }).catch(function (error) {
        onSelected(null, new Error(
          "Google Places could not retrieve the selected location. Check Places API (New) access and retry. " +
          (error && error.message ? error.message : "")
        ));
      });
    });

    return autocomplete;
  }

  function addressComponent(place, type) {
    var components = place && place.addressComponents || [];
    var found = components.find(function (component) {
      return component.types.indexOf(type) !== -1;
    });
    return found ? (found.longText || found.long_name || "") : "";
  }

  window.AquaVanguardGoogleMaps = {
    load: load,
    createMap: createMap,
    createMarker: createMarker,
    attachPlaceAutocomplete: attachPlaceAutocomplete,
    addressComponent: addressComponent
  };
})();
