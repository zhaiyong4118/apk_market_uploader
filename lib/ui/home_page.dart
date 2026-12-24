import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_profile.dart';
import '../models/market_type.dart';
import '../providers/app_controller.dart';
import 'market_status_card.dart';
import 'profile_editor.dart';
import 'theme.dart';
import 'upload_panel.dart';
import 'widgets.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Sidebar(),
          const VerticalDivider(width: 1),
          Expanded(
            child: state.selectedProfile == null
                ? const _EmptyState()
                : _MainPane(profile: state.selectedProfile!),
          ),
        ],
      ),
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final profiles = state.profiles;
    return Container(
      width: 288,
      color: AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Brand(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 12, 8),
            child: Row(
              children: [
                const Text(
                  '应用配置',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textTertiary,
                    letterSpacing: 0.8,
                  ),
                ),
                const Spacer(),
                Tooltip(
                  message: '新增包名配置',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => showProfileEditor(context, ref),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Icon(Icons.add,
                          size: 16, color: AppColors.textSecondary),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: profiles.isEmpty
                ? const Center(
                    child: Text(
                      '暂无配置',
                      style:
                          TextStyle(fontSize: 12, color: AppColors.textTertiary),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    itemCount: profiles.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 4),
                    itemBuilder: (context, i) {
                      final p = profiles[i];
                      return _ProfileTile(
                        profile: p,
                        selected: p.packageName == state.selectedPackageName,
                      );
                    },
                  ),
          ),
          const Divider(height: 1),
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 12, 18, 14),
            child: Row(
              children: [
                Icon(Icons.lock_outline,
                    size: 13, color: AppColors.textTertiary),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '敏感凭证仅存本机沙盒文件',
                    style: TextStyle(
                        fontSize: 11.5, color: AppColors.textTertiary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF5B7CFF), AppColors.primary],
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x332F5BFF),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(Icons.android, size: 21, color: Colors.white),
          ),
          const SizedBox(width: 12),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'APK 发布台',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  letterSpacing: 0.2,
                ),
              ),
              SizedBox(height: 2),
              Text(
                '华米OV荣耀 · 一键分发',
                style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfileTile extends ConsumerWidget {
  const _ProfileTile({required this.profile, required this.selected});

  final AppProfile profile;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = profile;
    final title = p.displayName.isNotEmpty ? p.displayName : p.packageName;
    final subtitle =
        p.displayName.isNotEmpty ? p.packageName : '${p.configuredMarkets.length} / 5 个市场已配置';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        hoverColor: AppColors.surfaceMuted,
        onTap: () => ref
            .read(appControllerProvider.notifier)
            .selectProfile(p.packageName),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(10, 9, 4, 9),
          decoration: BoxDecoration(
            color: selected ? AppColors.primarySoft : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected
                  ? AppColors.primary.withValues(alpha: 0.28)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? AppColors.surface : AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: selected ? AppColors.primarySoft : AppColors.border,
                  ),
                ),
                child: Icon(
                  Icons.android,
                  size: 18,
                  color: selected ? AppColors.primary : AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textTertiary),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        for (final m in kAllMarkets)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: p.credential(m).isConfigured
                                    ? marketColor(m)
                                    : const Color(0xFFE3E6EE),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '更多',
                padding: EdgeInsets.zero,
                iconSize: 17,
                icon: const Icon(Icons.more_horiz,
                    color: AppColors.textTertiary),
                onSelected: (v) async {
                  if (v == 'edit') {
                    await showProfileEditor(context, ref,
                        existingPackageName: p.packageName);
                  } else if (v == 'delete') {
                    final ok = await confirmDelete(context, p.packageName);
                    if (ok) {
                      ref
                          .read(appControllerProvider.notifier)
                          .deleteProfile(p.packageName);
                    }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'edit',
                    height: 38,
                    child: Text('编辑配置'),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    height: 38,
                    child: Text('删除配置',
                        style: TextStyle(color: AppColors.danger)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MainPane extends ConsumerWidget {
  const _MainPane({required this.profile});
  final AppProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final configured = profile.configuredMarkets.length;
    final incomplete = kAllMarkets
        .where((m) => profile.credential(m).isIncomplete)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          profile: profile,
          configured: configured,
          incomplete: incomplete,
          refreshing: state.refreshingStatus,
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 36),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionHeading(
                      title: '市场状态',
                      subtitle: '各市场最新版本与审核进度',
                    ),
                    const SizedBox(height: 12),
                    _StatusGrid(profile: profile),
                    const SizedBox(height: 28),
                    const SectionHeading(
                      title: '发布 APK',
                      subtitle: '拖入安装包，选择目标市场后一键分发',
                    ),
                    const SizedBox(height: 12),
                    const UploadPanel(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({
    required this.profile,
    required this.configured,
    required this.incomplete,
    required this.refreshing,
  });

  final AppProfile profile;
  final int configured;
  final int incomplete;
  final bool refreshing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasName = profile.displayName.isNotEmpty;
    final title = hasName ? profile.displayName : profile.packageName;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ),
                    if (hasName) ...[
                      const SizedBox(width: 10),
                      _PkgPill(profile.packageName),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      '$configured / ${kAllMarkets.length} 个市场已配置',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary),
                    ),
                    if (incomplete > 0) ...[
                      const SizedBox(width: 8),
                      StatusPill(
                        text: '$incomplete 个市场待补全',
                        color: AppColors.warning,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          OutlinedButton.icon(
            onPressed: refreshing
                ? null
                : () => ref.read(appControllerProvider.notifier).refreshStatuses(),
            icon: refreshing
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh, size: 16),
            label: Text(refreshing ? '刷新中…' : '刷新状态'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () => showProfileEditor(
              context,
              ref,
              existingPackageName: profile.packageName,
            ),
            icon: const Icon(Icons.tune, size: 16),
            label: const Text('编辑配置'),
          ),
        ],
      ),
    );
  }
}

class _PkgPill extends StatelessWidget {
  const _PkgPill(this.packageName);
  final String packageName;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        packageName,
        style: const TextStyle(
          fontSize: 11.5,
          color: AppColors.textSecondary,
          letterSpacing: 0.1,
        ),
      ),
    );
  }
}

class _StatusGrid extends StatelessWidget {
  const _StatusGrid({required this.profile});
  final AppProfile profile;

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        final statuses = ref.watch(appControllerProvider).statuses;
        return LayoutBuilder(builder: (context, c) {
          const spacing = 14.0;
          const cardHeight = 176.0;
          final cols = c.maxWidth >= 1240 ? 5 : (c.maxWidth >= 780 ? 3 : 2);
          final w = (c.maxWidth - spacing * (cols - 1)) / cols;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              for (final m in kAllMarkets)
                SizedBox(
                  width: w,
                  height: cardHeight,
                  child: MarketStatusCard(
                    market: m,
                    status: statuses[m],
                    credential: profile.credential(m),
                    packageName: profile.packageName,
                  ),
                ),
            ],
          );
        });
      },
    );
  }
}

class _EmptyState extends ConsumerWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 68,
            height: 68,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
            ),
            child: const Icon(Icons.android,
                size: 30, color: AppColors.primary),
          ),
          const SizedBox(height: 18),
          const Text(
            '还没有应用配置',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '新增一个包名配置，填写各市场 API 凭证后即可查询状态与发布 APK。',
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: () => showProfileEditor(context, ref),
            icon: const Icon(Icons.add, size: 17),
            label: const Text('新增配置'),
          ),
        ],
      ),
    );
  }
}

Future<bool> confirmDelete(BuildContext context, String pkg) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('删除配置'),
      content: Text('确定删除包名「$pkg」的配置？其本机保存的 API 凭证也会被清除。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('删除'),
        ),
      ],
    ),
  );
  return r ?? false;
}
