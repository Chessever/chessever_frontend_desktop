import 'package:web/web.dart' as web;

// Callers guard both with try/catch: storage can be denied or full.
String? readVisitorNudge(String key) => web.window.localStorage.getItem(key);
void writeVisitorNudge(String key, String value) =>
    web.window.localStorage.setItem(key, value);
