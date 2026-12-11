import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/config/telemetry_config.dart';

import 'support/usage_fakes.dart';

/// I-06 with the H1-4 authorization rules, E-14 and I-07 (`11_…` §5).
void main() {
  group('I-06 / H1-4: the endpoint shape is exact', () {
    test('a canonical synthetic endpoint parses', () {
      expect(UsageEndpoint.parse(endpointA)?.value, endpointA);
      expect(
        UsageEndpoint.parse(endpointA)!.routeUri(UsageRoute.erase).toString(),
        '$endpointA/erase',
      );
    });

    test('every deceptive or malformed variant is refused', () {
      const ref = 'aaaaaaaaaaaaaaaaaaaa';
      for (final bad in [
        'http://$ref.supabase.co/functions/v1/usage',
        'https://$ref.supabase.co/functions/v1/usage/',
        'https://$ref.supabase.co/functions/v1/usage?x=1',
        'https://$ref.supabase.co/functions/v1/usage#f',
        'https://$ref.supabase.co:443/functions/v1/usage',
        'https://$ref.supabase.co:8443/functions/v1/usage',
        'https://user@$ref.supabase.co/functions/v1/usage',
        'https://user:pw@$ref.supabase.co/functions/v1/usage',
        'https://$ref.supabase.co.evil.example/functions/v1/usage',
        'https://evil.example/$ref.supabase.co/functions/v1/usage',
        'https://evil.example/functions/v1/usage',
        'https://$ref.supabase.co@evil.example/functions/v1/usage',
        'https://$ref.supabase.co/functions/v1/usage/../x',
        'https://$ref.supabase.co/functions/v1/usage%2F',
        'https://$ref.supabase.co/functions/v1/Usage',
        'https://$ref.supabase.co/functions/v1/usagex',
        'https://$ref.supabase.co/functions/v1',
        'https://$ref.supabase.co/rest/v1/usage',
        'https://AAAAAAAAAAAAAAAAAAAA.supabase.co/functions/v1/usage',
        'https://aaaaaaaaaaaaaaaaaaa.supabase.co/functions/v1/usage',
        'https://aaaaaaaaaaaaaaaaaaaaa.supabase.co/functions/v1/usage',
        'https://$ref.supabase.in/functions/v1/usage',
        'https://$ref.supabase.co./functions/v1/usage',
        ' https://$ref.supabase.co/functions/v1/usage',
        'https://$ref.supabase.co/functions/v1/usage ',
        'https://a.$ref.supabase.co/functions/v1/usage',
        'https://$ref․supabase.co/functions/v1/usage',
        'HTTPS://$ref.supabase.co/functions/v1/usage',
        '',
        'usage',
      ]) {
        expect(UsageEndpoint.parse(bad), isNull, reason: bad);
      }
    });

    test('syntax is not authorization: only approved endpoints are '
        'authorized, each exactly', () {
      final auth = UsageEndpointAuthorization({
        endpointA,
        'not a url',
        endpointB,
      });
      expect(auth.authorize(endpointA)?.value, endpointA);
      expect(auth.authorize(endpointB)?.value, endpointB);
      expect(auth.authorize(endpointC), isNull);
      expect(auth.authorize('$endpointA/'), isNull);
      expect(auth.authorize(null), isNull);
      expect(auth.authorize(42), isNull);
    });

    test('production approves no endpoint until a separately authorized '
        'configuration step; the default build is unconfigured', () {
      expect(approvedUsageEndpoints, isEmpty);
      expect(UsageEndpointAuthorization.production().isEmpty, isTrue);
      final config = TelemetryConfig.fromEnvironment();
      expect(config.isConfigured, isFalse);
      expect(config.endpoint, isNull);
    });
  });

  group('E-14: configuration validation fails closed and never throws', () {
    TelemetryConfig parse({
      String url = endpointA,
      String channel = 'closed_test',
      String policy = policyUrl,
      String contact = contact,
      Set<String> approved = const {endpointA},
    }) => TelemetryConfig.parse(
      url: url,
      channel: channel,
      privacyPolicyUrl: policy,
      privacyContact: contact,
      authorization: UsageEndpointAuthorization(approved),
    );

    test('complete and valid: configured', () {
      final c = parse();
      expect(c.isConfigured, isTrue);
      expect(c.channel, TelemetryBuildChannel.closedTest);
      expect(
        parse(channel: 'production').channel,
        TelemetryBuildChannel.production,
      );
    });

    test('each missing or invalid value leaves the build unconfigured, '
        'with its reason', () {
      final cases = {
        TelemetryConfigIssue.endpointMissing: parse(url: ''),
        TelemetryConfigIssue.endpointMalformed: parse(
          url: 'https://x.example/usage',
        ),
        TelemetryConfigIssue.endpointNotApproved: parse(
          approved: const {endpointB},
        ),
        TelemetryConfigIssue.channelMissing: parse(channel: ''),
        TelemetryConfigIssue.channelInvalid: parse(channel: 'debug'),
        TelemetryConfigIssue.policyUrlMissing: parse(policy: ''),
        TelemetryConfigIssue.policyUrlInvalid: parse(
          policy: 'http://thirty.test/p',
        ),
        TelemetryConfigIssue.contactMissing: parse(contact: ''),
        TelemetryConfigIssue.contactInvalid: parse(contact: 'not an address'),
      };
      for (final MapEntry(key: issue, value: config) in cases.entries) {
        expect(config.isConfigured, isFalse, reason: '$issue');
        expect(config.issues, contains(issue));
      }
    });

    test('placeholders are refused (I-05 markers)', () {
      for (final p in [
        'https://example.com/privacy',
        'https://localhost/privacy',
        'https://thirty.test/TODO',
        'https://thirty.test/[P2]',
        'https://thirty.test/PENDING',
      ]) {
        expect(parse(policy: p).isConfigured, isFalse, reason: p);
      }
      for (final c in [
        'privacy@example.com',
        'todo@thirty.test',
        'pending@thirty.test',
      ]) {
        expect(parse(contact: c).isConfigured, isFalse, reason: c);
      }
    });

    test('garbage of every kind is handled without an exception', () {
      for (final junk in [
        '\u0000',
        '%%%',
        'x' * 5000,
        'https://',
        '://',
        '\n',
      ]) {
        expect(
          () => parse(url: junk, channel: junk, policy: junk, contact: junk),
          returnsNormally,
        );
      }
    });
  });

  test('I-07: no secret, service-role key, database URL or monitor token in '
      'the app\'s code, configuration or assets', () {
    final roots = [
      'lib',
      'android/app/src',
      'assets',
      'pubspec.yaml',
      'l10n.yaml',
    ];
    final patterns = [
      RegExp('sb_secret_'),
      RegExp('service_role', caseSensitive: false),
      RegExp(r'"role"\s*:\s*"service_role"'),
      RegExp(r'postgres(ql)?://', caseSensitive: false),
      RegExp('TELEMETRY_MONITOR_TOKEN'),
      RegExp('TELEMETRY_DB_URL'),
      RegExp('SUPABASE_DB_URL'),
      RegExp('SUPABASE_SERVICE_ROLE_KEY'),
      RegExp(r'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.'), // a JWT
    ];
    final hits = <String>[];
    for (final root in roots) {
      final entity = FileSystemEntity.typeSync(root);
      final files = switch (entity) {
        FileSystemEntityType.directory => Directory(
          root,
        ).listSync(recursive: true).whereType<File>().toList(),
        FileSystemEntityType.file => [File(root)],
        _ => <File>[],
      };
      for (final f in files) {
        final String text;
        try {
          text = f.readAsStringSync();
        } catch (_) {
          continue; // binary asset
        }
        for (final p in patterns) {
          if (p.hasMatch(text)) hits.add('${f.path}: ${p.pattern}');
        }
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
