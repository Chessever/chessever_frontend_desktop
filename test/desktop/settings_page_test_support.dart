import 'dart:async';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/panes/settings/settings_account_sections.dart';
import 'package:chessever/desktop/panes/settings/settings_board_sections.dart';
import 'package:chessever/desktop/panes/settings/settings_system_sections.dart';
import 'package:chessever/desktop/services/desktop_updater_state.dart';
import 'package:chessever/desktop/services/play/play_profile_repository.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/settings_account.dart';
import 'package:chessever/providers/app_version_provider.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/providers/auto_pin_preferences_provider.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/authentication/auth_repository.dart';
import 'package:chessever/repository/authentication/model/app_user.dart';
import 'package:chessever/repository/authentication/model/auth_state.dart';
import 'package:chessever/repository/local_storage/auto_pin_preferences/auto_pin_preferences_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Every write the page makes, as `method:value`, in order.
final settingsWrites = <String>[];

enum SettingsPreviewAccount { signedOut, guest, free, premium }

class SettingsPreviewState {
  const SettingsPreviewState({
    this.account = SettingsPreviewAccount.free,
    this.subscription,
    this.board = const BoardSettingsNew(),
    this.engine,
    this.update = const DesktopUpdateState.idle(),
    this.backend = true,
  });

  final SettingsPreviewAccount account;
  final SubscriptionState? subscription;
  final BoardSettingsNew board;
  final EngineSettings? engine;
  final DesktopUpdateState update;
  final bool backend;
}

List<Override> settingsPreviewOverrides(SettingsPreviewState s) {
  final account = switch (s.account) {
    SettingsPreviewAccount.signedOut => null,
    SettingsPreviewAccount.guest => const SettingsAccount(
      userId: 'guest-1',
      isAnonymous: true,
    ),
    _ => const SettingsAccount(
      userId: 'user-1',
      isAnonymous: false,
      email: 'magnus.reader@example.com',
      displayName: 'Magnus Reader',
      signInProvider: 'google',
    ),
  };
  final subscription =
      s.subscription ??
      (s.account == SettingsPreviewAccount.premium
          ? SubscriptionState(
            isSubscribed: true,
            expirationDate: DateTime(2027, 6, 24),
            willRenew: true,
            provider: 'stripe',
          )
          : SubscriptionState());
  final appUser =
      account == null || account.isAnonymous
          ? null
          : AppUser(
            id: 'user-1',
            email: 'magnus.reader@example.com',
            displayName: 'Magnus Reader',
            createdAt: DateTime(2025),
          );
  return [
    settingsBackendAvailableProvider.overrideWithValue(s.backend),
    settingsAccountProvider.overrideWith(() => _Account(account)),
    settingsAiSharingProvider.overrideWith((ref, id) async => false),
    settingsEngineStatusProvider.overrideWith(
      (ref) async => const SettingsEngineInfo(
        SettingsEngineStatus.running,
        path: '/Applications/ChessEver.app/Contents/Resources/stockfish',
      ),
    ),
    appVersionProvider.overrideWith((ref) async => '23.8.1'),
    subscriptionProvider.overrideWith((ref) => _Subscription(subscription)),
    currentUserProvider.overrideWithValue(appUser),
    authStateProvider.overrideWith(() => _Auth(appUser)),
    playUserProfileProvider.overrideWith(
      (ref) => Completer<PlayUserProfile>().future,
    ),
    boardSettingsProviderNew.overrideWith(
      () => RecordingBoardSettings(s.board),
    ),
    engineSettingsProviderNew.overrideWith(
      () => RecordingEngineSettings(s.engine ?? const EngineSettings()),
    ),
    autoPinPreferencesProvider.overrideWith(RecordingAutoPin.new),
    botvinnikEnabledProvider.overrideWith(_BotvinnikOn.new),
    keyboardShortcutsProvider.overrideWith(_DefaultShortcuts.new),
    settingsUpdateStateProvider.overrideWithValue(s.update),
  ];
}

class _Account extends SettingsAccountNotifier {
  _Account(this.account);
  final SettingsAccount? account;

  @override
  SettingsAccount? build() => account;
}

class _Subscription extends SubscriptionNotifier {
  _Subscription(super.initialState) : super.stub();

  @override
  Future<void> refresh() async {}
}

class _Auth extends AuthController {
  _Auth(this.user);
  final AppUser? user;

  @override
  Future<AppAuthState> build() async =>
      user == null
          ? const AppAuthState.unauthenticated()
          : AppAuthState.authenticated(user!);
}

class _BotvinnikOn extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => true;

  @override
  Future<void> setEnabled(bool enabled) async {
    settingsWrites.add('botvinnik:$enabled');
    state = AsyncData(enabled);
  }
}

class _DefaultShortcuts extends KeyboardShortcutsNotifier {
  @override
  Future<BoardShortcutMap> build() async =>
      BoardShortcutMap(defaultBoardShortcuts());
}

class RecordingBoardSettings extends BoardSettingsNotifierNew {
  RecordingBoardSettings(this.initial);
  final BoardSettingsNew initial;

  BoardSettingsNew get _s => state.valueOrNull ?? initial;
  void _set(String call, BoardSettingsNew next) {
    settingsWrites.add(call);
    state = AsyncData(next);
  }

  @override
  Future<BoardSettingsNew> build() async => initial;

  @override
  Future<void> setBoardThemeIndex(int index) async =>
      _set('setBoardThemeIndex:$index', _s.copyWith(boardThemeIndex: index));

  @override
  Future<void> setPieceSetIndex(int index) async =>
      _set('setPieceSetIndex:$index', _s.copyWith(pieceStyleIndex: index));

  @override
  Future<void> toggleSound(bool value) async =>
      _set('toggleSound:$value', _s.copyWith(soundEnabled: value));

  @override
  Future<void> setSoundVolume(
    double value, {
    bool preview = false,
  }) async => _set(
    'setSoundVolume:${value.toStringAsFixed(1)}${preview ? ':preview' : ''}',
    _s.copyWith(soundVolume: value),
  );

  @override
  Future<void> setSoundThemeIndex(int index, {bool preview = true}) async =>
      _set(
        'setSoundThemeIndex:$index${preview ? ':preview' : ''}',
        _s.copyWith(soundThemeIndex: index),
      );

  @override
  Future<void> toggleFigurine(bool value) async =>
      _set('toggleFigurine:$value', _s.copyWith(useFigurine: value));

  @override
  Future<void> toggleNotationInline(bool value) async =>
      _set('toggleNotationInline:$value', _s.copyWith(notationInline: value));

  @override
  Future<void> toggleRawPgnMode(bool value) async =>
      _set('toggleRawPgnMode:$value', _s.copyWith(rawPgnMode: value));

  @override
  Future<void> setGamesListViewModeIndex(int index) async => _set(
    'setGamesListViewModeIndex:$index',
    _s.copyWith(gamesListViewModeIndex: index),
  );

  @override
  Future<void> toggleEvaluationBar(bool value) async =>
      _set('toggleEvaluationBar:$value', _s.copyWith(showEvaluationBar: value));

  @override
  Future<void> toggleMoveNavigation(bool value) async => _set(
    'toggleMoveNavigation:$value',
    _s.copyWith(showMoveNavigation: value),
  );
}

class RecordingEngineSettings extends EngineSettingsNotifierNew {
  RecordingEngineSettings(this.initial);
  final EngineSettings initial;

  EngineSettings get _s => state.valueOrNull ?? initial;
  void _set(String call, EngineSettings next) {
    settingsWrites.add(call);
    state = AsyncData(next);
  }

  @override
  Future<EngineSettings> build() async => initial;

  @override
  Future<void> toggleTobyBar(bool value) async =>
      _set('toggleTobyBar:$value', _s.copyWith(showTobyBar: value));

  @override
  Future<void> toggleEngineGauge(bool value) async =>
      _set('toggleEngineGauge:$value', _s.copyWith(showEngineGauge: value));

  @override
  Future<void> setSearchTimeIndex(int index) async =>
      _set('setSearchTimeIndex:$index', _s.copyWith(searchTimeIndex: index));

  @override
  Future<void> setMaxArrowsOnBoard(int index) async =>
      _set('setMaxArrowsOnBoard:$index', _s.copyWith(maxArrowsOnBoard: index));
}

class RecordingAutoPin extends AutoPinPreferencesNotifier {
  @override
  Future<AutoPinPreferences> build() async => AutoPinPreferences.defaults;

  @override
  Future<void> setFavoritePlayersAutoPin(bool enabled) async {
    final value = enabled;
    settingsWrites.add('setFavoritePlayersAutoPin:$value');
  }

  @override
  Future<void> setCountrymenAutoPin(bool enabled) async {
    final value = enabled;
    settingsWrites.add('setCountrymenAutoPin:$value');
  }
}
