abstract final class AccountScope {
  static const legacyDataOwnerPhone = '15834181077';

  static String normalizePhone(String value) {
    return value.replaceAll(RegExp(r'[^0-9]'), '').trim();
  }

  static String normalizeUserId(String value) {
    return value.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  }

  static bool sameAccount({
    required String firstPhone,
    required String firstUserId,
    required String secondPhone,
    required String secondUserId,
  }) {
    final first = identity(phone: firstPhone, userId: firstUserId);
    final second = identity(phone: secondPhone, userId: secondUserId);
    return first.isNotEmpty && first == second;
  }

  static bool ownsLegacyData(String phone) {
    return normalizePhone(phone) == legacyDataOwnerPhone;
  }

  static String identity({required String phone, required String userId}) {
    final normalizedPhone = normalizePhone(phone);
    final normalizedUserId = normalizeUserId(userId);
    if (normalizedPhone.isEmpty || normalizedUserId.isEmpty) return '';
    return '${normalizedPhone}_$normalizedUserId';
  }

  static String storageKey(
    String baseKey, {
    required String phone,
    required String userId,
  }) {
    final accountIdentity = identity(phone: phone, userId: userId);
    if (accountIdentity.isEmpty) {
      throw StateError('当前账号缺少手机号或用户标识');
    }
    return '${baseKey}_$accountIdentity';
  }
}
