import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'data/providers.dart';
import 'data/statistics_repository.dart';
import 'model.dart';

class Statistics extends ConsumerStatefulWidget {
  const Statistics({
    super.key,
    required this.month,
    required this.onMonth,
    required this.openDetail,
  });
  final DateTime month;
  final ValueChanged<DateTime> onMonth;
  final void Function(String, Period, Kind, Category?) openDetail;
  @override
  ConsumerState<Statistics> createState() => _StatisticsState();
}

class _StatisticsState extends ConsumerState<Statistics> {
  StatisticsScope scope = StatisticsScope.month;
  Kind kind = Kind.expense;
  Period? custom;

  Future<void> selectScope(StatisticsScope selected) async {
    if (selected == StatisticsScope.custom) {
      final last = custom;
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200),
        initialDateRange: last == null
            ? null
            : DateTimeRange(
                start: last.start,
                end: DateTime(last.end.year, last.end.month, last.end.day - 1),
              ),
      );
      if (range == null || !mounted) return;
      custom = Period(
        range.start,
        DateTime(range.end.year, range.end.month, range.end.day + 1),
      );
    }
    setState(() => scope = selected);
  }

  @override
  Widget build(BuildContext context) {
    final request = statisticsRequest(
      scope: scope,
      today: DateTime.now(),
      month: widget.month,
      custom: custom,
    );
    final range = Period(request.start, request.end);
    final provider = statisticsProvider(request);
    final report = ref.watch(provider);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 8,
          children: [
            for (final s in StatisticsScope.values)
              ChoiceChip(
                label: Text(s.label),
                selected: scope == s,
                showCheckmark: false,
                onSelected: (_) => selectScope(s),
              ),
          ],
        ),
        if (scope == StatisticsScope.month)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(monthName(widget.month)),
              onPressed: () async {
                final value = await pickMonth(context, widget.month);
                if (mounted && value != null) widget.onMonth(value);
              },
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(periodLabel(range)),
          ),
        ...report.when<List<Widget>>(
          loading: () => [const Center(child: CircularProgressIndicator())],
          error: (_, _) => [
            TextButton(
              onPressed: () => ref.invalidate(provider),
              child: const Text('统计读取失败，重试'),
            ),
          ],
          data: (data) => sections(data, range),
        ),
      ],
    );
  }

  List<Widget> sections(StatisticsReport report, Period range) {
    final ranking = report.categories
        .where((r) => r.category.kind == kind)
        .toList();
    final total = kind == Kind.expense ? report.expense : report.income;
    void showCategory(Category c) => widget.openDetail(c.name, range, kind, c);
    return [
      Overview(label: '本期支出', income: report.income, expense: report.expense),
      if (report.comparison case final comparison?)
        _Comparison(
          comparison,
          onPeriod: (p) => widget.openDetail('支出', p, Kind.expense, null),
        ),
      const SizedBox(height: 12),
      Row(
        children: [
          const Expanded(
            child: Text(
              '分类占比',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
          ),
          SegmentedButton<Kind>(
            showSelectedIcon: false,
            segments: [
              for (final k in Kind.values)
                ButtonSegment(value: k, label: Text(k.label)),
            ],
            selected: {kind},
            onSelectionChanged: (s) => setState(() => kind = s.first),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (ranking.isEmpty)
        Padding(
          padding: const EdgeInsets.all(18),
          child: Text('这段时间暂无${kind.label}'),
        )
      else ...[
        Center(
          child: _CategoryRing(
            ranking: ranking,
            total: total,
            kind: kind,
            onSelect: showCategory,
          ),
        ),
        const SizedBox(height: 12),
        for (final r in ranking)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(r.category.icon, color: r.category.color),
            title: Text(r.category.name),
            subtitle: Text(
              '${(r.cents * 100 / total).toStringAsFixed(1)}% · ${r.count} 笔',
            ),
            trailing: Text('¥ ${money(r.cents)}  ›'),
            onTap: () => showCategory(r.category),
          ),
      ],
      const Divider(height: 32),
      const Text(
        '支出趋势',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
      _Trend(
        buckets: report.trend,
        monthly: report.byMonth,
        onBucket: (b) =>
            widget.openDetail(b.label, b.range, Kind.expense, null),
      ),
    ];
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison(this.comparison, {required this.onPeriod});
  final MonthComparison comparison;
  final ValueChanged<Period> onPeriod;

  Future<void> showPeriods(BuildContext context) async {
    final period = await showModalBottomSheet<Period>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) {
        Widget row(String label, Period range, int cents) => ListTile(
          title: Text(label),
          subtitle: Text(periodLabel(range)),
          trailing: Text('¥ ${money(cents)}  ›'),
          onTap: () => Navigator.pop(sheet, range),
        );
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    '支出对比',
                    style: Theme.of(sheet).textTheme.titleLarge,
                  ),
                ),
                row('本期', comparison.comparable, comparison.comparableExpense),
                row('上期', comparison.previous, comparison.previousExpense),
              ],
            ),
          ),
        );
      },
    );
    if (context.mounted && period != null) onPeriod(period);
  }

  @override
  Widget build(BuildContext context) {
    final percent = comparison.changePercent;
    final change = percent == null
        ? '上期无支出'
        : '${percent > 0 ? '+' : ''}${percent.toStringAsFixed(1)}%';
    final label = comparison.currentMonth ? '较上月同期' : '较上月';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 16,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('日均 ¥ ${money(comparison.dailyAverage)}'),
          TextButton(
            onPressed: () => showPeriods(context),
            child: Text('$label  $change  ›'),
          ),
        ],
      ),
    );
  }
}

class _CategoryRing extends StatelessWidget {
  const _CategoryRing({
    required this.ranking,
    required this.total,
    required this.kind,
    required this.onSelect,
  });
  final List<CategoryTotal> ranking;
  final int total;
  final Kind kind;
  final ValueChanged<Category> onSelect;
  static const double diameter = 122;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '${kind.label}分类占比图',
    child: GestureDetector(
      excludeFromSemantics: true,
      onTapUp: (tap) {
        final point =
            tap.localPosition - const Offset(diameter / 2, diameter / 2);
        if (point.distance < diameter / 2 - 18 ||
            point.distance > diameter / 2) {
          return;
        }
        final fraction =
            ((math.atan2(point.dy, point.dx) + math.pi / 2) % (2 * math.pi)) /
            (2 * math.pi);
        int cumulative = 0;
        for (final item in ranking) {
          cumulative += item.cents;
          if (fraction * total < cumulative) {
            onSelect(item.category);
            return;
          }
        }
      },
      child: SizedBox.square(
        dimension: diameter,
        child: CustomPaint(
          painter: _Ring(ranking, total),
          child: Center(child: Text('${ranking.length} 类')),
        ),
      ),
    ),
  );
}

class _Ring extends CustomPainter {
  _Ring(this.ranking, this.total);
  final List<CategoryTotal> ranking;
  final int total;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(9);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14;
    double angle = -math.pi / 2;
    for (final r in ranking) {
      final sweep = 2 * math.pi * r.cents / total;
      pen.color = r.category.color;
      canvas.drawArc(rect, angle, sweep, false, pen);
      angle += sweep;
    }
  }

  @override
  bool shouldRepaint(_Ring old) => old.ranking != ranking || old.total != total;
}

class _Trend extends StatelessWidget {
  const _Trend({
    required this.buckets,
    required this.monthly,
    required this.onBucket,
  });
  final List<TrendBucket> buckets;
  final bool monthly;
  final ValueChanged<TrendBucket> onBucket;
  @override
  Widget build(BuildContext context) {
    final maxVal = buckets.fold(1, (v, b) => math.max(v, b.cents));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Text(
          monthly ? '按月 · 元' : '按日 · 元',
          style: const TextStyle(color: muted),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 124,
          child: ListView.separated(
            key: ValueKey((
              buckets.first.range.start,
              buckets.last.range.end,
              monthly,
            )),
            scrollDirection: Axis.horizontal,
            itemCount: buckets.length,
            separatorBuilder: (_, _) => const SizedBox(width: 2),
            itemBuilder: (_, i) {
              final b = buckets[i];
              final date = b.range.start;
              final axisLabel = monthly
                  ? b.label
                  : "${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}";
              return Semantics(
                label: '${b.label}，支出 ${money(b.cents)} 元',
                button: true,
                child: InkWell(
                  onTap: () => onBucket(b),
                  child: SizedBox(
                    width: 46,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (b.cents > 0)
                          FittedBox(
                            child: Text(
                              money(b.cents),
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        Container(
                          width: 14,
                          height: b.cents == 0
                              ? 1
                              : math.max(2.0, 70 * b.cents / maxVal),
                          color: b.cents == 0 ? leaf : pine,
                        ),
                        const SizedBox(height: 5),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            axisLabel,
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
