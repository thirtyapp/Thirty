import 'dart:convert';

import 'usage_identity.dart';
import 'usage_sha256.dart';

/// The domain separator of the erasure-only fallback code (`02_…` §2).
const usageEraseCodeDomain = 'thirty-usage-erase-v1';

/// The erasure-only fallback code for a sharing key:
/// `base64url(SHA-256("thirty-usage-erase-v1" ‖ secret))`, unpadded — 43
/// characters.
///
/// `secret` here is the key's **32 raw bytes** (the decoded base64url), as
/// the server hashes them (`03_…` §5.3: `convert_to('thirty-usage-erase-v1',
/// 'UTF8') || p_secret`, where `p_secret` is the decoded `bytea`).
///
/// The code authorizes erasure only, through the controller's verified
/// fallback. It is never a request credential: no request this core builds
/// carries it, and it is computed only when asked, never stored. The key
/// itself can't be recovered from it.
///
/// Returns `null` for anything that isn't a valid sharing key.
String? usageEraseCode(String installSecret) {
  final secret = usageSecretBytes(installSecret);
  if (secret == null) return null;
  final digest = usageSha256([...utf8.encode(usageEraseCodeDomain), ...secret]);
  return usageBase64UrlNoPad(digest);
}
