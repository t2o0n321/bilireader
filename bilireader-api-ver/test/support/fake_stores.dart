import 'package:bilireader/core/network/api_result.dart';
import 'package:bilireader/core/storage/session_store.dart';
import 'package:bilireader/core/storage/token_store.dart';
import 'package:bilireader/core/version/domain/app_version.dart';
import 'package:bilireader/core/version/domain/app_version_refresher.dart';
import 'package:bilireader/core/version/domain/app_version_store.dart';
import 'package:bilireader/core/version/domain/version_source.dart';
import 'package:bilireader/features/system/domain/feedback_options.dart';
import 'package:bilireader/features/system/domain/system_entities.dart';
import 'package:bilireader/features/system/domain/system_repository.dart';

/// 記憶體版 TokenStore，供單元測試注入。[deletes] 累計刪除次數
///（斷言「同一次失效最多觸發一次清除」）。
class FakeTokenStore implements TokenStore {
  String? token;
  int deletes = 0;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async {
    token = value;
  }

  @override
  Future<void> delete() async {
    deletes++;
    token = null;
  }
}

/// 記憶體版 SessionStore，套用與正式實作相同的 uid<=0 / groupId<0 過濾。
class FakeSessionStore implements SessionStore {
  int? uid;
  int? groupId;

  @override
  Future<int?> readUid() async => (uid == null || uid! <= 0) ? null : uid;

  @override
  Future<void> writeUid(int value) async {
    uid = value;
  }

  @override
  Future<int?> readGroupId() async =>
      (groupId == null || groupId! < 0) ? null : groupId;

  @override
  Future<void> writeGroupId(int value) async {
    groupId = value;
  }

  @override
  Future<void> clear() async {
    uid = null;
    groupId = null;
  }
}

/// 記憶體版 VersionSource：回傳指定版本名稱並累計呼叫次數；[transportFailures]
/// 指定前 N 次呼叫擲傳輸層錯誤（模擬 CDN 連線失敗）。
class FakeVersionSource implements VersionSource {
  FakeVersionSource({this.name, this.transportFailures = 0});

  String? name;
  int transportFailures;
  int calls = 0;

  @override
  Future<String?> fetchLatestVersionName() async {
    calls++;
    if (transportFailures > 0) {
      transportFailures--;
      throw Exception('cdn transport failure');
    }
    return name;
  }
}

/// apply 會丟例外的版本狀態（模擬 PrefsAppVersionStore 寫入 prefs 時丟平臺
/// 例外：先改記憶體現值、持久化失敗，測試用）。
class ThrowingApplyAppVersionStore implements AppVersionStore {
  ThrowingApplyAppVersionStore([this._current = AppVersion.defaultVersion]);

  AppVersion _current;

  @override
  AppVersion get current => _current;

  @override
  Future<void> apply(AppVersion version) async {
    _current = version;
    throw StateError('prefs write failed');
  }
}

/// 刷新永遠丟例外的窄介面假件（驗證刷新器拋出非 DioException 時攔截器仍
/// 放行原始請求、不懸掛）。
class ThrowingRefreshAppVersionRefresher implements AppVersionRefresher {
  ThrowingRefreshAppVersionRefresher({this.current = AppVersion.defaultVersion});

  @override
  final AppVersion current;

  @override
  Future<AppVersion?> refreshFromCdnOrFallback() async {
    throw StateError('refresher boom');
  }
}

/// 現值取值（current getter）就丟例外的窄介面假件（
/// 驗證攔截器現值取值段在 try 內、拋例外時以**原始回應／錯誤**收尾，
/// 語意不偏離成 DioExceptionType.unknown、不靠 dio 版本 zone 兜底）。
class ThrowingCurrentAppVersionRefresher implements AppVersionRefresher {
  @override
  AppVersion get current => throw StateError('current boom');

  int refreshCalls = 0;

  @override
  Future<AppVersion?> refreshFromCdnOrFallback() async {
    refreshCalls++;
    return null;
  }
}

/// 刷新永遠回 null 的窄介面假件（模擬節流窗內／CDN 已放棄），並累計呼叫
/// 次數（驗證舊版頭重試路徑根本不走刷新）。
class NullRefreshAppVersionRefresher implements AppVersionRefresher {
  NullRefreshAppVersionRefresher(this.current);

  @override
  final AppVersion current;

  int calls = 0;

  @override
  Future<AppVersion?> refreshFromCdnOrFallback() async {
    calls++;
    return null;
  }
}

/// 無網路版 SystemRepository，供 shell / golden / smoke 測試：啟動流程（啟動公告 /
/// 自動簽到）走安全預設，不觸網、不彈公告。
class FakeSystemRepository implements SystemRepository {
  const FakeSystemRepository();

  @override
  Future<ApiResult<SignInResult>> signIn() async =>
      const ApiSuccess<SignInResult>(SignInResult(points: 0, totalScore: 0));

  @override
  Future<ApiResult<List<VersionLog>>> changelog() async =>
      const ApiSuccess<List<VersionLog>>(<VersionLog>[]);

  @override
  Future<ApiResult<StartupAnnouncement?>> startupAnnouncement() async =>
      const ApiSuccess<StartupAnnouncement?>(null);

  @override
  Future<ApiResult<int>> submitFeedback({
    required FeedbackSort sort,
    required FeedbackType type,
    required String title,
    required String content,
  }) async => const ApiSuccess<int>(0);
}
