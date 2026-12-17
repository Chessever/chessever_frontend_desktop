Future<String> watchWebReward(
  bool Function() eligible,
  void Function() grant, {
  required Future<String> Function(String unit) prepare,
}) async => 'unavailable';
