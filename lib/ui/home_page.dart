import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_profile.dart';
import '../models/market_type.dart';
import '../providers/app_controller.dart';
import '../providers/google_play_controller.dart';
import 'google_play_panel.dart';
import 'log_export_action.dart';
import 'market_status_card.dart';
import 'profile_add_dialog.dart';
import 'profile_transfer_actions.dart';
import 'theme.dart';
import 'upload_panel.dart';
import 'widgets.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final profile = state.selectedProfile;
    return Scaffold(
      body: profile == null ? const _EmptyState() : _MainPane(profile: profile),
    );
  }
}

enum _PublishTarget {
  domestic('国内市场', kApkMarkets),
  googlePlay('Google Play', [MarketType.googlePlay]);

  const _PublishTarget(this.label, this.markets);
  final String label;
  final List<MarketType> markets;
}

class _MainPane extends StatefulWidget {
  const _MainPane({required this.profile});
  final AppProfile profile;

  @override
  State<_MainPane> createState() => _MainPaneState();
}

class _MainPaneState extends State<_MainPane> {
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final configured = profile.configuredMarkets.length;
    final incomplete = kAllMarkets.where((m) => m.info.supportsApi && profile.credential(m).isIncomplete).length;
    return DefaultTabController(
      length: _PublishTarget.values.length,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(profile: profile, configured: configured, incomplete: incomplete),
          Material(
            color: AppColors.surface,
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              onTap: (index) => setState(() => _selected = index),
              tabs: [for (final target in _PublishTarget.values) Tab(text: target.label)],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _selected,
              children: [
                for (final target in _PublishTarget.values)
                  LayoutBuilder(
                    key: ValueKey(target),
                    builder: (context, c) => Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: c.maxWidth < 1100 ? 400 : 460,
                          child: _StatusPane(profile: profile, target: target),
                        ),
                        const VerticalDivider(width: 1, thickness: 1),
                        Expanded(
                          child: _PublishPane(target: target, active: target.index == _selected),
                        ),
                      ],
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

/// 刷新冷却期内的提示。
void _snackCooldown(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('刷新过于频繁，请 5 秒后再试'),
      duration: Duration(seconds: 2),
    ),
  );
}

/// 左侧:市场状态纵向列表(顶部带刷新按钮)。
class _StatusPane extends ConsumerWidget {
  const _StatusPane({required this.profile, required this.target});
  final AppProfile profile;
  final _PublishTarget target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final refreshing = target == _PublishTarget.googlePlay ? ref.watch(googlePlayControllerProvider).refreshing : ref.watch(appControllerProvider).refreshingStatus;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: SectionHeading(title: '市场状态', subtitle: '点击市场配置凭证'),
              ),
              OutlinedButton.icon(
                onPressed: refreshing
                    ? null
                    : () {
                        if (target == _PublishTarget.googlePlay) {
                          ref.read(googlePlayControllerProvider.notifier).refresh();
                          return;
                        }
                        final ctrl = ref.read(appControllerProvider.notifier);
                        if (!ctrl.canRefreshAll()) {
                          _snackCooldown(context);
                          return;
                        }
                        ctrl.refreshStatuses();
                      },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                icon: refreshing
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 14),
                label: Text(refreshing ? '刷新中…' : '刷新'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _StatusList(profile: profile, markets: target.markets),
        ],
      ),
    );
  }
}

/// 右侧:发布 APK、更新说明、发布市场与上传操作。
class _PublishPane extends ConsumerWidget {
  const _PublishPane({required this.target, required this.active});
  final _PublishTarget target;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pkg = ref.watch(appControllerProvider.select((s) => s.selectedPackageName));
    final domestic = target == _PublishTarget.domestic;
    return SingleChildScrollView(
      key: PageStorageKey(target),
      padding: const EdgeInsets.fromLTRB(24, 22, 28, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(
            title: domestic ? '发布 APK' : '发布 Google Play',
            subtitle: domestic ? '拖入安装包，选择目标市场后一键分发' : '独立上传 AAB，保存草稿或提交测试/正式发布',
          ),
          const SizedBox(height: 12),
          if (domestic) UploadPanel(active: active) else GooglePlayPanel(key: ValueKey(pkg), active: active),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.profile,
    required this.configured,
    required this.incomplete,
  });

  final AppProfile profile;
  final int configured;
  final int incomplete;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          const _BrandMark(),
          const SizedBox(width: 14),
          Expanded(
            child: _ProfileSwitcher(
              profile: profile,
              configured: configured,
              incomplete: incomplete,
            ),
          ),
          const SizedBox(width: 12),
          ProfileTransferActions(profile: profile),
          const SizedBox(width: 8),
          const LogExportAction(),
        ],
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'APK 发布台',
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF5B7CFF), AppColors.primary],
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x332F5BFF),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: const Icon(Icons.android, size: 19, color: Colors.white),
      ),
    );
  }
}

/// 应用配置切换入口(低频操作,收进标题下拉)。
class _ProfileSwitcher extends ConsumerWidget {
  const _ProfileSwitcher({
    required this.profile,
    required this.configured,
    required this.incomplete,
  });

  final AppProfile profile;
  final int configured;
  final int incomplete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasName = profile.displayName.isNotEmpty;
    final title = hasName ? profile.displayName : profile.packageName;
    return Align(
      alignment: Alignment.centerLeft,
      child: PopupMenuButton<String>(
        tooltip: '切换或新增应用配置',
        offset: const Offset(0, 10),
        position: PopupMenuPosition.under,
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 340),
        onSelected: (v) async {
          if (v == '__new__') {
            await showAddProfileDialog(context, ref);
          } else if (v != profile.packageName) {
            ref.read(appControllerProvider.notifier).selectProfile(v);
          }
        },
        itemBuilder: (_) {
          final profiles = ref.read(appControllerProvider).profiles;
          return [
            for (final p in profiles)
              PopupMenuItem<String>(
                value: p.packageName,
                height: 50,
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SwitcherEntry(
                      profile: p,
                      current: p.packageName == profile.packageName,
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: '删除配置',
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 16,
                        color: AppColors.textTertiary,
                      ),
                      onPressed: () async {
                        Navigator.of(context).pop();
                        final ok = await confirmDeleteProfile(context, p.packageName);
                        if (!ok || !context.mounted) return;
                        await ref.read(appControllerProvider.notifier).deleteProfile(p.packageName);
                      },
                    ),
                  ],
                ),
              ),
            if (profiles.isNotEmpty) const PopupMenuDivider(height: 8),
            const PopupMenuItem<String>(
              value: '__new__',
              height: 40,
              child: Row(
                children: [
                  Icon(Icons.add, size: 16, color: AppColors.textSecondary),
                  SizedBox(width: 8),
                  Text('新增应用配置'),
                ],
              ),
            ),
          ];
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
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
                  const SizedBox(width: 2),
                  const Icon(Icons.expand_more, size: 19, color: AppColors.textTertiary),
                ],
              ),
              const SizedBox(width: 24),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$configured / ${kAllMarkets.where((m) => m.info.supportsApi).length} 个市场已配置',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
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
      ),
    );
  }
}

class _SwitcherEntry extends StatelessWidget {
  const _SwitcherEntry({required this.profile, required this.current});

  final AppProfile profile;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final hasName = profile.displayName.isNotEmpty;
    return SizedBox(
      width: 200,
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: current ? AppColors.primarySoft : AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: Icon(
              Icons.android,
              size: 15,
              color: current ? AppColors.primary : AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  hasName ? profile.displayName : profile.packageName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: current ? FontWeight.w600 : FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (hasName)
                  Text(
                    profile.packageName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AppColors.textTertiary),
                  ),
              ],
            ),
          ),
          if (current)
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Icon(Icons.check, size: 16, color: AppColors.primary),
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

class _StatusList extends StatelessWidget {
  const _StatusList({required this.profile, required this.markets});
  final AppProfile profile;
  final List<MarketType> markets;

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        final state = ref.watch(appControllerProvider);
        final statuses = state.statuses;
        final play = ref.watch(googlePlayControllerProvider);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final m in markets)
              Padding(
                padding: EdgeInsets.only(bottom: m == markets.last ? 0 : 12),
                child: MarketStatusCard(
                  market: m,
                  status: m == MarketType.googlePlay ? play.status : statuses[m],
                  credential: profile.credential(m),
                  packageName: profile.packageName,
                  refreshing: m == MarketType.googlePlay ? play.refreshing : state.refreshingMarkets.contains(m),
                  onRefresh: () {
                    if (m == MarketType.googlePlay) {
                      ref.read(googlePlayControllerProvider.notifier).refresh();
                      return;
                    }
                    final ctrl = ref.read(appControllerProvider.notifier);
                    if (!ctrl.canRefreshMarket(m)) {
                      _snackCooldown(context);
                      return;
                    }
                    ctrl.refreshMarketStatus(m);
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _EmptyState extends ConsumerWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: const Row(
            children: [
              _BrandMark(),
              SizedBox(width: 12),
              Text(
                'APK 发布台',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  letterSpacing: 0.2,
                ),
              ),
              SizedBox(width: 8),
              Text(
                '华米OV荣耀一键分发 · 应用宝后台直达',
                style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
              ),
            ],
          ),
        ),
        Expanded(
          child: Center(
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
                  child: const Icon(Icons.android, size: 30, color: AppColors.primary),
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
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.icon(
                      onPressed: () => showAddProfileDialog(context, ref),
                      icon: const Icon(Icons.add, size: 17),
                      label: const Text('新增配置'),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => importProfileFromFile(context, ref),
                      icon: const Icon(Icons.file_download_outlined, size: 16),
                      label: const Text('导入配置'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
