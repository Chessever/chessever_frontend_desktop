/// A bundled page shown in a frame of its own: an iframe in the browser, the
/// system web view on desktop. Nothing of it loads before the frame is built.
enum FramedPage {
  board(
    folder: 'board_3d',
    meta: 'chessever-board-3d-root',
    channel: 'Board3D',
    title: 'Chessever 3D board',
  ),
  eventsGlobe(
    folder: 'events_globe',
    meta: 'chessever-events-globe-root',
    channel: 'EventsGlobe',
    title: 'Events on the globe',
  );

  const FramedPage({
    required this.folder,
    required this.meta,
    required this.channel,
    required this.title,
  });

  /// Its folder under `assets/`.
  final String folder;

  /// The tag in the website's index.html that names its published folder.
  final String meta;

  /// The page's way to the app on desktop; `window.receive<channel>` is the
  /// way back.
  final String channel;
  final String title;
}
