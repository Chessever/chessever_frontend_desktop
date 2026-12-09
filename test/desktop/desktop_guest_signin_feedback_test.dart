import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';

void main() {
  test('a failed guest data capture never shows exception text', () {
    final message = desktopSignInErrorMessage(
      const DesktopGuestDataCaptureException('PostgrestException(code: 500)'),
    );
    expect(message, isNot(contains('Exception')));
    expect(message, contains('Check your connection'));
  });
}
