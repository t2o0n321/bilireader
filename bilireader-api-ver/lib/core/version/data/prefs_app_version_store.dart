import 'package:shared_preferences/shared_preferences.dart';

import '../domain/app_version.dart';
import '../domain/app_version_store.dart';

/// `shared_preferences` 持久化版本狀態（比照 PrefsSessionStore 模式）：重新啟動
/// 沿用上次成功刷新的版本。只在成功取得時寫入、失敗不清快取（快取規則）。
class PrefsAppVersionStore implements AppVersionStore {
  PrefsAppVersionStore(this._prefs) : _current = _read(_prefs);

  final SharedPreferences _prefs;
  AppVersion _current;

  static const String _kCode = 'adaptive_version_code';
  static const String _kName = 'adaptive_version_name';

  /// 讀快取；缺值或值不合理（碼 <=0 / 名稱空）→ 專案預設版本。
  static AppVersion _read(SharedPreferences prefs) {
    final int? code = prefs.getInt(_kCode);
    final String? name = prefs.getString(_kName);
    if (code == null || code <= 0 || name == null || name.isEmpty) {
      return AppVersion.defaultVersion;
    }
    return AppVersion(code: code, name: name);
  }

  @override
  AppVersion get current => _current;

  @override
  Future<void> apply(AppVersion version) async {
    _current = version;
    await _prefs.setInt(_kCode, version.code);
    await _prefs.setString(_kName, version.name);
  }
}
