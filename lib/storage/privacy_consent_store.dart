import 'package:shared_preferences/shared_preferences.dart';

abstract final class PrivacyConsentStore {
  static const currentVersion = 2;
  static const _key = 'qihu.privacy.agreedVersion';

  static Future<bool> hasCurrentConsent() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getInt(_key) == currentVersion;
  }

  static Future<void> accept() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt(_key, currentVersion);
  }
}
