import 'app_version.dart';

/// 501 恢復路徑的窄介面：網路層（AdaptiveVersionInterceptor、
/// buildDioClient）只依賴此抽象，不直接吃具體 VersionRefresher 類別，可替換、
/// 可單獨以假件測試。實作見 application/version_refresher.dart。
abstract interface class AppVersionRefresher {
  /// 目前送出版本（與 store.current 同源；供攔截器比對請求實際送出的版本頭，
  /// （供比對）。
  AppVersion get current;

  /// 501 觸發的刷新（來源優先序與自我保護見實作）。回傳 null 代表不重試。
  Future<AppVersion?> refreshFromCdnOrFallback();
}
