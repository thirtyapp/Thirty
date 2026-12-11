import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../config/telemetry_config.dart';

/// The usage-data transport (`10_…` §1 I-2: `dart:io` `HttpClient`, no new
/// package): one `POST` of a JSON body to one route of one authorized
/// endpoint.
///
/// - **Redirects are refused.** A credentialed request never follows one; a
///   `3xx` answer is reported as [UsageHttpOutcome.redirectRejected] and its
///   target is never contacted (H1-4).
/// - **Bounded:** a request body over [usageMaxRequestBytes] is never sent;
///   an answer over the route's limit is abandoned unread.
/// - **Launch re-check:** `stillAuthorized` is called synchronously right
///   before the body is written; if it says no, the request is aborted and
///   nothing is sent (H1-2).
/// - **Nothing is logged:** no body, key, usage data ID, code, header or
///   address.

/// The function's request cap (`03_…` §6.1 step 2).
const usageMaxRequestBytes = 16384;

/// The largest answer read: an access page of 1,000 rows, with margin.
const usageMaxAccessResponseBytes = 4 * 1024 * 1024;

/// The largest answer read on the other routes.
const usageMaxSmallResponseBytes = 64 * 1024;

/// The longest `Retry-After` honoured.
const usageMaxRetryAfter = Duration(hours: 24);

enum UsageHttpOutcome {
  /// The server answered with a non-redirect status.
  response,

  /// The request could not be completed: no connection, a socket or TLS
  /// error, or a timeout. It may or may not have reached the server.
  networkError,

  /// A `3xx` answer: refused, never followed.
  redirectRejected,

  /// The answer was too large to read.
  responseTooLarge,

  /// Never sent: the body was too large.
  requestTooLarge,

  /// Never sent: no longer authorized at the moment of sending.
  cancelled,
}

final class UsageHttpResult {
  const UsageHttpResult(
    this.outcome, {
    this.status,
    this.json,
    this.retryAfter,
  });

  final UsageHttpOutcome outcome;
  final int? status;

  /// The answer, if it was a JSON object.
  final Map<String, Object?>? json;

  /// The server's `Retry-After`, clamped to [usageMaxRetryAfter].
  final Duration? retryAfter;

  bool get isResponse => outcome == UsageHttpOutcome.response;
}

abstract interface class UsageTransport {
  Future<UsageHttpResult> post(
    UsageEndpoint endpoint,
    UsageRoute route,
    Map<String, Object?> body, {
    required bool Function() stillAuthorized,
  });
}

/// Parses a `Retry-After` of delta-seconds; anything else is ignored.
Duration? parseUsageRetryAfter(String? raw) {
  if (raw == null) return null;
  final seconds = int.tryParse(raw.trim());
  if (seconds == null || seconds < 0) return null;
  final d = Duration(seconds: seconds);
  return d > usageMaxRetryAfter ? usageMaxRetryAfter : d;
}

class HttpClientUsageTransport implements UsageTransport {
  HttpClientUsageTransport({
    this.connectionTimeout = const Duration(seconds: 15),
    this.requestTimeout = const Duration(seconds: 30),
  });

  final Duration connectionTimeout;
  final Duration requestTimeout;

  @override
  Future<UsageHttpResult> post(
    UsageEndpoint endpoint,
    UsageRoute route,
    Map<String, Object?> body, {
    required bool Function() stillAuthorized,
  }) => postToUri(
    endpoint.routeUri(route),
    route,
    body,
    stillAuthorized: stillAuthorized,
  );

  /// [post]'s request logic for an explicit [uri]. The core only ever
  /// reaches it through [post], with an authorized endpoint; tests use it
  /// against a loopback server.
  @visibleForTesting
  Future<UsageHttpResult> postToUri(
    Uri uri,
    UsageRoute route,
    Map<String, Object?> body, {
    required bool Function() stillAuthorized,
  }) async {
    final bytes = utf8.encode(jsonEncode(body));
    if (bytes.length > usageMaxRequestBytes) {
      return const UsageHttpResult(UsageHttpOutcome.requestTooLarge);
    }
    final limit = route == UsageRoute.access
        ? usageMaxAccessResponseBytes
        : usageMaxSmallResponseBytes;
    final client = HttpClient()
      ..connectionTimeout = connectionTimeout
      ..userAgent = null
      ..maxConnectionsPerHost = 1;
    try {
      return await _post(
        client,
        uri,
        bytes,
        limit,
        stillAuthorized,
      ).timeout(requestTimeout);
    } on TimeoutException {
      return const UsageHttpResult(UsageHttpOutcome.networkError);
    } catch (_) {
      return const UsageHttpResult(UsageHttpOutcome.networkError);
    } finally {
      client.close(force: true);
    }
  }

  Future<UsageHttpResult> _post(
    HttpClient client,
    Uri uri,
    List<int> bytes,
    int limit,
    bool Function() stillAuthorized,
  ) async {
    final request = await client.postUrl(uri);
    request
      ..followRedirects = false
      ..maxRedirects = 0
      ..persistentConnection = false;
    request.headers
      ..contentType = ContentType.json
      ..contentLength = bytes.length;
    // The authoritative launch decision is re-checked here, synchronously,
    // with no await between it and the body being handed to the socket.
    if (!stillAuthorized()) {
      request.abort();
      return const UsageHttpResult(UsageHttpOutcome.cancelled);
    }
    request.add(bytes);
    final response = await request.close();
    final status = response.statusCode;
    if (status >= 300 && status < 400) {
      unawaited(response.drain<void>().catchError((_) {}));
      return UsageHttpResult(UsageHttpOutcome.redirectRejected, status: status);
    }
    final retryAfter = parseUsageRetryAfter(
      response.headers.value(HttpHeaders.retryAfterHeader),
    );
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in response) {
      buffer.add(chunk);
      if (buffer.length > limit) {
        return UsageHttpResult(
          UsageHttpOutcome.responseTooLarge,
          status: status,
        );
      }
    }
    Map<String, Object?>? json;
    try {
      final decoded = jsonDecode(utf8.decode(buffer.takeBytes()));
      if (decoded is Map<String, Object?>) json = decoded;
    } catch (_) {
      json = null;
    }
    return UsageHttpResult(
      UsageHttpOutcome.response,
      status: status,
      json: json,
      retryAfter: retryAfter,
    );
  }
}
