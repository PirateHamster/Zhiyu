import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'model.dart';
import 'data/providers.dart';
import 'data/ledger_repository.dart';

class CategoryPage extends ConsumerStatefulWidget {
  const CategoryPage({super.key});
  @override
  ConsumerState<CategoryPage> createState() => _CategoryPageState();
}

enum _Action { edit, up, down, archive, activate }

class _CategoryPageState extends ConsumerState<CategoryPage> {
  Kind kind = Kind.expense;
  bool busy = false;
  Future<void> edit([Category? category]) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => _CategoryEditor(kind: kind, category: category),
    ),
  );
  Future<void> act(Category category, _Action action) async {
    if (busy) return;
    if (action == _Action.edit) {
      await edit(category);
      return;
    }
    setState(() => busy = true);
    final repo = ref.read(repositoryProvider);
    try {
      if (action == _Action.up || action == _Action.down) {
        await repo.moveCategory(category, action == _Action.up ? -1 : 1);
      } else {
        await repo.setArchived(category.id, action == _Action.archive);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('分类更新失败，请重试')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('分类管理')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: edit,
      icon: const Icon(Icons.add),
      label: const Text('新增分类'),
    ),
    body: SafeArea(
      child: ref
          .watch(categoriesProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(
              child: TextButton(
                onPressed: () => ref.invalidate(categoriesProvider),
                child: const Text('读取失败，重试'),
              ),
            ),
            data: (all) {
              final selected = all.where((c) => c.kind == kind);
              final active = selected.where((c) => !c.archived).toList();
              final archived = selected.where((c) => c.archived);
              Widget row(Category c) => ListTile(
                key: ValueKey(c.id),
                contentPadding: EdgeInsets.zero,
                leading: Icon(c.icon, color: c.color),
                title: Text(c.name),
                onTap: () => edit(c),
                trailing: PopupMenuButton<_Action>(
                  tooltip: '${c.name}操作',
                  enabled: !busy,
                  onSelected: (a) => act(c, a),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: _Action.edit, child: Text('编辑')),
                    if (!c.archived) ...[
                      PopupMenuItem(
                        value: _Action.up,
                        enabled: c != active.first,
                        child: const Text('上移'),
                      ),
                      PopupMenuItem(
                        value: _Action.down,
                        enabled: c != active.last,
                        child: const Text('下移'),
                      ),
                      const PopupMenuItem(
                        value: _Action.archive,
                        child: Text('停用'),
                      ),
                    ] else
                      const PopupMenuItem(
                        value: _Action.activate,
                        child: Text('重新启用'),
                      ),
                  ],
                ),
              );
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 88),
                children: [
                  SegmentedButton<Kind>(
                    selected: {kind},
                    showSelectedIcon: false,
                    segments: [
                      for (final k in Kind.values)
                        ButtonSegment(value: k, label: Text(k.label)),
                    ],
                    onSelectionChanged: (s) => setState(() => kind = s.first),
                  ),
                  const SizedBox(height: 12),
                  if (active.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text('暂无可用分类，可新增或重新启用。'),
                    ),
                  ...active.map(row),
                  if (archived.isNotEmpty) ...[
                    const Divider(),
                    const Text('已停用', style: TextStyle(color: muted)),
                    ...archived.map(row),
                  ],
                ],
              );
            },
          ),
    ),
  );
}

class _CategoryEditor extends ConsumerStatefulWidget {
  const _CategoryEditor({required this.kind, this.category});
  final Kind kind;
  final Category? category;
  @override
  ConsumerState<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends ConsumerState<_CategoryEditor> {
  late final name = TextEditingController(text: widget.category?.name ?? '');
  late LedgerIcon glyph = widget.category?.glyph ?? LedgerIcon.other;
  late Color color = widget.category?.color ?? pine;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(repositoryProvider)
          .saveCategory(
            id: widget.category?.id,
            kind: widget.kind,
            name: name.text,
            glyph: glyph,
            color: color,
          );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is LedgerIssue ? e.message : '保存失败，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = {
      pine,
      leaf,
      ...defaultCategories.values.expand((list) => list).map((c) => c.color),
    };
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            '${widget.category == null ? '新增' : '编辑'}${widget.kind.label}分类',
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                controller: name,
                autofocus: widget.category == null,
                decoration: InputDecoration(
                  labelText: '分类名称',
                  errorText: error,
                ),
              ),
              const SizedBox(height: 20),
              const Text('图标'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final g in LedgerIcon.values)
                    IconButton(
                      isSelected: g == glyph,
                      tooltip: defaultCategories.values
                          .expand((v) => v)
                          .firstWhere((c) => c.glyph == g)
                          .name,
                      style: IconButton.styleFrom(
                        backgroundColor: g == glyph ? pine : Colors.white,
                        foregroundColor: g == glyph ? Colors.white : ink,
                      ),
                      onPressed: () => setState(() => glyph = g),
                      icon: Icon(g.icon),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              const Text('颜色'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 2,
                children: [
                  for (final (i, tint) in palette.indexed)
                    IconButton(
                      tooltip: '颜色 ${i + 1}',
                      isSelected: color == tint,
                      onPressed: () => setState(() => color = tint),
                      icon: CircleAvatar(
                        radius: 14,
                        backgroundColor: tint,
                        child: color == tint
                            ? const Icon(
                                Icons.check,
                                size: 18,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: busy ? null : save,
                child: const Text('保存分类'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
