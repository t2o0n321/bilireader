// 測試要換整個平台實作才能注入寫入失敗（mock 的 setValue 辦不到）；
// shared_preferences_platform_interface 是 shared_preferences 的 transitive
// 依賴，為免動 pubspec/lock（測試對照基準）不列入直接依賴，僅此檔豁免。
// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:bilireader/core/version/data/prefs_app_version_store.dart';
import 'package:bilireader/core/version/domain/app_version.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// 版本 store 持久化（改單鍵 JSON 原子寫）：
/// - 碼與名稱同鍵一次寫入（`adaptive_version_json`），不存在半成品混搭；
/// - 寫入失敗（commit false 或平台例外）→ 外拋且**記憶體現值不改**；
/// - 舊兩鍵（adaptive_version_code／adaptive_version_name）唯讀遷入。
/// 失敗注入方式照實寫：shared_preferences mock 無法注入真實 I/O 例外，
/// 本檔改整個 SharedPreferencesStorePlatform（比 AC-T12.3 的「比照順序假件」
/// 更內層，但仍非真實磁碟故障）。

/// commit 永遠回 false 的平台假件（寫入失敗路徑）。
class _CommitFailingPlatformStore extends InMemorySharedPreferencesStore {
  _CommitFailingPlatformStore.withData(super.data) : super.withData();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false; // 什麼都不落盤。
}

/// setValue 直接拋 platform 例外（另一種失敗注入）。
class _ThrowingPlatformStore extends InMemorySharedPreferencesStore {
  _ThrowingPlatformStore.withData(super.data) : super.withData();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    throw StateError('platform disk full');
  }
}

/// 換上自訂平台假件並重啟 SharedPreferences 單例（setMockInitialValues 先清
/// 快取與單例，再覆寫 platform）。
Future<SharedPreferences> _bootPlatform(
  SharedPreferencesStorePlatform platform,
) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  SharedPreferencesStorePlatform.instance = platform;
  return SharedPreferences.getInstance();
}

void main() {
  test('無快取 → 預設 39/1.74.1', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final PrefsAppVersionStore store = PrefsAppVersionStore(
      await SharedPreferences.getInstance(),
    );
    expect(store.current, const AppVersion(code: 39, name: '1.74.1'));
  });

  test('apply 單鍵原子寫：碼＋名稱同一 JSON；重啟沿用', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final PrefsAppVersionStore store = PrefsAppVersionStore(prefs);
    await store.apply(const AppVersion(code: 79, name: '1.9.6'));
    expect(store.current, const AppVersion(code: 79, name: '1.9.6'));

    // 兩欄在同一個鍵的單一值內（無兩段寫入的中間態）。
    expect(
      prefs.getKeys(),
      contains(PrefsAppVersionStore.versionKey),
    );
    expect(
      jsonDecode(prefs.getString(PrefsAppVersionStore.versionKey)!),
      <String, Object>{'code': 79, 'name': '1.9.6'},
    );

    final PrefsAppVersionStore restarted = PrefsAppVersionStore(
      await SharedPreferences.getInstance(),
    );
    expect(restarted.current, const AppVersion(code: 79, name: '1.9.6'));
  });

  test('寫入失敗（commit false）→ 外拋且現值**不改**（新語意）', () async {
    final SharedPreferences prefs = await _bootPlatform(
      _CommitFailingPlatformStore.withData(<String, Object>{
        'flutter.${PrefsAppVersionStore.versionKey}':
            '{"code":79,"name":"1.9.6"}',
      }),
    );
    final PrefsAppVersionStore store = PrefsAppVersionStore(prefs);
    expect(store.current, const AppVersion(code: 79, name: '1.9.6'));

    await expectLater(
      store.apply(const AppVersion(code: 81, name: '1.9.8')),
      throwsStateError,
    );
    expect(store.current, const AppVersion(code: 79, name: '1.9.6')); // 不回滾也不需要：現值從未先改。
  });

  test('平台寫入拋例外 → 現值同樣不改', () async {
    final SharedPreferences prefs = await _bootPlatform(
      _ThrowingPlatformStore.withData(<String, Object>{}),
    );
    final PrefsAppVersionStore store = PrefsAppVersionStore(prefs);
    await expectLater(
      store.apply(const AppVersion(code: 79, name: '1.9.6')),
      throwsStateError,
    );
    expect(store.current, AppVersion.defaultVersion);
  });

  test('舊兩鍵唯讀遷入：各欄合理即沿用（含混搭種子 79×1.74.1）', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'adaptive_version_code': 79,
      'adaptive_version_name': '1.74.1',
    });
    expect(
      PrefsAppVersionStore(await SharedPreferences.getInstance()).current,
      const AppVersion(code: 79, name: '1.74.1'),
    );
  });

  test('舊兩鍵缺值或爛值（碼 <=0／名稱空）→ 退回預設', () async {
    for (final Map<String, Object> seed in <Map<String, Object>>[
      <String, Object>{'adaptive_version_code': 0, 'adaptive_version_name': '1.9.6'},
      <String, Object>{'adaptive_version_code': 79, 'adaptive_version_name': ''},
      <String, Object>{'adaptive_version_code': 79},
      <String, Object>{'adaptive_version_name': '1.9.6'},
    ]) {
      SharedPreferences.setMockInitialValues(seed);
      expect(
        PrefsAppVersionStore(await SharedPreferences.getInstance()).current,
        AppVersion.defaultVersion,
        reason: '$seed',
      );
    }
  });

  test('新鍵 JSON 壞／缺欄／值不合理 → 退回預設（有舊鍵也不撿回）', () async {
    for (final String junk in <String>[
      '{not json',
      '{"code":79}',
      '{"name":"1.9.6"}',
      '{"code":-1,"name":"1.9.6"}',
      '{"code":79,"name":""}',
      '"just a string"',
    ]) {
      SharedPreferences.setMockInitialValues(<String, Object>{
        PrefsAppVersionStore.versionKey: junk,
        'adaptive_version_code': 79, // 同時存在舊鍵也不採用。
        'adaptive_version_name': '1.9.6',
      });
      expect(
        PrefsAppVersionStore(await SharedPreferences.getInstance()).current,
        AppVersion.defaultVersion,
        reason: junk,
      );
    }
  });
}
