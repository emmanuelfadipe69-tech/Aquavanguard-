(function () {
  "use strict";

  var loading = null;
  var mapsKey = "__AQUAVANGUARD_GOOGLE_MAPS_LOAD__";

  function getApiKey() {
    var config = window.__AQUAVANGUARD_SUPABASE_CONFIG__;
    return config && config.googleMapsApiKey ? config.googleMapsApiKey : "";
  }

  function load() {
    if (window.google && window.google.maps && window.google.maps.places) {
      return Promise.resolve(window.google.maps);
    }
    if (loading) return loading;
    var key = getApiKey();
    if (!key) {
      return Promise.reject(new Error("Google Maps is not configured. Add GOOGLE_MAPS_API_KEY to your local environment or Netlify settings."));
    }

    loading = new Promise(function (resolve, reject) {
      var timeout = window.setTimeout(function () {
        reject(new Error("Google Maps did not finish loading. Check the API key, enabled APIs, and billing."));
      }, 20000);
      window[mapsKey] = function () {
        window.clearTimeout(timeout);
        if (!window.google || !window.google.maps) {
          reject(new Error("Google Maps loaded without its Maps JavaScript API."));
          return;
        }
        Promise.all([
          window.google.maps.importLibrary("maps"),
          window.google.maps.importLibrary("places")
        ]).then(function () {
          resolve(window.google.maps);
        }).catch(function () {
          reject(new Error("Google Maps Places could not load. Check that the Maps JavaScript API and Places API are enabled."));
        });
      };
      window.gm_authFailure = function () {
        window.clearTimeout(timeout);
        reject(new Error("Google rejected the Maps API key. Check website referrer restrictions, API restrictions, and billing."));
      };
      var script = document.createElement("script");
      script.async = true;
      script.defer = true;
      script.src = "https://maps.googleapis.com/maps/api/js?key=" +
        encodeURIComponent(key) + "&v=weekly&libraries=places&loading=async&callback=" +
        encodeURIComponent(mapsKey);
      script.onerror = function () {
        window.clearTimeout(timeout);
        reject(new Error("Google Maps could not be downloaded. Check your internet connection and API configuration."));
      };
      document.head.appendChild(script);
    }).catch(function (error) {
      loading = null;
      throw error;
    });
    return loading;
  }

  function createMap(element, options) {
    if (!window.google || !window.google.maps) throw new Error("Google Maps has not loaded.");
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
    var autocomplete = new window.google.maps.places.Autocomplete(input, {
      fields: ["geometry", "name", "formatted_address", "address_components"]
    });
    autocomplete.addListener("place_changed", function () {
      var place = autocomplete.getPlace();
      if (!place.geometry || !place.geometry.location) {
        onSelected(null, new Error("Choose a suggested place with a map location."));
        return;
      }
      var location = place.geometry.location;
      var selected = {
        lat: location.lat(),
        lng: location.lng(),
        name: place.name || "",
        address: place.formatted_address || place.name || "",
        addressComponents: place.address_components || []
      };
      map.panTo({ lat: selected.lat, lng: selected.lng });
      map.setZoom(Math.max(map.getZoom() || 0, 15));
      onSelected(selected, null);
    });
    return autocomplete;
  }

  function addressComponent(place, type) {
    var components = place && place.addressComponents || [];
    var found = components.find(function (component) {
      return component.types.indexOf(type) !== -1;
    });
    return found ? found.long_name : "";
  }

  window.AquaVanguardGoogleMaps = {
    load: load,
    createMap: createMap,
    createMarker: createMarker,
    attachPlaceAutocomplete: attachPlaceAutocomplete,
    addressComponent: addressComponent
  };
})();
