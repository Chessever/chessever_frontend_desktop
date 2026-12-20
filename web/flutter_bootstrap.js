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

// The boot is retried once per tab before the failure is shown. Its key
// holds the time of that retry, so a later failure in the same tab (another
// deploy, minutes on) gets its own retry, and two failures in a row never
// loop.
var BOOT_RETRY_KEY = "chessever.boot.retry";
var BOOT_RETRY_WINDOW_MS = 2 * 60 * 1000;
var BOOT_REFETCH_TIMEOUT_MS = 5000;

function readBootRetry() {
  try {
    return Number(window.sessionStorage.getItem(BOOT_RETRY_KEY)) || 0;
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

// A deploy replaces the hashed main.dart.<hash>.wasm/.mjs files. A page whose
// HTML came from the build before can then ask for a file that is gone (404).
// The next load names the current files, so reload once, after fetching the
// page again past the browser cache. Returns false when it already tried.
function retryBoot() {
  var last = readBootRetry();
  if (last === null) return false; // No storage: no loop guard, no retry.
  var now = Date.now();
  if (last && now - last < BOOT_RETRY_WINDOW_MS) return false;
  if (!writeBootRetry(now)) return false;
  var reloaded = false;
  var reload = function () {
    if (reloaded) return;
    reloaded = true;
    window.location.reload();
  };
  // A stalled refetch must not leave "Loading" on screen: reload anyway.
  window.setTimeout(reload, BOOT_REFETCH_TIMEOUT_MS);
  try {
    // Read the whole page so the browser cache keeps the fresh copy.
    fetch(window.location.href, { cache: "reload", credentials: "same-origin" })
      .then(function (response) { return response.text(); })
      .then(reload, reload);
  } catch (_) {
    reload();
  }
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
  // Usually a file from the build before a deploy (404); one reload picks
  // up the current build.
  if (retry && retryBoot()) return;
  showBootMessage(
    "ChessEver didn\u2019t start.",
    "Something went wrong while the app was starting. Reloading usually " +
      "fixes it.",
    true,
  );
}
