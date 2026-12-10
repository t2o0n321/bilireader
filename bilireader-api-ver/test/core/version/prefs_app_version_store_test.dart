import 'package:bilireader/core/version/data/prefs_app_version_store.dart';
import 'package:bilireader/core/version/domain/app_version.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 版本 store 持久化：重啟沿用上次成功刷新的值；缺值/爛值退回預設。
void main() {
  test('無快取 → 預設 39/1.74.1', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final PrefsAppVersionStore store = PrefsAppVersionStore(
      await SharedPreferences.getInstance(),
    );
    expect(store.current, const AppVersion(code: 39, name: '1.74.1'));
  });

  test('apply 持久化 → 重新啟動（重讀 prefs）沿用新值', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final PrefsAppVersionStore store = PrefsAppVersionStore(prefs);
    await store.apply(const AppVersion(code: 79, name: '1.9.6'));

    final PrefsAppVersionStore restarted = PrefsAppVersionStore(
      await SharedPreferences.getInstance(),
    );
    expect(restarted.current, const AppVersion(code: 79, name: '1.9.6'));
  });

  test('快取值不合理（碼 <=0 或名稱空）→ 退回預設', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'adaptive_version_code': 0,
      'adaptive_version_name': '1.9.6',
    });
    expect(
      PrefsAppVersionStore(await SharedPreferences.getInstance()).current,
      AppVersion.defaultVersion,
    );

    SharedPreferences.setMockInitialValues(<String, Object>{
      'adaptive_version_code': 79,
      'adaptive_version_name': '',
    });
    expect(
      PrefsAppVersionStore(await SharedPreferences.getInstance()).current,
      AppVersion.defaultVersion,
    );
  });
}
