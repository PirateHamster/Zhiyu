import 'package:material_ui/material_ui.dart';

import 'package:drift/drift.dart'
    show BooleanExpressionOperators, OrderingTerm, Value;

import '../data/database.dart';
import '../data/ledger_repository.dart';
import '../model.dart';

enum AccountIcon {
  bank(Icons.credit_card_rounded, '银行卡'),
  wallet(Icons.account_balance_wallet_outlined, '钱包'),
  cash(Icons.payments_outlined, '现金'),
  savings(Icons.savings_outlined, '储蓄');

  const AccountIcon(this.icon, this.label);
  final IconData icon;
  final String label;
}

const accountColors = [
  pine,
  Color(0xff648581),
  Color(0xffaf8b64),
  Color(0xff90809b),
  Color(0xff637b99),
];

class AssetAccount {
  AssetAccount(
    this.id,
    this.name,
    this.initial,
    this.start, {
    required this.icon,
    required this.color,
    this.cutoffId = 0,
  });
  final int id, initial, cutoffId;
  DateTime start;
  String name;
  AccountIcon icon;
  Color color;
  bool archived = false;
}

// A transfer has two ends; a calibration stores a signed difference at one end.
class AssetMovement {
  const AssetMovement(
    this.id,
    this.account,
    this.to,
    this.cents,
    this.date,
    this.note,
  );
  final int id, account, cents;
  final int? to;
  final DateTime date;
  final String note;
  bool get transfer => to != null;
}

typedef AssetPoint = ({DateTime date, int? cents});

class AssetBook extends ChangeNotifier {
  AssetBook(this.db, {this.demo = false});
  final LedgerDatabase db;
  final bool demo;
  final accounts = <AssetAccount>[];
  final movements = <AssetMovement>[];
  int? lastAccount;
  List<AssetAccount> get active => accounts.where((a) => !a.archived).toList();
  AssetAccount account(int id) => accounts.firstWhere((a) => a.id == id);
  int? preferred(Entry? entry) =>
      entry?.accountId ??
      active.where((a) => a.id == lastAccount).firstOrNull?.id ??
      active.firstOrNull?.id;

  Future<void> reload() async {
    final (rows, moves, recent) = await db.transaction(() async {
      final rows =
          await (db.select(db.accounts)..orderBy([
                (a) => OrderingTerm.asc(a.sortOrder),
                (a) => OrderingTerm.asc(a.id),
              ]))
              .get();
      final moves = await (db.select(
        db.assetMovements,
      )..orderBy([(m) => OrderingTerm.asc(m.id)])).get();
      final ids = rows.where((a) => !a.archived).map((a) => a.id);
      final recent =
          await (db.select(db.transactions)
                ..where((t) => t.accountId.isIn(ids))
                ..orderBy([
                  (t) => OrderingTerm.desc(t.updatedAt),
                  (t) => OrderingTerm.desc(t.id),
                ])
                ..limit(1))
              .getSingleOrNull();
      return (rows, moves, recent);
    });
    final old = {for (final a in accounts) a.id: a};
    accounts.clear();
    for (final r in rows) {
      final start = DateTime.parse(r.start);
      final prior = old[r.id];
      final icon = AccountIcon.values.byName(r.icon), color = Color(r.color);
      final a =
          prior != null &&
              prior.initial == r.initial &&
              prior.cutoffId == r.cutoffId
          ? prior
          : AssetAccount(
              r.id,
              r.name,
              r.initial,
              start,
              icon: icon,
              color: color,
              cutoffId: r.cutoffId,
            );
      a.start = start;
      a.name = r.name;
      a.icon = icon;
      a.color = color;
      a.archived = r.archived;
      accounts.add(a);
    }
    movements
      ..clear()
      ..addAll(
        moves.map(
          (m) => AssetMovement(
            m.id,
            m.account,
            m.destination,
            m.cents,
            DateTime.parse(m.date),
            m.note,
          ),
        ),
      );
    lastAccount = recent?.accountId;
    notifyListeners();
  }

  Future<int> _insert(
    String name,
    int amount,
    DateTime start,
    AccountIcon icon,
    Color color,
    int cutoff,
  ) async {
    if (name.trim().isEmpty || amount.abs() > 99999999999) {
      throw const LedgerIssue('请检查账户名称和金额');
    }
    final last =
        await (db.select(db.accounts)
              ..orderBy([(a) => OrderingTerm.desc(a.sortOrder)])
              ..limit(1))
            .getSingleOrNull();
    return db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name.trim(),
            initial: amount,
            start: dateKey(start),
            cutoffId: cutoff,
            icon: icon.name,
            color: color.toARGB32(),
            sortOrder: (last?.sortOrder ?? -1) + 1,
          ),
        );
  }

  Future<AssetAccount> add(
    String name,
    int amount,
    DateTime start,
    AccountIcon icon,
    Color color,
  ) async {
    final id = await db.transaction(
      () => _insert(name, amount, start, icon, color, 0),
    );
    await reload();
    return account(id);
  }

  Future<void> initialize(
    Iterable<Entry> old,
    String name,
    int amount,
    DateTime start,
    AccountIcon icon,
    Color color, {
    required bool current,
  }) async {
    await db.transaction(() async {
      if ((await (db.select(db.accounts)..limit(1)).get()).isNotEmpty) {
        if (!demo) throw const LedgerIssue('账本已初始化，请通过余额校准调整余额');
        await db
            .update(db.transactions)
            .write(const TransactionsCompanion(accountId: Value(null)));
        await db.delete(db.assetMovements).go();
        await db.delete(db.accounts).go();
      }
      final last =
          await (db.select(db.transactions)
                ..orderBy([(t) => OrderingTerm.desc(t.id)])
                ..limit(1))
              .getSingleOrNull();
      final id = await _insert(
        name,
        amount,
        start,
        icon,
        color,
        current ? (last?.id ?? 0) : 0,
      );
      await db
          .update(db.transactions)
          .write(TransactionsCompanion(accountId: Value(id)));
    });
    await reload();
  }

  Future<void> saveEntry(
    LedgerRepository repo,
    Entry entry,
    int accountId,
  ) async {
    await repo.saveEntry(entry, accountId: accountId);
    if (active.any((a) => a.id == accountId)) lastAccount = accountId;
  }

  Future<void> updateAccount(
    AssetAccount a,
    String name,
    AccountIcon icon,
    Color color, {
    DateTime? start,
  }) async {
    await db.transaction(() async {
      if (start != null) {
        if (start.isBefore(DateTime(1900)) ||
            start.isAfter(dayOf(DateTime.now()))) {
          throw const LedgerIssue('请选择今天或更早的有效基准日期');
        }
        final first = await _firstMovement(a.id);
        if (first != null && dateKey(start).compareTo(first.date) > 0) {
          throw LedgerIssue('已有转账或校准，基准日最晚可选 ${first.date}');
        }
      }
      final changed =
          await (db.update(db.accounts)..where((r) => r.id.equals(a.id))).write(
            AccountsCompanion(
              name: Value(name.trim()),
              icon: Value(icon.name),
              color: Value(color.toARGB32()),
              start: start == null
                  ? const Value.absent()
                  : Value(dateKey(start)),
            ),
          );
      if (changed == 0) throw const LedgerIssue('该账户已经删除');
    });
    await reload();
  }

  Future<StoredMovement?> _firstMovement(int id) =>
      (db.select(db.assetMovements)
            ..where((m) => m.account.equals(id) | m.destination.equals(id))
            ..orderBy([(m) => OrderingTerm.asc(m.date)])
            ..limit(1))
          .getSingleOrNull();

  Future<StoredAccount> accountForDeletion(int id) async {
    final rows = await db.select(db.accounts).get();
    final target = rows.where((r) => r.id == id).firstOrNull;
    if (target == null) throw const LedgerIssue('该账户已经删除');
    final bill =
        await (db.select(db.transactions)
              ..where((t) => t.accountId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    if (bill != null || await _firstMovement(id) != null) {
      throw const LedgerIssue('此账户有关联记录。可以停用账户以保留账单、转账和校准记录。');
    }
    if (rows.length > 1 && !rows.any((r) => r.id != id && !r.archived)) {
      throw const LedgerIssue('其他账户均已停用，请先启用一个账户再删除。');
    }
    return target;
  }

  Future<void> deleteAccount(StoredAccount confirmed) async {
    await db.transaction(() async {
      final current = await accountForDeletion(confirmed.id);
      if (current != confirmed) throw const LedgerIssue('账户已变更，请重新确认删除');
      await (db.delete(
        db.accounts,
      )..where((a) => a.id.equals(confirmed.id))).go();
    });
    await reload();
  }

  Future<void> moveAccount(AssetAccount a, int offset) async {
    await db.transaction(() async {
      final rows =
          await (db.select(db.accounts)..orderBy([
                (r) => OrderingTerm.asc(r.sortOrder),
                (r) => OrderingTerm.asc(r.id),
              ]))
              .get();
      final index = rows.indexWhere((r) => r.id == a.id), next = index + offset;
      if (index < 0 || next < 0 || next >= rows.length) return;
      for (final (id, order) in [
        (a.id, rows[next].sortOrder),
        (rows[next].id, rows[index].sortOrder),
      ]) {
        await (db.update(db.accounts)..where((r) => r.id.equals(id))).write(
          AccountsCompanion(sortOrder: Value(order)),
        );
      }
    });
    await reload();
  }

  Future<void> toggle(AssetAccount a) async {
    await db.transaction(() async {
      final enabled = await (db.select(
        db.accounts,
      )..where((r) => r.archived.equals(false))).get();
      if (!a.archived && enabled.length <= 1) {
        throw const LedgerIssue('请先新增或启用另一个记账账户');
      }
      await (db.update(db.accounts)..where((r) => r.id.equals(a.id))).write(
        AccountsCompanion(archived: Value(!a.archived)),
      );
    });
    await reload();
  }

  Future<void> saveMovement({
    int? id,
    required int from,
    int? to,
    required int cents,
    required DateTime date,
    required String note,
    int? expectedBalance,
  }) async {
    if (to == from || cents == 0 || (to != null && cents < 0)) {
      throw const LedgerIssue('请检查账户与金额');
    }
    if (date.isAfter(dayOf(DateTime.now()))) {
      throw const LedgerIssue('请选择今天或更早的日期');
    }
    final savedId = await db.transaction(() async {
      final fresh = AssetBook(db);
      try {
        await fresh.reload();
        final old = id == null
            ? null
            : fresh.movements.where((m) => m.id == id).firstOrNull;
        if (id != null && old == null) throw const LedgerIssue('资金记录已变更');
        for (final accountId in [from, ?to]) {
          final a = fresh.account(accountId);
          if (date.isBefore(a.start)) {
            throw const LedgerIssue('资金记录日期应在账户基准日或之后');
          }
          if (to != null &&
              a.archived &&
              old?.account != accountId &&
              old?.to != accountId) {
            throw const LedgerIssue('请选择启用中的转账账户');
          }
        }
        if (expectedBalance != null) {
          final rows = await LedgerRepository(db).allEntries();
          if (fresh.balance(
                fresh.account(from),
                date,
                rows,
                beforeMovement: id,
              ) !=
              expectedBalance) {
            throw const LedgerIssue('账面余额已变化，请返回并重新校准');
          }
        }
        final v = AssetMovementsCompanion.insert(
          account: from,
          destination: Value(to),
          cents: cents,
          date: dateKey(date),
          note: note.trim(),
        );
        if (id == null) {
          return await db.into(db.assetMovements).insert(v);
        } else {
          await (db.update(
            db.assetMovements,
          )..where((r) => r.id.equals(id))).write(v);
          return id;
        }
      } finally {
        fresh.dispose();
      }
    });
    final saved = AssetMovement(
      savedId,
      from,
      to,
      cents,
      dayOf(date),
      note.trim(),
    );
    final index = movements.indexWhere((m) => m.id == savedId);
    if (index < 0) {
      movements.add(saved);
    } else {
      movements[index] = saved;
    }
    notifyListeners();
  }

  Future<void> removeMovement(int id) async {
    await (db.delete(db.assetMovements)..where((m) => m.id.equals(id))).go();
    movements.removeWhere((m) => m.id == id);
    notifyListeners();
  }

  int balance(
    AssetAccount a,
    DateTime end,
    Iterable<Entry> entries, {
    int? beforeMovement,
  }) {
    var sum = a.initial;
    for (final e in entries) {
      if (e.accountId != a.id ||
          e.date.isBefore(a.start) ||
          e.date.isAfter(end)) {
        continue;
      }
      if (e.date == a.start && e.id <= a.cutoffId) continue;
      sum += e.kind == Kind.income ? e.cents : -e.cents;
    }
    for (final m in movements) {
      if (m.id == beforeMovement ||
          m.date.isAfter(end) ||
          (m.date == end && beforeMovement != null && m.id >= beforeMovement)) {
        continue;
      }
      if (m.account == a.id) sum += m.transfer ? -m.cents : m.cents;
      if (m.to == a.id) sum += m.cents;
    }
    return sum;
  }

  int? total(DateTime day, Iterable<Entry> entries) {
    final known = accounts.where((a) => !day.isBefore(a.start));
    if (known.isEmpty) return null;
    return known.fold<int>(0, (sum, a) => sum + balance(a, day, entries));
  }

  List<AssetPoint> trend(int months, DateTime today, Iterable<Entry> entries) {
    final days = months == 1
        ? [
            for (int i = 29; i >= 0; i--)
              DateTime(today.year, today.month, today.day - i),
          ]
        : [
            for (int i = months - 1; i >= 0; i--)
              i == 0 ? today : DateTime(today.year, today.month - i + 1, 0),
          ];
    final changes = List.filled(days.length, 0);
    // Each change contributes from the first sample on or after its date.
    void add(DateTime date, int cents) {
      var low = 0, high = days.length;
      while (low < high) {
        final middle = (low + high) ~/ 2;
        if (days[middle].isBefore(date)) {
          low = middle + 1;
        } else {
          high = middle;
        }
      }
      if (low < days.length) changes[low] += cents;
    }

    final byId = {for (final a in accounts) a.id: a};
    DateTime? firstStart;
    for (final a in accounts) {
      add(a.start, a.initial);
      if (firstStart == null || a.start.isBefore(firstStart)) {
        firstStart = a.start;
      }
    }
    for (final e in entries) {
      final a = byId[e.accountId];
      if (a == null ||
          e.date.isBefore(a.start) ||
          (e.date == a.start && e.id <= a.cutoffId)) {
        continue;
      }
      add(e.date, e.kind == Kind.income ? e.cents : -e.cents);
    }
    // Both ends of every transfer are in the ledger and cancel in the total.
    for (final m in movements) {
      if (!m.transfer) add(m.date, m.cents);
    }
    final points = <AssetPoint>[];
    var running = 0;
    for (final (i, day) in days.indexed) {
      running += changes[i];
      final known = firstStart != null && !day.isBefore(firstStart);
      points.add((date: day, cents: known ? running : null));
    }
    return points;
  }
}
