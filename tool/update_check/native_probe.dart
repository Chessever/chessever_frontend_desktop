// Asks chessever.com the way the installed apps do (dart:io, its own user agent) and prints what comes back. Reads only.
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> rounds) async {
  final client = HttpClient();
  final paths = [
    for (final round in rounds) '/api/live-round/$round',
    '/api/events/detail?slug=fide-world-rapid-blitz-2026&section=games',
    '/updates/desktop/app-archive.json',
  ];
  for (final path in paths) {
    try {
      final request = await client.getUrl(Uri.parse('https://chessever.com$path'));
      final response = await request.close().timeout(const Duration(seconds: 15));
      final body = await utf8.decodeStream(response);
      var json = false;
      try {
        jsonDecode(body);
        json = true;
      } catch (_) {}
      final ok = response.statusCode == 200 && json;
      print('${ok ? 'PASS' : 'FAIL'} ${path.split('?').first} status ${response.statusCode}, JSON $json, ${body.length} characters, cf-mitigated ${response.headers.value('cf-mitigated')}');
    } catch (error) {
      print('FAIL ${path.split('?').first} $error');
    }
  }
  client.close(force: true);
}
