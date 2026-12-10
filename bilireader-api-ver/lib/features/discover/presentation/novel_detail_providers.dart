import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../data/discover_providers.dart';
import '../domain/novel_catalog.dart';
import '../domain/novel_summary.dart';

part 'novel_detail_providers.g.dart';

/// 訪客放行（定案）：詳情／推薦／目錄端點站方**匿名即回
/// 業務 200**（實測：getNovelInfo／alsoReading 匿名 200；
/// getchapter 匿名 200），不再本地閘登入——舊註解「實測未登入回
/// 401」過時，原 `_requireLogin` 本地閘把訪客擋在書外（App 自繞）。
/// 站方若仍回 401（如 token 過期殘留），由 ErrorMapper 的 AppError 顯示可理解
/// 訊息（「登入狀態已失效，請重新登入」），錯誤態保留到使用者按「重試」。
///
/// 防迴圈依據（取代舊本地閘的防迴圈理由，規範 §6.3）：本檔 provider **不再
/// watch authControllerProvider**——401→清除→登入態變動不會觸發本鏈重建重發；
/// 錯誤態另以 [_noAutoRetry] 停用 riverpod 3 預設 autoRetry（200ms 起指數退避，
/// 風暴的重發引擎），重發只來自使用者動作（下拉重試／重進頁面）。
Duration? _noAutoRetry(int retryCount, Object error) => null;

/// 小說詳情（`novel/getNovelInfo`，計瀏覽）。失敗以 `AsyncError(AppError)` 呈現。
@Riverpod(retry: _noAutoRetry)
Future<NovelSummary> novelDetail(Ref ref, int articleId) async {
  return (await ref.watch(bookRepositoryProvider).novelDetail(articleId))
      .dataOrThrow();
}

/// 也在看推薦（`novel/alsoReading`）。獨立 provider，失敗不影響主詳情。
@Riverpod(retry: _noAutoRetry)
Future<List<NovelSummary>> alsoReading(Ref ref, int articleId) async {
  return (await ref.watch(bookRepositoryProvider).alsoReading(articleId))
      .dataOrThrow();
}

/// 章節目錄（`novel/getchapter`，永久快取優先；訪客可讀，見檔頭說明）。
@Riverpod(retry: _noAutoRetry)
Future<NovelCatalog> novelCatalog(Ref ref, int articleId) async {
  return (await ref.watch(catalogRepositoryProvider).catalog(articleId))
      .dataOrThrow();
}
