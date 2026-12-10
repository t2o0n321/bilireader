import 'package:bilireader/core/di/infra_providers.dart';
import 'package:bilireader/core/router/auth_controller.dart';
import 'package:bilireader/core/storage/database/app_database.dart';
import 'package:bilireader/core/storage/database/database_providers.dart';
import 'package:bilireader/core/version/data/in_memory_app_version_store.dart';
import 'package:bilireader/core/version/version_providers.dart';
import 'package:bilireader/core/ws/app_web_socket.dart';
import 'package:bilireader/core/ws/socket_event.dart';
import 'package:bilireader/core/ws/ws_providers.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_stores.dart';

void main() {
  test(
    'WS 依賴宣告式：登入態翻轉 → socket provider 重建、舊連線 dispose 斷線',
    () async {
      final FakeTokenStore ts = FakeTokenStore();
      final FakeSessionStore ss = FakeSessionStore();
      final ProviderContainer container = ProviderContainer(
        overrides: [
          tokenStoreProvider.overrideWithValue(ts),
          sessionStoreProvider.overrideWithValue(ss),
          appVersionStoreProvider.overrideWithValue(InMemoryAppVersionStore()),
          // 登出走 owner-cache 清理（真 DAO）：比照 dao 測試改掛記憶體 DB。
          appDatabaseProvider.overrideWith((ref) {
            final AppDatabase db = AppDatabase(NativeDatabase.memory());
            ref.onDispose(db.close);
            return db;
          }),
        ],
      );
      addTearDown(container.dispose);
      // 模擬通知頁掛著 socket provider（有監聽者、非閒置）。
      final sub = container.listen(noticeSocketProvider, (_, _) {});
      addTearDown(sub.close);

      final AppWebSocket first = container.read(noticeSocketProvider);

      // 登入：狀態變動必須讓 socket provider 重建（舊 socket dispose＝斷線）。
      await container
          .read(authControllerProvider.notifier)
          .markLoggedIn(token: 't1', uid: 1, groupId: 6);
      await pumpEventQueue();
      final AppWebSocket second = container.read(noticeSocketProvider);
      expect(second, isNot(same(first)));
      expect(first.status.value, SocketStatus.idle); // 舊執行緒已 dispose（斷線）

      // 登出（走完整 clear 鏈）：修正前 onCleared 在 manager ref 上 invalidate
      // 下游 socket → CircularDependencyError 外漏；修正後不得拋、且再重建一次。
      await container.read(authControllerProvider.notifier).logout();
      await pumpEventQueue();
      final AppWebSocket third = container.read(noticeSocketProvider);
      expect(third, isNot(same(second)));
      expect(second.status.value, SocketStatus.idle);
      expect(container.read(authControllerProvider).isLoggedIn, isFalse);
    },
  );
}
