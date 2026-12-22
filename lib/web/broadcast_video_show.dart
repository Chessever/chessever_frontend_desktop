/// How the browser put a stream on screen.
enum BrowserBroadcastVideoShow {
  /// Not a browser, or a stream it cannot frame: load the site's embed page.
  unsupported,

  /// A new player is loading.
  loading,

  /// The player on screen changed to the stream.
  switched,
}
