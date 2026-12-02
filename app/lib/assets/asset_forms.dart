import 'package:material_ui/material_ui.dart';

import '../data/ledger_repository.dart';
import '../model.dart';
import 'asset_book.dart';

int? balanceInput(String text) {
  final s = text.trim();
  if (RegExp(r'^-?0{1,9}(?:\.0{1,2})?$').hasMatch(s)) return 0;
  final negative = s.startsWith('-');
  final cents = parseMoney(negative ? s.substring(1) : s);
  return cents == null
      ? null
      : negative
      ? -cents
      : cents;
}

String amountInput(int cents) =>
    money(cents).replaceAll(',', '').replaceAll('−', '-');
String assetDate(DateTime d) => '${d.year}年${shortDate(d)}';

class AccountForm extends StatefulWidget {
  const AccountForm(this.book, {super.key, this.account, this.initializeWith});
  final AssetBook book;
  final AssetAccount? account;
  final List<Entry>? initializeWith;
  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  late final name = TextEditingController(
    text: widget.account?.name ?? (setup ? '默认账户' : ''),
  );
  final amount = TextEditingController();
  late AccountIcon icon = widget.account?.icon ?? AccountIcon.bank;
  late Color color = widget.account?.color ?? pine;
  late final originalDate = widget.account?.start ?? dayOf(DateTime.now());
  late DateTime date = originalDate;
  bool current = true;
  String? error;
  bool get setup => widget.initializeWith != null;
  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    super.dispose();
  }

  bool busy = false;
  Future<void> save() async {
    if (busy) return;
    final title = name.text.trim(), cents = balanceInput(amount.text);
    if (title.isEmpty ||
        widget.book.accounts.any(
          (a) => !setup && a != widget.account && a.name == title,
        )) {
      setState(() => error = title.isEmpty ? '请填写账户名称' : '已有同名账户');
      return;
    }
    final a = widget.account;
    setState(() => busy = true);
    try {
      if (a != null) {
        await widget.book.updateAccount(
          a,
          title,
          icon,
          color,
          start: date == originalDate ? null : date,
        );
      } else {
        if (cents == null) {
          setState(() => error = '请填写余额，可为零，最多两位小数');
          return;
        }
        if (setup) {
          await widget.book.initialize(
            widget.initializeWith!,
            title,
            cents,
            current ? dayOf(DateTime.now()) : date,
            icon,
            color,
            current: current,
          );
        } else {
          await widget.book.add(title, cents, date, icon, color);
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is LedgerIssue ? e.message : '账户保存失败，请检查名称并重试',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.account != null;
    DateTime? firstMovement;
    if (editing) {
      final id = widget.account!.id;
      for (final m in widget.book.movements) {
        if ((m.account == id || m.to == id) &&
            (firstMovement == null || m.date.isBefore(firstMovement))) {
          firstMovement = m.date;
        }
      }
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          setup
              ? '初始化资产'
              : editing
              ? '编辑账户'
              : '新增账户',
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            if (setup) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('当前实际余额')),
                  ButtonSegment(value: false, label: Text('历史起始余额')),
                ],
                selected: {current},
                onSelectionChanged: (v) => setState(() => current = v.first),
                showSelectedIcon: false,
              ),
              const SizedBox(height: 12),
              Text(
                current
                    ? '推荐。今天已记的账单包含在余额中，从下一笔开始累计。'
                    : '填写基准日开始前的余额，基准日当天及之后的账单都会累计。',
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 18),
            ],
            TextField(
              controller: name,
              decoration: const InputDecoration(
                labelText: '账户名称',
                hintText: '例如：工资卡',
              ),
            ),
            if (!editing) ...[
              const SizedBox(height: 14),
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: InputDecoration(
                  labelText: setup && current ? '当前实际余额' : '初始余额',
                  prefixText: '¥ ',
                  hintText: '0.00',
                ),
              ),
            ] else
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('初始余额'),
                trailing: Text('¥ ${money(widget.account!.initial)}'),
              ),
            _DateTile(
              label: '余额基准日',
              date: setup && current ? dayOf(DateTime.now()) : date,
              lastDate: firstMovement,
              onChange: setup && current
                  ? null
                  : (d) => setState(() {
                      date = d;
                      error = null;
                    }),
            ),
            if (firstMovement != null)
              Text(
                '最早一笔转账或校准在${assetDate(firstMovement)}，基准日最晚可选这一天。',
                style: const TextStyle(color: muted),
              ),
            if (editing && date != originalDate)
              Text(
                widget.account!.cutoffId > 0
                    ? '余额和趋势将从新基准日重算。当天在初始化前已记的账单已包含在初始余额中，之后记入的会继续累计。'
                    : '余额和趋势将用原初始余额，加上新基准日当天及之后的收支重新计算。账单保留原日期。',
                style: const TextStyle(color: muted),
              ),
            const SizedBox(height: 14),
            const Text('账户图标'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final i in AccountIcon.values)
                  ChoiceChip(
                    avatar: Icon(i.icon, size: 16),
                    label: Text(i.label),
                    selected: icon == i,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => icon = i),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            const Text('账户颜色'),
            const SizedBox(height: 5),
            Wrap(
              children: [
                for (final (i, c) in accountColors.indexed)
                  IconButton(
                    tooltip: ['松绿', '青灰', '陶棕', '灰紫', '雾蓝'][i],
                    onPressed: () => setState(() => color = c),
                    icon: CircleAvatar(
                      radius: 15,
                      backgroundColor: c,
                      child: color == c
                          ? const Icon(
                              Icons.check,
                              size: 17,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: busy ? null : save,
              child: Text(setup ? '建立资产基准' : '保存账户'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({
    required this.label,
    required this.date,
    this.lastDate,
    this.onChange,
  });
  final String label;
  final DateTime date;
  final DateTime? lastDate;
  final ValueChanged<DateTime>? onChange;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.calendar_today_outlined, size: 18),
    title: Text(label),
    trailing: Text(assetDate(date)),
    onTap: onChange == null
        ? null
        : () async {
            final today = dayOf(DateTime.now());
            final end = lastDate != null && lastDate!.isBefore(today)
                ? lastDate!
                : today;
            final picked = await showDatePicker(
              context: context,
              initialDate: date.isAfter(end) ? end : date,
              firstDate: DateTime(1900),
              lastDate: end,
            );
            if (picked != null && context.mounted) onChange!(picked);
          },
  );
}

class MovementForm extends StatefulWidget {
  const MovementForm(
    this.book,
    this.entries, {
    super.key,
    required this.transfer,
    this.existing,
    this.accountId,
  });
  final AssetBook book;
  final List<Entry> entries;
  final bool transfer;
  final int? accountId;
  final AssetMovement? existing;
  @override
  State<MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends State<MovementForm> {
  late final options = widget.book.accounts
      .where(
        (a) =>
            !a.archived ||
            a.id == widget.existing?.account ||
            a.id == widget.existing?.to ||
            (!widget.transfer && a.id == widget.accountId),
      )
      .toList();
  late int from =
      widget.existing?.account ?? widget.accountId ?? options.first.id;
  late int? to =
      widget.existing?.to ?? options.where((a) => a.id != from).firstOrNull?.id;
  late DateTime date = widget.existing?.date ?? dayOf(DateTime.now());
  late final note = TextEditingController(text: widget.existing?.note);
  late final amount = TextEditingController(
    text: widget.existing == null
        ? ''
        : amountInput(
            widget.transfer
                ? widget.existing!.cents
                : bookBalance + widget.existing!.cents,
          ),
  );
  String? error;
  int get bookBalance => widget.book.balance(
    widget.book.account(from),
    date,
    widget.entries,
    beforeMovement: widget.existing?.id,
  );
  @override
  void dispose() {
    note.dispose();
    amount.dispose();
    super.dispose();
  }

  bool busy = false;
  Future<void> save() async {
    if (busy) return;
    final target = widget.transfer
        ? parseMoney(amount.text.trim())
        : balanceInput(amount.text);
    if (target == null || (widget.transfer && (from == to || to == null))) {
      setState(() => error = '请检查金额和账户');
      return;
    }
    final cents = widget.transfer ? target : target - bookBalance;
    if (!widget.transfer && cents == 0) {
      setState(() => error = '实际余额与账面余额一致，无需校准');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.book.saveMovement(
        id: widget.existing?.id,
        from: from,
        to: widget.transfer ? to : null,
        cents: cents,
        expectedBalance: widget.transfer ? null : bookBalance,
        date: date,
        note: note.text,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => error = e is LedgerIssue ? e.message : '资金记录保存失败，请重试');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget selector(
    String label,
    int id,
    Iterable<AssetAccount> list,
    ValueChanged<int> change,
  ) => DropdownButtonFormField<int>(
    key: ValueKey((label, id)),
    initialValue: id,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final a in list) DropdownMenuItem(value: a.id, child: Text(a.name)),
    ],
    onChanged: (v) {
      if (v != null) setState(() => change(v));
    },
  );
  @override
  Widget build(BuildContext context) {
    final transfer = widget.transfer;
    final a = widget.existing;
    final target = balanceInput(amount.text);
    return Scaffold(
      appBar: AppBar(
        title: Text(transfer ? '账户转账' : '余额校准'),
        actions: [
          if (a != null)
            IconButton(
              tooltip: '删除记录',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('删除这条资金记录？'),
                    content: const Text('账户余额和历史趋势会随之更新。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('删除'),
                      ),
                    ],
                  ),
                );
                if (yes == true && context.mounted) {
                  try {
                    await widget.book.removeMovement(a.id);
                    if (context.mounted) Navigator.pop(context);
                  } catch (_) {
                    if (mounted) setState(() => error = '删除失败，请重试');
                  }
                }
              },
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            selector(transfer ? '转出账户' : '校准账户', from, options, (v) {
              from = v;
              if (to == from) {
                to = options.where((a) => a.id != from).firstOrNull?.id;
              }
            }),
            if (transfer && to != null) ...[
              const SizedBox(height: 12),
              selector(
                '转入账户',
                to!,
                options.where((a) => a.id != from),
                (v) => to = v,
              ),
            ],
            _DateTile(
              label: '日期',
              date: date,
              onChange: (d) => setState(() => date = d),
            ),
            if (!transfer)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  '账面余额   ¥ ${money(bookBalance)}',
                  style: const TextStyle(color: muted),
                ),
              ),
            TextField(
              controller: amount,
              keyboardType: TextInputType.numberWithOptions(
                decimal: true,
                signed: !transfer,
              ),
              decoration: InputDecoration(
                labelText: transfer ? '转账金额' : '实际余额',
                prefixText: '¥ ',
                hintText: '0.00',
              ),
              onChanged: (_) => setState(() => error = null),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: '备注（选填）'),
            ),
            const SizedBox(height: 12),
            Text(
              transfer
                  ? '转账只改变两个账户的余额，总资产和收支统计保持一致。'
                  : target == null
                  ? '差额将单独记入资产调整。'
                  : '本次调整   ${target - bookBalance > 0 ? '+' : ''}¥ ${money(target - bookBalance)}',
              style: const TextStyle(color: muted),
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: busy ? null : save,
              child: Text(transfer ? '保存转账' : '保存校准'),
            ),
          ],
        ),
      ),
    );
  }
}
