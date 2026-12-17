import 'dart:js_interop';

extension type _RewardModule(JSObject _) implements JSObject {
  external JSPromise<JSString> watchRewarded(
    JSFunction eligible,
    JSFunction grant,
  );
}

Future<String> watchWebReward(
  bool Function() eligible,
  void Function() grant,
) async {
  final module = _RewardModule(
    await importModule('/rewarded_web.js'.toJS).toDart,
  );
  return (await module.watchRewarded(eligible.toJS, grant.toJS).toDart).toDart;
}
