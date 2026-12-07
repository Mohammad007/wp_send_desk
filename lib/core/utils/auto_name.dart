/// Gives rows without a name a placeholder: Test-01, Test-02, ...
///
/// Numbering continues after the highest Test-NN already in use, so a name
/// is never handed out twice.
class AutoNamer {
  AutoNamer([Iterable<String> existingNames = const []]) {
    for (final name in existingNames) {
      final m = _pattern.firstMatch(name.trim());
      if (m == null) continue;
      final n = int.parse(m.group(1)!);
      if (n > _last) _last = n;
    }
  }

  static final RegExp _pattern = RegExp(r'^test-(\d+)$', caseSensitive: false);

  int _last = 0;

  String next() {
    _last++;
    return 'Test-${_last.toString().padLeft(2, '0')}';
  }

  /// [name] when it has text, otherwise the next placeholder.
  String orNext(String name) => name.trim().isEmpty ? next() : name.trim();
}
