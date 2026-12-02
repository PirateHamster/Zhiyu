import 'package:drift/wasm.dart';
import 'package:web/web.dart' as web;

const _key = 'personal_ledger.active';
Future<String?> activeLedgerName() async =>
    web.window.localStorage.getItem(_key);
Future<void> activateLedger(String name) async =>
    web.window.localStorage.setItem(_key, name);

Future<void> discardStagingLedger(String name) async {
  final storage = await WasmDatabase.probe(
    sqlite3Uri: Uri.parse('sqlite3.wasm'),
    driftWorkerUri: Uri.parse('drift_worker.js'),
    databaseName: name,
  );
  for (final db in storage.existingDatabases.where((db) => db.$2 == name)) {
    await storage.deleteDatabase(db);
  }
}
