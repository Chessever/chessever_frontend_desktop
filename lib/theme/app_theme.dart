import 'package:forui/forui.dart' show FThemes, FThemeData;
import 'package:flutter/material.dart';

import 'package:chessever/utils/png_asset.dart';

// Color constants
const Color kPrimaryColor = Color(0xFF0FB4E5); // PRIMARY COLOR
const Color kDarkBlue = Color(0xFF17AAD6);
const Color kBlackColor = Color(0xFF000000); // BACKGROUND
// The page: one tonal step under the game-card grey ([kBlack2Color]), so
// cards lift off it without the page reading as black.
const Color kBackgroundColor = Color(0xFF141416); // BACKGROUND
const Color kLightYellowColor = Color(0xFFE9EDCC); // BACKGROUND
const Color kWhiteColor = Color(0xFFFFFFFF); // WHITE
const Color kPopUpColor = Color(0xff111111);
const Color kWhiteColor70 = Color(
  0xB3FFFFFF,
); // WHITE with 70% opacity (B3 = 70%)
const Color kDividerColor = Color(0xFF2C2C2E);
const Color kBlack2Color = Color(0xFF1A1A1C); // BLACK#2
const Color kBlack3Color = Color(0xFF252527); // BLACK#3

/// The resting edge of an event card (Home's and the Events list's).
const Color kEventCardEdgeColor = Color(0xFF2A2A2D);
const Color kLightGreyColor = Color(0xFF666666);
const Color kDarkGreyColor = Color(0xFF262626);
const Color kGrey900 = Color.fromRGBO(33, 33, 33, 1);
const Color kLightBlack = Color(0xFF222222);
const Color kGreenColor = Color(0xFF009C42); // GREEN
const Color kGreenColor2 = Color(0xFF45C86E); // GREEN
const Color kRedColor = Color(0xFFF5453A); // RED
const Color kDarkRedColor = Color.fromRGBO(255, 100, 103, 0.7); // DARKRED

// Move statistics bar segment colors (Lichess-style: white / grey / black)
const Color kMoveStatWhiteColor = Color(0xFFF0F0F0); // White wins segment
const Color kMoveStatDrawColor = Color(
  0xFF40404E,
); // Draw segment (dark slate grey)
const Color kMoveStatBlackColor = Color(
  0xFF0A0A0A,
); // Black wins segment (near-black)
const Color kChessBlackMoveColor = Color(
  0xFFFF8A65,
); // Warm coral-orange for black moves
const Color kLastMoveHighlightColor = Color(
  0xFFADB9CF,
); // Opaque blue-grey: renders distinct light/dark square hues
const Color kLastMoveHighlightLightSquare = Color(
  0xFFADB9CF,
); // Last-move highlight on light squares
const Color kLastMoveHighlightDarkSquare = Color(
  0xFF9DAAC2,
); // Last-move highlight on dark squares
const Color kBlueBoardMoveLight = Color(0xFF9FE2EF);
const Color kBlueBoardMoveDark = Color(0xFF65BFD3);
const Color kWoodBoardMoveLight = Color(0xFFFFE391);
const Color kWoodBoardMoveDark = Color(0xFFE4AD50);
const Color kGreenBoardMoveLight = Color(0xFFEAF58E);
const Color kGreenBoardMoveDark = Color(0xFFB7D568);
const Color kActiveCalendarColor = Color(0xff68D3FF);
const Color kpinColor = Color(0xFFBD3D44);
const Color kBoardColorDefault = Color(0xFF6B939F); // Default
const Color kBoardColorBrown = Color(0xFF855E39); // Brown
const Color kBoardColorGrey = Color(0xFF9E9E9E); // Grey
const Color kBoardColorGreen = Color(0xFFB1D9B0); // Green
const Color kgradientStartColors = Color(0xFF170116); // Green
const Color kgradientEndColors = Color(0xFF005B57); // Green
const Color kLightPink = Color(0xFFF39FD5);
const Color kborderLeftColors = Color(0xFF253135);
// Add these to your app_theme.dart
const Color kBoardDarkGreen = Color(0xFFB1D9B0);
const Color kBoardLightGreen = Colors.white; // #FFFFFF
const Color kBoardLightGrey = Color(0xFFD9D9D9);
const Color kBoardLightBrown = Color(0xFFC29D62);
const Color kBoardLightDefault = Color(0xFFD1E9E9);

const Color kInactiveTabColor = Color(
  0x66FFFFFF,
); // White with 40% opacity (66 = 40%)

// Secondary/hint text colors with proper contrast on dark backgrounds
const Color kSecondaryTextColor = Color(
  0xFF8E8E93,
); // iOS system gray - good contrast on dark
/// Meta text only (counts, chevrons, "Not set"): about 3.2:1 on the page, so
/// it never carries information the reader needs.
const Color kTertiaryTextColor = Color(
  0xFF636366,
); // Slightly dimmer but still readable

/// Status meaning, not decoration. Positive is the lighter green, because
/// [kGreenColor] is too dark to read as text on [kBlack2Color]. Danger marks
/// irreversible actions and failures only.
const Color kPositiveColor = kGreenColor2;
const Color kDangerColor = kRedColor;
const Color kPlaceholderColor = Color(
  0xFF48484A,
); // For disabled/placeholder states
const Color kSubtleIconColor = Color(0xFF8E8E93); // For secondary icons
const LinearGradient kAppLinearGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [
    Color(0xFFFFFFFF), // #FFF
    Color(0xFF999999), // #999
  ],
  stops: [0.0, 1.0],
  transform: GradientRotation(75 * 3.1415927 / 180),
);

RadialGradient radialOverlayGradient = RadialGradient(
  colors: [kWhiteColor.withAlpha(20), kLightBlack.withAlpha(20)],
);

// Profile initials gradient
const LinearGradient kProfileInitialsGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [
    Color(0xFF0FB4E5), // 0FB4E5 (0%)
    Color(0xFF08647F), // 08647F (100%)
  ],
  stops: [0.0, 1.0],
);

class AppTheme {
  static final ThemeData darkTheme = ThemeData(
    brightness: Brightness.dark,
    extensions: const [ChessColors.dark],
    colorScheme: ColorScheme.fromSeed(
      seedColor: kPrimaryColor,
      brightness: Brightness.dark,
      background: kBackgroundColor,
      primary: kPrimaryColor,
      onPrimary: kWhiteColor,
      surface: kBlack2Color,
      onSurface: kWhiteColor,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: kBackgroundColor,
      foregroundColor: kWhiteColor,
      elevation: 0,
    ),
    scaffoldBackgroundColor: kBackgroundColor,
    useMaterial3: true,
  );

  static final ThemeData lightTheme = ThemeData(
    extensions: const [ChessColors.light],
    brightness: Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: kPrimaryColor,
      primary: ChessColors.light.accent,
      onPrimary: kWhiteColor,
      surface: ChessColors.light.panel,
      onSurface: ChessColors.light.foreground,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: ChessColors.light.background,
      foregroundColor: ChessColors.light.foreground,
      elevation: 0,
    ),
    dividerColor: ChessColors.light.divider,
    scaffoldBackgroundColor: ChessColors.light.background,
    useMaterial3: true,
  );
}

/// Interface colors only. Piece colors, evaluation scores and board themes
/// have their own meanings independent of the app's brightness.
@immutable
class ChessColors extends ThemeExtension<ChessColors> {
  const ChessColors._(this.isLight);
  static const light = ChessColors._(true);
  static const dark = ChessColors._(false);
  final bool isLight;

  FThemeData get forui => isLight ? FThemes.zinc.light : FThemes.zinc.dark;
  Color get background => isLight ? const Color(0xFFF5F5F7) : kBackgroundColor;
  Color get panel => isLight ? const Color(0xFFFFFFFF) : kBlack2Color;
  Color get hover => isLight ? const Color(0xFFEBEBEF) : kBlack3Color;
  Color get foreground => isLight ? const Color(0xFF18181B) : kWhiteColor;
  Color get secondary => isLight ? const Color(0xFF52525B) : kWhiteColor70;
  Color get divider => isLight ? const Color(0xFFE4E4E7) : kDividerColor;
  // The accent carries small labels even on selected and hovered rows.
  Color get accent => isLight ? const Color(0xFF005F7F) : kPrimaryColor;
  Color get accentHover =>
      isLight ? const Color(0xFF004B65) : const Color(0xFF22C4F4);

  /// The rapid glyph is white artwork intended for a dark surface.
  Color? tempoAssetTint(String? asset) =>
      asset == PngAsset.rapidIcon && isLight ? secondary : null;

  /// Shared by the sidebar, tab strip and Home shortcuts.
  Color get navigationSurface => isLight ? const Color(0xFFE5F3FF) : panel;
  Color get navigationEdge => isLight ? const Color(0xFFC6DFF4) : divider;
  Color get navigationTitle => isLight ? const Color(0xFF153D60) : foreground;
  Color get navigationLabel => isLight ? const Color(0xFF385774) : secondary;
  Color get navigationHover => isLight ? const Color(0xFFD5EAFC) : hover;
  Color get navigationSelected =>
      isLight ? const Color(0xFFBFE2FF) : accent.withValues(alpha: 0.10);
  Color get navigationActiveInk => isLight ? active : accent;

  /// Small labels, dates and hints on panels, hover fills and tinted rows.
  Color get metadata => isLight ? secondary : const Color(0xFFA8A8B2);

  /// Preserve the existing emphasis on dark surfaces. On light surfaces,
  /// translucent black can fade into the fill, especially on selected rows.
  Color subduedText({required double darkAlpha}) =>
      isLight ? metadata : foreground.withValues(alpha: darkAlpha);

  Color get muted => isLight ? const Color(0xFF62626C) : kLightGreyColor;
  Color get hint => isLight ? const Color(0xFF60606B) : kSecondaryTextColor;
  Color get tertiary => isLight ? const Color(0xFF63636D) : kTertiaryTextColor;
  Color get inactive => isLight ? const Color(0xFF65656F) : kInactiveTabColor;
  Color get popup => isLight ? const Color(0xFFFFFFFF) : kPopUpColor;
  Color get edge => isLight ? const Color(0xFFE4E4E7) : kEventCardEdgeColor;
  Color get placeholder =>
      isLight ? const Color(0xFF686872) : kPlaceholderColor;
  Color get raised => isLight ? const Color(0xFFEBEBEF) : kDarkGreyColor;
  Color get highlight => isLight ? const Color(0xFF805300) : kLightYellowColor;
  Color get active => isLight ? const Color(0xFF006987) : kActiveCalendarColor;
  Color get danger => isLight ? const Color(0xFFB51F32) : kDangerColor;
  Color get positive => isLight ? const Color(0xFF066835) : kPositiveColor;

  /// Result badges and rating changes retain their established dark colours.
  Color get statusGreen => isLight ? positive : kGreenColor;
  Color get draw => isLight ? secondary : const Color(0xff8b93a7);
  Color get destructive => isLight ? danger : const Color(0xffeb5757);
  Color get warning => isLight ? highlight : const Color(0xfffabe46);
  Color get error => danger;
  Color get success => positive;

  @override
  ChessColors copyWith({bool? isLight}) =>
      (isLight ?? this.isLight) ? light : dark;

  @override
  ChessColors lerp(ChessColors? other, double t) =>
      other == null || t < .5 ? this : other;
}

extension ChessColorContext on BuildContext {
  ChessColors get chessColors =>
      Theme.of(this).extension<ChessColors>() ?? ChessColors.dark;
}
