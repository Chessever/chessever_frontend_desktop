import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final phoneShotKey = GlobalKey();

/// Real fonts, so a screenshot reads like the browser (tests draw Ahem).
Future<void> loadPhoneFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final path in paths) {
      final bytes = File(path).readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  final config = File('.dart_tool/package_config.json');
  final packages = jsonDecode(config.readAsStringSync())['packages'] as List;
  Uri root(String name) {
    final uri =
        packages.firstWhere((p) => p['name'] == name)['rootUri'] as String;
    return config.absolute.uri.resolve(uri.endsWith('/') ? uri : '$uri/');
  }

  final material =
      root(
        'flutter',
      ).resolve('../../bin/cache/artifacts/material_fonts/').toFilePath();
  await load('packages/forui_assets/ForuiLucideIcons', [
    root('forui_assets').resolve('assets/lucide.ttf').toFilePath(),
  ]);
  await load('Geist', ['assets/fonts/Geist-VariableFont_wght.ttf']);
  final inter = Directory.fromUri(root('forui').resolve('assets/fonts/inter/'));
  if (inter.existsSync()) {
    await load('packages/forui/Inter', [
      for (final file in inter.listSync())
        if (file.path.endsWith('.ttf') || file.path.endsWith('.otf')) file.path,
    ]);
  }
  await load('Roboto', ['$material/Roboto-Regular.ttf']);
  await load('MaterialIcons', ['$material/MaterialIcons-Regular.otf']);
}

Future<void> capturePhoneShot(
  WidgetTester tester,
  String shots,
  String name,
) async {
  await tester.pump(const Duration(milliseconds: 175));
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      final image = element.widget as Image;
      await precacheImage(image.image, element);
    }
  });
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(phoneShotKey),
  );
  final image = await tester.runAsync(() => boundary.toImage());
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  image!.dispose();
  Directory(shots).createSync(recursive: true);
  File('$shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}
