import 'package:flutter/foundation.dart';

import '../../constants/api_constants.dart';
import '../domain/app_version.dart';
import '../domain/app_version_refresher.dart';
import '../domain/app_version_store.dart';
import '../domain/version_source.dart';

/// 版本刷新控制器（定案之來源優先序）：
/// ①啟動公告 latestVersionCode/latestVersionName → [applyAnnouncementVersion]
///（既有請求鏈回寫，零新增請求）；
/// ②CDN 版本名稱＋內建名→碼映射（[VersionSource]，未知新版名稱用內建最新版碼）；
/// ③內建最新值 [AppVersion.builtInLatest]（CDN 抓不到／解析失敗的退路）。
///
/// 自我保護：單一飛躍（併發 501 只打一次 CDN）、[ApiConstants.versionRefreshDebounce]
/// 節流、CDN 失敗後本 session 不再打 CDN（避免卡死與轟炸）。只在成功取得時更新
/// 現值、失敗不清快取（快取規則）。
class VersionRefresher implements AppVersionRefresher {
  VersionRefresher({
    required VersionSource source,
    required AppVersionStore store,
    DateTime Function() now = DateTime.now,
  }) : _source = source,
       _store = store,
       _now = now;

  final VersionSource _source;
  final AppVersionStore _store;
  final DateTime Function() _now;

  /// 現值（供攔截器比對請求送出的版本頭）。
  @override
  AppVersion get current => _store.current;

  DateTime? _lastCdnAttempt;
  Future<AppVersion?>? _inFlight;
  bool _cdnAbandoned = false;

  /// 來源①：啟動公告回應回寫（非空就原樣套用；缺任一欄位不覆寫，成功才更新）。
  /// 與 _adopt 一致的「以碼防降級」：較低碼的公告不得把已
  /// 刷新的現值壓回去。回寫失敗不丟出（不得中斷公告顯示）。
  Future<void> applyAnnouncementVersion({
    String? versionName,
    int? versionCode,
  }) async {
    final String name = versionName?.trim() ?? '';
    if (name.isEmpty || versionCode == null || versionCode <= 0) {
      return;
    }
    final AppVersion next = AppVersion(code: versionCode, name: name);
    final AppVersion current = _store.current;
    if (next == current || next.code < current.code) {
      return;
    }
    try {
      await _store.apply(next);
    } on Object catch (e) {
      debugPrint('[version] 公告版本回寫失敗，維持現值繼續顯示公告：$e');
    }
  }

  /// 來源②③：501 觸發的刷新。回傳可用於重試的新版本；回 null 代表不重試
  ///（同名稱／已是內建最新／節流窗內／CDN 本 session 已放棄）。
  @override
  Future<AppVersion?> refreshFromCdnOrFallback() async {
    if (_cdnAbandoned) {
      return null;
    }
    final Future<AppVersion?>? inFlight = _inFlight;
    if (inFlight != null) {
      return inFlight; // 單一飛躍：併發 501 共用同一次刷新。
    }
    final DateTime? last = _lastCdnAttempt;
    if (last != null &&
        _now().difference(last) < ApiConstants.versionRefreshDebounce) {
      return null;
    }
    final Future<AppVersion?> future = _refreshOnce();
    _inFlight = future;
    try {
      return await future;
    } finally {
      if (_inFlight == future) {
        _inFlight = null;
      }
    }
  }

  Future<AppVersion?> _refreshOnce() async {
    _lastCdnAttempt = _now();
    // 來源實作約定回 null 表失敗；仍抵禦丟出例外（一律視為 CDN 失敗走退路）。
    String? name;
    try {
      name = await _source.fetchLatestVersionName();
    } on Object {
      name = null;
    }
    if (name == null) {
      _cdnAbandoned = true; // 之後不再打 CDN；本輪以內建最新值重試一次。
      return _adopt(AppVersion.builtInLatest);
    }
    // 名稱→碼採內建映射；未知新版名稱用內建最新版（1.9.6/79）的碼。
    return _adopt(
      AppVersion(
        code:
            ApiConstants.versionCodeByName[name] ??
            ApiConstants.fallbackVersionCode,
        name: name,
      ),
    );
  }

  /// 採用判斷：名稱等於現值 → 擋下原因不是版本號，不重試。
  /// 其餘以「碼」防降級：versionCode 是官方單調遞增的建置計數器（查證紀錄：
  /// 復查 12 組資料點確認嚴格遞增、與名稱無算式關係），
  /// 名稱跨命名制度（1.74.1→1.9.6）不可比新舊，碼可比；
  /// 未知名稱以映射退路碼 79 計。通過才寫入現值並回傳供重試；寫入失敗
  ///（prefs 例外）視同本次刷新失敗，回 null 不外拋。
  Future<AppVersion?> _adopt(AppVersion next) async {
    final AppVersion current = _store.current;
    if (next.name == current.name || next.code < current.code) {
      return null;
    }
    try {
      await _store.apply(next);
    } on Object catch (e) {
      debugPrint('[version] 刷新後寫入版本失敗，本次刷新視同失敗：$e');
      return null;
    }
    return next;
  }
}
