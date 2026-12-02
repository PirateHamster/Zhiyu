import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter/foundation.dart' show listEquals;

import '../model.dart';
import '../assets/asset_book.dart' show AccountIcon;
import 'database.dart';
import 'ledger_repository.dart';

class LedgerBackup {
  LedgerBackup._(
    this.categories,
    this.entries,
    this.accounts,
    this.movements,
    this.exportedAt,
  );
  final List<StoredCategory> categories;
  final List<StoredEntry> entries;
  final List<StoredAccount> accounts;
  final List<StoredMovement> movements;
  final DateTime exportedAt;

  Uint8List toJsonBytes() => utf8.encode(
    jsonEncode({
      'format_version': 2,
      'app_version': appVersion,
      'currency': 'CNY',
      'exported_at': exportedAt.toUtc().toIso8601String(),
      'accounts': accounts.map((a) => a.toJson()).toList(),
      'movements': movements.map((m) => m.toJson()).toList(),
      'categories': categories.map((c) => c.toJson()).toList(),
      'transactions': entries.map((e) => e.toJson()).toList(),
    }),
  );

  static LedgerBackup parse(Uint8List bytes) {
    try {
      final data = jsonDecode(utf8.decode(bytes));
      if (data is! Map<String, dynamic>) throw const FormatException();
      if (data['format_version'] is! int ||
          ![1, 2].contains(data['format_version'])) {
        throw const LedgerIssue('不支持这个备份版本，请选择「$appName」的 JSON 备份。');
      }
      if (data['currency'] != 'CNY') throw const LedgerIssue('此账本仅支持人民币备份。');
      final version = data['app_version'];
      final exportedAt = DateTime.tryParse(data['exported_at'] as String);
      if (version is! String || version.trim().isEmpty || exportedAt == null) {
        throw const FormatException();
      }
      final categories = <StoredCategory>[];
      final byId = <int, String>{};
      final names = <(String, String)>{};
      for (final row in data['categories'] as List) {
        final c = StoredCategory.fromJson(row as Map<String, dynamic>);
        if (c.id <= 0 ||
            byId.containsKey(c.id) ||
            c.name.trim().isEmpty ||
            c.name.trim() != c.name ||
            !names.add((c.type, c.name)) ||
            !Kind.values.any((k) => k.name == c.type) ||
            !LedgerIcon.values.any((i) => i.name == c.icon) ||
            c.color < 0 ||
            c.color > 0xffffffff ||
            c.sortOrder < 0) {
          throw const LedgerIssue('备份中的分类无效或重复。');
        }
        byId[c.id] = c.type;
        categories.add(c);
      }
      final modern = data['format_version'] == 2;
      final accounts = <StoredAccount>[], movements = <StoredMovement>[];
      final accountIds = <int, StoredAccount>{},
          accountNames = <String>{},
          movementIds = <int>{};
      bool validDay(String s) {
        final d = DateTime.tryParse(s);
        return d != null &&
            dateKey(d) == s &&
            !d.isBefore(DateTime(1900)) &&
            !d.isAfter(DateTime(2200));
      }

      for (final item in modern ? data['accounts'] as List : const []) {
        final a = StoredAccount.fromJson(item as Map<String, dynamic>);
        if (a.id <= 0 ||
            accountIds.containsKey(a.id) ||
            a.name.trim().isEmpty ||
            a.name.trim() != a.name ||
            !accountNames.add(a.name) ||
            a.initial.abs() > 99999999999 ||
            a.cutoffId < 0 ||
            a.cutoffId >= 9007199254740991 ||
            !validDay(a.start) ||
            !AccountIcon.values.any((i) => i.name == a.icon) ||
            a.color < 0 ||
            a.color > 0xffffffff ||
            a.sortOrder < 0) {
          throw const LedgerIssue('备份中的资产账户无效');
        }
        accountIds[a.id] = a;
        accounts.add(a);
      }
      if (accounts.isNotEmpty && accounts.every((a) => a.archived)) {
        throw const LedgerIssue('备份中没有启用的记账账户');
      }
      for (final item in modern ? data['movements'] as List : const []) {
        final m = StoredMovement.fromJson(item as Map<String, dynamic>);
        final from = accountIds[m.account], to = accountIds[m.destination];
        if (m.id <= 0 ||
            !movementIds.add(m.id) ||
            m.cents == 0 ||
            from == null ||
            !validDay(m.date) ||
            m.date.compareTo(from.start) < 0 ||
            (m.destination != null &&
                (to == null ||
                    m.cents < 0 ||
                    m.account == m.destination ||
                    m.date.compareTo(to.start) < 0))) {
          throw const LedgerIssue('备份中的转账或校准记录无效');
        }
        movements.add(m);
      }
      final entries = <StoredEntry>[];
      final ids = <int>{};
      for (final row in data['transactions'] as List) {
        final fields = row as Map<String, dynamic>;
        final e = StoredEntry.fromJson(
          modern ? fields : {...fields, 'accountId': null},
        );
        final date = DateTime.tryParse(e.occurredDate);
        if (e.id <= 0 ||
            !ids.add(e.id) ||
            (e.accountId == null
                ? accounts.isNotEmpty
                : !accountIds.containsKey(e.accountId)) ||
            byId[e.categoryId] != e.type ||
            e.amountMinor < 1 ||
            e.amountMinor > 99999999999 ||
            date == null ||
            dateKey(date) != e.occurredDate ||
            date.isBefore(DateTime(1900)) ||
            date.isAfter(DateTime(2200)) ||
            e.createdAt < 0 ||
            e.updatedAt < e.createdAt) {
          throw const LedgerIssue('备份中的账单金额、日期或分类关联无效。');
        }
        entries.add(e);
      }
      return LedgerBackup._(
        categories,
        entries,
        accounts,
        movements,
        exportedAt,
      );
    } on LedgerIssue {
      rethrow;
    } on Object {
      throw const LedgerIssue('无法读取备份，请选择完整的「$appName」JSON 备份文件。');
    }
  }

  String get dateRange {
    if (entries.isEmpty) return '没有账单';
    final dates = entries.map((e) => e.occurredDate).toList()..sort();
    return dates.first == dates.last
        ? dates.first
        : '${dates.first} 至 ${dates.last}';
  }

  static String amount(int cents) =>
      money(cents).replaceAll(',', '').replaceAll('−', '-');

  Uint8List toCsvBytes() {
    final names = {for (final c in categories) c.id: c.name};
    final sorted = [...entries]
      ..sort((a, b) {
        final day = b.occurredDate.compareTo(a.occurredDate);
        if (day != 0) return day;
        final time = b.createdAt.compareTo(a.createdAt);
        return time != 0 ? time : b.id.compareTo(a.id);
      });
    // Spreadsheet applications interpret some text prefixes as formulas.
    String textCell(String value) =>
        RegExp(r'^(?:\s*[=+@-]|[\t\r\n])').hasMatch(value) ? "'$value" : value;
    final accountNames = {for (final a in accounts) a.id: textCell(a.name)};
    final rows = <List<String>>[
      for (final e in sorted)
        [
          e.occurredDate,
          Kind.values.byName(e.type).label,
          textCell(names[e.categoryId]!),
          money(e.amountMinor).replaceAll(',', ''),
          textCell(e.note),
          if (accounts.isNotEmpty) ...[accountNames[e.accountId] ?? '', ''],
        ],
      for (final a in accounts)
        [a.start, '期初余额', '', amount(a.initial), '', accountNames[a.id]!, ''],
      for (final m in movements)
        [
          m.date,
          m.destination == null ? '余额校准' : '转账',
          '',
          amount(m.cents),
          textCell(m.note),
          accountNames[m.account]!,
          accountNames[m.destination] ?? '',
        ],
    ];
    // Stable order within each day keeps same-day bills in their existing order.
    final indexed = rows.indexed.toList()
      ..sort((a, b) {
        final d = b.$2.first.compareTo(a.$2.first);
        return d == 0 ? a.$1.compareTo(b.$1) : d;
      });
    return utf8.encode(
      Csv(addBom: true).encode([
        [
          '日期',
          '收支类型',
          '分类',
          '金额（元）',
          '备注',
          if (accounts.isNotEmpty) ...['账户', '对方账户'],
        ],
        for (final pair in indexed) pair.$2,
      ]),
    );
  }
}

class LedgerTransfer {
  LedgerTransfer(this.db);
  final LedgerDatabase db;

  Future<LedgerBackup> _read() async => LedgerBackup._(
    await (db.select(
      db.categories,
    )..orderBy([(c) => OrderingTerm.asc(c.id)])).get(),
    await (db.select(
      db.transactions,
    )..orderBy([(e) => OrderingTerm.asc(e.id)])).get(),
    await (db.select(
      db.accounts,
    )..orderBy([(a) => OrderingTerm.asc(a.id)])).get(),
    await (db.select(
      db.assetMovements,
    )..orderBy([(m) => OrderingTerm.asc(m.id)])).get(),
    DateTime.now(),
  );

  Future<LedgerBackup> snapshot() => db.transaction(_read);

  Future<bool> restore(
    LedgerBackup backup,
    Future<bool> Function(LedgerBackup) saveOriginal,
  ) async {
    final original = await snapshot();
    if (!await saveOriginal(original)) return false;
    await db.transaction(() async {
      final current = await _read();
      if (!listEquals(original.categories, current.categories) ||
          !listEquals(original.entries, current.entries) ||
          !listEquals(original.accounts, current.accounts) ||
          !listEquals(original.movements, current.movements)) {
        throw const LedgerIssue('保存安全备份期间账本有变动，请重新恢复。');
      }
      await db.delete(db.assetMovements).go();
      await db.delete(db.transactions).go();
      await db.delete(db.accounts).go();
      await db.delete(db.categories).go();
      await db.batch((b) {
        b.insertAll(db.accounts, backup.accounts);
        b.insertAll(db.categories, backup.categories);
        b.insertAll(db.assetMovements, backup.movements);
        b.insertAll(db.transactions, backup.entries);
      });
      final floor = backup.accounts.fold(
        0,
        (v, a) => v > a.cutoffId ? v : a.cutoffId,
      );
      if (floor > 0) {
        await db.customStatement(
          "INSERT INTO sqlite_sequence(name,seq) SELECT 'transactions',? WHERE NOT EXISTS(SELECT 1 FROM sqlite_sequence WHERE name='transactions')",
          [floor],
        );
        await db.customStatement(
          "UPDATE sqlite_sequence SET seq=? WHERE name='transactions' AND seq<?",
          [floor, floor],
        );
      }
    });
    return true;
  }
}
