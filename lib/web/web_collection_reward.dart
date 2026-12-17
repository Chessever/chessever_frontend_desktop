import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef RewardRequest =
    Future<Map<String, dynamic>> Function(Map<String, String> body);
typedef RewardPresenter =
    Future<String> Function(Future<String> Function(String) prepare);

/// A process-local capability. Never persist, log, or send it to the ad frame.
class VerifiedWebPass {
  VerifiedWebPass(this._token, this.account, this._duration)
    : _elapsed = Stopwatch()..start();
  final String _token;
  final String account;
  final Duration _duration;
  final Stopwatch _elapsed;
  Duration get remaining => _duration - _elapsed.elapsed;
  String? tokenFor(String? viewer) =>
      viewer == account && remaining > Duration.zero ? _token : null;
}

/// Owned by one account generation. A delayed SSV callback can be checked
/// again after dismissing the dialog without playing another ad.
class CollectionRewardFlow {
  CollectionRewardFlow(
    this.account, {
    this.polls = 12,
    this.delay = const Duration(seconds: 2),
  });
  final String account;
  final int polls;
  final Duration delay;
  String? _attempt;
  String? _token;
  Stopwatch? _age;
  bool _busy = false;
  bool _disposed = false;

  bool get pending =>
      _attempt != null && _age!.elapsed < const Duration(minutes: 15);
  void dispose() {
    _disposed = true;
    _clear();
  }

  void _clear() {
    _token = null;
    _attempt = null;
    _age = null;
  }

  bool get hasSignedInSession {
    final user = Supabase.instance.client.auth.currentSession?.user;
    return user != null && !user.isAnonymous && user.id == account;
  }

  Future<Map<String, dynamic>> request(Map<String, String> body) async {
    final client = Supabase.instance.client;
    if (!hasSignedInSession) {
      throw StateError('Account changed');
    }
    // Keep the observed browser event visible in the existing request
    // logs. Never put the token, viewer or attempt ID in the URL.
    final signal = body['signal'];
    final result = await client.functions
        .invoke(
          'rewarded-web',
          body: body,
          queryParameters: signal == null ? null : {'signal': signal},
        )
        .timeout(const Duration(seconds: 7));
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<String> unlock({
    required RewardPresenter present,
    required bool Function() current,
    required void Function(VerifiedWebPass pass) activate,
    required void Function() onPending,
    void Function()? grantLocalTool,
    RewardRequest? send,
  }) async {
    if (_busy || _disposed) return 'unavailable';
    _busy = true;
    final call = send ?? request;
    var signal = 'retry';
    bool valid() => !_disposed && current();
    try {
      if (!pending) {
        _clear();
        final random = Random.secure();
        final token = base64Url
            .encode(List.generate(32, (_) => random.nextInt(256)))
            .replaceAll('=', '');
        String? attempt;
        var localOnly = false;
        final result = await present((unit) async {
          if (!valid()) throw StateError('Account changed');
          final data = await call({
            'action': 'prepare',
            'unit': unit,
            'session_token': token,
          });
          if (valid() &&
              data['status'] == 'disabled' &&
              grantLocalTool != null) {
            localOnly = true;
            return 'local-tool';
          }
          final id = data['attempt_id'];
          if (!valid() ||
              id is! String ||
              !RegExp(
                r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
              ).hasMatch(id)) {
            throw StateError('Invalid attempt');
          }
          attempt = id;
          return id;
        });
        if (!valid()) return 'closed';
        if (localOnly) {
          if (result == 'earned') grantLocalTool!();
          return result;
        }
        if (result != 'dismissed' &&
            result != 'earned' &&
            result != 'completed') {
          return result;
        }
        signal = result;
        if (attempt == null) return 'unavailable';
        _attempt = attempt;
        _token = token;
        _age = Stopwatch()..start();
      }
      onPending();
      // A dismissed frame can still have a signed grant in flight. A
      // skipped ad should not block the viewer for the whole attempt TTL.
      final dismissOnly = signal == 'dismissed';
      final checks = dismissOnly ? min(polls, 3) : polls;
      for (var i = 0; i < checks && valid(); i++) {
        final elapsed = Stopwatch()..start();
        final data = await call({
          'action': 'activate',
          'signal': signal,
          'attempt_id': _attempt!,
          'session_token': _token!,
        });
        if (!valid()) return 'closed';
        if (data['status'] == 'active') {
          final duration = DateTime.parse(
            data['expires_at'] as String,
          ).difference(DateTime.parse(data['server_now'] as String));
          final left = duration - elapsed.elapsed;
          if (duration > const Duration(minutes: 10) || left <= Duration.zero) {
            _clear();
            return 'expired';
          }
          final pass = VerifiedWebPass(_token!, account, left);
          _clear();
          activate(pass);
          return 'earned';
        }
        if (data['status'] == 'expired') {
          _clear();
          return 'expired';
        }
        if (data['status'] != 'pending') break;
        if (i + 1 < checks) await Future<void>.delayed(delay);
      }
      if (dismissOnly) {
        _clear();
        return 'unconfirmed';
      }
      return 'pending';
    } catch (_) {
      return pending ? 'pending' : 'unavailable';
    } finally {
      _busy = false;
    }
  }
}
