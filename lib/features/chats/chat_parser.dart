import 'dart:convert';

import 'chat_models.dart';

/// Parses Android and iOS WhatsApp `.txt` chat exports locally on-device.
class WhatsAppChatParser {
  const WhatsAppChatParser._();

  // Android: "24/01/2025, 09:16 - Sender: Message" or "1/24/25, 9:16 AM - System event"
  static final RegExp _androidLine = RegExp(
    r'^(\d{1,4}[./-]\d{1,2}[./-]\d{2,4}),?\s+(\d{1,2}:\d{2}(?::\d{2})?(?:\s*[AaPp][Mm])?)\s+-\s+(.*)$',
  );

  // iOS: "[24/01/2025, 09:16:05] Sender: Message"
  static final RegExp _iosLine = RegExp(
    r'^\[(\d{1,4}[./-]\d{1,2}[./-]\d{2,4}),?\s+(\d{1,2}:\d{2}(?::\d{2})?(?:\s*[AaPp][Mm])?)\]\s+(.*)$',
  );

  static ParsedChatImport parse({
    required String fileName,
    required String content,
    DateOrderPreference dateOrder = DateOrderPreference.dayFirst,
  }) {
    final normalized = content
        .replaceAll('\uFEFF', '')
        .replaceAll('\u200E', '')
        .replaceAll('\u202F', ' ')
        .replaceAll('\u00A0', ' ')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');

    final lines = normalized.split('\n');

    // First pass: detect if numeric slash/dot dates are ambiguous across the file.
    var sawDayGt12 = false;
    var sawMonthGt12 = false;
    var sawNumericDate = false;
    var sawIsoYearFirst = false;

    for (final line in lines) {
      final match = _androidLine.firstMatch(line) ?? _iosLine.firstMatch(line);
      if (match == null) continue;
      final datePart = match.group(1)!;
      final parts = datePart.split(RegExp(r'[./-]'));
      if (parts.length != 3) continue;
      final p0 = int.tryParse(parts[0]) ?? 0;
      final p1 = int.tryParse(parts[1]) ?? 0;
      if (p0 > 1000) {
        sawIsoYearFirst = true;
      } else {
        sawNumericDate = true;
        if (p0 > 12) sawDayGt12 = true;
        if (p1 > 12) sawMonthGt12 = true;
      }
    }

    final isAmbiguous =
        sawNumericDate && !sawIsoYearFirst && !sawDayGt12 && !sawMonthGt12;
    final effectiveOrder = sawDayGt12
        ? DateOrderPreference.dayFirst
        : (sawMonthGt12 ? DateOrderPreference.monthFirst : dateOrder);

    final results = <ParsedChatMessage>[];
    final senders = <String>{};

    _PendingMessage? pending;

    void flushPending() {
      if (pending == null) return;
      final p = pending!;
      final cleanContent = p.content.trimRight();
      final hash = _computeDedupHash(
        timestampIso: p.timestamp.toIso8601String(),
        sender: p.senderName,
        content: cleanContent,
      );
      results.add(
        ParsedChatMessage(
          senderName: p.senderName,
          content: cleanContent,
          timestamp: p.timestamp,
          dedupHash: hash,
        ),
      );
      pending = null;
    }

    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      if (line.isEmpty) {
        if (pending != null) {
          pending!.content = '${pending!.content}\n';
        }
        continue;
      }

      final match = _androidLine.firstMatch(line) ?? _iosLine.firstMatch(line);
      if (match != null) {
        flushPending();
        final dateStr = match.group(1)!;
        final timeStr = match.group(2)!;
        final rest = match.group(3)!;

        final dt = _parseDateTime(dateStr, timeStr, effectiveOrder);
        if (dt == null) {
          results.add(
            ParsedChatMessage(
              senderName: 'Unsupported',
              content: line,
              timestamp: DateTime.fromMillisecondsSinceEpoch(0),
              dedupHash: _computeDedupHash(
                timestampIso: 'unsupported',
                sender: 'Unsupported',
                content: line,
              ),
              isUnsupportedLine: true,
              rawLine: line,
            ),
          );
          continue;
        }

        final colonIdx = rest.indexOf(': ');
        if (colonIdx > 0) {
          final sender = rest.substring(0, colonIdx).trim();
          final body = rest.substring(colonIdx + 2);
          senders.add(sender);
          pending = _PendingMessage(
            senderName: sender,
            content: body,
            timestamp: dt,
          );
        } else {
          // System notice (e.g. encryption banner, group event)
          results.add(
            ParsedChatMessage(
              senderName: 'System',
              content: rest.trim(),
              timestamp: dt,
              dedupHash: _computeDedupHash(
                timestampIso: dt.toIso8601String(),
                sender: 'System',
                content: rest.trim(),
              ),
              isUnsupportedLine: true,
              rawLine: line,
            ),
          );
        }
      } else if (pending != null) {
        // Multiline continuation
        pending!.content = '${pending!.content}\n$line';
      } else {
        // Unsupported leading line before any timestamped message
        results.add(
          ParsedChatMessage(
            senderName: 'Unsupported',
            content: line,
            timestamp: DateTime.fromMillisecondsSinceEpoch(0),
            dedupHash: _computeDedupHash(
              timestampIso: 'unsupported',
              sender: 'Unsupported',
              content: line,
            ),
            isUnsupportedLine: true,
            rawLine: line,
          ),
        );
      }
    }

    flushPending();

    final baseTitle = fileName
        .replaceAll(RegExp(r'\.txt$', caseSensitive: false), '')
        .replaceAll('_', ' ')
        .trim();
    final suggestedTitle = baseTitle.isEmpty
        ? (senders.isNotEmpty ? senders.first : 'Imported Chat')
        : baseTitle;

    return ParsedChatImport(
      fileName: fileName,
      messages: results,
      isDateAmbiguous: isAmbiguous,
      detectedSenders: senders.toList()..sort(),
      suggestedTitle: suggestedTitle,
    );
  }

  static DateTime? _parseDateTime(
    String dateStr,
    String timeStr,
    DateOrderPreference order,
  ) {
    final dateParts = dateStr.split(RegExp(r'[./-]'));
    if (dateParts.length != 3) return null;

    final p0 = int.tryParse(dateParts[0]);
    final p1 = int.tryParse(dateParts[1]);
    final p2 = int.tryParse(dateParts[2]);
    if (p0 == null || p1 == null || p2 == null) return null;

    late int year;
    late int month;
    late int day;

    if (p0 > 1000) {
      year = p0;
      month = p1;
      day = p2;
    } else {
      year = p2 < 100 ? 2000 + p2 : p2;
      if (order == DateOrderPreference.dayFirst) {
        day = p0;
        month = p1;
      } else {
        month = p0;
        day = p1;
      }
    }

    if (month < 1 || month > 12 || day < 1 || day > 31) return null;

    final upperTime = timeStr.trim().toUpperCase();
    final isAm = upperTime.endsWith('AM');
    final isPm = upperTime.endsWith('PM');
    final cleanTime = upperTime.replaceAll(RegExp(r'\s*[AP]M$'), '');
    final timeParts = cleanTime.split(':');
    if (timeParts.length < 2) return null;

    var hour = int.tryParse(timeParts[0]);
    final minute = int.tryParse(timeParts[1]);
    final second = timeParts.length > 2 ? (int.tryParse(timeParts[2]) ?? 0) : 0;
    if (hour == null || minute == null) return null;

    if (isAm && hour == 12) hour = 0;
    if (isPm && hour < 12) hour += 12;

    return DateTime(year, month, day, hour, minute, second);
  }

  /// Stable FNV-1a 64-bit hex digest for message deduplication across re-imports.
  static String _computeDedupHash({
    required String timestampIso,
    required String sender,
    required String content,
  }) {
    final bytes = utf8.encode('$timestampIso|$sender|$content');
    var hash = 0xcbf29ce484222325;
    const prime = 0x100000001b3;
    for (final b in bytes) {
      hash ^= b;
      hash = (hash * prime) & 0xFFFFFFFFFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }
}

class _PendingMessage {
  _PendingMessage({
    required this.senderName,
    required this.content,
    required this.timestamp,
  });

  final String senderName;
  String content;
  final DateTime timestamp;
}
