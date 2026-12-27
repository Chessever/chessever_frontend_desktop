/// An open browser picture-in-picture window rendering one Flutter view.
///
/// Shared by the browser implementation and the native stub so callers (and
/// tests) can hold one type on every platform.
abstract interface class BrowserPictureInPictureWindow {
  /// The Flutter view drawn inside the window.
  int get viewId;

  bool get isOpen;

  /// Completes once, however the window went away: [close], the window's own
  /// close button, or the browser replacing it with another PiP window.
  Future<void> get closed;

  void setTitle(String title);

  /// Match the host document to the board, including system mode changes.
  void setLightMode(bool light);

  /// Brings the page that opened the window forward, where the browser
  /// allows it.
  void focusOpener();

  Future<void> close();
}
