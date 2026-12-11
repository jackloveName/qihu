import 'package:shared_preferences/shared_preferences.dart';

abstract final class InstallationStateStore {
  static const _markerKey = 'qihu.installation.initialized';

  static Future<bool> initialize() async {
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool(_markerKey) == true) return false;
    await preferences.setBool(_markerKey, true);
    return true;
  }
}
