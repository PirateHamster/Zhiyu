import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:path_provider/path_provider.dart';

Future<void> saveMigrationFile(Uint8List bytes) async {
  final dir = await getApplicationSupportDirectory();
  final file = File(
    '${dir.path}/ledger-before-v2-${DateTime.now().microsecondsSinceEpoch}.json',
  );
  final temp = File('${file.path}.tmp');
  await temp.writeAsBytes(bytes, flush: true);
  if (!listEquals(await temp.readAsBytes(), bytes)) {
    throw StateError('升级备份校验失败');
  }
  await temp.rename(file.path);
}
