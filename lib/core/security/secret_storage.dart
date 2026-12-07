import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction over secure key-value storage for sensitive credentials.
abstract class SecretStorage {
  Future<void> writeToken(String token);
  Future<String?> readToken();
  Future<void> deleteToken();
}

/// Production secure storage backed by Android Keystore / EncryptedSharedPreferences.
class FlutterSecretStorage implements SecretStorage {
  FlutterSecretStorage({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
          );

  static const String _tokenKey = 'meta_cloud_api_access_token';
  final FlutterSecureStorage _storage;

  @override
  Future<void> writeToken(String token) async {
    await _storage.write(key: _tokenKey, value: token.trim());
  }

  @override
  Future<String?> readToken() async {
    final value = await _storage.read(key: _tokenKey);
    if (value == null || value.trim().isEmpty) return null;
    return value.trim();
  }

  @override
  Future<void> deleteToken() async {
    await _storage.delete(key: _tokenKey);
  }
}

/// In-memory implementation for unit and widget tests.
class InMemorySecretStorage implements SecretStorage {
  String? _token;

  @override
  Future<void> writeToken(String token) async {
    _token = token.trim();
  }

  @override
  Future<String?> readToken() async {
    if (_token == null || _token!.isEmpty) return null;
    return _token;
  }

  @override
  Future<void> deleteToken() async {
    _token = null;
  }
}

/// Masks a sensitive token for safe UI display without exposing secret material.
String maskToken(String? token) {
  if (token == null || token.trim().isEmpty) return 'Not configured';
  final trimmed = token.trim();
  if (trimmed.length <= 8) return '••••••••';
  final prefix = trimmed.substring(0, 4);
  final suffix = trimmed.substring(trimmed.length - 4);
  return '$prefix••••••••$suffix';
}

/// Redacts any occurrence of [secret] from arbitrary error or log strings.
String redactSecret(String text, String? secret) {
  if (secret == null || secret.trim().isEmpty) return text;
  return text.replaceAll(secret.trim(), '[REDACTED]');
}
