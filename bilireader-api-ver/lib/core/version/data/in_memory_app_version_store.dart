import '../domain/app_version.dart';
import '../domain/app_version_store.dart';

/// 記憶體版版本狀態（不持久化）：供測試注入，亦作未接 SharedPreferences 時的
/// 預設實作。
class InMemoryAppVersionStore implements AppVersionStore {
  InMemoryAppVersionStore([this._current = AppVersion.defaultVersion]);

  AppVersion _current;

  @override
  AppVersion get current => _current;

  @override
  Future<void> apply(AppVersion version) async {
    _current = version;
  }
}
