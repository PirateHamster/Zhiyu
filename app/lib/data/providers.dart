import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../model.dart';
import 'database.dart';
import 'ledger_repository.dart';
import 'statistics_repository.dart';

final databaseProvider = Provider<LedgerDatabase>((ref) {
  final db = LedgerDatabase.local();
  ref.onDispose(db.close);
  return db;
});
final repositoryProvider = Provider(
  (ref) => LedgerRepository(ref.watch(databaseProvider)),
);
final categoriesProvider = StreamProvider(
  (ref) => ref.watch(repositoryProvider).watchCategories(),
);
final statisticsProvider = StreamProvider.autoDispose
    .family<StatisticsReport, StatisticsRequest>(
      (ref, request) =>
          StatisticsRepository(ref.watch(databaseProvider)).watch(request),
    );
typedef EntryFilter = ({
  DateTime? start,
  DateTime? end,
  Kind? kind,
  int? categoryId,
});
final entriesProvider = StreamProvider.autoDispose
    .family<List<Entry>, EntryFilter>(
      (ref, filter) => ref
          .watch(repositoryProvider)
          .watchEntries(
            period: filter.start == null
                ? null
                : Period(filter.start!, filter.end!),
            kind: filter.kind,
            categoryId: filter.categoryId,
          ),
    );
