(function () {
  "use strict";

  var mapElement = document.getElementById("source-map");
  if (!mapElement) return;

  var status = document.getElementById("map-status");
  var retryButton = document.getElementById("map-retry");
  var list = document.getElementById("source-list");
  var resultsCount = document.getElementById("map-results-count");
  var reportsHeading = document.getElementById("reports-heading");
  var selectedRisk = document.getElementById("detail-risk");
  var selectedPrompt = document.getElementById("detail-prompt");
  var detailFields = document.getElementById("detail-fields");
  var detailObservation = document.getElementById("detail-observation");
  var detailPhoto = document.getElementById("detail-photo");
  var followUpReasons = document.getElementById("detail-follow-up-reasons");
  var followUpReasonsList = followUpReasons.querySelector("ul");
  var trustLadder = document.getElementById("detail-trust-ladder");
  var trustLabel = document.getElementById("detail-trust-label");
  var timelineSteps = Array.from(document.querySelectorAll("#detail-status-timeline [data-stage]"));
  var stageActions = document.getElementById("detail-stage-actions");
  var whatsappButton = document.getElementById("share-whatsapp-button");
  var printButton = document.getElementById("print-report-button");
  var printReport = document.getElementById("print-report");
  var map = null;
  var sources = [];
  var markers = [];
  var selectedSourceId = null;
  var activeFilter = "all";
  var activeStateId = "all";
  var searchMarker = null;
  var infoWindow = null;
  var states = [
    { id: "lagos", name: "Lagos State", center: { lat: 6.5244, lng: 3.3792 }, zoom: 10 },
    { id: "ondo", name: "Ondo State", center: { lat: 7.2571, lng: 5.2058 }, zoom: 9 }
  ];
  var riskLabels = {
    high: "Red — High risk",
    medium: "Orange — Medium risk",
    low: "Green — Low risk"
  };
  var riskColors = { high: "#ff5a5f", medium: "#ffb020", low: "#2ecc71" };

  function showStatus(message, isError) {
    status.textContent = message;
    status.hidden = !message;
    status.classList.toggle("is-error", Boolean(isError));
  }

  function withTimeout(promise, timeoutMs, message) {
    return new Promise(function (resolve, reject) {
      var timeout = window.setTimeout(function () {
        reject(new Error(message));
      }, timeoutMs);
      Promise.resolve(promise).then(function (value) {
        window.clearTimeout(timeout);
        resolve(value);
      }, function (error) {
        window.clearTimeout(timeout);
        reject(error);
      });
    });
  }

  function normalizeState(value) {
    return String(value || "").toLowerCase().replace(/\s+state$/i, "").trim();
  }

  function riskKey(value) {
    var key = String(value || "Low").toLowerCase();
    return Object.prototype.hasOwnProperty.call(riskLabels, key) ? key : "low";
  }

  function sourceMatchesFilter(source) {
    return (activeStateId === "all" || normalizeState(source.state) === activeStateId) &&
      (activeFilter === "all" || riskKey(source.risk) === activeFilter);
  }

  function filteredSources() {
    return sources.filter(sourceMatchesFilter);
  }

  function sourceTrust(source) {
    var statusValue = source.verificationStatus;
    if (statusValue === "professionally_verified") {
      return "Current professional assessment; not a guarantee of safe water";
    }
    if (statusValue === "outdated") return "Historical professional assessment — outdated";
    if (statusValue === "retesting_recommended") return "Retesting recommended; not current verification";
    if (statusValue === "verification_rejected") return "Professional assessment not approved";
    if (statusValue === "verification_pending_review") return "Professional assessment awaiting independent review";
    return "Unverified community observation";
  }

  function stageFor(source) {
    if (source.verificationStatus === "professionally_verified" ||
        source.verificationStatus === "outdated" ||
        source.verificationStatus === "retesting_recommended") return 4;
    if (source.status === "action_reported" || source.status === "follow_up_recorded") return 3;
    if (source.status === "received" || source.visibility === "public") return 2;
    return 1;
  }

  function updateTimeline(source) {
    var stage = stageFor(source);
    timelineSteps.forEach(function (item) {
      var step = Number(item.getAttribute("data-stage"));
      item.classList.toggle("is-complete", step <= stage);
      item.setAttribute("aria-current", step === stage ? "step" : "false");
    });
    stageActions.hidden = true;
  }

  function clearSelection() {
    selectedSourceId = null;
    selectedRisk.textContent = "Select a pin";
    selectedRisk.className = "detail-risk";
    selectedPrompt.textContent = "Select an AquaVanguard water-source marker or report below.";
    selectedPrompt.hidden = false;
    detailFields.hidden = true;
    detailObservation.hidden = true;
    followUpReasons.hidden = true;
    followUpReasonsList.replaceChildren();
    trustLadder.hidden = true;
    stageActions.hidden = true;
    timelineSteps.forEach(function (item) {
      item.classList.remove("is-complete");
      item.setAttribute("aria-current", "false");
    });
    if (detailPhoto) {
      detailPhoto.hidden = true;
      detailPhoto.removeAttribute("src");
    }
    var verifyLink = document.getElementById("verify-source-link");
    var reportLink = document.getElementById("community-report-link");
    if (verifyLink) verifyLink.hidden = true;
    if (reportLink) reportLink.hidden = true;
    if (whatsappButton) whatsappButton.disabled = true;
    if (printButton) printButton.disabled = true;
    if (printReport) printReport.hidden = true;
  }

  function selectSource(source, panToMarker) {
    selectedSourceId = source.id;
    selectedRisk.textContent = riskLabels[riskKey(source.risk)];
    selectedRisk.className = "detail-risk detail-risk-" + riskKey(source.risk);
    selectedPrompt.hidden = true;
    trustLadder.hidden = false;
    trustLabel.textContent = sourceTrust(source);
    detailFields.hidden = false;
    detailObservation.hidden = false;
    document.getElementById("detail-location").textContent =
      [source.area, source.lga, source.state].filter(Boolean).join(", ");
    document.getElementById("detail-type").textContent = source.type || "Not recorded";
    document.getElementById("detail-date").textContent =
      source.createdAt ? new Date(source.createdAt).toLocaleDateString() : "Not recorded";
    document.getElementById("detail-follow-up-level").textContent = riskLabels[riskKey(source.risk)];
    document.getElementById("detail-follow-up-date").textContent =
      source.updatedAt ? new Date(source.updatedAt).toLocaleDateString() : "Not recorded";
    followUpReasonsList.replaceChildren();
    (source.riskReasons || []).forEach(function (reason) {
      var item = document.createElement("li");
      item.textContent = String(reason).replace(/_/g, " ");
      followUpReasonsList.appendChild(item);
    });
    followUpReasons.hidden = followUpReasonsList.childElementCount === 0;
    detailObservation.textContent = "Preliminary classification from publicly approved community reports. Not a laboratory result.";
    if (detailPhoto) {
      detailPhoto.hidden = true;
      detailPhoto.removeAttribute("src");
      var noPhoto = document.getElementById("detail-no-photo");
      if (noPhoto) noPhoto.hidden = false;
    }
    var diagnosisLink = document.getElementById("diagnose-source-link");
    diagnosisLink.href = "diagnose.html?source=" + encodeURIComponent(source.id);
    var reportLink = document.getElementById("community-report-link");
    if (reportLink) {
      reportLink.hidden = false;
      reportLink.href = "community-reports.html?id=" + encodeURIComponent(source.id);
    }
    var verifyLink = document.getElementById("verify-source-link");
    if (verifyLink) {
      verifyLink.hidden = false;
      verifyLink.href = "community.html?source=" + encodeURIComponent(source.id);
    }
    if (whatsappButton) {
      whatsappButton.disabled = false;
      whatsappButton.onclick = function () {
        var message = [
          source.name,
          "Approximate area: " + [source.area, source.state].filter(Boolean).join(", "),
          "Source type: " + source.type,
          "Preliminary classification: " + riskLabels[riskKey(source.risk)],
          "Unverified observation, not a water test."
        ].join("\n");
        window.open("https://wa.me/?text=" + encodeURIComponent(message), "_blank", "noopener,noreferrer");
      };
    }
    if (printButton) {
      printButton.disabled = false;
      printButton.onclick = function () {
        document.getElementById("print-source-name").textContent = source.name;
        document.getElementById("print-area").textContent = source.area || "Not recorded";
        document.getElementById("print-state").textContent = source.state || "Not recorded";
        document.getElementById("print-type").textContent = source.type || "Not recorded";
        document.getElementById("print-level").textContent = riskLabels[riskKey(source.risk)];
        document.getElementById("print-date").textContent = source.createdAt || "Not recorded";
        document.getElementById("print-observations").textContent =
          "Preliminary classification based on publicly approved community observations. Not laboratory-tested.";
        document.getElementById("print-reasons").replaceChildren();
        document.getElementById("print-follow-up-date").textContent = source.updatedAt || "Not recorded";
        document.getElementById("print-retests").replaceChildren();
        document.getElementById("print-timeline").replaceChildren();
        printReport.hidden = false;
        window.print();
      };
    }
    updateTimeline(source);
    updateSourceList();
    if (panToMarker && map) {
      map.panTo({ lat: source.lat, lng: source.lng });
      map.setZoom(Math.max(map.getZoom() || 0, 14));
      var entry = markers.find(function (item) { return item.source.id === source.id; });
      if (entry) window.google.maps.event.trigger(entry.marker, "click");
    }
  }

  function updateSourceList() {
    list.replaceChildren();
    var visibleSources = filteredSources();
    visibleSources.forEach(function (source) {
      var item = document.createElement("li");
      var button = document.createElement("button");
      var dot = document.createElement("span");
      var content = document.createElement("span");
      var name = document.createElement("strong");
      var area = document.createElement("span");
      var trust = document.createElement("span");
      button.type = "button";
      button.className = "source-list-button";
      button.setAttribute("aria-pressed", String(source.id === selectedSourceId));
      if (source.id === selectedSourceId) button.classList.add("is-selected");
      dot.className = "risk-dot risk-dot-" + riskKey(source.risk);
      dot.setAttribute("aria-hidden", "true");
      content.className = "source-list-copy";
      name.className = "source-list-name";
      name.textContent = source.name;
      area.className = "source-list-area";
      area.textContent = [source.area, source.state].filter(Boolean).join(", ") +
        " · " + riskLabels[riskKey(source.risk)];
      trust.className = "source-list-trust";
      trust.textContent = sourceTrust(source);
      content.append(name, area, trust);
      button.append(dot, content);
      button.addEventListener("click", function () { selectSource(source, true); });
      item.appendChild(button);
      list.appendChild(item);
    });
    if (!visibleSources.length) {
      var empty = document.createElement("li");
      empty.className = "source-list-empty";
      empty.textContent = sources.length ?
        "No water sources match these filters." :
        "No publicly approved water sources with coordinates are available yet.";
      list.appendChild(empty);
    }
    resultsCount.textContent = visibleSources.length + " of " + sources.length + " water sources";
    if (reportsHeading) {
      var selectedState = states.find(function (item) { return item.id === activeStateId; });
      reportsHeading.textContent = selectedState ?
        "Water sources · " + selectedState.name : "Water sources · All locations";
    }
  }

  function updateMarkers() {
    markers.forEach(function (entry) {
      entry.marker.setMap(sourceMatchesFilter(entry.source) ? map : null);
    });
    if (selectedSourceId && !filteredSources().some(function (source) {
      return source.id === selectedSourceId;
    })) clearSelection();
    updateSourceList();
  }

  function addSourceMarker(source) {
    if (!Number.isFinite(source.lat) || !Number.isFinite(source.lng)) return;
    var marker = window.AquaVanguardGoogleMaps.createMarker(
      map,
      { lat: source.lat, lng: source.lng },
      riskColors[riskKey(source.risk)],
      source.name
    );
    marker.addListener("click", function () {
      selectSource(source, false);
      if (infoWindow) infoWindow.close();
      infoWindow = new window.google.maps.InfoWindow({
        content: "<strong>" + escapeHtml(source.name) + "</strong><br>" +
          escapeHtml([source.area, source.state].filter(Boolean).join(", ")) +
          "<br>" + escapeHtml(riskLabels[riskKey(source.risk)]) +
          "<br><small>Preliminary community classification; not a test result.</small>"
      });
      infoWindow.open({ map: map, anchor: marker });
    });
    markers.push({ source: source, marker: marker });
  }

  function escapeHtml(value) {
    return String(value).replace(/[&<>"']/g, function (character) {
      return {
        "&": "&amp;", "<": "&lt;", ">": "&gt;",
        '"': "&quot;", "'": "&#39;"
      }[character];
    });
  }

  function loadSources() {
    resultsCount.textContent = "Loading publicly approved water sources…";
    if (!window.AquaVanguardSharedStore || !window.AquaVanguardSupabase) {
      resultsCount.textContent = "Water sources could not be loaded.";
      showStatus("Shared water-source service is unavailable. Try again after configuration.", true);
      return Promise.reject(new Error("Supabase shared source service is unavailable."));
    }
    var request = window.AquaVanguardSupabase.initialize().then(function () {
      if (!window.AquaVanguardSupabase.isConfigured()) {
        throw new Error("Supabase is not configured. Set the project URL and publishable key.");
      }
      return window.AquaVanguardSharedStore.findSources({ limit: 500 });
    });
    return withTimeout(
      request,
      12000,
      "Water-source request timed out. Check your connection and Supabase configuration, then retry."
    ).then(function (rows) {
      sources = rows.filter(function (source) {
        return source && !source.isDemonstration &&
          Number.isFinite(Number(source.lat)) && Number.isFinite(Number(source.lng));
      }).map(function (source) {
        source.lat = Number(source.lat);
        source.lng = Number(source.lng);
        source.risk = riskKey(source.risk);
        return source;
      });
      if (map) {
        markers.forEach(function (entry) { entry.marker.setMap(null); });
        markers = [];
        sources.forEach(addSourceMarker);
        updateMarkers();
      } else {
        updateSourceList();
      }
      if (!sources.length) {
        showStatus("No publicly approved water sources with coordinates are available yet.");
      } else {
        showStatus("");
      }
    }).catch(function (error) {
      resultsCount.textContent = "Water sources could not be loaded.";
      showStatus(error.message || "Water sources could not be loaded. Check your connection and retry.", true);
      throw error;
    });
  }

  function initializeMap() {
    showStatus("Loading Google Maps…");
    return window.AquaVanguardGoogleMaps.load().then(function () {
      map = window.AquaVanguardGoogleMaps.createMap(mapElement, {
        center: { lat: 8.5, lng: 8.0 },
        zoom: 5
      });
      infoWindow = new window.google.maps.InfoWindow();
      var searchInput = document.getElementById("map-location-search");
      var searchButton = document.getElementById("map-search-btn");
      searchInput = window.AquaVanguardGoogleMaps.attachPlaceAutocomplete(searchInput, map, function (place, error) {
        if (error) {
          showStatus(error.message, true);
          return;
        }
        if (searchMarker) searchMarker.setMap(null);
        searchMarker = window.AquaVanguardGoogleMaps.createMarker(
          map, { lat: place.lat, lng: place.lng }, "#1387c9", place.name || place.address
        );
        var placeInfo = new window.google.maps.InfoWindow({
          content: "<strong>" + escapeHtml(place.name || place.address) +
            "</strong><br><small>Google Maps place only. This is not an AquaVanguard water-source report.</small>"
        });
        placeInfo.open({ map: map, anchor: searchMarker });
        showStatus("Place selected at " + place.lat.toFixed(5) + ", " + place.lng.toFixed(5) +
          ". A Google Maps place is not an AquaVanguard water-source report.");
        activeStateId = "all";
        updateMarkers();
      });
      searchButton.addEventListener("click", function () {
        searchInput.focus();
        showStatus("Type a place and choose a suggestion from Google Places.");
      });
      map.addListener("click", function (event) {
        showStatus("Map location: " + event.latLng.lat().toFixed(5) + ", " +
          event.latLng.lng().toFixed(5) +
          ". A map point is not an AquaVanguard water-source report.");
      });
      mapElement.setAttribute("aria-label", "Google map of publicly approved AquaVanguard water sources");
      return loadSources().catch(function (error) {
        console.error("AquaVanguard water-source load failed:", error);
      });
    }).catch(function (error) {
      showStatus(error.message || "Google Maps could not be initialized. Check configuration and retry.", true);
      if (!map) resultsCount.textContent = "Map could not be initialized; water sources were not loaded.";
      console.error("AquaVanguard Google map initialization failed:", error);
    });
  }

  document.querySelectorAll("[data-risk-filter]").forEach(function (button) {
    button.addEventListener("click", function () {
      activeFilter = button.getAttribute("data-risk-filter");
      document.querySelectorAll("[data-risk-filter]").forEach(function (other) {
        var active = other === button;
        other.classList.toggle("is-active", active);
        other.setAttribute("aria-pressed", String(active));
      });
      updateMarkers();
    });
  });

  document.querySelectorAll("[data-state-selector]").forEach(function (button) {
    button.addEventListener("click", function () {
      var state = states.find(function (item) {
        return item.id === button.getAttribute("data-state-selector");
      });
      if (!state) return;
      activeStateId = state.id;
      document.querySelectorAll("[data-state-selector]").forEach(function (other) {
        var active = other === button;
        other.classList.toggle("is-active", active);
        other.setAttribute("aria-pressed", String(active));
      });
      if (map) {
        map.panTo(state.center);
        map.setZoom(state.zoom);
      }
      clearSelection();
      updateMarkers();
    });
  });

  if (retryButton) {
    retryButton.addEventListener("click", function () {
      retryButton.disabled = true;
      Promise.resolve(map ? loadSources() : initializeMap()).catch(function (error) {
        console.error("AquaVanguard map retry failed:", error);
      }).then(function () {
        retryButton.disabled = false;
      });
    });
  }

  document.querySelectorAll("[data-risk-filter]").forEach(function (button) {
    button.addEventListener("click", function () {
      button.setAttribute("aria-pressed", String(button.getAttribute("data-risk-filter") === activeFilter));
    });
  });

  clearSelection();
  updateSourceList();
  initializeMap();
})();
