import 'package:chessever/web/web_document_base.dart';
import 'package:chessever/web/web_mount.dart';

/// Use the app Worker's existing website binding in a browser. The binding
/// accepts only explicitly registered public reads and never forwards cookies.
/// A native client has no document and reads the website directly.
Uri publicWebsiteApi(String path, {Uri? document}) {
  final base = document ?? webDocumentBase();
  if (base.scheme != 'https' && base.scheme != 'http') {
    return Uri.https('chessever.com', path);
  }
  return base.resolve(webBrowserPath('/_rankings$path', webMountPathOf(base)));
}
