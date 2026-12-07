import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class BackupService {
  static Future<void> export() async {
    final docs = await getApplicationDocumentsDirectory();
    final dbFile = File(p.join(docs.path, 'bangles.db'));
    final zipPath = p.join(docs.path, 'backup.zip');
    final encoder = ZipFileEncoder();
    encoder.create(zipPath);
    if (await dbFile.exists()) encoder.addFile(dbFile);
    encoder.close();
    await Share.shareXFiles([XFile(zipPath)]);
  }
}