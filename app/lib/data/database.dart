import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../model.dart' as model;
import 'active_ledger_io.dart'
    if (dart.library.js_interop) 'active_ledger_web.dart';
import 'migration_file_stub.dart' if (dart.library.io) 'migration_file_io.dart';
part 'database.g.dart';

@DataClassName('StoredCategory')
class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get type => text()();
  TextColumn get icon => text()();
  IntColumn get color => integer()();
  IntColumn get sortOrder => integer()();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  @override
  List<String> get customConstraints => [
    "CHECK (type IN ('expense', 'income'))",
    'CHECK (length(trim(name)) > 0)',
    'UNIQUE (type, name)',
    'UNIQUE (id, type)',
  ];
}

@DataClassName('StoredEntry')
@TableIndex(name: 'entries_date', columns: {#occurredDate})
@TableIndex(name: 'entries_category', columns: {#categoryId})
@TableIndex(name: 'entries_type_date', columns: {#type, #occurredDate})
class Transactions extends Table {
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();
  IntColumn get id => integer().autoIncrement()();
  TextColumn get type => text()();
  IntColumn get categoryId => integer()();
  IntColumn get amountMinor => integer()();
  TextColumn get occurredDate => text()();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor > 0)',
    'FOREIGN KEY (category_id, type) REFERENCES categories (id, type) ON DELETE RESTRICT',
  ];
}

@DataClassName('StoredAccount')
class Accounts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  IntColumn get initial => integer()();
  TextColumn get start => text()();
  IntColumn get cutoffId => integer()();
  TextColumn get icon => text()();
  IntColumn get color => integer()();
  IntColumn get sortOrder => integer()();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

@DataClassName('StoredMovement')
class AssetMovements extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get account => integer().references(Accounts, #id)();
  IntColumn get destination => integer().nullable().references(Accounts, #id)();
  IntColumn get cents => integer()();
  TextColumn get date => text()();
  TextColumn get note => text()();
  @override
  List<String> get customConstraints => [
    'CHECK (cents != 0 AND (destination IS NULL OR (destination != account AND cents > 0)))',
  ];
}

class UpgradeBackups extends Table {
  IntColumn get fromVersion => integer()();
  BlobColumn get contents => blob()();
  @override
  Set<Column> get primaryKey => {fromVersion};
}

@DriftDatabase(
  tables: [Categories, Accounts, Transactions, AssetMovements, UpgradeBackups],
)
class LedgerDatabase extends _$LedgerDatabase {
  LedgerDatabase(super.executor, {this.saveUpgradeFile});
  final Future<void> Function(Uint8List)? saveUpgradeFile;
  LedgerDatabase.local()
    : this(
        DatabaseConnection.delayed(
          activeLedgerName().then(
            (name) => _connection(name ?? 'personal_ledger'),
          ),
        ),
        saveUpgradeFile: saveMigrationFile,
      );

  LedgerDatabase.named(String name)
    : this(_connection(name), saveUpgradeFile: saveMigrationFile);

  static DatabaseConnection _connection(String name) => driftDatabase(
    name: name,
    web: DriftWebOptions(
      sqlite3Wasm: Uri.parse('sqlite3.wasm'),
      driftWorker: Uri.parse('drift_worker.js'),
    ),
  );

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => transaction(() async {
      await m.createAll();
      for (final list in model.defaultCategories.values) {
        await batch(
          (b) => b.insertAll(categories, [
            for (final (index, c) in list.indexed)
              CategoriesCompanion.insert(
                name: c.name,
                type: c.kind.name,
                icon: c.glyph.name,
                color: c.color.toARGB32(),
                sortOrder: index,
              ),
          ]),
        );
      }
      await customStatement('PRAGMA user_version = $schemaVersion');
    }),
    onUpgrade: (m, from, to) => transaction(() async {
      if (from != 1 || to != 2) throw StateError('不支持的账本版本');
      final cats = await select(categories).get();
      // Read only columns present in v1, before adding any v2 schema.
      final rows = await customSelect(
        'SELECT id, type, category_id AS categoryId, '
        'amount_minor AS amountMinor, occurred_date AS occurredDate, note, '
        'created_at AS createdAt, updated_at AS updatedAt FROM transactions ORDER BY id',
      ).get();
      final bytes = utf8.encode(
        jsonEncode({
          'format_version': 1,
          'app_version': '0.1.0',
          'currency': 'CNY',
          'exported_at': DateTime.now().toUtc().toIso8601String(),
          'categories': cats.map((c) => c.toJson()).toList(),
          'transactions': rows.map((r) => r.data).toList(),
        }),
      );
      await saveUpgradeFile?.call(bytes);
      await m.createTable(upgradeBackups);
      await into(upgradeBackups).insert(
        UpgradeBackupsCompanion.insert(
          fromVersion: const Value(1),
          contents: bytes,
        ),
      );
      await m.createTable(accounts);
      await m.addColumn(transactions, transactions.accountId);
      await m.createTable(assetMovements);
      if ((await customSelect('PRAGMA foreign_key_check').get()).isNotEmpty) {
        throw StateError('账本完整性检查失败');
      }
      await customStatement('PRAGMA user_version = 2');
    }),
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );
}
