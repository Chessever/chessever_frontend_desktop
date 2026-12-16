import 'dart:async';
import 'dart:convert';

import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/utils/board_customization_utils.dart';
import 'package:chessever/utils/chessground_image_cache.dart';
import 'package:chessever/utils/audio_player_service.dart';
import 'package:chessever/utils/sound_preferences.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Board color enum matching index values stored in Supabase (DEPRECATED - kept for migration)
enum BoardColor {
  defaultColor, // index 0
  brown, // index 1
  grey, // index 2
  green, // index 3
  orange, // index 4
  purple, // index 5
  blue, // index 6
  pink, // index 7
}

/// Board settings configuration class
class BoardSettingsNew {
  const BoardSettingsNew({
    this.boardColorIndex = 6,
    int? boardThemeIndex,
    this.showEvaluationBar = true,
    this.soundEnabled = true,
    this.soundThemeIndex = 0,
    this.soundVolume = kDefaultSoundVolume,
    this.chatEnabled = true,
    this.pieceStyleIndex = 0, // Now used for chessground PieceSet
    // GamesListViewMode.chessBoardGrid: game lists open as board-preview
    // grid cards (the rightmost Compact / List / Grid toggle) by default.
    this.gamesListViewModeIndex = 1,
    this.useFigurine =
        false, // Use letters (KQRBN) instead of chess piece symbols by default
    this.notationInline = false,
    this.showMoveNavigation = false,
    this.rawPgnMode = false,
  }) : boardThemeIndex = boardThemeIndex ?? 1,
       hasBoardThemePreference = boardThemeIndex != null;

  /// DEPRECATED: Kept for backwards compatibility migration only
  final int boardColorIndex;

  /// New: Index into kBoardThemes list (chessground themes)
  final int boardThemeIndex;

  /// An explicit Blue must remain distinguishable from the desktop default.
  /// Saving a different setting (e.g. list mode) does not choose a palette.
  final bool hasBoardThemePreference;
  final bool showEvaluationBar;
  final bool soundEnabled;
  final int soundThemeIndex;
  final double soundVolume;
  final bool chatEnabled;

  SoundTheme get soundTheme => SoundTheme.fromIndex(soundThemeIndex);

  /// Index into PieceSet.values (chessground piece sets)
  final int pieceStyleIndex;

  /// Games list view mode: 0=gamesCard, 1=chessBoardGrid, 2=chessBoard
  final int gamesListViewModeIndex;

  /// Use figurine notation (chess piece symbols) instead of letters (K, Q, R, B, N)
  final bool useFigurine;

  /// Notation layout: when true (default) render moves inline; when false use
  /// the indented ladder. Desktop-only preference — not persisted to Supabase.
  final bool notationInline;

  /// Desktop-only visual move navigation under the board. Hidden by default so
  /// the board can use the freed vertical space; keyboard and notation clicks
  /// remain the primary navigation path.
  final bool showMoveNavigation;

  /// Raw PGN mode: notation shows mainline moves only. Variations, comments,
  /// NAG glyphs and source/report annotations stay hidden (the phone app's
  /// setting of the same name). Device-local, like every field here.
  final bool rawPgnMode;

  /// Get the current piece set from chessground
  PieceSet get pieceSet => getPieceSetByIndex(pieceStyleIndex);

  /// Get the PieceAssets for the current piece set
  PieceAssets get pieceAssets => pieceSet.assets;

  /// Get the ChessboardColorScheme with our custom last move highlight
  ChessboardColorScheme get colorScheme =>
      getColorSchemeByIndex(boardThemeIndex);

  /// Get the board theme option
  BoardThemeOption get boardTheme => getBoardThemeByIndex(boardThemeIndex);

  // DEPRECATED: Legacy accessors kept for backwards compatibility
  BoardColor get boardColor {
    switch (boardColorIndex) {
      case 0:
        return BoardColor.defaultColor;
      case 1:
        return BoardColor.brown;
      case 2:
        return BoardColor.grey;
      case 3:
        return BoardColor.green;
      case 4:
        return BoardColor.orange;
      case 5:
        return BoardColor.purple;
      case 6:
        return BoardColor.blue;
      case 7:
        return BoardColor.pink;
      default:
        return BoardColor.defaultColor;
    }
  }

  Color get boardColorValue {
    switch (boardColor) {
      case BoardColor.defaultColor:
        return const Color(0xFF0FB4E5); // Teal/Default
      case BoardColor.brown:
        return Colors.brown;
      case BoardColor.grey:
        return Colors.grey;
      case BoardColor.green:
        return Colors.green;
      case BoardColor.orange:
        return Colors.orange;
      case BoardColor.purple:
        return Colors.purple;
      case BoardColor.blue:
        return Colors.blue;
      case BoardColor.pink:
        return Colors.pink;
    }
  }

  BoardSettingsNew copyWith({
    int? boardColorIndex,
    int? boardThemeIndex,
    bool? showEvaluationBar,
    bool? soundEnabled,
    int? soundThemeIndex,
    double? soundVolume,
    bool? chatEnabled,
    int? pieceStyleIndex,
    int? gamesListViewModeIndex,
    bool? useFigurine,
    bool? notationInline,
    bool? showMoveNavigation,
    bool? rawPgnMode,
  }) {
    return BoardSettingsNew(
      boardColorIndex: boardColorIndex ?? this.boardColorIndex,
      boardThemeIndex:
          boardThemeIndex ??
          (hasBoardThemePreference ? this.boardThemeIndex : null),
      showEvaluationBar: showEvaluationBar ?? this.showEvaluationBar,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      soundThemeIndex: soundThemeIndex ?? this.soundThemeIndex,
      soundVolume: soundVolume ?? this.soundVolume,
      chatEnabled: chatEnabled ?? this.chatEnabled,
      pieceStyleIndex: pieceStyleIndex ?? this.pieceStyleIndex,
      gamesListViewModeIndex:
          gamesListViewModeIndex ?? this.gamesListViewModeIndex,
      useFigurine: useFigurine ?? this.useFigurine,
      notationInline: notationInline ?? this.notationInline,
      showMoveNavigation: showMoveNavigation ?? this.showMoveNavigation,
      rawPgnMode: rawPgnMode ?? this.rawPgnMode,
    );
  }
}

/// Provider for managing board settings as device-local preferences.
final boardSettingsProviderNew =
    AsyncNotifierProvider<BoardSettingsNotifierNew, BoardSettingsNew>(
      BoardSettingsNotifierNew.new,
    );

class BoardSettingsNotifierNew extends AsyncNotifier<BoardSettingsNew> {
  static const String _cacheKey = 'cached_board_settings';

  @override
  Future<BoardSettingsNew> build() async {
    return await _loadSettings();
  }

  Future<BoardSettingsNew> _loadSettings() async {
    try {
      const defaults = BoardSettingsNew();
      await _preloadPieceSet(defaults.pieceSet, 'default');

      // Board/UI preferences are device-local. Do not fetch them from
      // Supabase, otherwise desktop and phone overwrite each other.
      final settings = await _getCachedSettings();
      if (settings.pieceSet != defaults.pieceSet) {
        await _preloadPieceSet(settings.pieceSet, 'saved');
        ChessgroundImageCache.evictPieceSetAfterNextFrame(defaults.pieceSet);
      }
      _applyAudioSettings(settings);
      return settings;
    } catch (e, st) {
      debugPrint('[BoardSettings] Error loading local settings: $e');
      debugPrint('[BoardSettings] Stack: $st');
      return const BoardSettingsNew();
    }
  }

  Future<void> _preloadPieceSet(PieceSet pieceSet, String label) async {
    try {
      await ChessgroundImageCache.preloadPieceSet(pieceSet);
    } catch (e, st) {
      debugPrint('[BoardSettings] Error preloading $label piece set: $e');
      debugPrint('[BoardSettings] Stack: $st');
    }
  }

  /// Set board color by index
  Future<void> setBoardColorIndex(int index) async {
    final clamped = index.clamp(0, 7); // 0-7 for the 8 color options
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    final newSettings = currentState.copyWith(boardColorIndex: clamped);
    debugPrint('🎨 BoardSettings: Color changed to index=$clamped');
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
  }

  /// Set board color by Color value
  Future<void> setBoardColor(Color color) async {
    int index = 0;
    if (color == Colors.brown) {
      index = 1;
    } else if (color == Colors.grey) {
      index = 2;
    } else if (color == Colors.green) {
      index = 3;
    } else if (color == Colors.orange) {
      index = 4;
    } else if (color == Colors.purple) {
      index = 5;
    } else if (color == Colors.blue) {
      index = 6;
    } else if (color == Colors.pink) {
      index = 7;
    }
    await setBoardColorIndex(index);
  }

  /// Toggle evaluation bar visibility
  Future<void> toggleEvaluationBar(bool value) async {
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    final newSettings = currentState.copyWith(showEvaluationBar: value);
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
  }

  /// Toggle sound
  Future<void> toggleSound(bool value) async {
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    final newSettings = currentState.copyWith(soundEnabled: value);
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
  }

  /// Set the move-sound theme.
  Future<void> setSoundThemeIndex(int index, {bool preview = true}) async {
    final clamped = index.clamp(0, SoundTheme.values.length - 1);
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    final newSettings = currentState.copyWith(soundThemeIndex: clamped);
    state = AsyncValue.data(newSettings);
    await _persist(newSettings, previewSound: preview);
  }

  /// Set the master move-sound volume.
  Future<void> setSoundVolume(double value, {bool preview = false}) async {
    final clamped = value.clamp(0.0, 1.0).toDouble();
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    final newSettings = currentState.copyWith(soundVolume: clamped);
    state = AsyncValue.data(newSettings);
    await _persist(newSettings, previewSound: preview);
  }

  /// Toggle chat
  Future<void> toggleChat(bool value) async {
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    final newSettings = currentState.copyWith(chatEnabled: value);
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
  }

  /// Set board theme by index (chessground themes)
  Future<void> setBoardThemeIndex(int index) async {
    final clamped = index.clamp(0, kBoardThemes.length - 1);
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    final newSettings = currentState.copyWith(boardThemeIndex: clamped);
    debugPrint(
      '🎨 BoardSettings: Board theme changed to index=$clamped (${kBoardThemes[clamped].name})',
    );
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
  }

  /// Set piece set by index (chessground piece sets)
  Future<void> setPieceSetIndex(int index) async {
    final clamped = index.clamp(0, PieceSet.values.length - 1);
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    if (currentState.pieceStyleIndex == clamped) {
      await _preloadPieceSet(currentState.pieceSet, 'current');
      return;
    }

    final newSettings = currentState.copyWith(pieceStyleIndex: clamped);
    debugPrint(
      '♟️ BoardSettings: Piece set changed to index=$clamped (${PieceSet.values[clamped].label})',
    );
    await _preloadPieceSet(newSettings.pieceSet, 'selected');
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
    ChessgroundImageCache.evictPieceSetAfterNextFrame(currentState.pieceSet);
  }

  /// Set games list view mode index (0=gamesCard, 1=chessBoardGrid, 2=chessBoard)
  Future<void> setGamesListViewModeIndex(int index) async {
    final clamped = index.clamp(0, 2);
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    final newSettings = currentState.copyWith(gamesListViewModeIndex: clamped);
    debugPrint(
      '📋 BoardSettings: Games list view mode changed to index=$clamped',
    );
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
  }

  /// Toggle notation layout between inline (true) and ladder (false).
  Future<void> toggleNotationInline(bool value) async {
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    if (currentState.notationInline == value) return;
    final newSettings = currentState.copyWith(notationInline: value);
    debugPrint(
      '📐 BoardSettings: Notation layout set to ${value ? 'inline' : 'ladder'}',
    );
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
  }

  /// Toggle the visible move-navigation controls under the desktop board.
  Future<void> toggleMoveNavigation(bool value) async {
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    if (currentState.showMoveNavigation == value) return;
    final newSettings = currentState.copyWith(showMoveNavigation: value);
    debugPrint(
      '🧭 BoardSettings: Move navigation controls ${value ? 'shown' : 'hidden'}',
    );
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
  }

  /// Toggle raw PGN mode (mainline moves only, no variations, comments or
  /// annotations). A viewing filter only: it never changes what Copy PGN
  /// offers, which stays governed by the game's own copy verdict.
  Future<void> toggleRawPgnMode(bool value) async {
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    if (currentState.rawPgnMode == value) return;
    final newSettings = currentState.copyWith(rawPgnMode: value);
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
  }

  /// Toggle figurine notation (chess piece symbols instead of letters)
  Future<void> toggleFigurine(bool value) async {
    final currentState = state.valueOrNull ?? const BoardSettingsNew();
    final newSettings = currentState.copyWith(useFigurine: value);
    debugPrint(
      '♔ BoardSettings: Figurine notation ${value ? 'enabled' : 'disabled'}',
    );
    state = AsyncValue.data(newSettings);
    await _persist(newSettings);
  }

  /// Refresh settings from the on-device cache.
  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _loadSettings());
  }

  /// Refresh device-local settings from the on-device cache.
  Future<void> syncFromSupabase() async {
    debugPrint('[BoardSettings] Refreshing local settings...');
    try {
      await refresh();
      debugPrint('[BoardSettings] Local refresh complete');
    } catch (e, st) {
      debugPrint('[BoardSettings] Error syncing: $e');
      debugPrint('[BoardSettings] Stack: $st');
    }
  }

  // Private methods

  Future<void> _persist(
    BoardSettingsNew settings, {
    bool previewSound = false,
  }) async {
    try {
      // Cache locally first (fast, immediate). Board/UI preferences are
      // intentionally not synced across platforms because desktop and phone
      // users can choose different layouts, board themes, notation, sounds,
      // and other device-specific settings.
      await _cacheSettings(settings);
      await AudioPlayerService.instance.applySoundPreferences(
        theme: settings.soundTheme,
        volume: settings.soundVolume,
        preview: previewSound && settings.soundEnabled,
      );
    } catch (e, st) {
      debugPrint('[BoardSettings] Error persisting settings: $e');
      debugPrint('[BoardSettings] Stack: $st');
      // Don't rethrow - we don't want to block UI on persistence errors
    }
  }

  Future<void> _cacheSettings(BoardSettingsNew settings) async {
    try {
      final db = AppDatabase.instance;
      final json = jsonEncode({
        'boardColorIndex': settings.boardColorIndex,
        'boardThemeIndex': settings.boardThemeIndex,
        'hasBoardThemePreference': settings.hasBoardThemePreference,
        'showEvaluationBar': settings.showEvaluationBar,
        'soundEnabled': settings.soundEnabled,
        'soundThemeIndex': settings.soundThemeIndex,
        'soundVolume': settings.soundVolume,
        'chatEnabled': settings.chatEnabled,
        'pieceStyleIndex': settings.pieceStyleIndex,
        'gamesListViewModeIndex': settings.gamesListViewModeIndex,
        'useFigurine': settings.useFigurine,
        'notationInline': settings.notationInline,
        'showMoveNavigation': settings.showMoveNavigation,
        'rawPgnMode': settings.rawPgnMode,
      });
      await db.setString(_cacheKey, json);
      debugPrint('[BoardSettings] Cached settings locally');
    } catch (e) {
      debugPrint('[BoardSettings] Error caching settings: $e');
    }
  }

  Future<BoardSettingsNew> _getCachedSettings() async {
    try {
      final db = AppDatabase.instance;
      final json = await db.getString(_cacheKey);
      if (json == null) {
        debugPrint('[BoardSettings] No cached settings, using defaults');
        return const BoardSettingsNew();
      }

      final map = jsonDecode(json) as Map<String, dynamic>;
      final defaults = const BoardSettingsNew();
      final boardColorIndex =
          map['boardColorIndex'] as int? ?? defaults.boardColorIndex;
      final hasBoardThemeIndex = map.containsKey('boardThemeIndex');
      int boardThemeIndex =
          hasBoardThemeIndex
              ? map['boardThemeIndex'] as int? ?? defaults.boardThemeIndex
              : (map.containsKey('boardColorIndex')
                  ? 0
                  : defaults.boardThemeIndex);

      // Migration: If boardThemeIndex is 0 (default) but boardColorIndex is set,
      // migrate old color to new theme
      if (boardThemeIndex == 0 && boardColorIndex > 0) {
        boardThemeIndex = migrateOldBoardColorToTheme(boardColorIndex);
        debugPrint(
          '[BoardSettings] Cache migration: boardColorIndex $boardColorIndex -> boardThemeIndex $boardThemeIndex',
        );
      }

      final settings = BoardSettingsNew(
        boardColorIndex: boardColorIndex,
        // Older caches do not carry this flag. Keep their stored palette.
        boardThemeIndex:
            map['hasBoardThemePreference'] == false ? null : boardThemeIndex,
        showEvaluationBar:
            map['showEvaluationBar'] as bool? ?? defaults.showEvaluationBar,
        soundEnabled: map['soundEnabled'] as bool? ?? defaults.soundEnabled,
        soundThemeIndex:
            map['soundThemeIndex'] as int? ?? defaults.soundThemeIndex,
        soundVolume:
            (map['soundVolume'] as num?)?.toDouble() ?? defaults.soundVolume,
        chatEnabled: map['chatEnabled'] as bool? ?? defaults.chatEnabled,
        pieceStyleIndex:
            map['pieceStyleIndex'] as int? ?? defaults.pieceStyleIndex,
        gamesListViewModeIndex:
            map['gamesListViewModeIndex'] as int? ??
            defaults.gamesListViewModeIndex,
        useFigurine: map['useFigurine'] as bool? ?? defaults.useFigurine,
        notationInline:
            map['notationInline'] as bool? ?? defaults.notationInline,
        showMoveNavigation:
            map['showMoveNavigation'] as bool? ?? defaults.showMoveNavigation,
        rawPgnMode: map['rawPgnMode'] as bool? ?? defaults.rawPgnMode,
      );
      debugPrint('[BoardSettings] Loaded settings from cache');
      return settings;
    } catch (e) {
      debugPrint('[BoardSettings] Error getting cached settings: $e');
      return const BoardSettingsNew();
    }
  }

  void _applyAudioSettings(BoardSettingsNew settings) {
    unawaited(
      AudioPlayerService.instance.applySoundPreferences(
        theme: settings.soundTheme,
        volume: settings.soundVolume,
      ),
    );
  }

  /// Clear cache (useful on sign out)
  Future<void> clearCache() async {
    try {
      final db = AppDatabase.instance;
      await db.remove(_cacheKey);
      debugPrint('[BoardSettings] Cleared cache');
    } catch (e) {
      debugPrint('[BoardSettings] Error clearing cache: $e');
    }
  }
}
