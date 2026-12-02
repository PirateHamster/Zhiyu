import 'package:material_ui/material_ui.dart';

import 'model.dart';

Future<DateTime?> pickMonth(BuildContext context, DateTime selected) {
  int year = selected.year;
  return showDialog<DateTime>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              tooltip: '上一年',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => update(() => year--),
            ),
            Text('$year 年'),
            IconButton(
              tooltip: '下一年',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => update(() => year++),
            ),
          ],
        ),
        content: SizedBox(
          width: 288,
          child: Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (var m = 1; m <= 12; m++)
                TextButton(
                  onPressed: () => Navigator.pop(context, DateTime(year, m)),
                  child: Text('$m 月'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class Overview extends StatelessWidget {
  const Overview({
    super.key,
    required this.label,
    required this.income,
    required this.expense,
  });
  final int income, expense;
  final String label;
  @override
  Widget build(BuildContext context) {
    Widget small(String title, int cents) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(color: Color(0xFFDBE4DA), fontSize: 12),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '¥ ${money(cents)}',
              style: const TextStyle(color: Colors.white, fontSize: 18),
            ),
          ),
        ],
      ),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: pine,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: Color(0xFFE1E9E1), fontSize: 13),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '¥ ${money(expense)}',
              style: const TextStyle(
                fontSize: 38,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                letterSpacing: -1.3,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: Color(0xFF526C60)),
          const SizedBox(height: 13),
          Row(children: [small('收入', income), small('结余', income - expense)]),
        ],
      ),
    );
  }
}

class EntryList extends StatelessWidget {
  const EntryList(this.entries, {super.key, required this.onEntry, this.onAdd});
  final List<Entry> entries;
  final ValueChanged<Entry> onEntry;
  final VoidCallback? onAdd;
  @override
  Widget build(BuildContext context) {
    final sorted = [...entries]
      ..sort((a, b) {
        final day = b.date.compareTo(a.date);
        if (day != 0) return day;
        final created = b.createdAt.compareTo(a.createdAt);
        return created == 0 ? b.id.compareTo(a.id) : created;
      });
    final groups = <DateTime, List<Entry>>{};
    for (final e in sorted) {
      groups.putIfAbsent(e.date, () => []).add(e);
    }
    if (groups.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Column(
          children: [
            const Icon(Icons.receipt_long_outlined, size: 34, color: leaf),
            const SizedBox(height: 12),
            const Text('这段时间没有账单'),
            if (onAdd != null)
              TextButton(onPressed: onAdd, child: const Text('记一笔')),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  shortDate(group.key),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '入 ${money(sumKind(group.value, Kind.income))}  ·  出 ${money(sumKind(group.value, Kind.expense))}',
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final e in group.value)
                  ListTile(
                    onTap: () => onEntry(e),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 1,
                    ),
                    leading: CircleAvatar(
                      radius: 18,
                      backgroundColor: e.category.color.withValues(alpha: .13),
                      child: Icon(
                        e.category.icon,
                        color: e.category.color,
                        size: 19,
                      ),
                    ),
                    title: Text(e.category.name),
                    subtitle: e.note.isEmpty
                        ? null
                        : Text(
                            e.note,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    trailing: Text(
                      '${e.kind == Kind.income ? '+' : '−'}${money(e.cents)}',
                      style: TextStyle(
                        color: e.kind == Kind.income ? pine : ink,
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
