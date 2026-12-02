import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../model.dart';
import 'database.dart';
import 'ledger_repository.dart';

enum StatisticsScope {
  week('本周'),
  month('月度'),
  year('本年'),
  custom('自定义');

  const StatisticsScope(this.label);
  final String label;
}

typedef StatisticsRequest = ({
  StatisticsScope scope,
  DateTime start,
  DateTime end,
  DateTime today,
});

StatisticsRequest statisticsRequest({
  required StatisticsScope scope,
  required DateTime today,
  required DateTime month,
  Period? custom,
}) {
  final day = dayOf(today);
  final monday = DateTime(day.year, day.month, day.day - day.weekday + 1);
  final range = switch (scope) {
    StatisticsScope.week => Period(
      monday,
      DateTime(monday.year, monday.month, monday.day + 7),
    ),
    StatisticsScope.month => Period(monthOf(month), monthOf(month, 1)),
    StatisticsScope.year => Period(DateTime(day.year), DateTime(day.year + 1)),
    StatisticsScope.custom => custom!,
  };
  return (scope: scope, start: range.start, end: range.end, today: day);
}

typedef CategoryTotal = ({Category category, int cents, int count});
typedef TrendBucket = ({Period range, String label, int cents});
typedef _ComparisonRanges = ({
  Period elapsed,
  Period comparable,
  Period previous,
  bool currentMonth,
});

class MonthComparison {
  const MonthComparison({
    required this.dailyAverage,
    required this.comparable,
    required this.previous,
    required this.comparableExpense,
    required this.previousExpense,
    required this.currentMonth,
  });
  final int dailyAverage, comparableExpense, previousExpense;
  final Period comparable, previous;
  final bool currentMonth;
  double? get changePercent => previousExpense == 0
      ? null
      : (comparableExpense - previousExpense) * 100 / previousExpense;
}

class StatisticsReport {
  const StatisticsReport({
    required this.income,
    required this.expense,
    required this.categories,
    required this.trend,
    required this.byMonth,
    required this.comparison,
  });
  final int income, expense;
  final List<CategoryTotal> categories;
  final List<TrendBucket> trend;
  final bool byMonth;
  final MonthComparison? comparison;
}

_ComparisonRanges? _comparisonRanges(StatisticsRequest request) {
  if (request.scope != StatisticsScope.month ||
      request.start.isAfter(request.today)) {
    return null;
  }
  final start = request.start, prior = monthOf(start, -1);
  if (monthOf(request.today) != start) {
    final whole = Period(start, request.end);
    return (
      elapsed: whole,
      comparable: whole,
      previous: Period(prior, start),
      currentMonth: false,
    );
  }
  final today = request.today;
  final commonDays = math.min(
    today.day,
    DateTime(start.year, start.month, 0).day,
  );
  return (
    elapsed: Period(start, DateTime(today.year, today.month, today.day + 1)),
    comparable: Period(
      start,
      DateTime(start.year, start.month, commonDays + 1),
    ),
    previous: Period(prior, DateTime(prior.year, prior.month, commonDays + 1)),
    currentMonth: true,
  );
}

class StatisticsRepository {
  StatisticsRepository(this.db);
  final LedgerDatabase db;

  // One reactive SQL snapshot supplies the chart, ranking and comparison. Only
  // aggregates and category metadata leave SQLite, never individual entries.
  Stream<StatisticsReport> watch(StatisticsRequest request) {
    final range = Period(request.start, request.end),
        comparison = _comparisonRanges(request);
    final byMonth =
        request.scope == StatisticsScope.year ||
        (request.scope == StatisticsScope.custom && range.days > 90);
    final t = db.transactions, c = db.categories;
    final bucket = byMonth ? t.occurredDate.substr(1, 7) : t.occurredDate;
    final sum = t.amountMinor.sum(), count = t.id.count();
    Expression<bool> inPeriod(Period p) =>
        t.occurredDate.isBiggerOrEqualValue(dateKey(p.start)) &
        t.occurredDate.isSmallerThanValue(dateKey(p.end));
    var filter = inPeriod(range);
    if (comparison != null) {
      filter =
          filter |
          (t.type.equals(Kind.expense.name) & inPeriod(comparison.previous));
    }
    final query =
        db.selectOnly(t).join([
            innerJoin(c, c.id.equalsExp(t.categoryId), useColumns: true),
          ])
          ..addColumns([bucket, sum, count])
          ..where(filter)
          ..groupBy([bucket, t.categoryId]);
    return query.watch().map((rows) {
      final expensesByDate = <DateTime, int>{};
      final byCategory = <Category, CategoryTotal>{};
      int income = 0,
          expense = 0,
          elapsedExpense = 0,
          comparableExpense = 0,
          priorExpense = 0;
      for (final row in rows) {
        final key = row.read(bucket)!;
        final date = DateTime.parse(byMonth ? '$key-01' : key);
        final cents = row.read(sum)!;
        if (comparison != null && comparison.previous.contains(date)) {
          priorExpense += cents;
          continue;
        }
        final category = row.readTable(c).toCategory();
        final old = byCategory[category];
        byCategory[category] = (
          category: category,
          cents: cents + (old?.cents ?? 0),
          count: row.read(count)! + (old?.count ?? 0),
        );
        if (category.kind == Kind.income) {
          income += cents;
        } else {
          expense += cents;
          expensesByDate.update(
            date,
            (value) => value + cents,
            ifAbsent: () => cents,
          );
          if (comparison != null) {
            if (comparison.elapsed.contains(date)) elapsedExpense += cents;
            if (comparison.comparable.contains(date)) {
              comparableExpense += cents;
            }
          }
        }
      }
      final ranking = byCategory.values.toList()
        ..sort((a, b) {
          final order = b.cents.compareTo(a.cents);
          return order == 0 ? a.category.id.compareTo(b.category.id) : order;
        });
      return StatisticsReport(
        income: income,
        expense: expense,
        categories: ranking,
        trend: _trend(range, expensesByDate, byMonth),
        byMonth: byMonth,
        comparison: comparison == null
            ? null
            : MonthComparison(
                dailyAverage:
                    (elapsedExpense + comparison.elapsed.days ~/ 2) ~/
                    comparison.elapsed.days,
                comparable: comparison.comparable,
                previous: comparison.previous,
                currentMonth: comparison.currentMonth,
                comparableExpense: comparableExpense,
                previousExpense: priorExpense,
              ),
      );
    });
  }

  List<TrendBucket> _trend(
    Period period,
    Map<DateTime, int> totals,
    bool byMonth,
  ) {
    final result = <TrendBucket>[];
    final last = DateTime(
      period.end.year,
      period.end.month,
      period.end.day - 1,
    );
    for (var start = period.start; start.isBefore(period.end);) {
      final next = byMonth
          ? monthOf(start, 1)
          : DateTime(start.year, start.month, start.day + 1);
      final range = Period(start, next.isAfter(period.end) ? period.end : next);
      final label = byMonth
          ? (period.start.year == last.year
                ? '${start.month}月'
                : '${start.year}.${start.month.toString().padLeft(2, '0')}')
          : shortDate(start);
      result.add((
        range: range,
        label: label,
        cents: totals[byMonth ? monthOf(start) : start] ?? 0,
      ));
      start = range.end;
    }
    return result;
  }
}
