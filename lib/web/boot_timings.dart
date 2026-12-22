/// How long each boot step took, in milliseconds from the start of the boot
/// (docs/web_analytics.md, "Boot timings").
class BootTimings {
  BootTimings(this._elapsedMs);

  final int Function() _elapsedMs;
  final Map<String, int> values = <String, int>{};

  void record(String step) => values[step] = _elapsedMs();

  /// Records [step] the moment [ready] answers true, however long the boot
  /// waits for something else before it reads the answer. A step that is not
  /// ready, or fails, records nothing.
  Future<bool> recordWhenReady(String step, Future<bool> ready) async {
    final done = await ready;
    if (done) record(step);
    return done;
  }
}
