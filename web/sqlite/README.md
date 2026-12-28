# SQLite for local databases in the web build

`sqlite3-3.9.3.wasm` is the `sqlite3.wasm` release asset of the Dart
`sqlite3` package, tag `sqlite3-3.9.3`
(https://github.com/simolus3/sqlite3.dart/releases/tag/sqlite3-3.9.3,
sha256 `e7451780e78c56ff864fe9317a0fbcd6aeb2e8de3beba7f5efd963202f7ec3d9`).
Its imports must match the Dart package version in pubspec.lock; update both
together (`test/web/local_sqlite_wasm_version_test.dart` checks this).
SQLite is public domain; the package is MIT licensed.

`lib/web/shims/local_sqlite_web.dart` loads it for the local chess library.
The `web/sqlite3.wasm` beside `sqflite_sw.js` belongs to sqflite's own worker
and is the same file. The build publishes every module of this folder under a
hashed name as well, which is how the worker finds its engine without asking.

`sqlite3-3.8.0.wasm` is the previous module. The previous module must
stay for at least a week after the deploy of a new one: tabs opened before it
and browsers that still have the old worker (up to a day) load the engine they
were built against. Without it they would open the same database a second way.
