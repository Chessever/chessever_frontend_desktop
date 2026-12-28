import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'package:sqflite_common/sqlite_api.dart';

final _open = <String, Database>{};
// run(worker address or '' for the main thread, sql): rows as text. The same database file and store as the app's.
Future<JSString> _run(String worker, String engine, String sql) async {
  try {
    final db = _open['$worker|$engine'] ??= await (worker == 'main'
            ? createDatabaseFactoryFfiWeb(noWebWorker: true, options: engine.isEmpty ? null : SqfliteFfiWebOptions(sqlite3WasmUri: Uri.parse(engine)))
            : worker.isEmpty ? databaseFactoryFfiWeb : createDatabaseFactoryFfiWeb(options: SqfliteFfiWebOptions(sharedWorkerUri: Uri.parse(worker))))
        .openDatabase('proof.db', options: OpenDatabaseOptions(version: 1, onCreate: (d, _) => d.execute('create table saved (id integer primary key, who text)')));
    final r = await db.rawQuery(sql);
    return r.toString().toJS;
  } catch (e) { return 'ERROR $e'.toJS; }
}
void main() { globalContext['run'] = ((JSString w, JSString e, JSString s) => _run(w.toDart, e.toDart, s.toDart).toJS).toJS; }
