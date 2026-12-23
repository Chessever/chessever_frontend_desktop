import 'package:chessever/desktop/services/web_file_intake.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('companions must match the selected name and directory', () {
    final incomplete = missingWebCbhCompanions([
      'A/GGGG.cbh',
      'A/gggg.CBP',
      'A/GGGG.cbt',
      'A/GGGG.cbc',
      'A/GGGG.cbs',
      'A/GGGG.cbg',
      'B/GGGG.cba',
      'A/GOTW.cba',
    ]);
    expect(incomplete.single.indexName, 'GGGG.cbh');
    expect(incomplete.single.missingNames, ['GGGG.cba']);
  });

  test('complete CBH, standalone CBV and PGN need no warning', () {
    expect(
      missingWebCbhCompanions([
        for (final ext in ['cbh', 'cbp', 'cbt', 'cbc', 'cbs', 'cbg', 'cba'])
          'GOTW.$ext',
        'Archive.cbv',
        'Games.pgn',
      ]),
      isEmpty,
    );
  });
}
