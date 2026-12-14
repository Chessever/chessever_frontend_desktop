import 'dart:io';

/// Optional [Process] extension for transports that already produce decoded
/// text lines (such as the Web Worker Stockfish bridge) so [UciEngine] can
/// consume lines directly without round-tripping strings through UTF-8 encode,
/// UTF-8 decode, and [LineSplitter].
abstract interface class DirectLineProcess implements Process {
  Stream<String> get stdoutLines;
}
