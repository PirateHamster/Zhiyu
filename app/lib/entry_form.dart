import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'data/ledger_repository.dart';

class EditResult {
  const EditResult(this.entry, {this.deleted = false});
  final Entry entry;
  final bool deleted;
}

class EntryForm extends StatefulWidget {
  const EntryForm({
    super.key,
    this.entry,
    required this.last,
    required this.categories,
    required this.repository,
    this.accounts = const {},
    this.initialAccount,
    this.saveWithAccount,
  });
  final Entry? entry;
  final Map<Kind, int> last;
  final List<Category> categories;
  final LedgerRepository repository;
  final Map<int, String> accounts;
  final int? initialAccount;
  final Future<void> Function(Entry, int)? saveWithAccount;
  @override
  State<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<EntryForm> {
  late Kind kind;
  Category? category;
  late DateTime date;
  late final TextEditingController amount, note;
  String? error;
  bool busy = false;
  late int? accountId = widget.initialAccount;
  List<Category> choices(Kind kind) => widget.categories
      .where(
        (c) => c.kind == kind && (!c.archived || c == widget.entry?.category),
      )
      .toList();
  Category? preferred(Kind kind) {
    final active = choices(kind).where((c) => !c.archived);
    return active.where((c) => c.id == widget.last[kind]).firstOrNull ??
        active.firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    kind = e?.kind ?? Kind.expense;
    category = e?.category ?? preferred(kind);
    date = e?.date ?? dayOf(DateTime.now());
    amount = TextEditingController(
      text: e == null ? '' : money(e.cents).replaceAll(',', ''),
    );
    note = TextEditingController(text: e?.note ?? '');
  }

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    final cents = parseMoney(amount.text.trim());
    if (cents == null) {
      setState(() => error = '请输入大于零的金额，最多两位小数（整数最多九位）');
      return;
    }
    final c = category;
    if (c == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先在设置中启用或新增分类')));
      return;
    }
    final entry = Entry(
      widget.entry?.id ?? 0,
      kind,
      c,
      cents,
      date,
      note.text.trim(),
      updatedAt: widget.entry?.updatedAt ?? 0,
    );
    await commit(EditResult(entry));
  }

  Future<void> commit(EditResult result) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (result.deleted) {
        await widget.repository.deleteEntry(result.entry);
      } else if (widget.saveWithAccount != null && accountId != null) {
        await widget.saveWithAccount!(result.entry, accountId!);
      } else {
        await widget.repository.saveEntry(result.entry);
      }
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is LedgerIssue ? e.message : '写入失败，请重试')),
      );
    }
  }

  Future<void> remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这笔账单？'),
        content: Text(
          '${widget.entry!.category.name} · ¥ ${money(widget.entry!.cents)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('保留'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await commit(EditResult(widget.entry!, deleted: true));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.entry == null ? '记一笔' : '编辑账单'),
        actions: [
          if (widget.entry != null)
            IconButton(
              tooltip: '删除账单',
              onPressed: busy ? null : remove,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          children: [
            SegmentedButton<Kind>(
              segments: [
                for (final k in Kind.values)
                  ButtonSegment(value: k, label: Text(k.label)),
              ],
              selected: {kind},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() {
                kind = v.first;
                category = preferred(kind);
              }),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: amount,
              autofocus: widget.entry == null,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: const TextStyle(
                fontSize: 36,
                color: pine,
                fontWeight: FontWeight.w600,
              ),
              onChanged: (_) {
                if (error != null) setState(() => error = null);
              },
              decoration: InputDecoration(
                labelText: '金额',
                prefixText: '¥ ',
                hintText: '0.00',
                errorText: error,
                errorMaxLines: 2,
              ),
            ),
            const SizedBox(height: 20),
            const Text('分类', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, box) => Wrap(
                spacing: 4,
                runSpacing: 6,
                children: [
                  if (choices(kind).isEmpty) const Text('暂无可用分类，可在设置中新增或启用。'),
                  for (final c in choices(kind))
                    SizedBox(
                      width: (box.maxWidth - 12) / 4,
                      child: Semantics(
                        selected: category == c,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            backgroundColor: category == c
                                ? pine
                                : Colors.white,
                            foregroundColor: category == c ? Colors.white : ink,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () => setState(() => category = c),
                          child: Column(
                            children: [
                              Icon(c.icon, size: 20),
                              Text(c.archived ? '${c.name}（已停用）' : c.name),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (widget.accounts.length > 1)
              DropdownButtonFormField<int>(
                initialValue: accountId,
                decoration: const InputDecoration(labelText: '账户'),
                items: [
                  for (final a in widget.accounts.entries)
                    DropdownMenuItem(value: a.key, child: Text(a.value)),
                ],
                onChanged: (id) => setState(() => accountId = id),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today_outlined),
              title: const Text('日期'),
              trailing: Text('${date.year}年${shortDate(date)}'),
              onTap: () async {
                final choice = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: DateTime(1900),
                  lastDate: DateTime(2200),
                );
                if (choice != null && mounted) setState(() => date = choice);
              },
            ),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: '备注（选填）'),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: FilledButton(
            onPressed: busy || category == null ? null : save,
            child: Text(busy ? '正在处理…' : '保存账单'),
          ),
        ),
      ),
    ),
  );
}
