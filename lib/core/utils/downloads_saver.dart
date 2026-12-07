import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Saves exports straight into the phone's Downloads folder.
class DownloadsSaver {
  DownloadsSaver._();

  static const MethodChannel _channel = MethodChannel('wa_send_desk/downloads');

  /// `name_20261206_0215.csv`, so repeated exports never overwrite.
  static String timestampedName(String base, String ext) =>
      '${base}_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.$ext';

  /// Writes [csv] to Downloads and returns where it went, e.g.
  /// `Download/test_numbers_20261206_021500.csv`. On Android 9 and older (or
  /// any other platform) it opens the share sheet instead and returns null.
  static Future<String?> saveCsv({
    required String fileName,
    required String csv,
  }) async {
    // UTF-8 BOM so Excel shows Hindi names correctly.
    final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]);
    if (Platform.isAndroid) {
      final saved = await _channel.invokeMethod<String>('saveToDownloads', {
        'name': fileName,
        'mime': 'text/csv',
        'bytes': bytes,
      });
      if (saved != null) return saved;
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(file.path)], subject: fileName);
    return null;
  }
}
