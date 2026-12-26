import 'dart:js_interop';

extension type _RewardModule(JSObject _) implements JSObject {
  external JSPromise<JSString> watchRewarded(
    JSFunction eligible,
    JSFunction grant,
    JSFunction prepare,
  );
}

Future<String> watchWebReward(
  bool Function() eligible,
  void Function() grant, {
  required Future<String> Function(String unit) prepare,
}) async {
  final _RewardModule module;
  try {
    module = _RewardModule(
      await importModule(
        '/rewarded_web.js?ssv=6'.toJS,
      ).toDart.timeout(const Duration(seconds: 7)),
    );
  } catch (_) {
    return 'module_failed';
  }
  final callback =
      ((JSString unit) => prepare(unit.toDart).then((id) => id.toJS).toJS).toJS;
  return (await module
          .watchRewarded(eligible.toJS, grant.toJS, callback)
          .toDart)
      .toDart;
}
