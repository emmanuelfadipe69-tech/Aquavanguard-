(function () {
  "use strict";

  var sdkUrl = "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/dist/umd/supabase.js";
  var state = {
    client: null,
    configured: false,
    session: null,
    user: null,
    ready: null
  };

  function getConfig() {
    var config = window.__AQUAVANGUARD_SUPABASE_CONFIG__;
    if (!config || !config.url || !config.publishableKey) return null;
    return config;
  }

  function loadSdk() {
    if (window.supabase && window.supabase.createClient) {
      return Promise.resolve(window.supabase);
    }
    return new Promise(function (resolve, reject) {
      var existing = document.querySelector('script[data-aqv-supabase-sdk]');
      if (existing) {
        existing.addEventListener("load", function () {
          resolve(window.supabase);
        }, { once: true });
        existing.addEventListener("error", function () {
          reject(new Error("The Supabase browser SDK could not load."));
        }, { once: true });
        return;
      }
      var script = document.createElement("script");
      script.src = sdkUrl;
      script.async = true;
      script.crossOrigin = "anonymous";
      script.dataset.aqvSupabaseSdk = "true";
      script.addEventListener("load", function () {
        resolve(window.supabase);
      }, { once: true });
      script.addEventListener("error", function () {
        reject(new Error("The Supabase browser SDK could not load."));
      }, { once: true });
      document.head.appendChild(script);
    });
  }

  function initialize() {
    if (state.ready) return state.ready;
    state.ready = new Promise(function (resolve, reject) {
      var config = getConfig();
      if (!config) {
        state.configured = false;
        resolve(state);
        return;
      }
      loadSdk().then(function (sdk) {
        state.client = sdk.createClient(config.url, config.publishableKey, {
          auth: {
            persistSession: true,
            autoRefreshToken: true,
            detectSessionInUrl: true
          }
        });
        state.configured = true;
        return state.client.auth.getSession();
      }).then(function (sessionResult) {
        if (sessionResult && sessionResult.error) throw sessionResult.error;
        if (sessionResult && sessionResult.data) {
          state.session = sessionResult.data.session;
          state.user = state.session ? state.session.user : null;
        }
        if (state.client) {
          state.client.auth.onAuthStateChange(function (_event, session) {
            state.session = session;
            state.user = session ? session.user : null;
            window.dispatchEvent(new CustomEvent("aqv-auth-change", {
              detail: { session: session, user: state.user }
            }));
          });
        }
        resolve(state);
      }).catch(function (error) {
        console.error("AquaVanguard Supabase initialization failed:", error);
        reject(error);
      });
    });
    return state.ready;
  }

  function signUp(email, password, displayName) {
    return initialize().then(function () {
      if (!state.configured || !state.client) throw new Error("Shared account services are not configured.");
      return state.client.auth.signUp({
        email: email,
        password: password,
        options: { data: { display_name: displayName || "" } }
      });
    }).then(function (result) {
      if (result.error) throw result.error;
      if (result.data && result.data.session && displayName) {
        return state.client.rpc("update_basic_profile", {
          p_display_name: displayName
        }).then(function (profileResult) {
          if (profileResult.error) throw profileResult.error;
          updateSession(result.data.session);
          return result;
        });
      }
      if (result.data) updateSession(result.data.session);
      return result;
    });
  }

  function signIn(email, password) {
    return initialize().then(function () {
      if (!state.configured || !state.client) throw new Error("Shared account services are not configured.");
      return state.client.auth.signInWithPassword({ email: email, password: password });
    }).then(function (result) {
      if (result.error) throw result.error;
      updateSession(result.data.session);
      return result;
    });
  }

  function signOut() {
    return initialize().then(function () {
      if (!state.configured || !state.client) throw new Error("Shared account services are not configured.");
      return state.client.auth.signOut();
    }).then(function (result) {
      if (result.error) throw result.error;
      updateSession(null);
      return result;
    });
  }

  function resetPassword(email) {
    return initialize().then(function () {
      if (!state.configured || !state.client) throw new Error("Shared account services are not configured.");
      var redirectUrl = window.location.origin + window.location.pathname + "?auth=recovery";
      return state.client.auth.resetPasswordForEmail(email, { redirectTo: redirectUrl });
    });
  }

  function updatePassword(newPassword) {
    return initialize().then(function () {
      if (!state.configured || !state.client) throw new Error("Shared account services are not configured.");
      return state.client.auth.updateUser({ password: newPassword });
    });
  }

  function signInWithGoogle() {
    return initialize().then(function () {
      if (!state.configured || !state.client) throw new Error("Shared account services are not configured.");
      var redirectUrl = window.location.origin + window.location.pathname;
      return state.client.auth.signInWithOAuth({
        provider: "google",
        options: { redirectTo: redirectUrl }
      });
    });
  }

  function updateSession(session) {
    state.session = session || null;
    state.user = session ? session.user : null;
    window.dispatchEvent(new CustomEvent("aqv-auth-change", {
      detail: { session: state.session, user: state.user }
    }));
  }

  window.AquaVanguardSupabase = {
    initialize: initialize,
    isConfigured: function () { return state.configured; },
    getClient: function () { return state.client; },
    getUser: function () { return state.user; },
    getSession: function () { return state.session; },
    signUp: signUp,
    signIn: signIn,
    signOut: signOut,
    signInWithGoogle: signInWithGoogle,
    resetPassword: resetPassword,
    updatePassword: updatePassword
  };

  window.addEventListener("load", function () {
    initialize().catch(function (error) {
      window.dispatchEvent(new CustomEvent("aqv-supabase-error", {
        detail: { message: error.message }
      }));
    });
  });
})();
