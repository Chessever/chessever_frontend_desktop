import 'package:chessever/providers/board_settings_provider_new.dart';

/// Keep a phone's first board consistent from Today to the game. An explicit
/// choice, including the desktop default, always takes precedence.
BoardSettingsNew phonePreviewSettings(BoardSettingsNew settings) =>
    settings.hasBoardThemePreference
        ? settings
        : settings.copyWith(boardThemeIndex: 9);
