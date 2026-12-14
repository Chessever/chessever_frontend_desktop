// Desktop only: reads where a task is from the progress text that
// `PlayerWorkspaceRepository` and `PlayerWorkspaceNotifier` report. Kept
// apart from the shared core (`import_job_model.dart`), which knows nothing
// of either app.

import 'import_job_model.dart';

int? _count(String raw) => int.tryParse(raw.replaceAll(RegExp(r'[,\s]'), ''));

/// What the workspace's progress text says about where a task is. The text
/// is built by `PlayerWorkspaceRepository` and `PlayerWorkspaceNotifier`, so
/// this stays in step with them; `import_job_test.dart` pins every message.
class ImportProgressSignal {
  const ImportProgressSignal({
    required this.phase,
    this.fetchStep,
    this.prepared,
    this.expected,
    this.received,
    this.readFraction,
  });

  final ImportPhase phase;
  final ImportFetchStep? fetchStep;
  final int? prepared;

  /// The server's own listing, exact for an unfiltered selection.
  final int? expected;

  /// Games in hand: the body was received.
  final int? received;
  final double? readFraction;
}

ImportProgressSignal importSignalForMessage(
  ImportSource source,
  String message, {
  double? fraction,
}) {
  final lower = message.toLowerCase().trim();
  if (source == ImportSource.pgnFile) {
    final reading =
        lower.startsWith('scanning') ||
        lower.startsWith('reading pgn') ||
        lower.startsWith('importing games') ||
        lower.startsWith('preparing pgn') ||
        lower.startsWith('pgn ready');
    return ImportProgressSignal(
      phase: ImportPhase.parsing,
      readFraction: reading ? fraction : null,
    );
  }
  if (lower.startsWith('preparing downloaded') ||
      lower.startsWith('saving') ||
      lower.startsWith('checking existing') ||
      lower.startsWith('finaliz') ||
      lower.startsWith('importing') ||
      lower.startsWith('downloaded pgn saved')) {
    return const ImportProgressSignal(phase: ImportPhase.parsing);
  }
  final prepared = RegExp(
    r'([\d,]+)\s+games received so far',
  ).firstMatch(message);
  final listed = RegExp(r'([\d,]+)\s+currently listed by').firstMatch(message);
  if (prepared != null || listed != null || lower.contains('preparing')) {
    if (source == ImportSource.chessever) {
      return const ImportProgressSignal(
        phase: ImportPhase.fetching,
        fetchStep: ImportFetchStep.gathering,
      );
    }
    // A 202 with no progress yet: the warm job waits in the server's queue
    // or is still checking the cache (contract 2.6). With a count it is
    // collecting.
    return ImportProgressSignal(
      phase: ImportPhase.fetching,
      fetchStep:
          prepared == null
              ? ImportFetchStep.serverQueue
              : ImportFetchStep.serverPreparing,
      prepared: prepared == null ? null : _count(prepared.group(1)!),
      expected: listed == null ? null : _count(listed.group(1)!),
    );
  }
  // A streamed body: headers are in, games are arriving.
  final receiving = RegExp(r'receiving ([\d,]+) games').firstMatch(message);
  if (receiving != null) {
    return ImportProgressSignal(
      phase: ImportPhase.fetching,
      fetchStep: ImportFetchStep.receiving,
      expected: _count(receiving.group(1)!),
    );
  }
  final finished = RegExp(
    r'\(([\d,]+) games\)|downloaded ([\d,]+) games',
  ).firstMatch(message);
  if (finished != null) {
    return ImportProgressSignal(
      phase: ImportPhase.fetching,
      fetchStep: ImportFetchStep.receiving,
      received: _count(finished.group(1) ?? finished.group(2)!),
    );
  }
  if (source == ImportSource.chessever) {
    return const ImportProgressSignal(
      phase: ImportPhase.fetching,
      fetchStep: ImportFetchStep.gathering,
    );
  }
  // "checking source cache", "Preparing Lichess sync": the request is out
  // and nothing has been reported yet.
  return const ImportProgressSignal(
    phase: ImportPhase.fetching,
    fetchStep: ImportFetchStep.serverQueue,
  );
}
