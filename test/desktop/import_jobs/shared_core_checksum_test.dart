import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared import-progress core must stay byte-identical with the phone
/// app (hub contract section 14). The canonical hashes are the hub's
/// `import-progress-core/SHA256SUMS`, copied beside the shared tests.
void main() {
  test('the shared core files match the hub checksums', () {
    final sums = File(
      'test/desktop/import_jobs/core/SHA256SUMS',
    ).readAsLinesSync().where((line) => line.trim().isNotEmpty);
    var checked = 0;
    for (final line in sums) {
      final parts = line.split(RegExp(r'\s+'));
      final expected = parts.first;
      final name = parts.last;
      final path =
          name.startsWith('test/')
              ? 'test/desktop/import_jobs/core/${name.substring(5)}'
              : 'lib/desktop/services/import_jobs/$name';
      final actual = sha256.convert(File(path).readAsBytesSync()).toString();
      expect(actual, expected, reason: '$path drifted from the hub copy');
      checked++;
    }
    expect(checked, 9);
  });
}
