// round_log.dart <round id> <file> <seconds>: notes every 2 seconds what chessever.com says about a round, with the time it came. Reads only.
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final client = HttpClient();
  final file = File(args[1]).openWrite();
  final end = DateTime.now().add(Duration(seconds: int.parse(args[2])));
  while (DateTime.now().isBefore(end)) {
    try {
      final request = await client.getUrl(Uri.parse('https://chessever.com/api/live-round/${args[0]}'));
      final response = await request.close().timeout(const Duration(seconds: 8));
      final body = await utf8.decodeStream(response);
      final came = DateTime.now().millisecondsSinceEpoch / 1000;
      file.writeln(jsonEncode({'came': came, 'status': response.statusCode, 'answer': response.statusCode == 200 ? jsonDecode(body) : null}));
    } catch (error) {
      file.writeln(jsonEncode({'came': DateTime.now().millisecondsSinceEpoch / 1000, 'error': '$error'}));
    }
    await file.flush();
    await Future<void>.delayed(const Duration(seconds: 2));
  }
  await file.close();
  client.close();
}
