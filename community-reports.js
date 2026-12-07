(function () {
  "use strict";

  var grid = document.getElementById("community-reports-grid");
  if (!grid) return;

  var searchForm = document.getElementById("community-reports-search");
  var searchInput = document.getElementById("community-search-input");
  var stateFilter = document.getElementById("community-state-filter");
  var typeFilter = document.getElementById("community-type-filter");
  var concernFilter = document.getElementById("community-concern-filter");
  var statusFilter = document.getElementById("community-status-filter");
  var verificationFilter = document.getElementById("community-verification-filter");
  var sortSelect = document.getElementById("community-sort");
  var resetButton = document.getElementById("community-reset-filters");
  var countElement = document.getElementById("community-reports-count");
  var pagination = document.getElementById("community-reports-pagination");
  var directoryView = document.getElementById("community-directory-view");
  var detailView = document.getElementById("community-report-detail");
  var pageSize = 8;
  var currentPage = 1;

  function stateName(state) {
    return state === "lagos" ? "Lagos State" : state === "ondo" ? "Ondo State" : state || "State not recorded";
  }

  function concernName(report) {
    var level = report.followUpLevel || report.risk || "Low";
    if (level === "High") return "Red — High risk";
    if (level === "Medium") return "Orange — Medium risk";
    return "Green — Low risk";
  }

  function statusName(report) {
    var names = {
      submitted: "Submitted",
      "awaiting-review": "Awaiting review",
      "under-review": "Under review",
      referred: "Referred to organisation",
      "action-reported": "Action reported",
      "follow-up-recorded": "Follow-up recorded",
      "verification-pending": "Verification pending",
      "independently-reviewed": "Independently reviewed",
      closed: "Closed or archived"
    };
    if (report.verificationStatus) {
      var verificationLabels = {
        professionally_verified: "Current professional assessment",
        verification_pending_review: "Professional assessment awaiting independent review",
        verification_requested: "Verification requested; not yet verified",
        retesting_recommended: "Retesting recommended; not current verification",
        outdated: "Historical assessment — outdated",
        verification_rejected: "Professional verification not approved",
        not_verified: "Unverified observation",
        "unverified-observation": "Unverified observation"
      };
      return verificationLabels[report.verificationStatus] || "Unverified observation";
    }
    return names[report.status] || "Submitted";
  }

  function formatDate(value) {
    if (!value) return "Date not recorded";
    var date = new Date(value);
    return Number.isNaN(date.getTime()) ? String(value) : date.toLocaleDateString();
  }

  function listReports() {
    if (window.AquaVanguardSharedStore &&
        window.AquaVanguardSupabase &&
        window.AquaVanguardSupabase.isConfigured()) {
      return window.AquaVanguardSharedStore.listPublicReports({
        state: stateFilter.value,
        type: typeFilter.value,
        concern: concernFilter.value,
        status: statusFilter.value,
        verification: verificationFilter ? verificationFilter.value : "all",
        search: searchInput.value.trim(),
        sort: sortSelect.value,
        offset: (currentPage - 1) * pageSize,
        limit: pageSize
      }).catch(function (error) {
        console.error("AquaVanguard shared reports could not be loaded:", error);
        countElement.textContent = "Shared reports could not be loaded. Showing local reports.";
        return [];
      });
    }
    if (!window.AquaVanguardStore) return Promise.resolve([]);
    return Promise.resolve(window.AquaVanguardStore.listReports().filter(function (report) {
      return report.visibility !== "private";
    }));
  }

  function getFilteredReports(reports) {
    var query = searchInput.value.trim().toLowerCase();
    reports = reports || [];

    reports = reports.filter(function (report) {
      var searchable = [
        report.publicId,
        report.id,
        report.title,
        report.name,
        report.area,
        report.lga,
        report.state,
        report.type,
        report.observation,
        concernName(report),
        statusName(report)
      ].join(" ").toLowerCase();

      if (query && searchable.indexOf(query) === -1) return false;
      if (stateFilter.value !== "all" && report.state !== stateFilter.value) return false;
      if (typeFilter.value !== "all" && String(report.type).toLowerCase() !== typeFilter.value.toLowerCase()) return false;
      if (concernFilter.value !== "all" && (report.followUpLevel || "Low") !== concernFilter.value) return false;
      if (statusFilter.value !== "all" && (report.status || "submitted") !== statusFilter.value) return false;
      return true;
    });

    reports.sort(function (a, b) {
      var aCreated = a.createdAt || a.followUpDate || "";
      var bCreated = b.createdAt || b.followUpDate || "";
      var aUpdated = a.updatedAt || aCreated;
      var bUpdated = b.updatedAt || bCreated;
      if (sortSelect.value === "oldest") return String(aCreated).localeCompare(String(bCreated));
      if (sortSelect.value === "updated") return String(bUpdated).localeCompare(String(aUpdated));
      if (sortSelect.value === "follow-up") return String(b.followUpDate || "").localeCompare(String(a.followUpDate || ""));
      if (sortSelect.value === "review") {
        var aReview = (a.status || "submitted") === "awaiting-review" ? 1 : 0;
        var bReview = (b.status || "submitted") === "awaiting-review" ? 1 : 0;
        return bReview - aReview;
      }
      return String(bCreated).localeCompare(String(aCreated));
    });

    return reports;
  }

  function makeReportCard(report) {
    var article = document.createElement("article");
    article.className = "community-report-card";

    var heading = document.createElement("h2");
    heading.textContent = report.title || report.name;

    var meta = document.createElement("p");
    meta.className = "community-report-card-meta";
    meta.textContent = (report.publicId || report.id) + " · " + report.type + " · " + stateName(report.state);

    var location = document.createElement("p");
    location.textContent = report.area || "Approximate community not recorded";

    var badges = document.createElement("div");
    badges.className = "community-report-badges";
    var concern = document.createElement("span");
    concern.className = "community-report-badge";
    concern.textContent = concernName(report);
    var status = document.createElement("span");
    status.className = "community-report-badge is-status";
    status.textContent = statusName(report);
    badges.append(concern, status);

    var description = document.createElement("p");
    description.textContent = report.observation || "No observations recorded.";

    var dates = document.createElement("p");
    dates.className = "community-report-card-dates";
    dates.textContent = "Submitted " + formatDate(report.createdAt) + " · Updated " + formatDate(report.updatedAt || report.createdAt);
    var contributions = document.createElement("p");
    contributions.className = "community-report-card-dates";
    contributions.textContent =
      (report.reportCount || 0) + " report(s) · " +
      (report.observationCount || 0) + " community contribution(s)";

    var link = document.createElement("a");
    link.className = "btn btn-ghost";
    link.href = "community-reports.html?id=" + encodeURIComponent(report.id);
    link.textContent = "View report";

    article.append(heading, meta, location, badges, description, dates, contributions, link);
    return article;
  }

  function renderPagination(totalPages) {
    pagination.replaceChildren();
    if (totalPages <= 1) return;

    for (var page = 1; page <= totalPages; page += 1) {
      var button = document.createElement("button");
      button.type = "button";
      button.className = "community-reports-page-button";
      button.textContent = String(page);
      button.setAttribute("aria-label", "Go to report page " + page);
      button.setAttribute("aria-current", String(page === currentPage));
      if (page === currentPage) button.disabled = true;
      (function (nextPage) {
        button.addEventListener("click", function () {
          currentPage = nextPage;
          renderDirectory();
          pagination.scrollIntoView({ behavior: "smooth", block: "nearest" });
        });
      })(page);
      pagination.appendChild(button);
    }
  }

  function renderDirectory() {
    directoryView.hidden = false;
    detailView.hidden = true;
    grid.setAttribute("aria-busy", "true");
    countElement.textContent = "Loading reports...";
    listReports().then(function (allReports) {
      var reports = getFilteredReports(allReports);
      if (window.AquaVanguardSupabase && window.AquaVanguardSupabase.isConfigured()) {
        reports = allReports;
      }
      var totalPages = Math.max(1, Math.ceil(reports.length / pageSize));
      currentPage = Math.min(currentPage, totalPages);
      var start = window.AquaVanguardSupabase && window.AquaVanguardSupabase.isConfigured() ?
        0 : (currentPage - 1) * pageSize;
      var visible = reports.slice(start, start + pageSize);

      grid.replaceChildren();
      if (!visible.length) {
        var empty = document.createElement("p");
        empty.className = "community-reports-empty";
        empty.textContent = "No public reports are available, or no reports match these filters.";
        grid.appendChild(empty);
      } else {
        visible.forEach(function (report) {
          grid.appendChild(makeReportCard(report));
        });
      }

      countElement.textContent = reports.length + " report" + (reports.length === 1 ? "" : "s") + " found";
      renderPagination(totalPages);
      grid.setAttribute("aria-busy", "false");
    }).catch(function (error) {
      grid.setAttribute("aria-busy", "false");
      countElement.textContent = error.message || "Reports could not be loaded.";
    });
  }

  function appendTimeline(detail, report) {
    var heading = document.createElement("h2");
    heading.textContent = "Report timeline";
    var list = document.createElement("ol");
    list.className = "community-report-timeline";
    var events = Array.isArray(report.timelineEvents) ? report.timelineEvents : [];
    if (!events.length) {
      events = [{ label: "Report submitted", occurredAt: report.createdAt, description: "Report record exists." }];
    }
    events.forEach(function (event) {
      var item = document.createElement("li");
      var title = document.createElement("strong");
      title.textContent = event.label;
      var description = document.createElement("p");
      description.textContent = event.description || "";
      var date = document.createElement("time");
      date.textContent = formatDate(event.occurredAt);
      item.append(title, date, description);
      list.appendChild(item);
    });
    detail.append(heading, list);
  }

  function renderDetail(reportId) {
    var localReport = window.AquaVanguardStore && window.AquaVanguardStore.getReport(reportId);
    var reportPromise =
      window.AquaVanguardSharedStore &&
      window.AquaVanguardSupabase &&
      window.AquaVanguardSupabase.isConfigured() ?
        window.AquaVanguardSharedStore.getPublicSource(reportId) :
        Promise.resolve(localReport);

    reportPromise.then(function (report) {
      if (!report || report.visibility === "private") {
        directoryView.hidden = true;
        detailView.hidden = false;
        detailView.replaceChildren();
        var unavailable = document.createElement("p");
        unavailable.className = "community-reports-empty";
        unavailable.textContent = "This report is unavailable or is marked private.";
        detailView.appendChild(unavailable);
        return;
      }

      directoryView.hidden = true;
      detailView.hidden = false;
      detailView.replaceChildren();

    var back = document.createElement("button");
    back.type = "button";
    back.className = "btn btn-ghost";
    back.textContent = "Back to Community Reports";
    back.addEventListener("click", function () {
      window.history.pushState({}, "", "community-reports.html");
      renderDirectory();
    });

    var heading = document.createElement("h1");
    heading.textContent = report.title || report.name;
    var meta = document.createElement("p");
    meta.className = "community-report-detail-meta";
    meta.textContent = (report.publicId || report.id) + " · " + report.type + " · " + report.area + ", " + stateName(report.state);

    var badges = document.createElement("div");
    badges.className = "community-report-badges";
    var concern = document.createElement("span");
    concern.className = "community-report-badge";
    concern.textContent = concernName(report);
    var status = document.createElement("span");
    status.className = "community-report-badge is-status";
    status.textContent = statusName(report);
    badges.append(concern, status);

    var observationHeading = document.createElement("h2");
    observationHeading.textContent = "Original observations";
    var observation = document.createElement("p");
    observation.textContent = report.observation || "No observations recorded.";

    var verificationHeading = document.createElement("h2");
    verificationHeading.textContent = "Verification";
    var verification = document.createElement("p");
    var verificationDescriptions = {
      professionally_verified: "Current professional assessment. This is not a guarantee that water is safe to drink.",
      verification_pending_review: "A professional assessment is awaiting independent administrator review.",
      verification_requested: "Verification has been requested; no independent approval is recorded.",
      retesting_recommended: "A prior professional assessment recommends retesting; it is not a current verification.",
      outdated: "A historical professional assessment exists but is outdated and must not be treated as current.",
      verification_rejected: "The submitted professional assessment was not approved.",
      not_verified: "Community observations are not independently verified and do not establish water safety."
    };
    verification.textContent = verificationDescriptions[report.verificationStatus] ||
      "Community observations are not independently verified and do not establish water safety.";

    var privacy = document.createElement("p");
    privacy.className = "community-report-detail-privacy";
    privacy.textContent = "Approximate location only. This record has not been confirmed as safe or unsafe.";

    var shareActions = document.createElement("div");
    shareActions.className = "community-report-detail-actions";
    var copyButton = document.createElement("button");
    copyButton.type = "button";
    copyButton.className = "btn btn-ghost";
    copyButton.textContent = "Copy report link";
    copyButton.addEventListener("click", function () {
      var link = window.location.href;
      if (navigator.clipboard) {
        navigator.clipboard.writeText(link).then(function () {
          copyButton.textContent = "Link copied";
        }).catch(function () {
          copyButton.textContent = "Copy unavailable";
        });
      } else {
        copyButton.textContent = "Copy unavailable";
      }
    });
    var shareButton = document.createElement("button");
    shareButton.type = "button";
    shareButton.className = "btn btn-ghost";
    shareButton.textContent = "Share report";
    if (!navigator.share) shareButton.hidden = true;
    shareButton.addEventListener("click", function () {
      navigator.share({
        title: report.title || report.name,
        text: "AquaVanguard community water report",
        url: window.location.href
      }).catch(function () {});
    });
    var mapLink = document.createElement("a");
    mapLink.className = "btn btn-ghost";
    mapLink.href = "map.html";
    mapLink.textContent = "Open map";
    var subscribeButton = document.createElement("button");
    subscribeButton.type = "button";
    subscribeButton.className = "btn btn-ghost";
    subscribeButton.textContent = "Subscribe to source updates";
    subscribeButton.addEventListener("click", function () {
      if (!window.AquaVanguardSupabase || !window.AquaVanguardSupabase.getUser()) {
        subscribeButton.textContent = "Sign in to subscribe";
        return;
      }
      subscribeButton.disabled = true;
      window.AquaVanguardSharedStore.subscribeToSource(report.id, true).then(function () {
        subscribeButton.textContent = "Subscribed";
      }).catch(function (error) {
        subscribeButton.disabled = false;
        subscribeButton.textContent = error.message || "Subscription failed";
      });
    });
    shareActions.append(copyButton, shareButton, mapLink, subscribeButton);

    detailView.append(back, heading, meta, badges, privacy, observationHeading, observation, verificationHeading, verification);
    appendTimeline(detailView, report);
    detailView.appendChild(shareActions);

    if (window.AquaVanguardSupabase && window.AquaVanguardSupabase.isConfigured() &&
        window.AquaVanguardSharedStore) {
      window.AquaVanguardSharedStore.listSourceTimeline(report.id).then(function (events) {
        if (!events.length) return;
        var timelineHeading = document.createElement("h2");
        timelineHeading.textContent = "Source timeline";
        var timelineList = document.createElement("ol");
        timelineList.className = "community-report-timeline";
        events.forEach(function (event) {
          var item = document.createElement("li");
          var title = document.createElement("strong");
          title.textContent = event.event_type.replace(/_/g, " ");
          var date = document.createElement("time");
          date.textContent = formatDate(event.occurred_at);
          var description = document.createElement("p");
          description.textContent = event.description;
          item.append(title, date, description);
          timelineList.appendChild(item);
        });
        detailView.insertBefore(timelineHeading, shareActions);
        detailView.insertBefore(timelineList, shareActions);
      }).catch(function (error) {
        console.error("AquaVanguard source timeline could not be loaded:", error);
      });
    }
    }).catch(function (error) {
      directoryView.hidden = true;
      detailView.hidden = false;
      detailView.replaceChildren();
      var unavailable = document.createElement("p");
      unavailable.className = "community-reports-empty";
      unavailable.textContent = error.message || "The report could not be loaded.";
      detailView.appendChild(unavailable);
    });
  }

  searchForm.addEventListener("submit", function (event) {
    event.preventDefault();
    currentPage = 1;
    renderDirectory();
  });

  resetButton.addEventListener("click", function () {
    searchForm.reset();
    stateFilter.value = "all";
    typeFilter.value = "all";
    concernFilter.value = "all";
    statusFilter.value = "all";
    if (verificationFilter) verificationFilter.value = "all";
    sortSelect.value = "newest";
    currentPage = 1;
    renderDirectory();
  });

  var params = new URLSearchParams(window.location.search);
  var reportId = params.get("id");
  if (reportId) {
    renderDetail(reportId);
  } else {
    renderDirectory();
  }
})();
