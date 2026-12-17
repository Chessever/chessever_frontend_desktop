import 'dart:js_interop';

extension type _RewardModule(JSObject _) implements JSObject {
  external JSPromise<JSString> watchRewarded(
    JSFunction eligible,
    JSFunction grant,
    JSFunction? prepare,
  );
}

Future<String> watchWebReward(
  bool Function() eligible,
  void Function() grant, {
  Future<String> Function(String unit)? prepare,
}) async {
  final module = _RewardModule(
    await importModule('/rewarded_web.js?ssv=2'.toJS).toDart,
  );
  final callback =
      prepare == null
          ? null
          : ((JSString unit) => prepare(unit.toDart).then((id) => id.toJS).toJS)
              .toJS;
  return (await module
          .watchRewarded(eligible.toJS, grant.toJS, callback)
          .toDart)
      .toDart;
}
