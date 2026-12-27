import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/raw_pgn_mode_sync.dart'
    show kRawPgnModeDescription, rawPgnModeSettingsTooltip;
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/services/engine/uci_engine.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/toby_enabled.dart';
import 'package:chessever/desktop/state/settings_account.dart';
import 'package:chessever/desktop/widgets/desktop_value_slider.dart';
import 'package:chessever/desktop/widgets/settings/settings_board_look.dart';
import 'package:chessever/desktop/widgets/settings/settings_notation_sample.dart';
import 'package:chessever/desktop/widgets/settings/settings_primitives.dart';
import 'package:chessever/providers/auto_pin_preferences_provider.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/local_storage/auto_pin_preferences/auto_pin_preferences_repository.dart';
import 'package:chessever/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/sound_preferences.dart';

/// Where analysis gets Stockfish, from the binary search and health check.
/// Tests and previews replace it; the app asks the machine.
final settingsEngineStatusProvider =
    FutureProvider.autoDispose<SettingsEngineInfo>((ref) async {
      if (kIsWeb) {
        return const SettingsEngineInfo(SettingsEngineStatus.builtIn);
      }
      final path = await findStockfishBinary();
      if (path == null) {
        return const SettingsEngineInfo(SettingsEngineStatus.notFound);
      }
      return SettingsEngineInfo(
        StockfishSingleton().isEngineHealthy
            ? SettingsEngineStatus.running
            : SettingsEngineStatus.notStarted,
        path: path,
      );
    });

enum SettingsEngineStatus { builtIn, running, notStarted, notFound }

class SettingsEngineInfo {
  const SettingsEngineInfo(this.status, {this.path});
  final SettingsEngineStatus status;
  final String? path;
}

/// A section whose device settings failed to load says so, instead of
/// keeping its placeholder bars forever.
class SettingsLoadError extends StatelessWidget {
  const SettingsLoadError({super.key});

  @override
  Widget build(BuildContext context) => const SettingsGroup(
    children: [
      SettingsRow(
        label: 'These settings could not be loaded',
        description:
            'Restart ChessEver to try again. Your saved choices are not '
            'changed.',
      ),
    ],
  );
}

/// While a section's settings load from the device, its rows keep their
/// place as quiet bars instead of showing defaults that then jump.
class SettingsLoadingGroup extends StatelessWidget {
  const SettingsLoadingGroup({super.key, this.rows = 3});
  final int rows;

  @override
  Widget build(BuildContext context) {
    Widget bar(double width) => Container(
      width: width,
      height: 10,
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(4),
      ),
    );
    return SettingsGroup(
      children: [
        for (var i = 0; i < rows; i++)
          SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [bar(140), const Spacer(), bar(36)]),
            ),
          ),
      ],
    );
  }
}

// ─── Board ───────────────────────────────────────────────────────────────────

class SettingsBoardSection extends ConsumerWidget {
  const SettingsBoardSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boardAsync = ref.watch(boardSettingsProviderNew);
    final engineAsync = ref.watch(engineSettingsProviderNew);
    final board = boardAsync.valueOrNull;
    final engine = engineAsync.valueOrNull;
    const header = SettingsSectionHeader(
      icon: Icons.grid_view_rounded,
      title: 'Board',
    );
    if (board == null || engine == null) {
      final failed = boardAsync.hasError || engineAsync.hasError;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          failed
              ? const SettingsLoadError()
              : const SettingsLoadingGroup(rows: 4),
        ],
      );
    }
    final n = ref.read(boardSettingsProviderNew.notifier);
    final e = ref.read(engineSettingsProviderNew.notifier);
    final analysis = ref.watch(boardAnalysisPreferencesProvider);
    final a = ref.read(boardAnalysisPreferencesProvider.notifier);
    final arrowsOn = analysis.arrows(engine) != BoardAnalysisArrows.off;
    final cardBars = board.showEvaluationBar && engine.showEngineGauge;
    final mode =
        GamesListViewMode.values[board.gamesListViewModeIndex.clamp(
          0,
          GamesListViewMode.values.length - 1,
        )];
    const viewOrder = [
      GamesListViewMode.gamesCard,
      GamesListViewMode.chessBoard,
      GamesListViewMode.chessBoardGrid,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        SettingsGroup(
          padding: const EdgeInsets.all(20),
          children: [
            SettingsBoardLook(
              themeIndex: board.boardThemeIndex,
              pieceIndex: board.pieceStyleIndex,
              showArrow: arrowsOn,
              onTheme: (i) => unawaited(n.setBoardThemeIndex(i)),
              onPieces: (i) => unawaited(n.setPieceSetIndex(i)),
            ),
          ],
        ),
        const SettingsCaption('Around the board'),
        SettingsGroup(
          children: [
            SettingsRow(
              label: 'Games list',
              description: 'How event and round games are listed.',
              trailing: SettingsSegmented(
                choices: const [
                  SettingsChoice('Cards', icon: Icons.view_agenda_outlined),
                  SettingsChoice('List', icon: Icons.view_list_rounded),
                  SettingsChoice('Grid', icon: Icons.grid_view_rounded),
                ],
                selectedIndex: viewOrder.indexOf(mode),
                onSelect:
                    (i) => unawaited(
                      n.setGamesListViewModeIndex(viewOrder[i].index),
                    ),
              ),
            ),
            SettingsRow(
              label: 'Evaluation bar on game cards',
              description:
                  'A thin engine bar beside each game in event lists and '
                  'grids.',
              onToggle:
                  () => _setCardBars(n, e, a, analysis, engine, !cardBars),
              toggled: cardBars,
              trailing: SettingsSwitch(
                value: cardBars,
                onChange: (v) => _setCardBars(n, e, a, analysis, engine, v),
              ),
            ),
            SettingsRow(
              label: 'Move buttons under the board',
              description: 'First, back, forward and last, below the board.',
              onToggle:
                  () => unawaited(
                    n.toggleMoveNavigation(!board.showMoveNavigation),
                  ),
              toggled: board.showMoveNavigation,
              trailing: SettingsSwitch(
                value: board.showMoveNavigation,
                onChange: (v) => unawaited(n.toggleMoveNavigation(v)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Game cards show their bar only when both the board flag and the engine
  /// gauge are on, so turning the row on makes sure both are. The gauge also
  /// stands in for the Board's Stockfish bar until the reader picks that
  /// switch, so its current look is saved first and the Board bar does not
  /// change with the cards.
  static void _setCardBars(
    BoardSettingsNotifierNew n,
    EngineSettingsNotifierNew e,
    BoardAnalysisSettings a,
    BoardAnalysisPreferences analysis,
    EngineSettings engine,
    bool on,
  ) {
    unawaited(n.toggleEvaluationBar(on));
    if (on && !engine.showEngineGauge) {
      if (analysis.stockfishBarChoice == null) {
        a.setStockfishBar(analysis.stockfishBar(engine));
      }
      unawaited(e.toggleEngineGauge(true));
    }
  }
}

// ─── Sound ───────────────────────────────────────────────────────────────────

class SettingsSoundSection extends HookConsumerWidget {
  const SettingsSoundSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boardAsync = ref.watch(boardSettingsProviderNew);
    final board = boardAsync.valueOrNull;
    final previewTimer = useRef<Timer?>(null);
    useEffect(() => () => previewTimer.value?.cancel(), const []);
    const header = SettingsSectionHeader(
      icon: Icons.volume_up_outlined,
      title: 'Sound',
    );
    if (board == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          boardAsync.hasError
              ? const SettingsLoadError()
              : const SettingsLoadingGroup(),
        ],
      );
    }
    final n = ref.read(boardSettingsProviderNew.notifier);
    final on = board.soundEnabled;
    final volume = '${(board.soundVolume * 100).round()}%';
    void playSample() =>
        unawaited(n.setSoundThemeIndex(board.soundThemeIndex, preview: true));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        SettingsGroup(
          children: [
            SettingsRow(
              label: 'Move sounds',
              description: 'Moves, captures, checks and the end of a game.',
              onToggle: () => unawaited(n.toggleSound(!on)),
              toggled: on,
              trailing: SettingsSwitch(
                value: on,
                onChange: (v) => unawaited(n.toggleSound(v)),
              ),
            ),
            SettingsRow(
              label: 'Volume',
              enabled: on,
              stacked: false,
              trailing: SizedBox(
                width: 236,
                child: Row(
                  children: [
                    Expanded(
                      child: DesktopValueSlider(
                        min: 0,
                        max: 100,
                        divisions: 10,
                        value: board.soundVolume * 100,
                        tooltipFormatter: (v) => '${v.round()}%',
                        onChanged:
                            on
                                ? (v) {
                                  unawaited(n.setSoundVolume(v / 100));
                                  // Play one sample once the thumb settles.
                                  previewTimer.value?.cancel();
                                  previewTimer.value = Timer(
                                    const Duration(milliseconds: 260),
                                    () => unawaited(
                                      n.setSoundVolume(v / 100, preview: true),
                                    ),
                                  );
                                }
                                : null,
                      ),
                    ),
                    SizedBox(
                      width: 42,
                      child: Text(
                        volume,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: context.chessColors.hint,
                          fontSize: 13,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SettingsRow(
              label: 'Sound set',
              description:
                  'Standard is ChessEver’s own. The others come from Lichess.',
              enabled: on,
              below: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Opacity(
                      opacity: on ? 1 : 0.45,
                      child: IgnorePointer(
                        ignoring: !on,
                        child: SettingsSegmented(
                          choices: [
                            for (final theme in SoundTheme.values)
                              SettingsChoice(theme.label),
                          ],
                          selectedIndex: board.soundThemeIndex,
                          onSelect: (i) => unawaited(n.setSoundThemeIndex(i)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SettingsButton(
                    label: 'Play',
                    icon: Icons.play_arrow_rounded,
                    tooltip: 'Play a move in this set',
                    onPress: on ? playSample : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ─── Notation ────────────────────────────────────────────────────────────────

class SettingsNotationSection extends ConsumerWidget {
  const SettingsNotationSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boardAsync = ref.watch(boardSettingsProviderNew);
    final board = boardAsync.valueOrNull;
    const header = SettingsSectionHeader(
      icon: Icons.format_list_numbered_rounded,
      title: 'Notation',
    );
    if (board == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          boardAsync.hasError
              ? const SettingsLoadError()
              : const SettingsLoadingGroup(),
        ],
      );
    }
    final n = ref.read(boardSettingsProviderNew.notifier);
    // The bound key, as the board's shortcut map has it (rebindable).
    final rawPgnShortcut =
        (ref.watch(keyboardShortcutsProvider).valueOrNull ??
                BoardShortcutMap(defaultBoardShortcuts()))
            .chordsFor(BoardActionKey.toggleRawPgn)
            .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        SettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: SettingsNotationSample(
                figurine: board.useFigurine,
                inline: board.notationInline,
                mainlineOnly: board.rawPgnMode,
                pieceIndex: board.pieceStyleIndex,
              ),
            ),
            SettingsRow(
              label: 'Pieces in moves',
              description: 'Letters, or the piece set’s figurines.',
              trailing: SettingsSegmented(
                choices: const [
                  SettingsChoice('Letters'),
                  SettingsChoice('Figurines'),
                ],
                selectedIndex: board.useFigurine ? 1 : 0,
                onSelect: (i) => unawaited(n.toggleFigurine(i == 1)),
              ),
            ),
            SettingsRow(
              label: 'Move list layout',
              description:
                  'A flowing paragraph, or one row per move pair. Phone-width '
                  'screens always flow.',
              trailing: SettingsSegmented(
                choices: const [
                  SettingsChoice('Paragraph'),
                  SettingsChoice('Columns'),
                ],
                selectedIndex: board.notationInline ? 0 : 1,
                onSelect: (i) => unawaited(n.toggleNotationInline(i == 0)),
              ),
            ),
            SettingsRow(
              label: 'Raw PGN mode',
              description: kRawPgnModeDescription,
              onToggle: () => unawaited(n.toggleRawPgnMode(!board.rawPgnMode)),
              toggled: board.rawPgnMode,
              trailing: DesktopTooltip(
                message: rawPgnModeSettingsTooltip(
                  rawPgnShortcut == null ? null : rawPgnShortcut.label,
                ),
                child: SettingsSwitch(
                  value: board.rawPgnMode,
                  onChange: (v) => unawaited(n.toggleRawPgnMode(v)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ─── Analysis ────────────────────────────────────────────────────────────────

class SettingsAnalysisSection extends ConsumerWidget {
  const SettingsAnalysisSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engineAsync = ref.watch(engineSettingsProviderNew);
    final engine = engineAsync.valueOrNull;
    final info = ref.watch(settingsEngineStatusProvider).valueOrNull;
    final header = SettingsSectionHeader(
      icon: Icons.insights_outlined,
      title: 'Analysis',
      trailing: _EngineStatus(status: info?.status),
    );
    if (engine == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          engineAsync.hasError
              ? const SettingsLoadError()
              : const SettingsLoadingGroup(rows: 4),
        ],
      );
    }
    final e = ref.read(engineSettingsProviderNew.notifier);
    final prefs = ref.watch(boardAnalysisPreferencesProvider);
    final a = ref.read(boardAnalysisPreferencesProvider.notifier);
    final tobyOn = ref.watch(tobyEnabledProvider);
    final account = ref.watch(settingsAccountProvider);
    final sources = boardArrowSources(tobyEnabled: tobyOn);
    final source = prefs.arrows(engine);
    final sourceIndex = sources.indexOf(source).clamp(0, sources.length - 1);
    final stockfishOn = prefs.stockfishAnalysis;
    final bar = prefs.stockfishBar(engine);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        SettingsGroup(
          children: [
            if (info != null) _EngineRow(info: info),
            SettingsRow(
              label: 'Stockfish lines',
              description: 'Stockfish’s best moves beside the board.',
              onToggle: () => a.setStockfishAnalysis(!stockfishOn),
              toggled: stockfishOn,
              trailing: SettingsSwitch(
                value: stockfishOn,
                onChange: a.setStockfishAnalysis,
              ),
            ),
            SettingsRow(
              label: 'Stockfish bar',
              description: 'The evaluation bar beside the board.',
              onToggle: () => a.setStockfishBar(!bar),
              toggled: bar,
              trailing: SettingsSwitch(value: bar, onChange: a.setStockfishBar),
            ),
            SettingsRow(
              label: 'Toby',
              description: kTobySwitchDescription,
              caption: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    kTobySwitchDescription,
                    style: kSettingsDescriptionStyle(context),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    account?.isPermanent == true
                        ? 'Saved to your account.'
                        : 'Saved on this device.',
                    style: TextStyle(
                      color: context.chessColors.hint,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              onToggle: () => a.setTobyAnalysis(!prefs.tobyAnalysis),
              toggled: prefs.tobyAnalysis,
              trailing: SettingsSwitch(
                value: prefs.tobyAnalysis,
                onChange: a.setTobyAnalysis,
              ),
            ),
            if (tobyOn)
              SettingsRow(
                label: 'Toby bar',
                description:
                    'Toby’s win, draw and loss chances beside the board.',
                onToggle: () => unawaited(e.toggleTobyBar(!engine.showTobyBar)),
                toggled: engine.showTobyBar,
                trailing: SettingsSwitch(
                  value: engine.showTobyBar,
                  onChange: (v) => unawaited(e.toggleTobyBar(v)),
                ),
              ),
          ],
        ),
        const SettingsCaption('Lines and arrows'),
        SettingsGroup(
          children: [
            SettingsRow(
              label: 'Arrows from',
              description: 'Which analysis draws its moves on the board.',
              trailing: SettingsSegmented(
                choices: [
                  for (final s in sources)
                    SettingsChoice(boardArrowSourceLabel(s)),
                ],
                selectedIndex: sourceIndex,
                onSelect: (i) => a.setArrows(sources[i]),
              ),
            ),
            SettingsRow(
              label: 'Arrows at most',
              enabled: source != BoardAnalysisArrows.off,
              trailing: SettingsSegmented(
                choices: [
                  for (final label in EngineSettings.maxArrowsLabels)
                    SettingsChoice(label),
                ],
                selectedIndex: engine.maxArrowsOnBoard,
                onSelect: (i) => unawaited(e.setMaxArrowsOnBoard(i)),
              ),
            ),
            SettingsRow(
              label: 'Lines',
              description: 'How many moves Stockfish compares.',
              trailing: SettingsSegmented(
                choices: [
                  for (final label in EngineSettings.principalVariationLabels)
                    SettingsChoice(label),
                ],
                selectedIndex: prefs.stockfishLineIndex,
                onSelect: a.setStockfishLineIndex,
              ),
            ),
            SettingsRow(
              label: 'Thinking time',
              description: 'Per position. Longer is stronger.',
              trailing: SettingsSegmented(
                choices: [
                  for (final label in EngineSettings.searchTimeLabels)
                    SettingsChoice(label),
                ],
                selectedIndex: engine.searchTimeIndex,
                onSelect: (i) => unawaited(e.setSearchTimeIndex(i)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _EngineStatus extends ConsumerWidget {
  const _EngineStatus({required this.status});
  final SettingsEngineStatus? status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (status) {
      null => const SizedBox.shrink(),
      SettingsEngineStatus.builtIn => const SettingsStatusChip(
        label: 'Stockfish in your browser',
        tone: SettingsChipTone.positive,
      ),
      SettingsEngineStatus.running => const SettingsStatusChip(
        label: 'Stockfish running',
        tone: SettingsChipTone.positive,
      ),
      SettingsEngineStatus.notStarted => const SettingsStatusChip(
        label: 'Stockfish not started',
      ),
      SettingsEngineStatus.notFound => const SettingsStatusChip(
        label: 'Stockfish not found',
        tone: SettingsChipTone.problem,
      ),
    };
  }
}

/// Where Stockfish runs from, with the one action that helps.
class _EngineRow extends ConsumerWidget {
  const _EngineRow({required this.info});
  final SettingsEngineInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final description = switch (info.status) {
      SettingsEngineStatus.builtIn =>
        'Runs in your browser, in a background worker. Nothing to install.',
      SettingsEngineStatus.running => info.path ?? 'Running.',
      SettingsEngineStatus.notStarted =>
        '${info.path ?? 'Found'}. It starts with the first analysis, or now.',
      SettingsEngineStatus.notFound =>
        !kIsWeb && isMacAppStore
            ? 'The built-in Stockfish could not be found. Install ChessEver '
                'again from the App Store.'
            : 'No Stockfish was found on this computer. Install it (on macOS: '
                'brew install stockfish) or put it on your PATH, then reopen '
                'Settings.',
    };
    return SettingsRow(
      label: 'Engine',
      description: description,
      trailing:
          info.status == SettingsEngineStatus.notStarted
              ? SettingsButton(
                label: 'Start',
                onPress: () async {
                  await StockfishSingleton().warmUp();
                  ref.invalidate(settingsEngineStatusProvider);
                },
              )
              : null,
    );
  }
}

// ─── Live events ─────────────────────────────────────────────────────────────

class SettingsLiveEventsSection extends ConsumerWidget {
  const SettingsLiveEventsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs =
        ref.watch(autoPinPreferencesProvider).valueOrNull ??
        AutoPinPreferences.defaults;
    final n = ref.read(autoPinPreferencesProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeader(
          icon: Icons.push_pin_outlined,
          title: 'Pinned games',
        ),
        SettingsGroup(
          children: [
            SettingsRow(
              label: 'Favourite players',
              description:
                  'Games of players you starred go to the top of every '
                  'event.',
              onToggle:
                  () => unawaited(
                    n.setFavoritePlayersAutoPin(
                      !prefs.favoritePlayersAutoPinEnabled,
                    ),
                  ),
              toggled: prefs.favoritePlayersAutoPinEnabled,
              trailing: SettingsSwitch(
                value: prefs.favoritePlayersAutoPinEnabled,
                onChange: (v) => unawaited(n.setFavoritePlayersAutoPin(v)),
              ),
            ),
            SettingsRow(
              label: 'Players from my country',
              description:
                  'Games of players from your country go to the top of '
                  'every event.',
              onToggle:
                  () => unawaited(
                    n.setCountrymenAutoPin(!prefs.countrymenAutoPinEnabled),
                  ),
              toggled: prefs.countrymenAutoPinEnabled,
              trailing: SettingsSwitch(
                value: prefs.countrymenAutoPinEnabled,
                onChange: (v) => unawaited(n.setCountrymenAutoPin(v)),
              ),
            ),
            SettingsRow(
              label: 'Your country',
              description: 'Chosen in Countrymen, which lists its players.',
              onTap:
                  () => ref
                      .read(desktopTabsProvider.notifier)
                      .open(TabKind.countrymen),
              trailing: const SettingsValueChevron(),
            ),
          ],
        ),
      ],
    );
  }
}
