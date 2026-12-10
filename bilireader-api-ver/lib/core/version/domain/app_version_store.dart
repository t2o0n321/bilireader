import 'app_version.dart';

/// 版本 header 現值狀態（VersionHeaderState）：REST VersionInterceptor、自適應
/// 攔截器與 WS 握手共用的唯一事實來源；使用方唯讀，更新由版本刷新流程進行
///（自適應版本定案，取代直接讀 api_constants 常數）。
abstract interface class AppVersionStore {
  /// 目前送出的版本（同步讀，供攔截器 onRequest 使用）。
  AppVersion get current;

  /// 套用新版本並持久化。只在成功取得版本情報時呼叫；失敗不清現值（快取規則）。
  Future<void> apply(AppVersion version);
}
