import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// The formats of the usage-data identity (P1 Option A, `02_…` §2), and the
/// only place a new one is made.
///
/// - **Usage data ID** (`install_id`): a lowercase UUID v4 — 122 random bits.
///   It carries no authority.
/// - **Sharing key** (`install_secret`): 32 random bytes, base64url without
///   padding (43 characters). It never leaves the critical state file except
///   in the body of a request to its own authorized endpoint.
///
/// Both come from [Random.secure] and are created **only** by
/// `UsageSharing.optIn` — never at start-up, by a producer, from a legacy
/// key, an app update or a server answer (I-2 mandate §7).
abstract interface class UsageIdentitySource {
  String newInstallId();
  String newInstallSecret();
  String newEventId();
}

/// The production source: [Random.secure].
class SecureUsageIdentitySource implements UsageIdentitySource {
  SecureUsageIdentitySource([Random? random])
    : _random = random ?? Random.secure();

  final Random _random;

  @override
  String newInstallId() => usageUuidV4(_bytes(16));

  @override
  String newInstallSecret() => usageBase64UrlNoPad(_bytes(32));

  @override
  String newEventId() => usageUuidV4(_bytes(16));

  Uint8List _bytes(int n) {
    final out = Uint8List(n);
    for (var i = 0; i < n; i++) {
      out[i] = _random.nextInt(256);
    }
    return out;
  }
}

/// A lowercase RFC 4122 version-4 UUID from 16 bytes; the version and
/// variant bits are set here.
String usageUuidV4(Uint8List bytes) {
  if (bytes.length != 16) throw ArgumentError('16 bytes');
  final b = Uint8List.fromList(bytes);
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final hex = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  const groups = [(0, 8), (8, 12), (12, 16), (16, 20), (20, 32)];
  return [for (final (from, to) in groups) hex.substring(from, to)].join('-');
}

final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// Whether [value] is a lowercase UUID v4, exactly.
bool isUsageUuidV4(Object? value) => value is String && _uuidV4.hasMatch(value);

String usageBase64UrlNoPad(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

final _secretShape = RegExp(r'^[A-Za-z0-9_-]{43}$');

/// The 32 bytes of a sharing key, or `null` if [value] is not exactly a
/// 43-character unpadded base64url encoding of 32 bytes.
Uint8List? usageSecretBytes(Object? value) {
  if (value is! String || !_secretShape.hasMatch(value)) return null;
  try {
    final bytes = base64Url.decode('$value=');
    if (bytes.length != 32) return null;
    // Canonical only: the last character may carry no stray bits.
    if (usageBase64UrlNoPad(bytes) != value) return null;
    return bytes;
  } on FormatException {
    return null;
  }
}

bool isUsageSecret(Object? value) => usageSecretBytes(value) != null;
