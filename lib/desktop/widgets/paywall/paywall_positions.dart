part of 'paywall_scene.dart';

// One game per feature, independent of plan, price and account. Each board
// is the position AFTER the highlighted move. Scores are precomputed with
// Stockfish 19 from White's perspective. A forced mate fills the bar.
// Game scores: PGN Mentor and tonymorris/immortalgames (immortal_games.pgn).
PaywallMoment _positionFor(
  DesktopAccessReason reason,
  DesktopAccessContext? context,
) => switch (reason) {
  DesktopAccessReason.premiumPaidSource => _sourcePosition(context),
  // Morphy vs. the Duke and Count, 1858, 16.Qb8+ (Opera Game)
  DesktopAccessReason.premiumProfileFilterCombination => const (
    fen: '1Q2kb1r/p2n1ppp/4q3/4p1B1/4P3/8/PPP2PPP/2KR4 b k - 1 16',
    move: 'b3b8',
    cp: 10000,
  ),
  // D. Byrne vs. Fischer, 1956, 17...Be6 (Game of the Century)
  DesktopAccessReason.premiumGameReport => const (
    fen: 'r3r1k1/pp3pbp/1qp1b1p1/2B5/2BP4/Q1n2N2/P4PPP/3R1K1R w - - 4 18',
    move: 'g4e6',
    cp: -319,
  ),
  // Karpov vs. Kasparov, 1985, 16...Nd3 (World Championship, game 16)
  DesktopAccessReason.premiumHeadToHead => const (
    fen: 'r2qr1k1/5ppp/p4n2/1pbP1bB1/8/N1Nn1B2/PP1Q1PPP/3R1RK1 w - - 2 17',
    move: 'b4d3',
    cp: -23,
  ),
  // Carlsen vs. Karjakin, 2016, 50.Qh6+ (World Championship tiebreak)
  DesktopAccessReason.premiumBoardSplit => const (
    fen: '2R5/4bppk/1p1p3Q/5R1P/4P3/5P2/r4q1P/7K b - - 6 50',
    move: 'f4h6',
    cp: 10000,
  ),
  // Bogoljubov vs. Alekhine, 1922, 33...c1=Q+
  DesktopAccessReason.premiumProfileBulkOperation => const (
    fen: '5R2/2pb2pk/5n1p/5p2/2PPpP1P/3nP1P1/3N1NR1/2q3KB w - - 0 34',
    move: 'c2c1q',
    cp: -618,
  ),
  // Carlsen vs. Ernst, 2004, 18.Ng6
  DesktopAccessReason.premiumLikes => const (
    fen: '3r1rk1/pp2bpp1/4pnNp/q1p4P/3P1B2/8/PPP1QPP1/1K1R3R b - - 1 18',
    move: 'e5g6',
    cp: 109,
  ),
  // Levitsky vs. Marshall, 1912, 23...Qg3 (Gold Coins Game)
  DesktopAccessReason.premiumCommunityLikes => const (
    fen: '5rk1/pp4pp/4p3/2R3Q1/3n4/6qr/P1P2PPP/5RK1 w - - 2 24',
    move: 'c3g3',
    cp: -719,
  ),
  // Steinitz vs. von Bardeleben, 1895, 22.Rxe7+
  DesktopAccessReason.premiumLikesOutsideWindow => const (
    fen: 'r1r1k3/pp1qR2p/5pp1/3p2N1/6Q1/8/PP3PPP/2R3K1 b - - 0 22',
    move: 'e1e7',
    cp: 609,
  ),
  // Deep Blue vs. Kasparov, 1997, 8.Nxe6 (New York, game 6)
  DesktopAccessReason.premiumPlay => const (
    fen: 'r1bqkb1r/pp1n1pp1/2p1Nn1p/8/3P4/3B1N2/PPP2PPP/R1BQK2R b KQkq - 0 8',
    move: 'g5e6',
    cp: 138,
  ),
  // Aronian vs. Anand, 2013, 16...Nde5 (Anand’s Immortal)
  DesktopAccessReason.premiumPrepareComputed => const (
    fen: '2rq1rk1/pb3ppN/4p3/1pb1n3/3P1Pn1/P1N5/1PQ1B1PP/R1B2RK1 w - - 3 17',
    move: 'd7e5',
    cp: -212,
  ),
  // Botvinnik vs. Tal, 1960, 21...Nf4 (World Championship, game 6)
  DesktopAccessReason.quotaPrepOpponents => const (
    fen: '2r3k1/pp4bp/3p2p1/3Ppb2/1qr2n2/2N1B1PP/PP2QPBK/R1R5 w - - 2 22',
    move: 'h5f4',
    cp: 127,
  ),
  // Polgár vs. Kasparov, 2002, 37.Rd7
  DesktopAccessReason.quotaPrepOwnAccounts => const (
    fen: '1k5r/p2R2p1/1pR5/2p2P2/2P1K3/7r/PP3P2/8 b - - 3 37',
    move: 'd5d7',
    cp: 434,
  ),
  // Deep Blue vs. Kasparov, 1996, 35.Nxf7+ (Philadelphia, game 1)
  DesktopAccessReason.premiumEngineTournament => const (
    fen: '7k/2R2N1p/5q2/3Q4/3p4/PP3pPP/5n1K/4r3 b - - 0 35',
    move: 'd6f7',
    cp: 614,
  ),
  // Polugaevsky vs. Nezhmetdinov, 1958, 24...Rxf4
  DesktopAccessReason.premiumTobyPrediction => const (
    fen: 'r5k1/ppp4p/3p3b/3Pn3/1n2Prp1/1P2K1P1/PBB1N2q/R2Q3R w - - 0 25',
    move: 'f7f4',
    cp: -224,
  ),
  // Botvinnik vs. Capablanca, 1938, 30.Ba3 (AVRO)
  DesktopAccessReason.premiumBotvinnikAllowance => const (
    fen: '8/p3q1kp/1p2Pnp1/3pQ3/2pP4/BnP3N1/6PP/6K1 b - - 6 30',
    move: 'b2a3',
    cp: 621,
  ),
  // Tal vs. Larsen, 1965, 16.Nd5
  DesktopAccessReason.premiumOpeningTreeBuild => const (
    fen: 'rqb2rk1/3nbppp/p2pp3/3N2P1/1p1BPP2/3B1Q2/PPP4P/2KR3R b - - 1 16',
    move: 'c3d5',
    cp: -111,
  ),
  // Estrin vs. Berliner, 1965, 10...e4
  DesktopAccessReason.premiumOpeningTreeExplore => const (
    fen: 'r3kb1r/p1p2ppp/8/1p1n4/3np1bq/2P2PN1/PP1P2PP/RNBQKB1R w KQkq - 0 11',
    move: 'e5e4',
    cp: 229,
  ),
  // Nezhmetdinov vs. Chernikov, 1962, 12.Qxf6
  DesktopAccessReason.premiumExplorerDepth => const (
    fen: 'r1b2rk1/pp1ppp1p/5Qp1/q7/3nP3/1BN1B3/PPP2PPP/R4RK1 b - - 0 12',
    move: 'h4f6',
    cp: 34,
  ),
  // Fischer vs. Spassky, 1972, 20.e4 (World Championship, game 6)
  DesktopAccessReason.premiumExplorerPlayerScope => const (
    fen: '2r2qk1/r2n2p1/p3p2p/2pp4/4P3/Q7/PP2BPPP/2R2RK1 b - - 0 20',
    move: 'e3e4',
    cp: 30,
  ),
  // Sämisch vs. Nimzowitsch, 1923, 25...h6 (Immortal Zugzwang Game)
  DesktopAccessReason.premiumExplorerExactPosition => const (
    fen: '6k1/3q2p1/p2bp2p/3p1r2/1p1Pp3/3bQ1PP/PP1B1rB1/1N2R1RK w - - 0 26',
    move: 'h7h6',
    cp: -621,
  ),
  // Karpov vs. Unzicker, 1974, 24.Ba7
  DesktopAccessReason.premiumRepertoireGames => const (
    fen:
        'r1rq1bk1/Bn1b1p1p/3p1np1/1p1Pp3/1Pp1P3/2P2NNP/R2Q1PP1/1B2R1K1 b - - 3 24',
    move: 'e3a7',
    cp: 106,
  ),
  // Spassky vs. Bronstein, 1960, 16.Nxf7
  DesktopAccessReason.premiumRepertoireEntries => const (
    fen: 'r1bqrnk1/ppp1bNp1/7p/2P5/3P4/3Q1N2/PPB1p1PP/R4RK1 b - - 0 16',
    move: 'd6f7',
    cp: 283,
  ),
  // Paulsen vs. Morphy, 1857, 17...Qxf3
  DesktopAccessReason.premiumPgnImport => const (
    fen: '4r1k1/p1pb1ppp/Qbp1r3/8/1P6/2P2q2/R2P1PPP/2B2RK1 w - - 0 18',
    move: 'd3f3',
    cp: -408,
  ),
  // Réti vs. Alekhine, 1925, 26...Re3
  DesktopAccessReason.premiumPgnCopy => const (
    fen: 'r5k1/1pq2pp1/2p2n2/1PNn4/2QN2b1/4r1P1/3RPP2/2R3KB w - - 1 27',
    move: 'e8e3',
    cp: 19,
  ),
  // Ivanchuk vs. Yusupov, 1991, 26...Qh2+
  DesktopAccessReason.premiumStructuredFilter => const (
    fen: 'r3r2k/p4pb1/2NB3p/5N2/2PP1pn1/1Q2p3/P3P1Bq/R2R2K1 w - - 1 27',
    move: 'h4h2',
    cp: -1,
  ),
  // Sultan Khan vs. Capablanca, 1930, 22...R8c2+
  DesktopAccessReason.premiumStructuredSort => const (
    fen: '4n1k1/pb2q1pp/1p1p4/3p2P1/3PpBBP/PQ2P3/1PrK1P2/R1r4R w - - 5 23',
    move: 'c8c2',
    cp: 261,
  ),
  // Kasparov vs. Kramnik, 1996, 24...Rxf3
  DesktopAccessReason.premiumMultiKeySort => const (
    fen: 'r5k1/1b4pp/p7/2N5/1p2P3/1P3rbq/7P/R1BQ1RK1 w - - 0 25',
    move: 'f8f3',
    cp: 0,
  ),
  // Karjakin vs. Anand, 2006, 31.f8=N+
  DesktopAccessReason.premiumLocalPositionQuery => const (
    fen: 'q1r2N2/4Q1pk/3p4/8/4P2P/rp2B3/6B1/1K1R3R b - - 0 31',
    move: 'f7f8n',
    cp: -554,
  ),
  // Pillsbury vs. E. Lasker, 1896, 18...Ra3
  DesktopAccessReason.premiumCollectionRead => const (
    fen: '5rk1/pp3pp1/4Pb1p/q2p3Q/3P4/r7/PP4PP/1K1R1B1R w - - 1 19',
    move: 'c3a3',
    cp: -108,
  ),
  // Ivanchuk vs. Shirov, 1996, 21.Qg7
  DesktopAccessReason.premiumCollectionMembership => const (
    fen: '2k2b1r/pb1r1pQ1/5P2/1qnp4/Npp5/4B1P1/1P3PBP/R4RK1 b - - 5 21',
    move: 'g4g7',
    cp: 0,
  ),
  // R. Byrne vs. Fischer, 1963, 15...Nxf2
  DesktopAccessReason.premiumPrepareTarget => const (
    fen: 'r2qr1k1/p4pbp/bp3np1/3p4/8/BPN1P1P1/P1Q1NnBP/R2R2K1 w - - 0 16',
    move: 'd3f2',
    cp: -468,
  ),
  // Botvinnik vs. Fischer, 1962, 59.f5
  DesktopAccessReason.premiumPrepareSource => const (
    fen: '1R6/8/2k5/p4P2/8/r6p/7K/8 b - - 0 59',
    move: 'f4f5',
    cp: 0,
  ),
  // Glucksberg vs. Najdorf, 1929, 22...h5# (Polish Immortal)
  DesktopAccessReason.premiumMiniatureNotToday => const (
    fen: 'r4rk1/pp4p1/2p5/3pP1Np/2P3K1/3B2P1/PP5q/R1BQ1RN1 w - - 0 23',
    move: 'h7h5',
    cp: -10000,
  ),
  // Bird vs. Morphy, 1858, 18...Qa3
  DesktopAccessReason.premiumCommunityLikesNotToday => const (
    fen: '1rb3k1/p1p3pp/2pb4/3p4/3Pp3/q7/PPPQBB1P/2KR3R w - - 1 19',
    move: 'h3a3',
    cp: -113,
  ),
  // Kamsky vs. Kramnik, 1994, 31.Bc6+
  DesktopAccessReason.quotaGameReportsPerUtcDay => const (
    fen: '1r6/pP1k1p2/R1BB1P2/4p3/2qb4/2p3P1/5P1P/1R4K1 b - - 5 31',
    move: 'g2c6',
    cp: 367,
  ),
  _ => kPaywallMoment,
};

PaywallMoment _sourcePosition(DesktopAccessContext? context) {
  // Kasparov vs. Topalov, 1999, 24.Rxd4 (Kasparov’s Immortal)
  if (context == null) {
    return const (
      fen: 'b2r3r/k4p1p/p2q1np1/NppP4/3R1Q2/P4PPB/1PP4P/1K2R3 b - - 0 24',
      move: 'd1d4',
      cp: -34,
    );
  }
  // Anderssen vs. Kieseritzky, 1851, 22.Qf6+ (Immortal Game)
  if (context.feature == DesktopFeature.purchase) {
    return const (
      fen: 'r1bk2nr/p2p1pNp/n2B1Q2/1p1NP2P/6P1/3P4/P1P1K3/q5b1 b - - 2 22',
      move: 'f3f6',
      cp: 10000,
    );
  }
  // Match the source and verb used by the paywall heading. Restoring a
  // game can change the feature that displays it, but preserves its origin.
  return switch (context.origin) {
    DesktopDiscoveryOrigin.miniatures => _miniature(context.action),
    DesktopDiscoveryOrigin.smartCollection => _collection(context.action),
    _ => _game(context.action),
  };
}

PaywallMoment _game(DesktopAction action) => switch (action) {
  // Capablanca vs. Baca Arús, 1912, 16.Rxd6
  DesktopAction.copy => const (
    fen: 'r1b2rk1/pp3n1p/3R1qp1/4np2/2B5/1P2PN1P/PBQ2PP1/2K4R b - - 0 16',
    move: 'd1d6',
    cp: 648,
  ),
  // Serper vs. Nikolaidis, 1993, 20.Bb5
  DesktopAction.save => const (
    fen: 'r1b1kn1r/6b1/p1qP2p1/1BP1pp1n/Pp5p/4BP2/1P1Q1NPP/R4RK1 b kq - 2 20',
    move: 'e2b5',
    cp: 391,
  ),
  // Adams vs. Kasparov, 2005, 23...Na3+
  DesktopAction.export => const (
    fen: 'br3r2/2q2ppk/p2pp3/2N1b1BP/4P3/n1N2P2/1P1QB3/1K4RR w - - 1 24',
    move: 'c2a3',
    cp: -488,
  ),
  // Liu vs. Donner, 1978, 16.Qxg6+
  DesktopAction.share => const (
    fen: 'r2qnr2/pp3kb1/2npb1Q1/2pN1pP1/4P3/8/PPP1BP2/R1B1K1NR b KQ - 0 16',
    move: 'h7g6',
    cp: 10000,
  ),
  // Jobava vs. Bareev, 2003, 27.Kxa5
  DesktopAction.fetchPgn || DesktopAction.insertMove => const (
    fen: 'r3rk2/p4p2/5n1P/Kppp1NN1/8/6b1/P1P2PP1/3R3R b - - 0 27',
    move: 'a4a5',
    cp: 195,
  ),
  // Anand vs. Topalov, 2005, 19.Bg6+
  DesktopAction.previewNavigate => const (
    fen: 'r2qk2r/3b2p1/p3ppBp/3p4/1p1b1BP1/1P3N2/PNP4P/2KR3R b kq - 1 19',
    move: 'e4g6',
    cp: -154,
  ),
  // Anderssen vs. Dufresne, 1852, 21.Qxd7+ (Evergreen Game)
  _ => const (
    fen: '1r2k1r1/pbpQnp1p/1b3P2/8/8/B1PB1q2/P4PPP/3R2K1 b - - 0 21',
    move: 'a4d7',
    cp: 10000,
  ),
};

PaywallMoment _collection(DesktopAction action) => switch (action) {
  // Kožul vs. Rublevsky, 2004, 46.b8=Q
  DesktopAction.copy => const (
    fen: '1Q3rk1/2P2p2/B5b1/3q3p/P3p3/6P1/5QKP/8 b - - 0 46',
    move: 'b7b8q',
    cp: 612,
  ),
  // Deep Blue vs. Kasparov, 1997, 37.Be4 (New York, game 2)
  DesktopAction.save => const (
    fen: 'r1r1q1k1/6p1/3b1p1p/1p1PpP2/1Pp1B3/2P4P/R4QP1/R5K1 b - - 1 37',
    move: 'c2e4',
    cp: 115,
  ),
  // Kramnik vs. Anand, 2004, 25.Rxh6
  DesktopAction.export => const (
    fen: '5rk1/1p3pp1/pq1p1bQR/1n1BpP2/4P3/2r3P1/PP1N4/1K1R4 b - - 0 25',
    move: 'h1h6',
    cp: 0,
  ),
  // Landa vs. Shaposhnikov, 2005, 23.Bg7+
  DesktopAction.share => const (
    fen: '3rr2k/p2nb1B1/qpp1pn2/7P/PPPP4/3Q1N2/5PP1/R5K1 b - - 2 23',
    move: 'h6g7',
    cp: 10000,
  ),
  // Korchmar vs. Poliak, 1931, 22.Rxg7
  DesktopAction.fetchPgn || DesktopAction.insertMove => const (
    fen: '3b1k2/1ppq1rRp/r4p1B/3Q4/1p6/8/PPP2PPP/4R1K1 b - - 0 22',
    move: 'g3g7',
    cp: 1189,
  ),
  // Topalov vs. Aronian, 2006, 18.Rxe4
  DesktopAction.previewNavigate => const (
    fen: '1rbq1rk1/p3bppp/2p5/1pPp4/3PR3/1PB2NP1/P4PBP/R2Q2K1 b - - 0 18',
    move: 'e1e4',
    cp: 6,
  ),
  // Topalov vs. Shirov, 1998, 47...Bh3
  _ => const (
    fen: '8/8/4kpp1/3p4/p6P/2B4b/6P1/6K1 w - - 3 48',
    move: 'f5h3',
    cp: -379,
  ),
};

PaywallMoment _miniature(DesktopAction action) => switch (action) {
  // E. Lasker vs. Thomas, 1912, 15.g3+
  DesktopAction.copy => const (
    fen: 'rn3r2/pbppq1p1/1p2pN2/8/3P1kNP/3B2P1/PPP2P2/R3K2R b KQ - 0 15',
    move: 'g2g3',
    cp: 10000,
  ),
  // Hamppe vs. Meitner, 1872, 16.Kxc6 (Immortal Draw)
  DesktopAction.save => const (
    fen: 'r1bk3r/2p2ppp/1pK5/p2pp3/8/P7/1PPP2PP/R1BQ2NR b - - 0 16',
    move: 'b5c6',
    cp: 0,
  ),
  // Larsen vs. Spassky, 1970, 14...Rh1
  DesktopAction.export => const (
    fen: '2kr4/ppp1qpp1/2p5/2b2b2/2P1pPP1/1P2P1p1/PBQPB3/RN2K1Rr w Q - 2 15',
    move: 'h8h1',
    cp: -722,
  ),
  // Reinisch vs. Traxler, 1890, 17...c5#
  DesktopAction.share => const (
    fen: 'r2Nk2r/3p2pp/8/2p1p3/1K1b4/1B1b4/PPPPQ1PP/RNB4R w kq - 0 18',
    move: 'c7c5',
    cp: -10000,
  ),
  // Charousek vs. Wollner, 1893, 17.Qe8+
  DesktopAction.fetchPgn || DesktopAction.insertMove => const (
    fen: 'r3Qk2/pppb1Pp1/2np3p/2b5/2B2Bnq/2N5/PP4PP/4RR1K b - - 7 17',
    move: 'e2e8',
    cp: 10000,
  ),
  // Hoffmann vs. Petrov, 1844, 20...Rf3#
  DesktopAction.previewNavigate => const (
    fen: 'r5k1/ppp3p1/3pb3/7p/8/5r1K/PB3bPP/RN1Q3R w - - 2 21',
    move: 'f5f3',
    cp: -10000,
  ),
  // Réti vs. Tartakower, 1910, 9.Qd8+
  _ => const (
    fen: 'rnbQkb1r/pp3ppp/2p5/4q3/4n3/8/PPPB1PPP/2KR1BNR b kq - 1 9',
    move: 'd3d8',
    cp: 10000,
  ),
};

// Śliwa vs. Bronstein, 1957, 25.Bd5
const PaywallMoment _emptyFavorites = (
  fen: '5qk1/p5b1/4N1pp/2PB4/1n1n1P1P/2Nb2P1/PP1Q4/2KR3R b - - 2 25',
  move: 'g2d5',
  cp: 900,
);

// Shirov vs. Polgár, 1994, 28.Kc4
const PaywallMoment _emptyLineup = (
  fen: 'r3k2r/5p2/p3p3/2p1b2P/2KnP3/2B3N1/1P4BP/7R b kq - 9 28',
  move: 'd3c4',
  cp: -566,
);

const PaywallStack _savedGames = (
  // Atalık vs. Sax, 1997, 13...Qe1+
  left: (
    fen: 'r1b1k2r/ppp2ppp/8/4p3/2BPQ3/P3P3/2n1KPPP/R1B1q1NR w kq - 3 14',
    move: 'a5e1',
    cp: -16,
  ),
  // Rotlewi vs. Rubinstein, 1907, 23...Rd2 (Rubinstein’s Immortal)
  front: (
    fen: '6k1/1b3ppp/pb2p3/1p2P3/1P2BPnP/P1r5/1B1rQ2P/R4R1K w - - 1 24',
    move: 'd8d2',
    cp: -10000,
  ),
  // Oll vs. Ulibin, 1989, 10.Bxh6
  right: (
    fen: 'r1bq1rk1/pp2npp1/2n1p2B/2ppP2Q/3P4/P1PB4/2P2PPP/R3K1NR b KQ - 0 10',
    move: 'c1h6',
    cp: 291,
  ),
);

const PaywallStack _databases = (
  // Kharlov vs. Topalov, 2004, 49...e3
  left: (
    fen: '8/8/1p4k1/pNpp2P1/P4q1p/1PP1pb2/6R1/4Q1K1 w - - 0 50',
    move: 'e4e3',
    cp: -469,
  ),
  // Zukertort vs. Blackburne, 1883, 28.Qb4
  front: (
    fen: '2r4k/pb2q2P/1p6/3Pp3/1Q2p3/1P2R3/PBr3PP/5RK1 b - - 1 28',
    move: 'd2b4',
    cp: 867,
  ),
  // Maróczy vs. Chigorin, 1903, 15.Rxe7
  right: (
    fen: 'r2q1knr/pp1nRp1p/3B2b1/1B1P4/3P4/5Q2/PPP3PP/5RK1 b - - 0 15',
    move: 'e1e7',
    cp: 79,
  ),
);
