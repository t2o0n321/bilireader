import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/app_version.dart';
import '../domain/app_version_store.dart';

/// `shared_preferences` 持久化版本狀態（比照 PrefsSessionStore 模式）：重新啟動
/// 沿用上次成功刷新的版本。只在成功取得時寫入、失敗不清快取（快取規則）。
///
/// 改為**單鍵 JSON 原子寫**：
/// - 碼與名稱同存一鍵（[versionKey]）單一 JSON 值，一次 `setString` 落盤，
///   結構上不存在「新碼×舊名」半成品混搭快取（原兩段寫入的中間態）；
/// - 寫入失敗（平台例外或 commit 回 false）→ 外拋（由 VersionRefresher 依
/// 語意視同刷新失敗），且**記憶體現值不改**——原實作先改現值再寫入，
///   失敗當次留髒值。
/// - 本倉 shared_preferences 2.5.5 已無 `setAll` API（lib/src/
///   shared_preferences_legacy.dart 僅剩逐鍵 set），故以單鍵 JSON 達成一次寫入。
class PrefsAppVersionStore implements AppVersionStore {
  PrefsAppVersionStore(this._prefs) : _current = _read(_prefs);

  final SharedPreferences _prefs;
  AppVersion _current;

  /// 版本現值唯一持久鍵（值＝`{"code":int,"name":String}`）。
  static const String versionKey = 'adaptive_version_json';

  /// 單鍵化之前的兩鍵 schema：**唯讀遷入**（新版本不再寫入；
  /// 開發機舊快取首次讀取沿用，之後由 [versionKey] 接管）。
  static const String _legacyCodeKey = 'adaptive_version_code';
  static const String _legacyNameKey = 'adaptive_version_name';

  /// 讀快取：新鍵優先，值不合理（JSON 壞／缺欄／碼 <=0／名稱空）→ 預設，
  /// **不撿回舊鍵**（新鍵存在代表已用新 schema，壞值視為污染退預設）；
  /// 新鍵不存在才讀舊兩鍵（比照舊語意：碼 <=0／名稱空 → 預設）。
  static AppVersion _read(SharedPreferences prefs) {
    final String? raw = prefs.getString(versionKey);
    if (raw != null) {
      return _parse(raw) ?? AppVersion.defaultVersion;
    }
    final int? code = prefs.getInt(_legacyCodeKey);
    final String? name = prefs.getString(_legacyNameKey);
    if (code == null || code <= 0 || name == null || name.isEmpty) {
      return AppVersion.defaultVersion;
    }
    return AppVersion(code: code, name: name);
  }

  static AppVersion? _parse(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final Object? code = decoded['code'];
      final Object? name = decoded['name'];
      if (code is! num || code.toInt() <= 0 || name is! String || name.isEmpty) {
        return null;
      }
      return AppVersion(code: code.toInt(), name: name);
    } on FormatException {
      return null;
    }
  }

  @override
  AppVersion get current => _current;

  @override
  Future<void> apply(AppVersion version) async {
    final bool committed = await _prefs.setString(
      versionKey,
      jsonEncode(<String, Object>{'code': version.code, 'name': version.name}),
    );
    if (!committed) {
      // commit false：持久層沒寫進去，現值保持舊值（失敗不改現值）。
      throw StateError('adaptive version prefs commit failed: $version');
    }
    _current = version; // 只有寫入成功才更新現值。
  }
}
