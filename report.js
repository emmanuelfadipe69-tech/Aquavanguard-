/* =====================================================
   AquaVanguard - local community source reports
   ===================================================== */
(function () {
  "use strict";

  var form = document.getElementById("report-form");
  if (!form) return;

  var stateSelect = document.getElementById("report-state");
  var latInput = document.getElementById("report-lat");
  var lngInput = document.getElementById("report-lng");
  var locationStatus = document.getElementById("report-location-status");
  var feedback = document.getElementById("report-feedback");
  var reportCount = document.getElementById("report-count");
  var reportList = document.getElementById("report-list");
  var photoInput = document.getElementById("report-photo");
  var locationMarker = null;
  var map = null;
  var sourceSelect = document.getElementById("report-source-id");
  var sourceStatus = document.getElementById("report-source-status");

  var stateViews = {
    lagos: { center: [6.5244, 3.3792], bounds: [[6.15, 2.65], [6.95, 4.45]] },
    ondo: { center: [7.2571, 5.2058], bounds: [[5.75, 4.25], [7.6, 6.1]] }
  };

  function showFeedback(message, isError, includeBrand) {
    feedback.replaceChildren();
    var text = document.createElement("p");
    if (includeBrand) {
      text.appendChild(document.createTextNode("All "));
      var logo = document.createElement("span");
      logo.className = "logo-word";
      logo.setAttribute("aria-label", "AquaVanguard");
      var logoImage = document.createElement("img");
      logoImage.className = "logo-a";
      logoImage.src = "icons/logo-a.svg";
      logoImage.alt = "";
      logoImage.setAttribute("aria-hidden", "true");
      logo.appendChild(logoImage);
      logo.appendChild(document.createTextNode("AAquaVanguard"));
      text.appendChild(logo);
      text.appendChild(document.createTextNode(" demo records were removed from this browser."));
    } else {
      text.textContent = message;
    }
    feedback.appendChild(text);
    if (!isError) {
      var link = document.createElement("a");
      link.className = "btn btn-ghost";
      link.href = "map.html";
      link.textContent = "View on map";
      feedback.appendChild(link);
    }
    feedback.classList.toggle("is-error", Boolean(isError));
    feedback.hidden = false;
  }

  function setLocation(lat, lng, moveMap) {
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) return;
    latInput.value = String(lat);
    lngInput.value = String(lng);
    locationStatus.textContent = "Point selected. The saved location will be rounded to an approximate area.";
    if (map) {
      if (!locationMarker) {
        locationMarker = L.marker([lat, lng]).addTo(map);
      } else {
        locationMarker.setLatLng([lat, lng]);
      }
      if (moveMap) map.setView([lat, lng], Math.max(map.getZoom(), 13));
    }
  }

  function clearLocation() {
    latInput.value = "";
    lngInput.value = "";
    locationStatus.textContent = "No point selected yet.";
    if (map && locationMarker) {
      map.removeLayer(locationMarker);
      locationMarker = null;
    }
  }

  function refreshCount() {
    if (window.AquaVanguardSupabase &&
        window.AquaVanguardSupabase.isConfigured() &&
        window.AquaVanguardSharedStore) {
      reportCount.textContent = "Loading shared reports...";
      reportList.replaceChildren();
      window.AquaVanguardSharedStore.listOwnReports().then(function (reports) {
        reportCount.textContent = reports.length + " report" + (reports.length === 1 ? "" : "s") + " submitted to the shared database.";
        reports.forEach(function (report) {
          var item = document.createElement("li");
          var name = document.createElement("strong");
          var trust = document.createElement("span");
          name.textContent = (report.publicId || report.id) + " · " + (report.title || "Water-source report");
          trust.className = "report-trust-label";
          trust.textContent = report.status + " · " + (report.visibility === "public" ? "Public" : "Private or pending moderation");
          item.append(name, trust);
          reportList.appendChild(item);
        });
      }).catch(function (error) {
        reportCount.textContent = "Sign in to view your shared reports.";
        if (error.message && error.message !== "Sign in to view your reports.") {
          reportCount.textContent = error.message;
        }
      });
      return;
    }
    try {
      var reports = window.AquaVanguardStore.listReports();
      var verifications = window.AquaVanguardStore.listVerifications();
      var count = reports.length;
      reportCount.textContent = count + " report" + (count === 1 ? "" : "s") + " saved in this browser.";
      reportList.replaceChildren();
      reports.forEach(function (report) {
        var item = document.createElement("li");
        var name = document.createElement("strong");
        var trust = document.createElement("span");
        name.textContent = report.name + " · " + report.area;
        trust.className = "report-trust-label";
        trust.textContent = verifications.some(function (verification) {
          return verification.reportId === report.id;
        }) ? "Retest recorded (self-reported)" : "Unverified observation";
        item.append(name, trust);
        reportList.appendChild(item);
      });
    } catch (error) {
      reportCount.textContent = error.message;
      console.error("AquaVanguard report count failed:", error);
    }
  }

  function readOptionalPhoto() {
    var file = photoInput.files && photoInput.files[0];
    if (!file) return Promise.resolve(null);
    if (!file.type || file.type.indexOf("image/") !== 0) {
      return Promise.reject(new Error("Choose an image file for the optional photo."));
    }
    if (file.size > 10 * 1024 * 1024) {
      return Promise.reject(new Error("The photo must be 10 MB or smaller."));
    }
    return Promise.resolve(file);
  }

  if (window.L) {
    var initialView = stateViews[stateSelect.value] || stateViews.lagos;
    map = L.map("report-map", {
      zoomControl: true,
      scrollWheelZoom: false,
      touchZoom: true,
      dragging: true,
      tap: true,
      minZoom: 7,
      maxZoom: 18
    }).setView(initialView.center, 10);
    L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}", {
      attribution: "Tiles &copy; Esri &mdash; Sources: Esri, HERE, Garmin, OpenStreetMap contributors",
      maxZoom: 18
    }).addTo(map);
    map.on("click", function (event) {
      setLocation(event.latlng.lat, event.latlng.lng, false);
    });

    function handleReportWheel(event) {
      event.preventDefault();
      event.stopPropagation();
      if (event.ctrlKey) {
        var zoomPoint = map.mouseEventToContainerPoint(event);
        var zoomDirection = event.deltaY < 0 ? 1 : -1;
        map.setZoomAround(zoomPoint, map.getZoom() + zoomDirection);
        return;
      }
      var deltaScale = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? map.getSize().y : 1;
      map.panBy([event.deltaX * deltaScale, event.deltaY * deltaScale], { animate: false });
    }

    map.getContainer().addEventListener("wheel", handleReportWheel, { passive: false });

    var knownLocations = {
      "agege": [6.6154, 3.3239],
      "ikeja": [6.6018, 3.3515],
      "makoko": [6.4962, 3.3898],
      "lekki": [6.4698, 3.5852],
      "yaba": [6.5095, 3.3711],
      "surulere": [6.5000, 3.3500],
      "oshodi": [6.5569, 3.3414],
      "mushin": [6.5280, 3.3541],
      "ikorodu": [6.6194, 3.5082],
      "badagry": [6.4150, 2.8813],
      "epe": [6.5841, 3.9834],
      "victoria island": [6.4281, 3.4219],
      "ikoyi": [6.4549, 3.4346],
      "alimosho": [6.6106, 3.2831],
      "festac": [6.4664, 3.2835],
      "ajah": [6.4667, 3.5667],
      "apapa": [6.4488, 3.3590],
      "akure": [7.2571, 5.2058],
      "ondo": [7.0932, 4.8353],
      "owo": [7.1962, 5.5868],
      "okitipupa": [6.5025, 4.7795],
      "ikare": [7.5248, 5.7568],
      "ore": [6.7472, 4.8761]
    };

    var searchInput = document.getElementById("report-location-search");
    var searchBtn = document.getElementById("report-search-btn");

    var searchHighlight = null;

    function highlightLocation(lat, lng) {
      if (searchHighlight) {
        map.removeLayer(searchHighlight);
      }
      searchHighlight = L.circle([lat, lng], {
        radius: 450,
        color: "#00e5ff",
        weight: 4,
        opacity: 0.95,
        fillColor: "#00e5ff",
        fillOpacity: 0.22
      }).addTo(map);
    }

    function performSearch() {
      var query = searchInput ? searchInput.value.trim() : "";
      if (!query) return;
      locationStatus.textContent = "Searching OpenStreetMap for \"" + query + "\"...";
      var searchQuery = query.toLowerCase().indexOf("nigeria") !== -1 ? query : query + ", Nigeria";

      fetch("https://nominatim.openstreetmap.org/search?format=json&q=" + encodeURIComponent(searchQuery) + "&countrycodes=ng&limit=1")
        .then(function (res) {
          if (!res.ok) throw new Error("Server error " + res.status);
          return res.json();
        })
        .then(function (data) {
          if (data && data.length > 0) {
            var result = data[0];
            var lat = parseFloat(result.lat);
            var lng = parseFloat(result.lon);
            var shortName = result.display_name.split(",")[0];

            document.getElementById("report-map").scrollIntoView({ behavior: "smooth", block: "center" });
            setLocation(lat, lng, false);
            highlightLocation(lat, lng);
            map.flyTo([lat, lng], 15, { duration: 1.2 });

            if (locationMarker) {
              var popupHtml =
                "<div style='min-width:190px;font-family:sans-serif;line-height:1.4;'>" +
                "<strong style='font-size:1.05em;'>" + shortName + "</strong><br>" +
                "<span style='font-size:0.85em;color:#555;'>" + result.display_name.split(",").slice(0, 3).join(",") + "</span><hr style='margin:6px 0;border:0;border-top:1px solid #ddd;'>" +
                "<strong>Location selected for an approximate report area.</strong></div>";
              locationMarker.bindPopup(popupHtml).openPopup();
            }

            locationStatus.textContent = "Found: " + result.display_name + ". No water-quality measurements were inferred.";
          } else {
            locationStatus.textContent = "Location \"" + query + "\" not found. Try a nearby town, LGA, or tap the map.";
          }
        })
        .catch(function (err) {
          var key = query.toLowerCase().trim();
          var fallback = knownLocations[key];
          if (!fallback) {
            Object.keys(knownLocations).some(function (k) {
              if (key.indexOf(k) !== -1 || k.indexOf(key) !== -1) {
                fallback = knownLocations[k];
                return true;
              }
              return false;
            });
          }
          if (fallback) {
            document.getElementById("report-map").scrollIntoView({ behavior: "smooth", block: "center" });
            setLocation(fallback[0], fallback[1], false);
            highlightLocation(fallback[0], fallback[1]);
            map.flyTo(fallback, 15, { duration: 1.2 });
            if (locationMarker) {
              locationMarker.bindPopup("<strong>" + query + "</strong><br>Approximate location selected. No water-quality measurements were inferred.").openPopup();
            }
            locationStatus.textContent = "Found: " + query + " (offline area match).";
          } else {
            console.error("Geocoding search error:", err);
            locationStatus.textContent = "Could not find \"" + query + "\". Check your connection or tap the map directly.";
          }
        });
    }

    if (searchBtn && searchInput) {
      searchBtn.addEventListener("click", performSearch);
      searchInput.addEventListener("keydown", function (e) {
        if (e.key === "Enter") {
          e.preventDefault();
          performSearch();
        }
      });
    }
  } else {
    locationStatus.textContent = "The map could not load. Use the approximate device location button if available.";
    console.error("AquaVanguard report: Leaflet did not load.");
  }

  stateSelect.addEventListener("change", function () {
    var stateView = stateViews[stateSelect.value];
    if (map && stateView) map.fitBounds(stateView.bounds, { maxZoom: 10 });
    clearLocation();
  });

  document.getElementById("report-use-location").addEventListener("click", function () {
    if (!navigator.geolocation) {
      locationStatus.textContent = "This browser does not provide device location. Tap the map to choose an area.";
      return;
    }
    locationStatus.textContent = "Requesting device location permission...";
    navigator.geolocation.getCurrentPosition(function (position) {
      setLocation(position.coords.latitude, position.coords.longitude, true);
    }, function (error) {
      console.error("AquaVanguard location request failed:", error);
      locationStatus.textContent = error.code === error.PERMISSION_DENIED ?
        "Location permission was denied. Tap the map to choose an approximate area." :
        "Could not get device location. Tap the map to choose an approximate area.";
    }, { enableHighAccuracy: false, timeout: 10000, maximumAge: 300000 });
  });

  form.addEventListener("submit", function (event) {
    event.preventDefault();
    if (!form.reportValidity()) return;
    if (!latInput.value || !lngInput.value) {
      showFeedback("Choose an approximate point by tapping the map or using device location.", true);
      return;
    }
    var selectedStateView = stateViews[stateSelect.value];
    var lat = Number(latInput.value);
    var lng = Number(lngInput.value);
    var withinSelectedState = selectedStateView &&
      lat >= selectedStateView.bounds[0][0] && lat <= selectedStateView.bounds[1][0] &&
      lng >= selectedStateView.bounds[0][1] && lng <= selectedStateView.bounds[1][1];
    if (!withinSelectedState) {
      showFeedback("The selected point is outside the chosen state. Change the state or choose a point within it.", true);
      return;
    }

    readOptionalPhoto().then(async function (photoFile) {
      var values = new FormData(form);
      var observations = values.getAll("observations");
      var notes = String(values.get("notes") || "").trim();
      var descriptionParts = ["Community report · user observation · not independently verified"];
      if (observations.length) descriptionParts.push(observations.join(", "));
      if (notes) descriptionParts.push(notes);

      var selectedObservations = new Set(observations);
      var followUp = window.getFollowUpLevel({
        appearance: selectedObservations.has("Possible fuel or chemical sheen") ? "oil" :
          selectedObservations.has("Foam or floating waste") ? "severe" :
            selectedObservations.has("Unusual color or cloudiness") ? "cloudy" : "clear",
        smell: selectedObservations.has("Unusual smell") ? "unusual" : "none",
        pollution: selectedObservations.has("Waste or sewage nearby") ? "sewage" : "none",
        flooding: selectedObservations.has("Recent flooding or heavy rain") ? "yes" : "no",
        recentRain: "no"
      });
      var today = new Date();
      var followUpDate = [
        today.getFullYear(),
        String(today.getMonth() + 1).padStart(2, "0"),
        String(today.getDate()).padStart(2, "0")
      ].join("-");
      var lat = Math.round(Number(latInput.value) * 100) / 100;
      var lng = Math.round(Number(lngInput.value) * 100) / 100;
      var status = values.get("status");
      var risk = followUp.level.toLowerCase();
      var reportInput = {
        state: String(values.get("state")),
        name: String(values.get("name")).trim(),
        area: String(values.get("area")).trim(),
        lga: String(values.get("lga") || "").trim(),
        type: String(values.get("type")),
        waterSourceId: String(values.get("waterSourceId") || ""),
        status: String(status),
        visibility: String(values.get("visibility") || "public"),
        risk: risk,
        followUpLevel: followUp.level,
        riskReasons: followUp.reasons,
        followUpDate: followUpDate,
        followUpReasons: followUp.reasons,
        date: new Date().toLocaleDateString(),
        observation: descriptionParts.join(". "),
        lat: lat,
        lng: lng,
        photo: photoFile
      };
      var source = null;
      var submittedShared = false;
      var sharedError = null;
      var evidenceError = null;

      if (window.AquaVanguardSharedStore &&
          window.AquaVanguardSupabase &&
          window.AquaVanguardSupabase.isConfigured()) {
        try {
          source = await window.AquaVanguardSharedStore.submitReport(reportInput);
          submittedShared = true;
          if (photoFile) {
            try {
              var evidence = await window.AquaVanguardSharedStore.uploadEvidence(
                "community-observation-evidence",
                photoFile
              );
              await window.AquaVanguardSharedStore.submitObservation(
                reportInput.waterSourceId,
                source.id,
                "community_report_evidence",
                descriptionParts.join(". "),
                evidence.path
              );
            } catch (error) {
              evidenceError = error;
              console.error("AquaVanguard evidence upload failed after report submission:", error);
            }
          }
        } catch (error) {
          sharedError = error;
          console.error("AquaVanguard shared report submission failed:", error);
        }
      }

      if (!source) {
        if (window.AquaVanguardSupabase &&
            window.AquaVanguardSupabase.isConfigured()) {
          source = { id: null, queued: true };
        } else {
          source = window.AquaVanguardStore.saveReport(reportInput);
        }
      }

      form.reset();
      clearLocation();
      if (submittedShared) {
        showFeedback(
          "Report submitted to the shared database. It is awaiting moderation and is not publicly visible until approved.",
          false
        );
        if (evidenceError) {
          var evidenceNotice = document.createElement("p");
          evidenceNotice.textContent = "The report was submitted, but its optional evidence upload failed: " +
            evidenceError.message;
          feedback.appendChild(evidenceNotice);
        }
      } else if (sharedError) {
        window.AquaVanguardSharedStore.queueReport(reportInput);
        showFeedback(
          "The shared submission failed. The report is queued on this device and will not be shown as submitted until the server confirms it.",
          true
        );
      } else {
        showFeedback(
          "Report saved on this device at an approximate location. It is an unverified community observation, not a water-quality test.",
          false
        );
      }
      if (!source.queued && (source.sourceId || source.id)) {
        var diagnoseLink = document.createElement("a");
        diagnoseLink.className = "btn btn-ghost";
        diagnoseLink.href = "diagnose.html?source=" + encodeURIComponent(source.sourceId || source.id);
        diagnoseLink.textContent = "Diagnose this source";
        feedback.appendChild(diagnoseLink);
      }

      var reportedConcern = observations.indexOf("Possible fuel or chemical sheen") !== -1 ?
        "chemical" :
        observations.indexOf("Recent flooding or heavy rain") !== -1 ||
          observations.indexOf("Waste or sewage nearby") !== -1 ?
          "microbial" :
          observations.indexOf("Unusual color or cloudiness") !== -1 ?
            "cloudy" : "unknown";
      if (!source.queued && (source.sourceId || source.id)) {
        var actionLink = document.createElement("a");
        actionLink.className = "btn btn-ghost";
        actionLink.href = "blueprints.html?concern=" + reportedConcern +
          "&source=" + encodeURIComponent(source.sourceId || source.id);
        actionLink.textContent = "See related videos and next steps";
        feedback.appendChild(actionLink);
      }
      function loadExistingSources() {
        if (!window.AquaVanguardSharedStore ||
            !window.AquaVanguardSupabase ||
            !sourceSelect ||
            !sourceStatus) return;
        window.AquaVanguardSupabase.initialize().then(function () {
          if (!window.AquaVanguardSupabase.isConfigured()) return;
          return window.AquaVanguardSharedStore.findSources({ limit: 100 });
        }).then(function (sources) {
          if (!sources) return;
          var stateValue = stateSelect.value;
          var applicable = sources.filter(function (source) {
            return source.state === stateValue;
          });
          applicable.forEach(function (source) {
            var option = document.createElement("option");
            option.value = source.id;
            option.textContent =
              source.publicId + " · " + source.name + " · " + source.area +
              " · " + source.risk;
            sourceSelect.appendChild(option);
          });
          sourceStatus.textContent = applicable.length ?
            applicable.length + " existing shared source(s) available for the selected state." :
            "No existing shared source is listed for the selected state. You may register a new source.";
        }).catch(function (error) {
          sourceStatus.textContent = "Shared sources could not be loaded. A browser-local draft is still available.";
          console.error("AquaVanguard existing sources could not be loaded:", error);
        });
      }

      stateSelect.addEventListener("change", function () {
        Array.from(sourceSelect.querySelectorAll("option")).forEach(function (option) {
          if (option.value) option.remove();
        });
        loadExistingSources();
      });

      loadExistingSources();
      refreshCount();
    }).catch(function (error) {
      showFeedback(error.message || "The report could not be saved.", true);
    });
  });

  form.addEventListener("reset", function () {
    feedback.hidden = true;
    clearLocation();
  });

  document.getElementById("report-clear-local").addEventListener("click", function () {
    if (!window.confirm("Clear all community reports, test entries, and retests saved in this browser? This cannot be undone.")) return;
    try {
      window.AquaVanguardStore.clear();
      refreshCount();
      showFeedback("", false, true);
    } catch (error) {
      showFeedback(error.message, true);
      console.error("AquaVanguard local records could not be cleared.", error);
    }
  });

  refreshCount();
  window.addEventListener("aqv-auth-change", refreshCount);
})();





