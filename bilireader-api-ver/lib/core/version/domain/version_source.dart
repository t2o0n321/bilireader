/// 版本情報外部來源（來源優先序第二：官方 CDN 下載頁）。
///
/// 只回傳最新版本「名稱」字串，抓不到或內容格式不符回 null。CDN 內容屬外部
/// 不可信資料：實作須以嚴格格式解析，除版本名稱外不採用任何欄位。
abstract interface class VersionSource {
  Future<String?> fetchLatestVersionName();
}
