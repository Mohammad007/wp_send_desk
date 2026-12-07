import 'package:csv/csv.dart';

class CsvUtils {
  const CsvUtils._();

  static List<List<dynamic>> parse(String content, {String delimiter = ','}) {
    final normalized = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    return CsvToListConverter(
      eol: '\n',
      fieldDelimiter: delimiter,
      shouldParseNumbers: false,
    ).convert(normalized);
  }

  static String encode(List<List<dynamic>> rows) {
    return const ListToCsvConverter(eol: '\n').convert(rows);
  }
}
