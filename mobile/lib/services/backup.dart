import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Passphrase-encrypted backup file.
///
/// Format (UTF-8 JSON, so the web app can read it later with WebCrypto):
/// `{"skyband":"encrypted-backup","v":1,"kdf":"PBKDF2-HMAC-SHA256","iter":N,"salt":b64,
///   "cipher":"AES-256-GCM","nonce":b64,"ct":b64(ciphertext ‖ 16-byte tag)}`
/// The header string `skyband-backup-v1` is bound in as associated data.
class BackupCodec {
  const BackupCodec({this.iterations = defaultIterations});

  static const defaultIterations = 310000;
  static const minPassphrase = 8;
  static const _aad = 'skyband-backup-v1';
  static const _magic = 'encrypted-backup';

  final int iterations;

  static final _aes = AesGcm.with256bits();

  static Future<SecretKey> _derive(String passphrase, List<int> salt, int iterations) async {
    // Runs off the UI thread: a few hundred thousand HMAC rounds take a second or two on a phone.
    final bytes = await Isolate.run(() async {
      final kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
      final k = await kdf.deriveKeyFromPassword(password: passphrase, nonce: salt);
      return k.extractBytes();
    });
    return SecretKey(bytes);
  }

  Future<Uint8List> encrypt(Map<String, Object?> payload, String passphrase) async {
    if (passphrase.length < minPassphrase) throw const BackupException('Use a passphrase of at least 8 characters');
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final key = await _derive(passphrase, salt, iterations);
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: key,
      nonce: _aes.newNonce(),
      aad: utf8.encode(_aad),
    );
    final file = {
      'skyband': _magic,
      'v': 1,
      'kdf': 'PBKDF2-HMAC-SHA256',
      'iter': iterations,
      'salt': base64Encode(salt),
      'cipher': 'AES-256-GCM',
      'nonce': base64Encode(box.nonce),
      'ct': base64Encode([...box.cipherText, ...box.mac.bytes]),
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(file)));
  }

  /// Throws [BackupException] for a file that isn't a skyband backup, a wrong passphrase or a damaged file.
  Future<Map<String, Object?>> decrypt(Uint8List bytes, String passphrase) async {
    Map<String, Object?> f;
    try {
      final raw = jsonDecode(utf8.decode(bytes));
      if (raw is! Map<String, Object?>) throw const FormatException();
      f = raw;
    } catch (_) {
      throw const BackupException('That file isn’t a skyband backup');
    }
    if (f['skyband'] != _magic) throw const BackupException('That file isn’t a skyband backup');
    if (f['v'] != 1 || f['kdf'] != 'PBKDF2-HMAC-SHA256' || f['cipher'] != 'AES-256-GCM') {
      throw const BackupException('This backup was made by a newer skyband. Update the app first.');
    }
    final iter = f['iter'];
    if (iter is! int || iter < 1000 || iter > 5000000) throw const BackupException('That backup file is damaged');
    late List<int> salt, nonce, ct;
    try {
      salt = base64Decode(f['salt']! as String);
      nonce = base64Decode(f['nonce']! as String);
      ct = base64Decode(f['ct']! as String);
    } catch (_) {
      throw const BackupException('That backup file is damaged');
    }
    if (ct.length < 16 || nonce.length != 12) throw const BackupException('That backup file is damaged');
    final key = await _derive(passphrase, salt, iter);
    List<int> clear;
    try {
      clear = await _aes.decrypt(
        SecretBox(ct.sublist(0, ct.length - 16), nonce: nonce, mac: Mac(ct.sublist(ct.length - 16))),
        secretKey: key,
        aad: utf8.encode(_aad),
      );
    } on SecretBoxAuthenticationError {
      throw const BackupException('Wrong passphrase, or the file was changed');
    }
    final payload = jsonDecode(utf8.decode(clear));
    if (payload is! Map<String, Object?>) throw const BackupException('That backup file is damaged');
    return payload;
  }
}
