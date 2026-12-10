import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../di/infra_providers.dart';

part 'auth_controller.g.dart';

/// 認證狀態快照。groupId 語意見 apk/docs（1=管理員、5=作者、6=用愛發電）。
@immutable
class AuthSnapshot {
  const AuthSnapshot({required this.isLoggedIn, this.groupId});

  final bool isLoggedIn;
  final int? groupId;

  /// 是否具作者專區權限（規範 §2.2 / doc 09）。
  bool get canAccessAuthorZone =>
      isLoggedIn && (groupId == 1 || groupId == 5 || groupId == 6);
}

/// 全域認證狀態（keepAlive）。以 [AuthSessionManager] 為本地 session 來源。
/// 啟動時載入儲存的 token/uid/groupid；登入/登出/401·666 失效時更新（規範 §6.3）。
@Riverpod(keepAlive: true)
class AuthController extends _$AuthController {
  @override
  AuthSnapshot build() {
    unawaited(_restore());
    return const AuthSnapshot(isLoggedIn: false);
  }

  Future<void> _restore() async {
    final data = await ref.read(authSessionManagerProvider).load();
    state = AuthSnapshot(isLoggedIn: data.isLoggedIn, groupId: data.groupId);
  }

  /// 登入 / 登出 / 註冊後由 auth feature 呼叫，重新從 session 載入狀態。
  Future<void> refresh() => _restore();

  /// 登入 / 註冊成功後保存 session（Phase 4 認證流程呼叫）。
  Future<void> markLoggedIn({
    required String token,
    int? uid,
    int? groupId,
  }) async {
    await ref
        .read(authSessionManagerProvider)
        .persist(token: token, uid: uid, groupId: groupId);
    state = AuthSnapshot(isLoggedIn: true, groupId: groupId);
  }

  /// 登出：無論 server 是否成功都清本地登入態（規範 §7.3）。
  Future<void> logout() async {
    await ref.read(authSessionManagerProvider).clear();
    state = const AuthSnapshot(isLoggedIn: false);
  }

  /// 401/666 集中處理（規範 §6.3）：5 秒 debounce 清 token/uid/groupid，並更新狀態。
  ///
  /// 狀態收口：**只要執行過清除，無論清理成敗**，state
  /// 一律落 logged-out。清除鏈本身已設計為例外不外漏（AuthSessionManager.clear
  /// 逐步最佳努力）；此處再兜底未預期例外，auth 態不得卡 logged-in——否則
  /// 詳情頁等觀察端每輪放行重發，形成登入失效迴圈風暴。同一次失效因 debounce
  /// 保留，最多觸發一次清除；debounce 命中（未執行清除）時不動狀態。
  Future<void> onAuthFailure(int code) async {
    bool cleared = false;
    bool failed = false;
    try {
      cleared = await ref
          .read(authSessionManagerProvider)
          .clearWithDebounce(nowMs: DateTime.now().millisecondsSinceEpoch);
    } on Object catch (e, s) {
      failed = true;
      debugPrint('[auth] 401/666 清除鏈未預期例外（狀態收口 logged-out）：$e\n$s');
    }
    if (cleared || failed) {
      state = const AuthSnapshot(isLoggedIn: false);
    }
  }
}
