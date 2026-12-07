(function () {
  "use strict";

  var offlineKey = "AquaVanguard-submission-queue-v1";

  function readQueue() {
    try {
      var raw = window.localStorage.getItem(offlineKey);
      var parsed = raw ? JSON.parse(raw) : [];
      return Array.isArray(parsed) ? parsed : [];
    } catch (error) {
      console.error("AquaVanguard submission queue could not be read:", error);
      return [];
    }
  }

  function writeQueue(queue) {
    window.localStorage.setItem(offlineKey, JSON.stringify(queue));
  }

  function queueReport(report) {
    var queue = readQueue();
    var idempotencyKey =
      "aqv-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 10);
    report.idempotencyKey = idempotencyKey;
    queue.unshift({
      idempotencyKey: idempotencyKey,
      status: "waiting",
      createdAt: new Date().toISOString(),
      attempts: 0,
      report: report
    });
    writeQueue(queue);
    return idempotencyKey;
  }

  function getConcernLevel(report) {
    var level = report.followUpLevel || report.risk;
    if (level === "High") return "High";
    if (level === "Medium") return "Medium";
    return "Low";
  }

  function normalizePublicReport(row) {
    return {
      id: row.id,
      publicId: row.public_id,
      title: row.title,
      name: row.source_name,
      area: row.community,
      lga: row.lga || "",
      state: row.state,
      type: row.source_type,
      observation: row.observations,
      followUpLevel: row.concern_level,
      status: row.status,
      visibility: row.visibility,
      lat: row.approximate_lat,
      lng: row.approximate_lng,
      createdAt: row.created_at,
      updatedAt: row.updated_at,
      verificationStatus: row.verification_level || "unverified-observation"
    };
  }

  function normalizeSource(row) {
    return {
      id: row.id,
      publicId: row.public_id,
      name: row.name,
      type: row.source_type,
      area: row.community,
      lga: row.lga || "",
      state: row.state,
      lat: row.approximate_lat,
      lng: row.approximate_lng,
      risk: row.preliminary_risk,
      riskReasons: row.risk_reasons || [],
      verificationStatus: row.verification_status,
      activityStatus: row.activity_status,
      isDemonstration: row.is_demonstration,
      reportCount: row.reports ? (row.reports[0] ? row.reports[0].count : 0) : (row.report_count || 0),
      observationCount: row.community_observations ? (row.community_observations[0] ? row.community_observations[0].count : 0) : (row.observation_count || 0),
      createdAt: row.created_at,
      updatedAt: row.updated_at
    };
  }

  function findSources(options) {
    options = options || {};
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!window.AquaVanguardSupabase.isConfigured() || !client) return [];
      var query = client
        .from("water_source_directory")
        .select("id,public_id,name,source_type,state,lga,community,approximate_lat,approximate_lng,preliminary_risk,risk_reasons,verification_status,activity_status,is_demonstration,created_at,updated_at,report_count,observation_count")
        .eq("is_demonstration", false)
        .neq("activity_status", "archived");
      if (options.state && options.state !== "all") query = query.eq("state", options.state);
      if (options.type && options.type !== "all") query = query.eq("source_type", options.type);
      if (options.risk && options.risk !== "all") query = query.eq("preliminary_risk", options.risk);
      if (options.search) {
        query = query.or(
          "public_id.ilike." + "%" + options.search + "%," +
          "name.ilike." + "%" + options.search + "%," +
          "community.ilike." + "%" + options.search + "%," +
          "lga.ilike." + "%" + options.search + "%," +
          "state.ilike." + "%" + options.search + "%"
        );
      }
      var limit = Number(options.limit) || 20;
      return query.order("updated_at", { ascending: false }).limit(limit);
    }).then(function (result) {
      if (!result) return [];
      if (result.error) throw result.error;
      return (result.data || []).map(normalizeSource);
    });
  }

  function registerSource(source) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!window.AquaVanguardSupabase.isConfigured() || !client) {
        throw new Error("Shared source registration is not configured.");
      }
      var user = window.AquaVanguardSupabase.getUser();
      if (!user) {
        throw new Error("Sign in is required to register a shared water source.");
      }
      return client.rpc("register_water_source", {
        p_name: source.name,
        p_source_type: source.type,
        p_state: source.state,
        p_lga: source.lga || null,
        p_community: source.area,
        p_lat: source.lat,
        p_lng: source.lng
      });
    }).then(function (result) {
      if (result.error) throw result.error;
      return { id: result.data };
    });
  }

  function getPublicSource(id) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!window.AquaVanguardSupabase.isConfigured() || !client) return null;
      return client
        .from("water_source_directory")
        .select("*")
        .eq("is_demonstration", false)
        .or("id.eq." + id + ",public_id.eq." + id)
        .maybeSingle();
    }).then(function (result) {
      if (!result) return null;
      if (result.error) throw result.error;
      return result.data ? normalizeSource(result.data) : null;
    });
  }

  function listSourceReports(sourceId) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!window.AquaVanguardSupabase.isConfigured() || !client) return [];
      return client
        .from("reports")
        .select("id,public_id,title,observations,preliminary_risk,risk_reasons,status,visibility,created_at,updated_at")
        .eq("water_source_id", sourceId)
        .eq("visibility", "public")
        .order("created_at", { ascending: false })
        .limit(50);
    }).then(function (result) {
      if (!result) return [];
      if (result.error) throw result.error;
      return result.data || [];
    });
  }

  function listSourceTimeline(sourceId) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!window.AquaVanguardSupabase.isConfigured() || !client) return [];
      return client
        .from("source_timeline_events")
        .select("id,event_type,description,occurred_at")
        .eq("water_source_id", sourceId)
        .order("occurred_at", { ascending: false })
        .limit(100);
    }).then(function (result) {
      if (!result) return [];
      if (result.error) throw result.error;
      return result.data || [];
    });
  }

  function submitReport(report) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!window.AquaVanguardSupabase.isConfigured() || !client) {
        throw new Error("Shared reporting is not configured. The report remains in local mode.");
      }

      var idempotencyKey =
        report.idempotencyKey ||
        "aqv-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 10);
      var user = window.AquaVanguardSupabase.getUser();
      if (!user) {
        throw new Error("Sign in is required to submit a shared report.");
      }
      report.idempotencyKey = report.idempotencyKey ||
        "aqv-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 10);
      var sourceId = report.waterSourceId || null;
      var source;
      if (sourceId) {
        source = { id: sourceId };
      } else {
        return registerSource(report).then(function (registeredSource) {
          report.waterSourceId = registeredSource.id;
          return submitReportForSource(report, registeredSource.id);
        });
      }
      return submitReportForSource(report, source.id);
    });
  }

  function submitReportForSource(report, sourceId) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      var idempotencyKey =
        report.idempotencyKey ||
        "aqv-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 10);
      var user = window.AquaVanguardSupabase.getUser();
      return client.rpc("submit_report", {
        p_water_source_id: sourceId,
        p_title: report.name,
        p_observations: report.observation,
        p_reason_codes: report.riskReasons ? report.riskReasons.map(function (reason) {
          return /sheen|fuel|chemical/i.test(reason) ? "appearance_oil" :
            /foam|floating/i.test(reason) ? "appearance_severe" :
            /cloud|sediment|mud/i.test(reason) ? "appearance_cloudy" :
            /sewage|fecal/i.test(reason) ? "pollution_sewage" :
            /drainage|waste/i.test(reason) ? "pollution_runoff" :
            /flood/i.test(reason) ? "flooding_yes" :
            /heavy rain/i.test(reason) ? "recent_rain_yes" :
            "appearance_cloudy";
        }) : [],
        p_visibility: report.visibility === "private" ? "private" : "public",
        p_idempotency_key: idempotencyKey
      });
    }).then(function (result) {
      if (result.error) throw result.error;
      return {
        id: result.data,
        sourceId: sourceId,
        publicId: "Pending moderation",
        title: report.name,
        name: report.name,
        area: report.area,
        state: report.state,
        type: report.type,
        observation: report.observation,
        followUpLevel: getConcernLevel(report),
        status: "submitted",
        visibility: report.visibility === "private" ? "private" : "under_moderation"
      };
    });
  }

  function listPublicReports(options) {
    options = options || {};
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!window.AquaVanguardSupabase.isConfigured() || !client) return [];

      var query = client
        .from("water_source_directory")
        .select("id,public_id,name,source_type,state,lga,community,approximate_lat,approximate_lng,preliminary_risk,risk_reasons,verification_status,activity_status,is_demonstration,created_at,updated_at,report_count,observation_count")
        .eq("is_demonstration", false)
        .neq("activity_status", "archived");

      if (options.state && options.state !== "all") query = query.eq("state", options.state);
      if (options.type && options.type !== "all") query = query.eq("source_type", options.type);
      if (options.concern && options.concern !== "all") query = query.eq("preliminary_risk", options.concern);
      if (options.verification && options.verification !== "all") query = query.eq("verification_status", options.verification);
      if (options.search) {
        query = query.or(
          "public_id.ilike." + "%" + options.search + "%," +
          "name.ilike." + "%" + options.search + "%," +
          "community.ilike." + "%" + options.search + "%," +
          "lga.ilike." + "%" + options.search + "%," +
          "state.ilike." + "%" + options.search + "%"
        );
      }

      if (options.sort === "oldest") query = query.order("created_at", { ascending: true });
      else if (options.sort === "updated") query = query.order("updated_at", { ascending: false });
      else query = query.order("created_at", { ascending: false });

      var offset = Number(options.offset) || 0;
      var limit = Number(options.limit) || 8;
      return query.range(offset, offset + limit - 1);
    }).then(function (result) {
      if (!result) return [];
      if (result.error) throw result.error;
      return (result.data || []).map(normalizeSource);
    });
  }

  function getPublicReport(id) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!window.AquaVanguardSupabase.isConfigured() || !client) return null;
      return client
        .from("reports")
        .select("id,public_id,water_source_id,title,observations,preliminary_risk,risk_reasons,status,visibility,created_at,updated_at")
        .eq("visibility", "public")
        .or("id.eq." + id + ",public_id.eq." + id)
        .maybeSingle();
    }).then(function (result) {
      if (!result) return null;
      if (result.error) throw result.error;
      return result.data ? normalizePublicReport(result.data) : null;
    });
  }

  function processQueue() {
    var queue = readQueue();
    if (!queue.length) return Promise.resolve({ synced: 0, remaining: 0 });
    return window.AquaVanguardSupabase.initialize().then(function () {
      if (!window.AquaVanguardSupabase.isConfigured()) {
        return { synced: 0, remaining: queue.length };
      }
      var remaining = [];
      var synced = 0;
      return queue.reduce(function (chain, item) {
        return chain.then(function () {
          var duplicate = item.report.idempotencyKey;
          return submitReport(item.report).then(function () {
            synced += 1;
            void duplicate;
          }).catch(function (error) {
            item.status = "failed";
            item.attempts = (item.attempts || 0) + 1;
            item.lastError = error.message || "Submission failed";
            remaining.push(item);
          });
        });
      }, Promise.resolve()).then(function () {
        writeQueue(remaining);
        return { synced: synced, remaining: remaining.length };
      });
    });
  }

  function listOwnReports() {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      var user = window.AquaVanguardSupabase.getUser();
      if (!window.AquaVanguardSupabase.isConfigured() || !client) return [];
      if (!user) throw new Error("Sign in to view your reports.");
      return client
        .from("reports")
        .select("id,public_id,water_source_id,title,observations,preliminary_risk,risk_reasons,status,visibility,created_at,updated_at")
        .eq("reporter_id", user.id)
        .order("created_at", { ascending: false });
    }).then(function (result) {
      if (!result) return [];
      if (result.error) throw result.error;
      return (result.data || []).map(normalizePublicReport);
    });
  }

  function uploadEvidence(bucket, file) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      var user = window.AquaVanguardSupabase.getUser();
      if (!client || !user) throw new Error("Sign in is required to upload evidence.");
      var allowedBuckets = [
        "community-observation-evidence",
        "follow-up-evidence",
        "verification-documents",
        "verifier-credential-documents"
      ];
      if (allowedBuckets.indexOf(bucket) === -1) throw new Error("Unknown evidence bucket.");
      if (!file) throw new Error("Choose a file to upload.");
      if (file.size > 10 * 1024 * 1024) throw new Error("Evidence must be 10 MB or smaller.");
      var allowedTypes = ["image/jpeg", "image/png", "image/webp", "application/pdf"];
      if (allowedTypes.indexOf(file.type) === -1) {
        throw new Error("Evidence must be JPEG, PNG, WebP, or PDF.");
      }
      var extension = (file.name.split(".").pop() || "bin").replace(/[^a-z0-9]/gi, "").toLowerCase();
      var path = user.id + "/" + Date.now().toString(36) + "-" +
        Math.random().toString(36).slice(2, 10) + "." + extension;
      return client.storage.from(bucket).upload(path, file, {
        cacheControl: "3600",
        upsert: false,
        contentType: file.type
      }).then(function (result) {
        if (result.error) throw result.error;
        return { path: path, bucket: bucket };
      });
    });
  }

  function submitObservation(sourceId, reportId, observationType, observations, evidencePath) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!client) throw new Error("Shared reporting is not configured.");
      return client.rpc("submit_community_observation", {
        p_source_id: sourceId,
        p_report_id: reportId || null,
        p_observation_type: observationType,
        p_observations: observations,
        p_evidence_path: evidencePath || null
      });
    }).then(function (result) {
      if (result.error) throw result.error;
      return result.data;
    });
  }

  function submitFollowUp(sourceId, reportId, parameter, measurementValue, units, testingMethod, evidencePath) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!client) throw new Error("Shared reporting is not configured.");
      return client.rpc("submit_follow_up", {
        p_source_id: sourceId,
        p_report_id: reportId || null,
        p_parameter: parameter,
        p_measurement_value: measurementValue,
        p_units: units || null,
        p_testing_method: testingMethod || null,
        p_evidence_path: evidencePath || null
      });
    }).then(function (result) {
      if (result.error) throw result.error;
      return result.data;
    });
  }

  function subscribeToSource(sourceId, enabled) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      var user = window.AquaVanguardSupabase.getUser();
      if (!client || !user) throw new Error("Sign in is required to manage subscriptions.");
      if (enabled === false) {
        return client
          .from("report_subscriptions")
          .delete()
          .eq("water_source_id", sourceId)
          .eq("user_id", user.id);
      }
      return client
        .from("report_subscriptions")
        .upsert({
          water_source_id: sourceId,
          user_id: user.id,
          notifications_enabled: true
        }, { onConflict: "water_source_id,user_id" });
    }).then(function (result) {
      if (result && result.error) throw result.error;
      return true;
    });
  }

  function listNotifications() {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      var user = window.AquaVanguardSupabase.getUser();
      if (!client || !user) return [];
      return client
        .from("notifications")
        .select("id,water_source_id,report_id,event_type,event_key,title,body,is_read,created_at")
        .eq("user_id", user.id)
        .order("created_at", { ascending: false })
        .limit(50);
    }).then(function (result) {
      if (!result) return [];
      if (result.error) throw result.error;
      return result.data || [];
    });
  }

  function markNotificationRead(notificationId) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!client) throw new Error("Shared reporting is not configured.");
      return client.rpc("mark_notification_read", { p_notification_id: notificationId });
    }).then(function (result) {
      if (result.error) throw result.error;
      return true;
    });
  }

  function submitVerifierCredentials(verifierName, professionalRole, credentials, documentPath, organizationId) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!client) throw new Error("Shared reporting is not configured.");
      return client.rpc("submit_verifier_credentials", {
        p_verifier_name: verifierName,
        p_professional_role: professionalRole,
        p_credentials: credentials,
        p_document_path: documentPath,
        p_organization_id: organizationId || null
      });
    }).then(function (result) {
      if (result.error) throw result.error;
      return result.data;
    });
  }

  function submitVerification(options) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!client) throw new Error("Shared verification is not configured.");
      return client.rpc("submit_verification", {
        p_source_id: options.sourceId,
        p_verifier_credential_id: options.credentialId,
        p_verification_method: options.method,
        p_sample_collected_at: options.sampleCollectedAt || null,
        p_assessment_date: options.assessmentDate,
        p_laboratory_name: options.laboratoryName || null,
        p_limitations: options.limitations || null,
        p_supporting_document_path: options.documentPath || null,
        p_parameters: options.parameters || []
      });
    }).then(function (result) {
      if (result.error) throw result.error;
      return result.data;
    });
  }

  function updateBasicProfile(displayName) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!client) throw new Error("Shared account services are not configured.");
      return client.rpc("update_basic_profile", { p_display_name: displayName });
    }).then(function (result) {
      if (result.error) throw result.error;
      return true;
    });
  }

  function getPrivateEvidence(bucket, rpcName, recordId) {
    return window.AquaVanguardSupabase.initialize().then(function () {
      var client = window.AquaVanguardSupabase.getClient();
      if (!client) throw new Error("Shared storage is not configured.");
      var params = {};
      if (rpcName === "get_observation_evidence_path") params.p_observation_id = recordId;
      if (rpcName === "get_follow_up_evidence_path") params.p_follow_up_id = recordId;
      if (rpcName === "get_verification_document_path") params.p_verification_id = recordId;
      if (rpcName === "get_verifier_credential_document_path") params.p_credential_id = recordId;
      return client.rpc(rpcName, params);
    }).then(function (result) {
      if (result.error) throw result.error;
      if (!result.data) return null;
      var client = window.AquaVanguardSupabase.getClient();
      return client.storage.from(bucket).createSignedUrl(result.data, 300);
    }).then(function (result) {
      if (result && result.error) throw result.error;
      return result && result.data ? result.data.signedUrl : null;
    });
  }

  window.AquaVanguardSharedStore = {
    submitReport: submitReport,
    findSources: findSources,
    registerSource: registerSource,
    getPublicSource: getPublicSource,
    listSourceReports: listSourceReports,
    listSourceTimeline: listSourceTimeline,
    listPublicReports: listPublicReports,
    getPublicReport: getPublicReport,
    listOwnReports: listOwnReports,
    uploadEvidence: uploadEvidence,
    submitObservation: submitObservation,
    submitFollowUp: submitFollowUp,
    subscribeToSource: subscribeToSource,
    listNotifications: listNotifications,
    markNotificationRead: markNotificationRead,
    submitVerifierCredentials: submitVerifierCredentials,
    submitVerification: submitVerification,
    updateBasicProfile: updateBasicProfile,
    getPrivateEvidence: getPrivateEvidence,
    queueReport: queueReport,
    readQueue: readQueue,
    processQueue: processQueue
  };
})();
