import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/providers.dart';
import '../model.dart';

const historyPageSize = 50;
typedef HistoryRow = ({
  int id,
  bool movement,
  String label,
  String note,
  DateTime day,
  int cents,
});

// The third sort key keeps same-day bills and movements with equal IDs stable
// across page boundaries. The extra row tells the UI whether to offer Next.
final accountHistoryProvider = StreamProvider.autoDispose
    .family<List<HistoryRow>, ({int account, int page})>((ref, key) {
      final db = ref.watch(databaseProvider);
      return db
          .customSelect(
            '''
    SELECT t.id AS id, 0 AS movement, t.occurred_date AS day, c.name AS label, t.note,
           CASE t.type WHEN 'income' THEN t.amount_minor ELSE -t.amount_minor END AS cents
    FROM transactions t JOIN categories c ON c.id = t.category_id
    WHERE t.account_id = ?1
    UNION ALL
    SELECT m.id, 1, m.date,
           CASE WHEN m.destination IS NULL THEN '余额校准'
                WHEN m.account = ?1 THEN '转至 ' || dst.name ELSE '转自 ' || src.name END,
           m.note, CASE WHEN m.destination IS NOT NULL AND m.account = ?1 THEN -m.cents ELSE m.cents END
    FROM asset_movements m JOIN accounts src ON src.id = m.account
    LEFT JOIN accounts dst ON dst.id = m.destination
    WHERE m.account = ?1 OR m.destination = ?1
    ORDER BY day DESC, id DESC, movement ASC
    LIMIT ?2 OFFSET ?3
  ''',
            variables: [
              Variable.withInt(key.account),
              Variable.withInt(historyPageSize + 1),
              Variable.withInt(key.page * historyPageSize),
            ],
            readsFrom: {
              db.transactions,
              db.categories,
              db.assetMovements,
              db.accounts,
            },
          )
          .watch()
          .map(
            (rows) => [
              for (final r in rows)
                (
                  id: r.read<int>('id'),
                  movement: r.read<int>('movement') == 1,
                  day: DateTime.parse(r.read<String>('day')),
                  label: r.read<String>('label'),
                  note: r.read<String>('note'),
                  cents: r.read<int>('cents'),
                ),
            ],
          );
    });

final accountBillTotalProvider = StreamProvider.autoDispose
    .family<int, ({int account, String day})>((ref, key) {
      final db = ref.watch(databaseProvider);
      return db
          .customSelect(
            '''
    SELECT COALESCE(SUM(CASE t.type WHEN 'income' THEN t.amount_minor ELSE -t.amount_minor END), 0) AS total
    FROM transactions t JOIN accounts a ON t.account_id = a.id
    WHERE a.id = ? AND t.occurred_date <= ? AND
          (t.occurred_date > a.start OR (t.occurred_date = a.start AND t.id > a.cutoff_id))
  ''',
            variables: [
              Variable.withInt(key.account),
              Variable.withString(key.day),
            ],
            readsFrom: {db.accounts, db.transactions},
          )
          .watchSingle()
          .map((r) => r.read<int>('total'));
    });

class AccountHistory extends ConsumerStatefulWidget {
  const AccountHistory({
    super.key,
    required this.account,
    required this.onOpen,
  });
  final int account;
  final ValueChanged<HistoryRow> onOpen;

  @override
  ConsumerState<AccountHistory> createState() => _AccountHistoryState();
}

class _AccountHistoryState extends ConsumerState<AccountHistory> {
  int page = 0;
  void changePage(int next) {
    setState(() => page = next);
    Scrollable.of(context).position.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final provider = accountHistoryProvider((
      account: widget.account,
      page: page,
    ));
    return ref
        .watch(provider)
        .when(
          loading: () => const SliverToBoxAdapter(
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => SliverToBoxAdapter(
            child: TextButton(
              onPressed: () => ref.invalidate(provider),
              child: const Text('重新读取资金记录'),
            ),
          ),
          data: (rows) {
            final more = rows.length > historyPageSize;
            final count = more ? historyPageSize : rows.length;
            if (count == 0 && page == 0) {
              return const SliverToBoxAdapter(
                child: Text('暂无资金记录', style: TextStyle(color: muted)),
              );
            }
            return SliverList.builder(
              itemCount: count + (page > 0 || more ? 1 : 0),
              itemBuilder: (context, i) {
                if (i == count) {
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: page == 0
                            ? null
                            : () => changePage(page - 1),
                        child: const Text('上一页'),
                      ),
                      Text('第 ${page + 1} 页'),
                      TextButton(
                        onPressed: more ? () => changePage(page + 1) : null,
                        child: const Text('下一页'),
                      ),
                    ],
                  );
                }
                final r = rows[i];
                return Material(
                  color: Colors.white,
                  child: ListTile(
                    title: Text(r.label),
                    subtitle: Text('${shortDate(r.day)}  ${r.note}'),
                    trailing: Text(
                      '${r.cents > 0 ? '+' : ''}${money(r.cents)}',
                    ),
                    onTap: () => widget.onOpen(r),
                  ),
                );
              },
            );
          },
        );
  }
}
