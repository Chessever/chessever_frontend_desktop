import 'direct_broadcast_transport.dart';

DirectBroadcastTransport createTransport() => _StubDirectBroadcastTransport();

class _StubDirectBroadcastTransport implements DirectBroadcastTransport {
  @override
  Future<DirectBroadcastStreamConnection> open(
    Uri uri, {
    Duration connectTimeout = const Duration(seconds: 6),
  }) => throw UnsupportedError('Direct broadcast streams require web or io.');

  @override
  Future<bool> postViewport(
    Uri uri, {
    required String streamId,
    required String? boards,
    Duration timeout = const Duration(seconds: 5),
  }) => throw UnsupportedError('Direct broadcast streams require web or io.');
}
