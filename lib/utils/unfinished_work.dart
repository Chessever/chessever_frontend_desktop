/// Counts the reader's actions that are not saved yet, from the tap until the
/// server has them. A like first looks up the game and writes it afterwards,
/// so no single request says whether it is done.
///
/// The website asks before it reloads the page (lib/web/web_auto_update.dart).
abstract final class UnfinishedWork {
  static int _count = 0;

  static bool get any => _count > 0;

  /// Counts from this call until the returned function is called.
  static void Function() begin() {
    _count++;
    var open = true;
    return () {
      if (!open) return;
      open = false;
      _count--;
    };
  }

  /// Runs [action] and counts it until it has finished or failed.
  static Future<T> track<T>(Future<T> Function() action) async {
    final done = begin();
    try {
      return await action();
    } finally {
      done();
    }
  }
}
