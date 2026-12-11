import 'dart:async';

import '../models.dart';
import '../storage/session_token_store.dart';
import 'account_scope.dart';
import 'api/api_client.dart';
import 'api/config_api.dart';

class _CloudSession {
  const _CloudSession({
    required this.token,
    required this.accountPhone,
    required this.accountUserId,
    required this.storageKey,
  });

  final String token;
  final String accountPhone;
  final String accountUserId;
  final String storageKey;
}

class AccountDataSync {
  AccountDataSync(this.state, {ApiClient? apiClient})
    : _api = apiClient ?? ApiClient() {
    _config = ConfigApi(_api);
  }

  static const storageBaseKey = 'QIHU_APP_STATE_V2';
  static const legacyStorageKey = 'QIHU_APP_STATE_V1';
  static AccountDataSync? active;

  final AppState state;
  final ApiClient _api;
  late final ConfigApi _config;
  Timer? _debounce;
  String? _boundIdentity;
  bool _restoring = false;
  bool _disposed = false;

  static String storageKeyFor({
    required String accountPhone,
    required String accountUserId,
  }) {
    return AccountScope.storageKey(
      storageBaseKey,
      phone: accountPhone,
      userId: accountUserId,
    );
  }

  Future<void> initialize() async {
    active = this;
    state.addListener(_onStateChanged);
    await _restoreOrSeed();
  }

  Future<void> handleSignIn() async {
    await _restoreOrSeed();
  }

  Future<void> _restoreOrSeed() async {
    if (_restoring || !state.signedIn || state.isGuest) return;
    _restoring = true;
    try {
      final session = await _readCurrentSession();
      if (session == null) return;
      _bindSession();
      await state.preparePhotosForCloud();
      if (!await _isCurrentSession(session)) return;
      final remote = await _config.readUser(session.storageKey, session.token);
      if (!await _isCurrentSession(session)) return;
      var restored = await state.restoreCloudSnapshot(
        remote,
        expectedAccountPhone: session.accountPhone,
        expectedAccountUserId: session.accountUserId,
      );
      if (!restored &&
          AccountScope.ownsLegacyData(session.accountPhone) &&
          await _isCurrentSession(session)) {
        final legacy = await _config.readUser(legacyStorageKey, session.token);
        if (await _isCurrentSession(session)) {
          restored = await state.restoreCloudSnapshot(
            legacy,
            expectedAccountPhone: session.accountPhone,
            expectedAccountUserId: session.accountUserId,
            allowLegacyUnscoped: true,
          );
        }
      }
      if (await _isCurrentSession(session)) {
        await _save(session);
      }
    } on Object {
      // Local data remains available if cloud synchronization is unavailable.
    } finally {
      _restoring = false;
    }
  }

  void _onStateChanged() {
    if (_disposed) return;
    if (!state.signedIn || state.isGuest) {
      _boundIdentity = null;
      _debounce?.cancel();
      return;
    }
    if (_boundIdentity != null && _boundIdentity != state.accountIdentity) {
      _boundIdentity = null;
      _debounce?.cancel();
    }
    if (_restoring) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1800), () {
      unawaited(syncNow());
    });
  }

  Future<void> syncNow() async {
    if (_restoring || !state.signedIn || state.isGuest || _disposed) return;
    final session = await _readCurrentSession();
    if (session == null) return;
    _bindSession();
    await _save(session);
  }

  Future<void> _save(_CloudSession session) async {
    try {
      await state.preparePhotosForCloud();
      if (!await _isCurrentSession(session)) return;
      await _config.saveUser(
        key: session.storageKey,
        value: state.exportCloudSnapshot(),
        remark: '栖护账号数据',
        token: session.token,
      );
    } on Object {
      // The local snapshot remains authoritative until the next successful sync.
    }
  }

  Future<_CloudSession?> _readCurrentSession() async {
    final token = await SessionTokenStore.read();
    if (token == null ||
        token.trim().isEmpty ||
        _disposed ||
        !state.signedIn ||
        state.isGuest ||
        !state.hasAccountIdentity) {
      return null;
    }
    return _CloudSession(
      token: token.trim(),
      accountPhone: state.accountPhone,
      accountUserId: state.accountUserId,
      storageKey: storageKeyFor(
        accountPhone: state.accountPhone,
        accountUserId: state.accountUserId,
      ),
    );
  }

  Future<bool> _isCurrentSession(_CloudSession session) async {
    final current = await _readCurrentSession();
    return current != null &&
        current.token == session.token &&
        current.storageKey == session.storageKey;
  }

  void _bindSession() {
    _boundIdentity = state.accountIdentity;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _debounce?.cancel();
    state.removeListener(_onStateChanged);
    if (identical(active, this)) active = null;
    _api.close();
  }
}
