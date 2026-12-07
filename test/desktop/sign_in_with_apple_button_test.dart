import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/widgets/sign_in_with_apple_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_google_button.dart';
import 'package:chessever/utils/svg_asset.dart';

/// App Review rejected the Mac App Store build (guideline 4) for a Sign in
/// with Apple logo that was not Apple's artwork. These tests pin the rules
/// of Apple's Human Interface Guidelines for custom buttons.
void main() {
  Widget host(Widget child) => MaterialApp(
    home: Scaffold(
      backgroundColor: Colors.black,
      body: Center(child: SizedBox(width: 320, child: child)),
    ),
  );

  test('the logo is the unmodified Apple Design Resources file', () {
    final bytes = File(SvgAsset.signInWithAppleLogo).readAsBytesSync();
    // "Logo - SIWA - Left-aligned - Black - Medium.svg" from
    // Logo-Sign-in-with-Apple.dmg on developer.apple.com/design/resources.
    expect(
      sha256.convert(bytes).toString(),
      '0f56330a7a4fe2db06ec79fdbfed1eec1d434557f052add6d848daa31877f380',
    );
  });

  test('only the three titles Apple allows exist', () {
    expect(SignInWithAppleTitle.values.map((t) => t.text), [
      'Sign in with Apple',
      'Sign up with Apple',
      'Continue with Apple',
    ]);
  });

  for (final height in [36.0, 44.0, 48.0]) {
    testWidgets('logo fills the ${height}pt height and title is 43%', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(SignInWithAppleButton(height: height, onPressed: () {})),
      );

      final logo = tester.widget<SvgPicture>(find.byType(SvgPicture));
      expect(logo.height, height);
      expect(logo.width, closeTo(height * 31 / 44, 0.001));
      expect(tester.getSize(find.byType(SvgPicture)).height, height);
      expect(tester.getSize(find.byType(SignInWithAppleButton)).height, height);

      final title = tester.widget<Text>(find.text('Continue with Apple'));
      expect(title.style?.fontSize, (height * 0.43).roundToDouble());
      expect(title.style?.color, Colors.black);
    });
  }

  testWidgets('white fill, at least 140pt wide, and pressable', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      host(
        SignInWithAppleButton(
          title: SignInWithAppleTitle.signIn,
          onPressed: () => taps++,
        ),
      ),
    );

    final box = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byType(SignInWithAppleButton),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect((box.decoration! as BoxDecoration).color, Colors.white);
    expect(
      tester.getSize(find.byType(SignInWithAppleButton)).width,
      greaterThanOrEqualTo(SignInWithAppleButton.minWidth),
    );

    await tester.tap(find.text('Sign in with Apple'));
    expect(taps, 1);
  });

  testWidgets('a stacked Google and Apple pair lines up marks and titles', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SignInWithGoogleButton(onPressed: () {}),
            const SizedBox(height: 12),
            SignInWithAppleButton(onPressed: () {}),
          ],
        ),
      ),
    );

    Rect mark(Type button) => tester.getRect(
      find.descendant(
        of: find.byType(button),
        matching: find.byType(SvgPicture),
      ),
    );
    final google = mark(SignInWithGoogleButton);
    final apple = mark(SignInWithAppleButton);
    // Both marks are centred in slots of the same width at the leading edge.
    expect(google.center.dx, moreOrLessEquals(apple.center.dx));
    expect(
      tester.getCenter(find.text('Continue with Google')).dx,
      moreOrLessEquals(tester.getCenter(find.text('Continue with Apple')).dx),
    );
    expect(
      tester.getSize(find.byType(SignInWithGoogleButton)),
      tester.getSize(find.byType(SignInWithAppleButton)),
    );
  });
}
