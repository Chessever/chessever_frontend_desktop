{{flutter_js}}
try {
  {{flutter_build_config}}
} catch (error) {
  // The Dart feature check in the generated config calls WebAssembly.validate
  // before loader.load. Some embedded browsers disable the API completely.
  if (!window._flutter || !window._flutter.buildConfig) throw error;
  window._flutter.supportsDart2Wasm = false;
}

// Same as Flutter's generated bootstrap, plus removing the "Loading" text in
// index.html once the engine is ready to draw.
//
// Flutter enables the Wasm build only on Chromium by default and sends Firefox
// and Safari to the JavaScript build, which cannot run this app (dartchess
// needs 64-bit integers). Allow capable versions of both to try Wasm.
//
// The JavaScript build is dropped from the candidates: all it could do is
// draw the unsupported-browser notice (lib/web/web_unsupported_browser.dart),
// and reaching that cost ~9 MB (main.dart.js plus canvaskit.wasm). A browser
// the Wasm build cannot run now gets the same notice as plain HTML.
_flutter.buildConfig.builds = _flutter.buildConfig.builds.filter(
  function (build) { return build.compileTarget === "dart2wasm"; },
);

// The boot is retried at most twice per tab before the failure is shown. The
// key holds "<time of the last retry>/<retries so far>", so a later failure in
// the same tab (another deploy, minutes on) gets its own retries, and failures
// in a row never loop.
var BOOT_RETRY_KEY = "chessever.boot.retry";
var BOOT_RETRY_WINDOW_MS = 2 * 60 * 1000;
var BOOT_MAX_RETRIES = 2;
var BOOT_REFETCH_TIMEOUT_MS = 5000;
var BOOT_FILES_WAIT_MS = 30 * 1000;
var BOOT_FILES_POLL_MS = 2000;

function readBootRetry() {
  try {
    var parts = (window.sessionStorage.getItem(BOOT_RETRY_KEY) || "").split("/");
    var time = Number(parts[0]) || 0;
    // Builds before the count stored the time alone, after their one retry.
    return { time: time, count: time ? Number(parts[1]) || 1 : 0 };
  } catch (_) {
    return null;
  }
}

function writeBootRetry(value) {
  try {
    if (value) {
      window.sessionStorage.setItem(BOOT_RETRY_KEY, String(value));
    } else {
      window.sessionStorage.removeItem(BOOT_RETRY_KEY);
    }
    return true;
  } catch (_) {
    return false;
  }
}

window.addEventListener("flutter-first-frame", function () {
  writeBootRetry(0);
}, { once: true });

function showBootMessage(title, body, actions) {
  var boot = document.getElementById("boot");
  if (!boot) return;
  boot.className = "message";
  boot.setAttribute("role", "alert");
  boot.removeAttribute("aria-label");
  boot.innerHTML = '<div><p class="boot-brand">ChessEver</p><h1>' + title +
    "</h1><p>" + body + "</p></div>";
  if (!actions) return;
  var row = document.createElement("div");
  row.className = "boot-actions";
  var reload = document.createElement("button");
  reload.type = "button";
  reload.textContent = "Reload";
  reload.addEventListener("click", function () {
    writeBootRetry(0);
    window.location.reload();
  });
  row.appendChild(reload);
  var download = document.createElement("a");
  download.href = "https://chessever.com/download";
  download.textContent = "Get the desktop app";
  row.appendChild(download);
  boot.firstChild.appendChild(row);
  reload.focus();
}

// Reads the page past the browser cache and requests every app file it names.
// `files` is null while one of them is missing.
function fetchAppFiles(onPage) {
  // Read the whole page so the browser cache keeps the fresh copy.
  return fetch(window.location.href, { cache: "reload", credentials: "same-origin" })
    .then(function (response) { return response.text(); })
    .then(function (html) {
      if (onPage) onPage();
      var names = html.match(/main\.dart\.[0-9a-f]{8}\.(?:mjs|wasm)/g) || [];
      names = names.filter(function (name, i) { return names.indexOf(name) === i; });
      return Promise.all(names.map(function (name) {
        return fetch(name).catch(function () { return null; });
      })).then(function (files) {
        var ok = files.every(function (file) { return file && file.ok; });
        return { names: names, files: ok ? files : null };
      });
    });
}

function readAll(files) {
  return Promise.all(files.map(function (file) { return file.arrayBuffer(); }));
}

// For a long-open tab about to reload by itself (lib/web/web_auto_update.dart):
// resolves to true once the files of another build are in the browser cache.
window.__chesseverNewBuildReady = function () {
  var running = _flutter.buildConfig.builds.map(function (build) {
    return build.mainWasmPath;
  });
  return fetchAppFiles().then(function (app) {
    var wasm = app.names.filter(function (name) { return /\.wasm$/.test(name); });
    if (!app.files || !wasm.length || running.indexOf(wasm[0]) >= 0) return false;
    return readAll(app.files).then(function () { return true; });
  }).catch(function () { return false; });
};

// Counts the changes on their way to the database, so that a reload never cuts
// one off. Reads through database functions are also POST and are left out;
// the app counts the actions behind those itself (lib/utils/unfinished_work.dart).
var pendingWrites = 0;
window.__chesseverTrackWrites = function () {
  var send = window.fetch;
  window.__chesseverTrackWrites = function () {};
  window.fetch = function (input, init) {
    var method = ((init && init.method) || (input && input.method) || "GET").toUpperCase();
    var url = String((input && input.url) || input);
    var response = send.apply(window, arguments);
    if (/^(PUT|PATCH|DELETE)$/.test(method) ||
        (method === "POST" && /\/rest\/v1\/(?!rpc\/)/.test(url))) {
      pendingWrites++;
      var done = function () { pendingWrites--; };
      response.then(done, done);
    }
    return response;
  };
};
window.__chesseverSending = function () { return pendingWrites > 0; };

// A deploy replaces the hashed main.dart.<hash>.wasm/.mjs files, and for up to
// about a minute some Cloudflare servers still run the version before it. A
// page can then name a file that the server asked for it does not have (404),
// in either direction, and an immediate reload can meet the same server. So
// read the page again, past the browser cache, until every app file it names
// downloads, and only then reload: the files are served as immutable, so the
// reload takes them from the browser cache. Returns false when out of retries.
function retryBoot() {
  var last = readBootRetry();
  if (last === null) return false; // No storage: no loop guard, no retry.
  var recent = last.time && Date.now() - last.time < BOOT_RETRY_WINDOW_MS;
  var count = recent ? last.count + 1 : 1;
  if (count > BOOT_MAX_RETRIES) return false;
  if (!writeBootRetry(Date.now() + "/" + count)) return false;
  var reloaded = false;
  var reload = function () {
    if (reloaded) return;
    reloaded = true;
    writeBootRetry(Date.now() + "/" + count);
    window.location.reload();
  };
  // A stalled refetch must not leave "Loading" on screen: reload anyway.
  var timer = window.setTimeout(reload, BOOT_REFETCH_TIMEOUT_MS);
  var waiting = false;
  var check = function () {
    if (reloaded) return;
    fetchAppFiles(function () {
      if (waiting) return;
      waiting = true;
      window.clearTimeout(timer);
      timer = window.setTimeout(reload, BOOT_FILES_WAIT_MS);
    })
      .then(function (app) {
        if (!app.files) {
          window.setTimeout(check, BOOT_FILES_POLL_MS);
          return;
        }
        // All there: a slow download may take longer than the wait.
        window.clearTimeout(timer);
        return readAll(app.files).then(reload);
      })
      .catch(reload);
  };
  check();
  return true;
}

_flutter.loader.load({
  config: { wasmAllowList: { gecko: true, webkit: true } },
  onEntrypointLoaded: async function (engineInitializer) {
    // The SDK invokes this callback without awaiting the returned promise.
    // A rejection here will not reach loader.load().catch below.
    try {
      const appRunner = await engineInitializer.initializeEngine();
      // Only this object can add the second Flutter view for picture in picture.
      window.__chesseverFlutterApp = await appRunner.runApp();
    } catch (error) {
      // App initialization may already have started. Offer manual recovery
      // instead of automatically replaying navigation or sign-in callbacks.
      handleBootFailure(error, false);
    }
  },
}).catch(handleBootFailure);

function handleBootFailure(error, retry = true) {
  console.error(error);
  // Once the app has drawn, #boot is gone: leave the running app alone.
  if (!document.getElementById("boot")) return;
  // flutter.js throws this when no candidate build suits the browser.
  if (/could not find a build compatible/.test(String(error && error.message))) {
    showBootMessage(
      "This browser cannot run ChessEver.",
      "Use Chrome or Edge 137+, Firefox 147+, or Safari 26.2+ " +
        "(iOS or iPadOS 26.2+). Get the desktop app at " +
        '<a href="https://chessever.com/download">chessever.com/download</a>.',
    );
    return;
  }
  // Usually a file missing during a deploy (404): wait for it and reload.
  if (retry && retryBoot()) return;
  showBootMessage(
    "ChessEver didn\u2019t start.",
    "Something went wrong while the app was starting. Reloading usually " +
      "fixes it.",
    true,
  );
}
