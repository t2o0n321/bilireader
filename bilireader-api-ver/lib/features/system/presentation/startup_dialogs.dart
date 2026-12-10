import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../domain/system_entities.dart';
import 'system_controllers.dart';

/// 顯示啟動公告 modal（設計稿「③ 啟動公告 Announcement」`.dlg`）。任何方式關閉都標記已看
///（同一份不再彈，內容更新才再彈）。有 actionUrl 才顯示行動按鈕。
Future<void> showStartupAnnouncementDialog(
  BuildContext context,
  WidgetRef ref,
  StartupAnnouncement ann,
) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.5), // .scrim
    builder: (BuildContext ctx) => _AnnouncementDialog(ann: ann),
  );
  // 關閉後標記已看（下次啟動不再彈；內容變更會有新簽章而重彈）。
  await ref.read(systemStartupProvider.notifier).markAnnouncementSeen(ann);
}

class _AnnouncementDialog extends ConsumerWidget {
  const _AnnouncementDialog({required this.ann});

  final StartupAnnouncement ann;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String title = (ann.title ?? '').trim().isEmpty
        ? '站內公告'
        : ann.title!.trim();
    final String body = (ann.content ?? '').trim();
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: _DlgCard(
        kicker: '站內公告',
        title: title,
        body: body,
        actionText: ann.hasAction ? (ann.actionText ?? '查看詳情') : null,
        onAction: ann.hasAction
            ? () async {
                await ref
                    .read(systemStartupProvider.notifier)
                    .openUrl(ann.actionUrl!);
                if (context.mounted) {
                  Navigator.of(context).pop();
                }
              }
            : null,
        secondaryText: '我知道了',
        onSecondary: () => Navigator.of(context).pop(),
        onClose: () => Navigator.of(context).pop(),
      ),
    );
  }
}

/// `.dlg` 卡片（啟動公告用）：`.dkick`、標題、內文、
/// 主行動 `.dbtn`、次行動 `.dsec`、右上關閉 `.dclose`。
class _DlgCard extends StatelessWidget {
  const _DlgCard({
    required this.kicker,
    required this.title,
    required this.body,
    this.actionText,
    this.onAction,
    this.secondaryText,
    this.onSecondary,
    this.onClose,
  });

  final String kicker;
  final String title;
  final String body;
  final String? actionText;
  final Future<void> Function()? onAction;
  final String? secondaryText;
  final VoidCallback? onSecondary;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surf,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.line),
      ),
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
      child: Stack(
        children: <Widget>[
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Text(
                  kicker,
                  style: AppTypography.mono.copyWith(
                    fontSize: 9,
                    letterSpacing: 1.4,
                    color: AppColors.acc,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Center(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: AppTypography.titleLarge.copyWith(
                    fontFamily: AppTypography.fontSerif,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (body.isNotEmpty)
                Text(
                  body,
                  style: AppTypography.bodyMedium.copyWith(
                    fontSize: 12,
                    height: 1.75,
                    color: AppColors.mut,
                  ),
                ),
              const SizedBox(height: 20),
              if (actionText != null)
                _DlgPrimary(label: actionText!, onTap: onAction),
              if (secondaryText != null)
                _DlgSecondary(label: secondaryText!, onTap: onSecondary),
            ],
          ),
          if (onClose != null)
            Positioned(
              top: -6,
              right: -6,
              child: GestureDetector(
                onTap: onClose,
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(Icons.close, size: 16, color: AppColors.mut),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// `.dbtn`：主行動按鈕。
class _DlgPrimary extends StatelessWidget {
  const _DlgPrimary({required this.label, required this.onTap});

  final String label;
  final Future<void> Function()? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.acc,
          foregroundColor: AppColors.btxt,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: onTap == null ? null : () => onTap!(),
        child: Text(
          label,
          style: AppTypography.bodyMedium.copyWith(
            fontSize: 14,
            color: AppColors.btxt,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// `.dsec`：次要行動（關閉）。
class _DlgSecondary extends StatelessWidget {
  const _DlgSecondary({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        height: 44,
        child: TextButton(
          onPressed: onTap,
          child: Text(
            label,
            style: AppTypography.bodySmall.copyWith(
              fontSize: 13,
              color: AppColors.mut,
            ),
          ),
        ),
      ),
    );
  }
}
