import 'package:chessever/web/web_file_system.dart';

Future<bool> persistImportStorage() => WebFileSystem.saveNow();
