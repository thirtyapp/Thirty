import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_transport.dart';
import 'package:thirty/core/config/telemetry_config.dart';

/// The transport's request logic against a **loopback** server on this
/// machine (no external connection): redirects refused and never followed
/// (H1-4), the launch re-check (H1-2), size bounds, `Retry-After`.
void main() {
  late HttpServer server;
  late HttpServer elsewhere;
  final received = <String>[];
  final elsewhereHits = <String>[];
  late Future<void> Function(HttpRequest) handle;

  setUp(() async {
    received.clear();
    elsewhereHits.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    elsewhere = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      received.add('${r.method} ${r.uri.path} ${await utf8.decodeStream(r)}');
      await handle(r);
    });
    elsewhere.listen((r) async {
      elsewhereHits.add(await utf8.decodeStream(r));
      r.response.statusCode = 200;
      await r.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await elsewhere.close(force: true);
  });

  Uri uri(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');
  final transport = HttpClientUsageTransport();

  test('a JSON answer is returned with its status and Retry-After', () async {
    handle = (r) async {
      r.response
        ..statusCode = 503
        ..headers.set('Retry-After', '21600')
        ..headers.contentType = ContentType.json
        ..write('{"status":"ingest_paused"}');
      await r.response.close();
    };
    final res = await transport.postToUri(
      uri('/usage/events'),
      UsageRoute.events,
      {'a': 1},
      stillAuthorized: () => true,
    );
    expect(res.outcome, UsageHttpOutcome.response);
    expect(res.status, 503);
    expect(res.json, {'status': 'ingest_paused'});
    expect(res.retryAfter, const Duration(hours: 6));
    expect(received.single, 'POST /usage/events {"a":1}');
  });

  test('H1-4: a redirect is refused and its target never contacted — the '
      'credentials go nowhere else', () async {
    for (final status in [301, 302, 303, 307, 308]) {
      handle = (r) async {
        r.response
          ..statusCode = status
          ..headers.set('Location', 'http://127.0.0.1:${elsewhere.port}/x');
        await r.response.close();
      };
      final res = await transport.postToUri(
        uri('/usage/erase'),
        UsageRoute.erase,
        {'install_secret': 'synthetic'},
        stillAuthorized: () => true,
      );
      expect(res.outcome, UsageHttpOutcome.redirectRejected, reason: '$status');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(elsewhereHits, isEmpty);
  });

  test('H1-2: not authorized at the moment of sending — aborted, no body '
      'reaches the server', () async {
    handle = (r) async {
      r.response.statusCode = 200;
      await r.response.close();
    };
    final res = await transport.postToUri(
      uri('/usage/events'),
      UsageRoute.events,
      {'install_secret': 'synthetic'},
      stillAuthorized: () => false,
    );
    expect(res.outcome, UsageHttpOutcome.cancelled);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(received.where((r) => r.contains('synthetic')), isEmpty);
  });

  test('bounds: an oversized body is never sent; an oversized answer is '
      'abandoned', () async {
    handle = (r) async {
      r.response
        ..statusCode = 200
        ..write('x' * (usageMaxSmallResponseBytes + 10));
      await r.response.close();
    };
    final tooBig = await transport.postToUri(
      uri('/usage/events'),
      UsageRoute.events,
      {'pad': 'y' * usageMaxRequestBytes},
      stillAuthorized: () => true,
    );
    expect(tooBig.outcome, UsageHttpOutcome.requestTooLarge);
    expect(received, isEmpty);
    final big = await transport.postToUri(
      uri('/usage/register'),
      UsageRoute.register,
      {},
      stillAuthorized: () => true,
    );
    expect(big.outcome, UsageHttpOutcome.responseTooLarge);
  });

  test('a non-JSON answer has no json; a refused connection is a network '
      'error', () async {
    handle = (r) async {
      r.response
        ..statusCode = 200
        ..write('<html>');
      await r.response.close();
    };
    final html = await transport.postToUri(
      uri('/usage/erase'),
      UsageRoute.erase,
      {},
      stillAuthorized: () => true,
    );
    expect(html.status, 200);
    expect(html.json, isNull);
    final port = server.port;
    await server.close(force: true);
    final down = await transport.postToUri(
      Uri.parse('http://127.0.0.1:$port/usage/erase'),
      UsageRoute.erase,
      {},
      stillAuthorized: () => true,
    );
    expect(down.outcome, UsageHttpOutcome.networkError);
  });

  test('Retry-After: delta-seconds only, clamped to 24 h', () {
    expect(parseUsageRetryAfter('60'), const Duration(minutes: 1));
    expect(parseUsageRetryAfter('999999'), const Duration(hours: 24));
    expect(parseUsageRetryAfter('-1'), isNull);
    expect(parseUsageRetryAfter('Wed, 21 Oct 2026 07:28:00 GMT'), isNull);
    expect(parseUsageRetryAfter(null), isNull);
  });

  test('the production transport builds its URL only from an authorized '
      'endpoint\'s route', () {
    final source = File(
      'lib/core/analytics/usage_transport.dart',
    ).readAsStringSync();
    expect(
      RegExp(r'postToUri\(').allMatches(source),
      hasLength(2),
    ); // def + post()
    expect(source, contains('endpoint.routeUri(route)'));
    expect(source, contains('..followRedirects = false'));
    expect(source, contains('..maxRedirects = 0'));
    expect(source, isNot(contains('print(')));
    expect(source, isNot(contains('debugPrint')));
  });
}
