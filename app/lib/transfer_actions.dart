import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data/ledger_recovery.dart';
import 'data/ledger_repository.dart';
import 'data/ledger_transfer.dart';
import 'data/providers.dart';
import 'model.dart' show appName;

final _upgradeBackupProvider = FutureProvider((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.upgradeBackups)..limit(1)).getSingleOrNull();
});

class LedgerFiles {
  Future<Uint8List?> openBackup() async {
    final selected = await FilePicker.pickFiles(dialogTitle: '选择账本备份');
    if (selected.isEmpty) return null;
    return selected.single.readAsBytes();
  }

  Future<bool> save(String name, Uint8List bytes, String mimeType) async =>
      await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        mimeType: mimeType,
      ) !=
      null;
}

final ledgerFilesProvider = Provider((_) => LedgerFiles());

class LedgerOpenError extends ConsumerStatefulWidget {
  const LedgerOpenError({super.key});

  @override
  ConsumerState<LedgerOpenError> createState() => _LedgerOpenErrorState();
}

class _LedgerOpenErrorState extends ConsumerState<LedgerOpenError> {
  bool busy = false;
  String? error;

  Future<void> restore() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final bytes = await ref.read(ledgerFilesProvider).openBackup();
      if (bytes == null || !mounted) return;
      final backup = LedgerBackup.parse(bytes);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('从备份打开账本？'),
          content: Text(
            '${backup.entries.length} 笔账单 · ${backup.accounts.length} 个账户\n${backup.dateRange}\n\n将保留原数据库，并使用这份备份建立新账本。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认恢复'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await recoverLedger(backup);
      if (mounted) ref.invalidate(databaseProvider);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is LedgerIssue ? e.message : '恢复失败，请检查备份文件和剩余空间。',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: busy ? null : () => ref.invalidate(databaseProvider),
              child: const Text('无法打开账本，点击重试'),
            ),
            FilledButton(
              onPressed: busy ? null : restore,
              child: Text(busy ? '正在恢复…' : '从备份恢复'),
            ),
            if (error != null) Text(error!),
          ],
        ),
      ),
    ),
  );
}

class TransferActions extends ConsumerStatefulWidget {
  const TransferActions({super.key, this.onRestored});
  final Future<void> Function()? onRestored;
  @override
  ConsumerState<TransferActions> createState() => _TransferActionsState();
}

class _TransferActionsState extends ConsumerState<TransferActions> {
  String? busy;

  String fileName(String label, String extension) {
    final timestamp = DateTime.now()
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(':', '-');
    return '$appName-$label-$timestamp.$extension';
  }

  Future<String?> export({required bool csv}) async {
    final files = ref.read(ledgerFilesProvider);
    final data = await LedgerTransfer(ref.read(databaseProvider)).snapshot();
    if (!mounted) return null;
    final saved = csv
        ? await files.save(fileName('账单', 'csv'), data.toCsvBytes(), 'text/csv')
        : await files.save(
            fileName('备份', 'json'),
            data.toJsonBytes(),
            'application/json',
          );
    // Web downloads do not return a file URI.
    if (!saved) return kIsWeb ? '已开始下载，请在浏览器下载记录中查看' : null;
    return csv ? '已导出 ${data.entries.length} 笔账单' : '已导出完整备份';
  }

  Future<String?> restore() async {
    final files = ref.read(ledgerFilesProvider);
    final transfer = LedgerTransfer(ref.read(databaseProvider));
    final input = await files.openBackup();
    if (input == null || !mounted) return null;
    final data = LedgerBackup.parse(input);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('用这份备份替换账本？'),
        content: Text(
          '${data.entries.length} 笔账单 · ${data.categories.length} 个分类\n${data.accounts.length} 个账户 · ${data.movements.length} 条资金记录\n${data.dateRange}\n\n下一步先选择位置保存当前账本的安全备份。保存成功后，将用文件中的账单和分类替换当前数据。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('保存备份并恢复'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return null;
    final restored = await transfer.restore(data, (original) async {
      final bytes = original.toJsonBytes();
      final saved = await files.save(
        fileName('恢复前', 'json'),
        bytes,
        'application/json',
      );
      if (saved || !kIsWeb || !mounted) return saved;
      // Browsers cannot confirm whether the download was saved. Read it back
      // before replacing the ledger.
      final verify = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('核对安全备份'),
          content: const Text('请选择刚下载的“恢复前”文件。核对成功后再替换账本。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('选择文件'),
            ),
          ],
        ),
      );
      if (verify != true || !mounted) return false;
      final copy = await files.openBackup();
      if (copy == null) return false;
      if (!listEquals(copy, bytes)) {
        throw const LedgerIssue('文件与安全备份不一致，已取消恢复。');
      }
      return true;
    });
    if (restored) await widget.onRestored?.call();
    return restored ? '已恢复 ${data.entries.length} 笔账单' : '已取消恢复，当前账本已保留';
  }

  Future<void> run(String label, Future<String?> Function() action) async {
    if (busy != null) return;
    setState(() => busy = label);
    String? message;
    try {
      message = await action();
    } on LedgerIssue catch (error) {
      message = error.message;
    } catch (_) {
      message = '$label失败，请检查文件或存储位置后重试。';
    } finally {
      if (mounted) setState(() => busy = null);
    }
    if (mounted && message != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget tile(
    String title,
    String subtitle,
    IconData icon,
    Future<String?> Function() action,
  ) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: busy == title
        ? const Icon(Icons.hourglass_top, semanticLabel: '处理中')
        : const Icon(Icons.chevron_right),
    onTap: busy == null ? () => run(title, action) : null,
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      tile(
        '备份账本',
        '完整 JSON 备份含明文财务信息，请妥善保存',
        Icons.inventory_2_outlined,
        () => export(csv: false),
      ),
      tile('恢复账本', '恢复账单、分类、账户及资金记录', Icons.restore_outlined, restore),
      if (ref.watch(_upgradeBackupProvider).value case final copy?)
        tile('导出升级前备份', '首次升级时自动保存的旧账本', Icons.history, () async {
          final ok = await ref
              .read(ledgerFilesProvider)
              .save(fileName('升级前', 'json'), copy.contents, 'application/json');
          return ok ? '已导出升级前备份' : null;
        }),
      tile(
        '导出 CSV',
        '用 Excel 或 WPS 查看所有账单',
        Icons.file_download_outlined,
        () => export(csv: true),
      ),
    ],
  );
}
