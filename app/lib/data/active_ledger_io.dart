import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<File> _marker() async =>
    File('${(await getApplicationDocumentsDirectory()).path}/active-ledger');

Future<String?> activeLedgerName() async {
  final marker = await _marker();
  return await marker.exists() ? marker.readAsString() : null;
}

Future<void> activateLedger(String name) async {
  final marker = await _marker();
  final pending = File('${marker.path}.$name.tmp');
  try {
    await pending.writeAsString(name, flush: true);
    await pending.rename(marker.path);
  } catch (_) {
    if (await pending.exists()) await pending.delete();
    rethrow;
  }
}

Future<void> discardStagingLedger(String name) async {
  final dir = await getApplicationDocumentsDirectory();
  for (final suffix in ['', '-journal', '-wal', '-shm']) {
    final file = File('${dir.path}/$name.sqlite$suffix');
    if (await file.exists()) await file.delete();
  }
}
