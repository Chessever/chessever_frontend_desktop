import 'package:flutter_test/flutter_test.dart';
import 'package:chessever/desktop/services/cbh_conversion_service.dart';

void main() {
  test('summary counts unique unrendered records, not all raw frames', () {
    expect(
      CbhConversionService.describePreservation({
        'uninterpretedRecords': [1, 2],
        'unattachedRecords': [2, 3],
        'rawAnnotationRecords': 100,
      }),
      '3 records contain ChessBase fields retained as raw metadata, not displayed.',
    );
    expect(
      CbhConversionService.describePreservation({
        'unattachedRecords': [1],
      }),
      '1 record contains ChessBase fields retained as raw metadata, not displayed.',
    );
    expect(
      CbhConversionService.describePreservation({'rawAnnotationRecords': 100}),
      isNull,
    );
  });
}
