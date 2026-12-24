import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_state.dart';
import '../models/market_type.dart';
import '../providers/app_controller.dart';
import 'market_status_card.dart';
import 'profile_editor.dart';
import 'upload_panel.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ProfileSidebar(state: state, ref: ref),
          const VerticalDivider(width: 1),
          Expanded(
            child: state.selectedProfile == null
                ? const _EmptyHint()
                : _MainPane(profileName: state.selectedPackageName!),
          ),
        ],
      ),
    );
  }
}

class _ProfileSidebar extends StatelessWidget {
  const _ProfileSidebar({required this.state, required this.ref});

  final AppState state;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final profiles = state.profiles;
    return SizedBox(
      width: 240,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 4),
            child: Row(
              children: [
                const Text('配置',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                IconButton(
                  tooltip: '新增包名配置',
                  icon: const Icon(Icons.add),
                  onPressed: () => _edit(context, null),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: profiles.isEmpty
                ? const Center(child: Text('暂无配置'))
                : ListView.builder(
                    itemCount: profiles.length,
                    itemBuilder: (context, i) {
                      final p = profiles[i];
                      final pkg = p.packageName;
                      final selected = pkg == state.selectedPackageName;
                      return ListTile(
                        selected: selected,
                        dense: true,
                        title: Text(pkg, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          p.displayName.isNotEmpty
                              ? p.displayName
                              : '${p.configuredMarkets.length} 个市场已配置',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        onTap: () =>
                            ref.read(appControllerProvider.notifier).selectProfile(pkg),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            if (v == 'edit') {
                              await _edit(context, pkg);
                            } else if (v == 'delete') {
                              final ok = await confirmDelete(context, pkg);
                              if (ok) {
                                ref
                                    .read(appControllerProvider.notifier)
                                    .deleteProfile(pkg);
                              }
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('编辑')),
                            PopupMenuItem(value: 'delete', child: Text('删除')),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, String? pkg) async {
    await showProfileEditor(context, ref, existingPackageName: pkg);
  }
}

class _MainPane extends StatelessWidget {
  const _MainPane({required this.profileName});
  final String profileName;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('当前包名：$profileName',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const _StatusBar(),
        const SizedBox(height: 16),
        const UploadPanel(),
      ],
    );
  }
}

class _StatusBar extends ConsumerWidget {
  const _StatusBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('市场状态', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(width: 8),
            if (state.refreshingStatus)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '刷新',
                icon: const Icon(Icons.refresh),
                onPressed: () =>
                    ref.read(appControllerProvider.notifier).refreshStatuses(),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final m in kAllMarkets)
              MarketStatusCard(
                market: m,
                status: state.statuses[m],
                configured:
                    state.selectedProfile?.credential(m).isConfigured ?? false,
              ),
          ],
        ),
      ],
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text('左侧「+」新增一个包名配置，并在各市场填写 API 凭证。',
          style: TextStyle(color: Colors.grey)),
    );
  }
}

Future<bool> confirmDelete(BuildContext context, String pkg) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('删除配置'),
      content: Text('确定删除包名「$pkg」的配置？其 Keychain 凭证也会被清除。'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消')),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除')),
      ],
    ),
  );
  return r ?? false;
}
