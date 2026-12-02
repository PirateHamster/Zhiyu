import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/ledger_repository.dart';
import '../data/providers.dart';
import '../model.dart';
import 'account_history.dart';
import 'asset_book.dart';
import 'asset_forms.dart';

const allAssetEntries = (start: null, end: null, kind: null, categoryId: null);
Future<T?> _open<T>(BuildContext context, Widget page) =>
    Navigator.push<T>(context, MaterialPageRoute(builder: (_) => page));

class AssetPage extends ConsumerWidget {
  const AssetPage(
    this.book, {
    super.key,
    required this.editEntry,
    this.account,
  });
  final AssetBook book;
  final AssetAccount? account;
  final ValueChanged<Entry> editEntry;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = account;
    if (a != null) {
      return ListenableBuilder(
        listenable: book,
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: Text(a.name)),
          body: SafeArea(
            child: Consumer(
              builder: (context, ref, _) => _details(context, a, ref),
            ),
          ),
        ),
      );
    }
    return ref
        .watch(entriesProvider(allAssetEntries))
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => TextButton(
            onPressed: () => ref.invalidate(entriesProvider(allAssetEntries)),
            child: const Text('重新读取账单'),
          ),
          data: (entries) => ListenableBuilder(
            listenable: book,
            builder: (context, _) => _overview(context, entries),
          ),
        );
  }

  Future<void> movement(
    BuildContext context,
    List<Entry> entries,
    bool transfer, {
    AssetMovement? existing,
  }) async {
    if (transfer && existing == null && book.active.length < 2) {
      final add = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('转账需要两个启用的账户'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('新增账户'),
            ),
          ],
        ),
      );
      if (add != true || !context.mounted) return;
      final added = await _open<bool>(context, AccountForm(book));
      if (added != true || !context.mounted) return;
    }
    await _open<void>(
      context,
      MovementForm(
        book,
        entries,
        transfer: transfer,
        existing: existing,
        accountId: account?.id,
      ),
    );
  }

  Widget _overview(BuildContext context, List<Entry> entries) {
    if (book.accounts.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(
            Icons.account_balance_wallet_outlined,
            size: 42,
            color: pine,
          ),
          const SizedBox(height: 16),
          Text('设置你的第一个账户', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          const Text('填入实际余额，就可以开始跟踪总资产。已有账单会关联到这个账户。'),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () =>
                _open(context, AccountForm(book, initializeWith: entries)),
            child: const Text('初始化资产'),
          ),
        ],
      );
    }
    final now = dayOf(DateTime.now()), month = monthOf(now);
    final total = book.total(now, entries) ?? 0,
        previous = book.total(DateTime(month.year, month.month, 0), entries);
    final recent = entries.where(
      (e) => !e.date.isBefore(month) && !e.date.isAfter(now),
    );
    Widget metric(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: Color(0xffd1dfd3), fontSize: 12),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: pine,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '总资产',
                      style: TextStyle(fontSize: 16, color: Colors.white),
                    ),
                  ),
                  Text(
                    '截至 ${shortDate(now)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xffd1dfd3),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '¥ ${money(total)}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 38,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -1.3,
                  ),
                ),
              ),
              const SizedBox(height: 15),
              const Divider(height: 1, color: Color(0xff526c60)),
              const SizedBox(height: 13),
              Row(
                children: [
                  metric('本月收入', money(sumKind(recent, Kind.income))),
                  metric('本月支出', money(sumKind(recent, Kind.expense))),
                  metric(
                    '本月资产变化',
                    previous == null
                        ? '—'
                        : '${total > previous ? '+' : ''}${money(total - previous)}',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                onPressed: () => movement(context, entries, true),
                icon: const Icon(Icons.swap_horiz_rounded, size: 20),
                label: const Text('账户转账'),
              ),
            ),
            Container(width: 1, height: 16, color: const Color(0xffd9dfd8)),
            Expanded(
              child: TextButton.icon(
                onPressed: () => movement(context, entries, false),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: const Text('余额校准'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _AssetTrend(book, entries, now),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(
              child: Text(
                '我的账户',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton.icon(
              onPressed: () => _open(context, AccountForm(book)),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('新增账户'),
            ),
          ],
        ),
        Material(
          color: Colors.white,
          shape: _panelShape,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, a) in book.accounts.indexed) ...[
                if (i > 0) const Divider(height: 1, indent: 70),
                ListTile(
                  leading: _badge(a),
                  title: Text(a.name),
                  subtitle: a.archived
                      ? const Text('已停用')
                      : a.name == a.icon.label
                      ? null
                      : Text(a.icon.label),
                  trailing: Text(
                    '¥ ${money(book.balance(a, now, entries))}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () => _open(
                    context,
                    AssetPage(book, editEntry: editEntry, account: a),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _deleteAccount(BuildContext context, AssetAccount a) async {
    try {
      final target = await book.accountForDeletion(a.id);
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('删除「${target.name}」？'),
          content: Text(
            target.initial == 0
                ? '这个账户没有关联记录。删除后无法撤销。'
                : '这个账户没有关联记录。删除后，其初始余额 ¥ ${money(target.initial)} 将从资产总额和历史趋势中移除。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除账户'),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      await book.deleteAccount(target);
      if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('账户已删除')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error is LedgerIssue ? error.message : '账户删除失败，请重试'),
          ),
        );
      }
    }
  }

  Widget _details(BuildContext context, AssetAccount a, WidgetRef ref) {
    final today = dayOf(DateTime.now());
    final bills = accountBillTotalProvider((
      account: a.id,
      day: dateKey(today),
    ));
    final repo = ref.read(repositoryProvider);
    Future<void> openMovement([AssetMovement? existing]) async {
      try {
        final rows = existing?.transfer == true
            ? <Entry>[]
            : await repo.allEntries();
        if (context.mounted) {
          await movement(
            context,
            rows,
            existing?.transfer ?? false,
            existing: existing,
          );
        }
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('读取资金记录失败，请重试')));
        }
      }
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          sliver: SliverList.list(
            children: [
              Row(
                children: [
                  _badge(a),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.name,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          a.archived ? '已停用' : a.icon.label,
                          style: const TextStyle(color: muted),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: '管理账户',
                    onSelected: (v) async {
                      if (v == 'delete') {
                        await _deleteAccount(context, a);
                        return;
                      }
                      if (v == 'edit') {
                        await _open(context, AccountForm(book, account: a));
                        return;
                      }
                      if (v == 'toggle') {
                        try {
                          await book.toggle(a);
                        } on LedgerIssue catch (e) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text(e.message)));
                        }
                        return;
                      }
                      await book.moveAccount(a, v == 'up' ? -1 : 1);
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('编辑账户')),
                      PopupMenuItem(
                        value: 'up',
                        enabled: book.accounts.first != a,
                        child: const Text('上移'),
                      ),
                      PopupMenuItem(
                        value: 'down',
                        enabled: book.accounts.last != a,
                        child: const Text('下移'),
                      ),
                      PopupMenuItem(
                        value: 'toggle',
                        child: Text(a.archived ? '启用账户' : '停用账户'),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          '删除账户',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
              ref
                  .watch(bills)
                  .when(
                    data: (total) => Text(
                      '¥ ${money(book.balance(a, today, const []) + total)}',
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    loading: () => const Text('余额读取中…'),
                    error: (_, _) => TextButton(
                      onPressed: () => ref.invalidate(bills),
                      child: const Text('重新读取余额'),
                    ),
                  ),
              Text(
                '基准 ${assetDate(a.start)} · ¥ ${money(a.initial)}',
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => openMovement(),
                  icon: const Icon(Icons.tune, size: 18),
                  label: const Text('余额校准'),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '资金记录',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          sliver: AccountHistory(
            account: a.id,
            onOpen: (row) async {
              if (row.movement) {
                final m = book.movements
                    .where((m) => m.id == row.id)
                    .firstOrNull;
                if (m != null) await openMovement(m);
              } else {
                try {
                  final entry = await repo.getEntry(row.id);
                  if (entry != null && context.mounted) editEntry(entry);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('读取账单失败，请重试')));
                  }
                }
              }
            },
          ),
        ),
      ],
    );
  }
}

final _panelShape = RoundedRectangleBorder(
  side: const BorderSide(color: Color(0xffe1e6df)),
  borderRadius: BorderRadius.circular(18),
);
final _panel = BoxDecoration(
  color: Colors.white,
  border: Border.all(color: const Color(0xffe1e6df)),
  borderRadius: BorderRadius.circular(18),
);
Widget _badge(AssetAccount a) => CircleAvatar(
  backgroundColor: a.color.withValues(alpha: .12),
  foregroundColor: a.color,
  child: Icon(a.icon.icon, size: 21),
);

class _AssetTrend extends StatefulWidget {
  const _AssetTrend(this.book, this.entries, this.now);
  final AssetBook book;
  final List<Entry> entries;
  final DateTime now;
  @override
  State<_AssetTrend> createState() => _AssetTrendState();
}

class _AssetTrendState extends State<_AssetTrend> {
  int months = 6;
  int? selected;
  List<AssetPoint> calculate() =>
      widget.book.trend(months, widget.now, widget.entries);
  late List<AssetPoint> points = calculate();

  @override
  void didUpdateWidget(_AssetTrend oldWidget) {
    super.didUpdateWidget(oldWidget);
    points = calculate();
  }

  @override
  Widget build(BuildContext context) {
    final index = selected ?? points.length - 1;
    final point = points[index];
    String describe(AssetPoint p) =>
        '${assetDate(p.date)}，${p.cents == null ? '尚无资产基准' : '余额 ${money(p.cents!)} 元'}';
    String monthLabel(DateTime d) =>
        months == 1 ? '${d.month}/${d.day}' : '${d.month}月';
    return Container(
      decoration: _panel,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '资产趋势',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 6,
            children: [
              for (final (n, label) in [(1, '近1个月'), (6, '近6个月'), (12, '近1年')])
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                  selected: n == months,
                  label: Text(label),
                  onSelected: (_) => setState(() {
                    months = n;
                    points = calculate();
                    selected = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '${assetDate(point.date)}  ·  ${point.cents == null ? '尚无资产基准' : '¥ ${money(point.cents!)}'}',
            style: const TextStyle(fontSize: 13, color: muted),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              void select(double x) => setState(
                () => selected =
                    ((x - 4) / (box.maxWidth - 8) * (points.length - 1))
                        .round()
                        .clamp(0, points.length - 1),
              );
              return Semantics(
                label: '资产趋势图',
                container: true,
                value: describe(point),
                increasedValue: index < points.length - 1
                    ? describe(points[index + 1])
                    : null,
                decreasedValue: index > 0 ? describe(points[index - 1]) : null,
                onIncrease: index < points.length - 1
                    ? () => setState(() => selected = index + 1)
                    : null,
                onDecrease: index > 0
                    ? () => setState(() => selected = index - 1)
                    : null,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => select(d.localPosition.dx),
                  onHorizontalDragUpdate: (d) => select(d.localPosition.dx),
                  child: CustomPaint(
                    size: Size(box.maxWidth, 82),
                    painter: _TrendPainter(points, index),
                  ),
                ),
              );
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final i in [0, points.length ~/ 2, points.length - 1])
                Text(
                  monthLabel(points[i].date),
                  style: const TextStyle(color: muted, fontSize: 11),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.points, this.selected);
  final List<AssetPoint> points;
  final int selected;
  @override
  void paint(Canvas canvas, Size size) {
    final values = points.map((p) => p.cents).nonNulls;
    final grid = Paint()..color = const Color(0xffe9ede7);
    for (final y in [8.0, size.height / 2, size.height - 6]) {
      canvas.drawLine(Offset(4, y), Offset(size.width - 4, y), grid);
    }
    if (values.isEmpty) return;
    final low = values.reduce(math.min), high = values.reduce(math.max);
    final line = Path(), area = Path();
    Offset? first, last, chosen;
    for (final (i, p) in points.indexed) {
      if (p.cents == null) continue;
      final x = 4 + (size.width - 8) * i / (points.length - 1),
          y = low == high
              ? size.height / 2
              : 8 + (size.height - 18) * (high - p.cents!) / (high - low);
      final pos = Offset(x, y);
      if (first == null) {
        first = pos;
        line.moveTo(x, y);
        area.moveTo(x, y);
      } else {
        line.lineTo(x, y);
        area.lineTo(x, y);
      }
      last = pos;
      if (i == selected) chosen = pos;
    }
    if (first == null || last == null) return;
    area
      ..lineTo(last.dx, size.height - 4)
      ..lineTo(first.dx, size.height - 4)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x38829d88), Color(0x06829d88)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = pine
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    canvas.drawCircle(last, 2.5, Paint()..color = pine);
    if (chosen != null) {
      canvas.drawCircle(chosen, 4.5, Paint()..color = Colors.white);
      canvas.drawCircle(chosen, 3, Paint()..color = pine);
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.points != points || old.selected != selected;
}
