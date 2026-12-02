import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/providers.dart';
import 'category_page.dart';
import 'common.dart';
import 'entry_form.dart';
import 'model.dart';
import 'statistics.dart';
import 'transfer_actions.dart';
import 'assets/asset_book.dart';
import 'assets/asset_page.dart';
import 'assets/asset_forms.dart';

void main() => runApp(const ProviderScope(child: LedgerApp()));

class LedgerApp extends StatelessWidget {
  const LedgerApp({super.key, this.home = const _OpenLedger()});
  final Widget home;
  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: pine)
        .copyWith(primary: pine, surface: paper, onSurface: ink);
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('zh', 'CN')],
      locale: const Locale('zh', 'CN'),
      theme: base.copyWith(
        scaffoldBackgroundColor: paper,
        textTheme: base.textTheme
            .apply(bodyColor: ink, displayColor: ink)
            .copyWith(
              bodyMedium: base.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        appBarTheme: const AppBarTheme(
          backgroundColor: paper,
          surfaceTintColor: Colors.transparent,
          foregroundColor: ink,
          centerTitle: false,
          titleSpacing: 20,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
        ),
      ),
      home: home,
    );
  }
}

final _bookProvider = FutureProvider<AssetBook>(retry: (_, _) => null, (
  ref,
) async {
  final book = AssetBook(ref.watch(databaseProvider));
  await book.reload();
  ref.onDispose(book.dispose);
  return book;
});

class _OpenLedger extends ConsumerWidget {
  const _OpenLedger();
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(_bookProvider)
      .when(
        loading: () =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (_, _) => const LedgerOpenError(),
        data: (book) => LedgerHome(assets: book),
      );
}

class LedgerHome extends ConsumerStatefulWidget {
  const LedgerHome({super.key, required this.assets});
  final AssetBook assets;
  @override
  ConsumerState<LedgerHome> createState() => _LedgerHomeState();
}

class _LedgerHomeState extends ConsumerState<LedgerHome> {
  bool opening = false;
  DateTime month = monthOf(DateTime.now());
  late String tab = widget.assets.demo ? '资产' : '账单';
  Kind? filterKind;
  Category? filterCategory;
  Future<void> edit([Entry? existing]) async {
    if (opening) return;
    opening = true;
    try {
      final repo = ref.read(repositoryProvider);
      final choices = await ref.read(categoriesProvider.future);
      final last = await repo.lastCategories();
      final assets = widget.assets;
      final selectedAccount = assets.preferred(existing);
      if (!mounted) return;
      final result = await Navigator.push<EditResult>(
        context,
        MaterialPageRoute(
          builder: (_) => EntryForm(
            entry: existing,
            last: last,
            categories: choices,
            repository: repo,
            accounts: {
              for (final a in assets.accounts)
                if (!a.archived || a.id == selectedAccount) a.id: a.name,
            },
            initialAccount: selectedAccount,
            saveWithAccount: (e, id) => assets.saveEntry(repo, e, id),
          ),
        ),
      );
      if (result == null || !mounted) return;
      if (existing == null) {
        setState(() {
          month = monthOf(result.entry.date);
          filterKind = null;
          filterCategory = null;
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.deleted ? '账单已删除' : '账单已保存'),
          duration: const Duration(seconds: 1),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('账本读取失败，请重试')));
      }
    } finally {
      opening = false;
    }
  }

  void detail(String title, Period period, Kind kind, Category? category) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text('$title明细')),
          body: Consumer(
            builder: (context, ref, _) {
              final provider = entriesProvider((
                start: period.start,
                end: period.end,
                kind: kind,
                categoryId: category?.id,
              ));
              return ref
                  .watch(provider)
                  .when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => TextButton(
                      onPressed: () => ref.invalidate(provider),
                      child: const Text('读取失败，重试'),
                    ),
                    data: (rows) => ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        Text(periodLabel(period)),
                        const SizedBox(height: 8),
                        Text(
                          '${rows.length} 笔 · ${kind.label} ¥ ${money(sumKind(rows, kind))}',
                        ),
                        EntryList(rows, onEntry: edit),
                      ],
                    ),
                  );
            },
          ),
        ),
      ),
    );
  }

  Future<void> filters() async {
    final categories = ref.read(categoriesProvider).value;
    if (categories == null) return;
    var kind = filterKind;
    var cat = filterCategory;
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (outer) => StatefulBuilder(
        builder: (context, update) {
          final options = categories.where(
            (c) => kind == null || c.kind == kind,
          );
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('筛选账单', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final k in [null, ...Kind.values])
                      ChoiceChip(
                        label: Text(k?.label ?? '全部类型'),
                        selected: kind == k,
                        onSelected: (_) => update(() {
                          kind = k;
                          cat = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('全部分类'),
                      selected: cat == null,
                      onSelected: (_) => update(() => cat = null),
                    ),
                    for (final c in options)
                      ChoiceChip(
                        label: Text(
                          kind == null &&
                                  categories.any(
                                    (other) =>
                                        other.kind != c.kind &&
                                        other.name == c.name,
                                  )
                              ? '${c.name}（${c.kind.label}）'
                              : c.name,
                        ),
                        selected: cat == c,
                        onSelected: (_) => update(() => cat = c),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(outer, true),
                    child: const Text('应用筛选'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (accepted == true && mounted) {
      setState(() {
        filterKind = kind;
        filterCategory = cat;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final categoryList = ref.watch(categoriesProvider);
    final periodFilter = entriesProvider((
      start: month,
      end: monthOf(month, 1),
      kind: null,
      categoryId: null,
    ));
    return Scaffold(
      appBar: tab != '账单'
          ? null
          : AppBar(
              excludeHeaderSemantics: true,
              title: TextButton.icon(
                onPressed: () async {
                  final result = await pickMonth(context, month);
                  if (result != null && mounted) {
                    setState(() => month = result);
                  }
                },
                icon: const Icon(Icons.calendar_month_outlined, size: 18),
                label: Text('${monthName(month)}  ▾'),
              ),
            ),
      body: SafeArea(
        bottom: false,
        child: tab == '资产'
            ? AssetPage(widget.assets, editEntry: edit)
            : tab == '设置'
            ? SettingsPage(
                assets: widget.assets,
                onInitialized: () => setState(() => tab = '资产'),
              )
            : tab == '统计'
            ? Statistics(
                month: month,
                onMonth: (m) => setState(() => month = m),
                openDetail: detail,
              )
            : ref
                  .watch(periodFilter)
                  .when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => Center(
                      child: TextButton(
                        onPressed: () {
                          ref.invalidate(databaseProvider);
                        },
                        child: const Text('无法打开本地账本，重试'),
                      ),
                    ),
                    data: (rows) {
                      final monthly = rows;
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
                        children: [
                          Overview(
                            label: '本月支出',
                            income: sumKind(monthly, Kind.income),
                            expense: sumKind(monthly, Kind.expense),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '收支明细',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: categoryList.hasValue
                                    ? filters
                                    : null,
                                icon: const Icon(Icons.filter_list, size: 17),
                                label: Text(
                                  categoryList.value
                                          ?.where((c) => c == filterCategory)
                                          .firstOrNull
                                          ?.name ??
                                      filterKind?.label ??
                                      '筛选',
                                ),
                              ),
                            ],
                          ),
                          EntryList(
                            monthly
                                .where(
                                  (e) =>
                                      (filterKind == null ||
                                          e.kind == filterKind) &&
                                      (filterCategory == null ||
                                          e.category == filterCategory),
                                )
                                .toList(),
                            onEntry: edit,
                            onAdd: edit,
                          ),
                        ],
                      );
                    },
                  ),
      ),
      bottomNavigationBar: Material(
        color: Colors.white,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _NavItem(
                  '账单',
                  Icons.receipt_long_outlined,
                  tab == '账单',
                  () => setState(() => tab = '账单'),
                ),
                _NavItem(
                  '统计',
                  Icons.bar_chart_outlined,
                  tab == '统计',
                  () => setState(() => tab = '统计'),
                ),
                IconButton.filled(
                  tooltip: '记一笔',
                  onPressed: edit,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(56, 48),
                    backgroundColor: pine,
                  ),
                  icon: const Icon(Icons.add, size: 28),
                ),
                ...[
                  _NavItem(
                    '资产',
                    Icons.account_balance_wallet_outlined,
                    tab == '资产',
                    () => setState(() => tab = '资产'),
                  ),
                  _NavItem(
                    '设置',
                    Icons.tune_rounded,
                    tab == '设置',
                    () => setState(() => tab = '设置'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem(this.label, this.icon, this.active, this.action);
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback action;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: active,
    child: TextButton(
      onPressed: action,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: active ? pine : muted),
          Text(
            label,
            style: TextStyle(
              color: active ? pine : muted,
              fontWeight: active ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    ),
  );
}

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key, required this.assets, this.onInitialized});
  final AssetBook assets;
  final VoidCallback? onInitialized;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = !assets.demo
        ? null
        : ref.watch(entriesProvider(allAssetEntries)).value;
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('分类管理'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const CategoryPage()),
            ),
          ),
          const Divider(),
          if (!assets.demo)
            TransferActions(onRestored: assets.reload)
          else
            ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: const Text('体验首次资产初始化'),
              subtitle: const Text('用当前或历史余额重新建立示例账本的资产基准'),
              onTap: entries == null
                  ? null
                  : () async {
                      final saved = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              AccountForm(assets, initializeWith: entries),
                        ),
                      );
                      if (saved == true && context.mounted) {
                        onInitialized?.call();
                      }
                    },
            ),
          const Divider(),
          ListTile(
            leading: Image.asset(
              'assets/branding/zhiyu.png',
              width: 36,
              height: 36,
            ),
            title: const Text(appName),
            subtitle: Text(
              !assets.demo
                  ? '版本 $appVersion · 账单保存在本机。卸载应用可能丢失数据。'
                  : '示例账本 · 刷新后重置',
            ),
          ),
        ],
      ),
    );
  }
}
