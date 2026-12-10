import 'package:dio/dio.dart';

import '../../constants/api_constants.dart';

/// 裝名頭攔截器：照官方 1.9.6 Retrofit 鏈
/// `AppPackageInterceptor` 慣例，對白名單路徑補送
/// `X-App-Package-Name: com.linovelib.bilinovel`（寫死常數）。
///
/// 官方來源（唯讀反編譯，路徑逐條抄於 [ApiConstants.packageNamePaths]）：
/// - `AppPackageInterceptor.java:83-96` intercept：normalizePath → 白名單命中
///   → 加 X-App-Package-Name；
/// - `:38-46` normalizePath：自第一個 `/client/` 起截，找不到原樣；
///   官方輸入為 URL path（query／fragment 已剝除，`ec/x.java:70-77`），
///   故本檔同取 `uri.path`。
/// - `:48-52` requiresPackageName：READING ∪ REWARD 兩組白名單聯集。
///
/// 邊界：
/// - **不實作任何簽章／完整性驗證**（實測裝名頭非簽章硬門檻）；
///   官方 :87-90 的「實際包名≠官方包名即拋 ClientUpgradeRequiredException」
///   是官方自我檢查，本 App 送值寫死、恒等成立，不落地。
/// - REWARD_PATHS 的 `X-App-Install-Id`（官方 :93-95）本輪不做（範圍控制）。
/// - WebSocket 不適用：官方 WS 握手手刻 header、不含裝名頭（结论與證據見
///   docs/架構.md §三）。
class PackageNameInterceptor extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (requiresPackageName(options.uri.path)) {
      options.headers[ApiConstants.headerAppPackageName] =
          ApiConstants.officialPackageName;
    }
    handler.next(options);
  }

  /// 官方 normalizePath（AppPackageInterceptor.java:38-46）：取第一個
  /// [ApiConstants.packageNamePathAnchor] 起的子字串；無錨點回原值。
  static String normalizePath(String path) {
    final int i = path.indexOf(ApiConstants.packageNamePathAnchor);
    return i < 0 ? path : path.substring(i);
  }

  /// 是否需裝名頭（官方 requiresPackageName，:48-52：normalizePath 後
  /// 命中 [ApiConstants.packageNamePaths]）。
  static bool requiresPackageName(String path) =>
      ApiConstants.packageNamePaths.contains(normalizePath(path));
}
