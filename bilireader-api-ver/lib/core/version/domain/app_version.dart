import 'package:flutter/foundation.dart';

import '../../constants/api_constants.dart';

/// 目前送出的 App 版本（`App-Version-Code` / `App-Version-Name`）。
/// 不可變值型別；現值由 AppVersionStore（見 app_version_store.dart）持有
///（自適應版本定案）。
@immutable
class AppVersion {
  const AppVersion({required this.code, required this.name});

  /// 專案預設版本（無本機快取時的第一個值；即原硬編 39 / 1.74.1）。
  static const AppVersion defaultVersion = AppVersion(
    code: ApiConstants.defaultVersionCode,
    name: ApiConstants.defaultVersionName,
  );

  /// 內建最新已知版本（CDN 抓不到／解析失敗時的退路，第三來源）。
  static const AppVersion builtInLatest = AppVersion(
    code: ApiConstants.fallbackVersionCode,
    name: ApiConstants.fallbackVersionName,
  );

  final int code;
  final String name;

  /// 送出版本 header（REST VersionInterceptor 與 WS 握手共用同一格式）。
  Map<String, String> get headers => <String, String>{
    ApiConstants.headerVersionCode: '$code',
    ApiConstants.headerVersionName: name,
  };

  /// 自請求實際送出的 header 解析版本（攔截器據此
  /// 比對 store 現值，判斷該請求是否帶著舊版頭送出）。缺欄位或值不合理 →
  /// null，代表無法判定，呼叫方應走刷新路徑。
  static AppVersion? fromSentHeaders(Map<String, dynamic> headers) {
    final Object? code = headers[ApiConstants.headerVersionCode];
    final Object? name = headers[ApiConstants.headerVersionName];
    final int? parsedCode = code is int ? code : int.tryParse('${code ?? ''}');
    if (parsedCode == null || name is! String || name.isEmpty) {
      return null;
    }
    return AppVersion(code: parsedCode, name: name);
  }

  /// 比兩個點分數字版本名稱（數值逐段比較：1.9.10 > 1.9.6；段數不同以 0 補齊）。
  /// 注意：官方換過命名制度（1.74.x → 1.9.x，碼仍遞增），**跨制度的名稱大小無意義**，
  /// 此比較僅適用於同格式名稱；有映射表可查時應改用映射碼（見 version_refresher）。
  static int compareNames(String a, String b) {
    final List<int> xa = _segments(a);
    final List<int> xb = _segments(b);
    final int n = xa.length > xb.length ? xa.length : xb.length;
    for (int i = 0; i < n; i++) {
      final int va = i < xa.length ? xa[i] : 0;
      final int vb = i < xb.length ? xb[i] : 0;
      if (va != vb) {
        return va.compareTo(vb);
      }
    }
    return 0;
  }

  static List<int> _segments(String version) => version
      .split('.')
      .map((String part) => int.tryParse(part.trim()) ?? 0)
      .toList();

  @override
  bool operator ==(Object other) =>
      other is AppVersion && other.code == code && other.name == name;

  @override
  int get hashCode => Object.hash(code, name);

  @override
  String toString() => 'AppVersion($code/$name)';
}
