import 'package:material_ui/material_ui.dart';

const appName = '知余';
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.1.2');
const pine = Color(0xFF29483D);
const paper = Color(0xFFF7F8F4);
const ink = Color(0xFF202721);
const muted = Color(0xFF59675E);
const leaf = Color(0xFF829D88);

enum Kind {
  expense('支出'),
  income('收入');

  const Kind(this.label);
  final String label;
}

enum LedgerIcon {
  meal(Icons.restaurant_outlined),
  drink(Icons.local_cafe_outlined),
  transit(Icons.directions_transit_outlined),
  shopping(Icons.shopping_bag_outlined),
  home(Icons.cottage_outlined),
  leisure(Icons.theaters_outlined),
  book(Icons.menu_book_outlined),
  medical(Icons.medical_services_outlined),
  travel(Icons.luggage_outlined),
  gift(Icons.card_giftcard_outlined),
  investment(Icons.trending_up_outlined),
  other(Icons.more_horiz),
  work(Icons.work_outline),
  badge(Icons.badge_outlined),
  refund(Icons.assignment_return_outlined);

  const LedgerIcon(this.icon);
  final IconData icon;
}

class Category {
  const Category(
    this.name,
    this.glyph,
    this.color, {
    this.id = 0,
    this.kind = Kind.expense,
    this.archived = false,
  });
  final int id;
  final Kind kind;
  final String name;
  final LedgerIcon glyph;
  final Color color;
  final bool archived;
  IconData get icon => glyph.icon;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || id != 0 && other is Category && id == other.id;
  @override
  int get hashCode => id == 0 ? identityHashCode(this) : id.hashCode;
}

const defaultCategories = {
  Kind.expense: [
    Category('餐饮', LedgerIcon.meal, Color(0xFF577E68)),
    Category('饮品', LedgerIcon.drink, Color(0xFFB39570)),
    Category('交通', LedgerIcon.transit, Color(0xFF789696)),
    Category('购物', LedgerIcon.shopping, Color(0xFFA68A84)),
    Category('居住', LedgerIcon.home, Color(0xFF847C6B)),
    Category('娱乐', LedgerIcon.leisure, Color(0xFF897E9D)),
    Category('学习', LedgerIcon.book, Color(0xFF617F8D)),
    Category('医疗', LedgerIcon.medical, Color(0xFF979771)),
    Category('旅行', LedgerIcon.travel, Color(0xFF5F8381)),
    Category('人情', LedgerIcon.gift, Color(0xFF967D84)),
    Category('投资', LedgerIcon.investment, Color(0xFF667E63)),
    Category('其他', LedgerIcon.other, Color(0xFF838881)),
  ],
  Kind.income: [
    Category('工资', LedgerIcon.work, pine, kind: Kind.income),
    Category('奖金', LedgerIcon.gift, Color(0xFF889D79), kind: Kind.income),
    Category('兼职', LedgerIcon.badge, Color(0xFFB1976F), kind: Kind.income),
    Category('退款', LedgerIcon.refund, Color(0xFF768D99), kind: Kind.income),
    Category('其他', LedgerIcon.other, Color(0xFF838881), kind: Kind.income),
  ],
};

DateTime dayOf(DateTime date) => DateTime(date.year, date.month, date.day);
DateTime monthOf(DateTime date, [int offset = 0]) =>
    DateTime(date.year, date.month + offset);
String shortDate(DateTime date) => '${date.month}月${date.day}日';
String monthName(DateTime date) => '${date.year}年${date.month}月';
String money(int cents) {
  final units = (cents.abs() ~/ 100).toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '${cents < 0 ? '−' : ''}$units.${(cents.abs() % 100).toString().padLeft(2, '0')}';
}

int? parseMoney(String raw) {
  if (!RegExp(r'^\d{1,9}(?:\.\d{1,2})?$').hasMatch(raw)) return null;
  final parts = raw.split('.');
  final value =
      int.parse(parts.first) * 100 +
      (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
  return value > 0 ? value : null;
}

class Entry {
  const Entry(
    this.id,
    this.kind,
    this.category,
    this.cents,
    this.date,
    this.note, {
    this.createdAt = 0,
    this.accountId,
    this.updatedAt = 0,
  });
  final int createdAt, updatedAt;
  final int? accountId;
  final int id, cents;
  final Kind kind;
  final Category category;
  final DateTime date;
  final String note;
}

int sumKind(Iterable<Entry> entries, Kind kind) =>
    entries.where((e) => e.kind == kind).fold(0, (sum, e) => sum + e.cents);

String periodLabel(Period period) {
  final start = period.start;
  final last = DateTime(period.end.year, period.end.month, period.end.day - 1);
  final firstLabel = '${start.year}年${shortDate(start)}';
  if (start == last) return firstLabel;
  final lastLabel = start.year == last.year
      ? shortDate(last)
      : '${last.year}年${shortDate(last)}';
  return '$firstLabel — $lastLabel';
}

class Period {
  Period(this.start, this.end);
  final DateTime start, end; // Local civil dates, end exclusive.
  // Count calendar days even where changing clocks shorten or lengthen a day.
  int get days => DateTime.utc(
    end.year,
    end.month,
    end.day,
  ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);
}
