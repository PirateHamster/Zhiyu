import 'package:uuid/uuid.dart';

import 'active_ledger_io.dart'
    if (dart.library.js_interop) 'active_ledger_web.dart';
import 'database.dart';
import 'ledger_repository.dart';
import 'ledger_transfer.dart';

/// Only publish the new database after reopening it. The original database and
/// its SQLite journal stay together, even if the app stops during recovery.
Future<void> recoverLedger(LedgerBackup backup) async {
  final name = 'personal_ledger_${const Uuid().v4()}';
  try {
    await _prepare(name, backup);
    await activateLedger(name);
  } catch (_) {
    await discardStagingLedger(name);
    rethrow;
  }
}

Future<void> _prepare(String name, LedgerBackup backup) async {
  final staging = LedgerDatabase.named(name);
  try {
    await LedgerTransfer(staging).restore(backup, (_) async => true);
  } finally {
    await staging.close();
  }

  final check = LedgerDatabase.named(name);
  try {
    final result = await check.customSelect('PRAGMA quick_check').getSingle();
    final counts = await check.customSelect('''
      SELECT (SELECT COUNT(*) FROM transactions) AS entries,
             (SELECT COUNT(*) FROM accounts) AS accounts,
             (SELECT COUNT(*) FROM categories) AS categories,
             (SELECT COUNT(*) FROM asset_movements) AS movements
    ''').getSingle();
    if (result.read<String>('quick_check') != 'ok' ||
        counts.read<int>('entries') != backup.entries.length ||
        counts.read<int>('accounts') != backup.accounts.length ||
        counts.read<int>('categories') != backup.categories.length ||
        counts.read<int>('movements') != backup.movements.length) {
      throw const LedgerIssue('恢复后的账本校验失败');
    }
  } finally {
    await check.close();
  }
}
