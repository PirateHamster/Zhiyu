import 'package:drift/drift.dart';
import 'package:material_ui/material_ui.dart' show Color;

import '../model.dart';
import 'database.dart';

class LedgerIssue implements Exception {
  const LedgerIssue(this.message);
  final String message;
}

String dateKey(DateTime date) => date.toIso8601String().split('T').first;

extension CategoryMapping on StoredCategory {
  Category toCategory() => Category(
    name,
    LedgerIcon.values.byName(icon),
    Color(color),
    id: id,
    kind: Kind.values.byName(type),
    archived: isArchived,
  );
}

class LedgerRepository {
  LedgerRepository(this.db);
  final LedgerDatabase db;

  Stream<List<Category>> watchCategories() {
    final query = db.select(db.categories)
      ..orderBy([
        (c) => OrderingTerm.asc(c.sortOrder),
        (c) => OrderingTerm.asc(c.id),
      ]);
    return query.watch().map(
      (rows) => rows.map((r) => r.toCategory()).toList(),
    );
  }

  JoinedSelectStatement _entries({
    Period? period,
    Kind? kind,
    int? categoryId,
    int? id,
  }) {
    final t = db.transactions, c = db.categories;
    final query = db.select(t).join([
      innerJoin(c, c.id.equalsExp(t.categoryId)),
    ]);
    if (period != null) {
      query.where(
        t.occurredDate.isBiggerOrEqualValue(dateKey(period.start)) &
            t.occurredDate.isSmallerThanValue(dateKey(period.end)),
      );
    }
    if (kind != null) query.where(t.type.equals(kind.name));
    if (categoryId != null) query.where(t.categoryId.equals(categoryId));
    if (id != null) query.where(t.id.equals(id));
    query.orderBy([
      OrderingTerm.desc(t.occurredDate),
      OrderingTerm.desc(t.createdAt),
      OrderingTerm.desc(t.id),
    ]);
    return query;
  }

  Entry _entry(TypedResult row) {
    final t = row.readTable(db.transactions),
        c = row.readTable(db.categories).toCategory();
    return Entry(
      t.id,
      c.kind,
      c,
      t.amountMinor,
      DateTime.parse(t.occurredDate),
      t.note,
      createdAt: t.createdAt,
      accountId: t.accountId,
      updatedAt: t.updatedAt,
    );
  }

  Future<List<Entry>> allEntries() => _entries().map(_entry).get();

  Stream<List<Entry>> watchEntries({
    Period? period,
    Kind? kind,
    int? categoryId,
  }) => _entries(
    period: period,
    kind: kind,
    categoryId: categoryId,
  ).map(_entry).watch();
  Future<Entry?> getEntry(int id) =>
      _entries(id: id).map(_entry).getSingleOrNull();

  Future<Map<Kind, int>> lastCategories() async {
    final last = <Kind, int>{};
    for (final kind in Kind.values) {
      final q = db.select(db.transactions)
        ..where((t) => t.type.equals(kind.name))
        ..orderBy([
          (t) => OrderingTerm.desc(t.updatedAt),
          (t) => OrderingTerm.desc(t.id),
        ])
        ..limit(1);
      final row = await q.getSingleOrNull();
      if (row != null) last[kind] = row.categoryId;
    }
    return last;
  }

  Future<int> saveEntry(Entry draft, {int? accountId}) =>
      db.transaction(() async {
        if (draft.cents <= 0 || draft.cents > 99999999999) {
          throw const LedgerIssue('请输入有效金额');
        }
        final c = await (db.select(
          db.categories,
        )..where((r) => r.id.equals(draft.category.id))).getSingleOrNull();
        final t = db.transactions;
        final existing = draft.id == 0
            ? null
            : await (db.select(
                t,
              )..where((r) => r.id.equals(draft.id))).getSingleOrNull();
        if (draft.id != 0 &&
            (existing == null || existing.updatedAt != draft.updatedAt)) {
          throw const LedgerIssue('账单已变更，请返回流水重新打开');
        }
        if (c == null ||
            c.type != draft.kind.name ||
            (c.isArchived && existing?.categoryId != c.id)) {
          throw const LedgerIssue('此分类不可用，请重新选择');
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        var linked = accountId ?? existing?.accountId;
        if (linked == null) {
          final active =
              await (db.select(db.accounts)
                    ..where((a) => a.archived.equals(false))
                    ..orderBy([(a) => OrderingTerm.asc(a.sortOrder)])
                    ..limit(1))
                  .getSingleOrNull();
          linked = active?.id;
        } else {
          final account = await (db.select(
            db.accounts,
          )..where((a) => a.id.equals(linked!))).getSingleOrNull();
          if (account == null ||
              account.archived && existing?.accountId != linked) {
            throw const LedgerIssue('请选择启用中的账户');
          }
        }
        final values = TransactionsCompanion(
          accountId: Value(linked),
          type: Value(c.type),
          categoryId: Value(c.id),
          amountMinor: Value(draft.cents),
          occurredDate: Value(dateKey(draft.date)),
          note: Value(draft.note.trim()),
          updatedAt: Value(
            existing != null && now <= existing.updatedAt
                ? existing.updatedAt + 1
                : now,
          ),
        );
        if (existing == null) {
          return db.into(t).insert(values.copyWith(createdAt: Value(now)));
        }
        await (db.update(
          t,
        )..where((r) => r.id.equals(existing.id))).write(values);
        return existing.id;
      });

  Future<void> deleteEntry(Entry entry) async {
    final count =
        await (db.delete(db.transactions)..where(
              (t) =>
                  t.id.equals(entry.id) & t.updatedAt.equals(entry.updatedAt),
            ))
            .go();
    if (count != 1) throw const LedgerIssue('账单已变更，请返回流水重新打开');
  }

  Future<void> saveCategory({
    int? id,
    required Kind kind,
    required String name,
    required LedgerIcon glyph,
    required Color color,
  }) => db.transaction(() async {
    final normalized = name.trim();
    if (normalized.isEmpty) throw const LedgerIssue('请输入分类名称');
    final c = db.categories;
    final match =
        await (db.select(c)..where(
              (r) => r.type.equals(kind.name) & r.name.equals(normalized),
            ))
            .getSingleOrNull();
    if (match != null && match.id != id) throw const LedgerIssue('同类型已有这个分类名称');
    final values = CategoriesCompanion(
      name: Value(normalized),
      icon: Value(glyph.name),
      color: Value(color.toARGB32()),
    );
    if (id == null) {
      final highest = c.sortOrder.max();
      final row =
          await (db.selectOnly(c)
                ..addColumns([highest])
                ..where(c.type.equals(kind.name)))
              .getSingle();
      await db
          .into(c)
          .insert(
            values.copyWith(
              type: Value(kind.name),
              sortOrder: Value((row.read(highest) ?? -1) + 1),
            ),
          );
    } else {
      final count =
          await (db.update(c)
                ..where((r) => r.id.equals(id) & r.type.equals(kind.name)))
              .write(values);
      if (count != 1) throw const LedgerIssue('分类已变更，请重新打开');
    }
  });

  Future<void> setArchived(int id, bool value) async {
    final count =
        await (db.update(db.categories)..where((r) => r.id.equals(id))).write(
          CategoriesCompanion(isArchived: Value(value)),
        );
    if (count != 1) throw const LedgerIssue('找不到此分类');
  }

  Future<void> moveCategory(Category category, int direction) =>
      db.transaction(() async {
        if (direction != -1 && direction != 1) {
          throw ArgumentError.value(direction);
        }
        final c = db.categories;
        final sorted =
            await (db.select(c)
                  ..where(
                    (r) =>
                        r.type.equals(category.kind.name) &
                        r.isArchived.equals(false),
                  )
                  ..orderBy([
                    (r) => OrderingTerm.asc(r.sortOrder),
                    (r) => OrderingTerm.asc(r.id),
                  ]))
                .get();
        final index = sorted.indexWhere((v) => v.id == category.id),
            other = index + direction;
        if (index < 0 || other < 0 || other >= sorted.length) return;
        final a = sorted[index], b = sorted[other];
        await (db.update(c)..where((r) => r.id.equals(a.id))).write(
          CategoriesCompanion(sortOrder: Value(b.sortOrder)),
        );
        await (db.update(c)..where((r) => r.id.equals(b.id))).write(
          CategoriesCompanion(sortOrder: Value(a.sortOrder)),
        );
      });
}
