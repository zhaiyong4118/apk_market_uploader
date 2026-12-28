import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_profile.dart';
import '../providers/app_controller.dart';
import '../services/app_logger.dart';
import '../storage/profile_transfer.dart';
import 'export_file.dart';
import 'theme.dart';
import 'widgets.dart';

/// 标题栏右侧:导入配置(JSON)与导出当前包配置(JSON)。
class ProfileTransferActions extends ConsumerWidget {
  const ProfileTransferActions({super.key, required this.profile});

  final AppProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          onPressed: () => importProfileFromFile(context, ref),
          style: _buttonStyle,
          icon: const Icon(Icons.file_download_outlined, size: 14),
          label: const Text('导入'),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: () => exportProfileToFile(context, ref, profile),
          style: _buttonStyle,
          icon: const Icon(Icons.file_upload_outlined, size: 14),
          label: const Text('导出'),
        ),
      ],
    );
  }
}

final _buttonStyle = OutlinedButton.styleFrom(
  minimumSize: const Size(0, 32),
  padding: const EdgeInsets.symmetric(horizontal: 10),
  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
);

void _snack(
  ScaffoldMessengerState messenger,
  String msg, {
  bool error = false,
}) {
  messenger.showSnackBar(
    SnackBar(
      content: Text(msg),
      duration: Duration(seconds: error ? 4 : 3),
      backgroundColor: error ? AppColors.danger : null,
    ),
  );
}

/// 将指定包的配置导出为 JSON 文件(含敏感凭证)。
Future<void> exportProfileToFile(
  BuildContext context,
  WidgetRef ref,
  AppProfile profile,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final prefs = ref.read(prefsProvider);
  final json = ref
      .read(appControllerProvider.notifier)
      .exportProfileJson(profile.packageName);
  final bytes = utf8.encode(json);
  final safeName = profile.packageName.replaceAll(RegExp(r'[^\w.]'), '_');

  String? path;
  try {
    path = await FilePicker.platform.saveFile(
      dialogTitle: '导出配置',
      fileName: '$safeName.json',
      initialDirectory: prefs.getString(kLastProfileExportDir),
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
  } catch (e) {
    AppLogger.instance.log('export', '配置导出打开保存窗口失败: $e');
    _snack(messenger, '打开保存窗口失败: $e', error: true);
    return;
  }
  if (path == null) return;
  if (!path.toLowerCase().endsWith('.json')) path = '$path.json';

  try {
    await writeExportFile(
      path: path,
      bytes: bytes,
      prefs: prefs,
      dirKey: kLastProfileExportDir,
      label: '配置 ${profile.packageName} 已导出',
    );
    _snack(messenger, '已导出到 $path（含各市场敏感凭证，请妥善保管）');
  } catch (e) {
    AppLogger.instance.log('export', '配置 ${profile.packageName} 导出写入失败: $path ($e)');
    _snack(messenger, '写入文件失败: $e', error: true);
  }
}

/// 从 JSON 文件导入单个包配置;同名包已存在时询问取消或覆盖。
Future<void> importProfileFromFile(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);

  String? path;
  try {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: '导入配置',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    path = result?.files.firstOrNull?.path;
  } catch (e) {
    _snack(messenger, '打开文件窗口失败: $e', error: true);
    return;
  }
  if (path == null) return;

  final AppProfile profile;
  try {
    profile = ProfileTransfer.decode(await File(path).readAsString());
  } catch (e) {
    final detail = e is FormatException ? e.message : '$e';
    _snack(messenger, '导入失败: $detail', error: true);
    return;
  }

  final exists = ref
      .read(appControllerProvider)
      .profiles
      .any((p) => p.packageName == profile.packageName);
  if (exists) {
    if (!context.mounted) return;
    final overwrite = await confirmOverwriteProfile(context, profile.packageName);
    if (!overwrite) return;
  }

  try {
    final replaced =
        await ref.read(appControllerProvider.notifier).importProfile(profile);
    _snack(
      messenger,
      '${replaced ? '已覆盖配置' : '已导入配置'}: ${profile.packageName}',
    );
  } catch (e) {
    _snack(messenger, '导入失败: $e', error: true);
  }
}
