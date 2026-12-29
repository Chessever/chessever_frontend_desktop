import 'direct_stream_switch_stub.dart'
    if (dart.library.js_interop) 'direct_stream_switch_web.dart'
    as impl;

/// Compile-time kill switch for direct broadcast streaming.
const bool directStreamBuildEnabled = bool.fromEnvironment(
  'DIRECT_BROADCAST_STREAM',
  defaultValue: true,
);

/// Default state for direct broadcast streaming, combining the build flag with
/// the Worker-injected `<meta name="chessever-direct-stream" content="off">`
/// off switch on the web.
bool directStreamSwitchDefault() =>
    directStreamBuildEnabled && impl.directStreamMetaEnabled();
