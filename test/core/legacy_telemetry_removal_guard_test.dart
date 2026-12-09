import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// I-01 and I-02 (P1 Option A, slice I-1): the legacy telemetry is gone from
/// the application code, for good.
///
/// Every `.dart` file under `lib/` is scanned as text — code, comments and
/// generated files alike; there is no directory exclusion. The only
/// permitted occurrences are the three exact retired-key declarations the
/// start-up clean-up needs, each in its one file, each exactly once.

/// I-01: the retired telemetry's symbols, wire names and keys.
const legacyTelemetryTokens = [
  'AnalyticsEventType',
  'analytics_events',
  'recommendation_shown',
  'circle_attempt_reported',
  'circle_usefulness_reported',
  'tester_id',
  'analytics_consent_v1',
  'analytics_cohort',
  // The removed implementation and its gate, by name and by path.
  'analyticsServiceProvider',
  'AnalyticsService',
  'analyticsConsentProvider',
  'testerIdentityProvider',
  'UsageDataCopy',
  'core/analytics/',
];

/// I-02: the legacy Supabase integration and transport.
const legacySupabaseTokens = [
  'Supabase.initialize',
  'Supabase.instance',
  'package:supabase_flutter',
  'SUPABASE_URL',
  'SUPABASE_PUBLISHABLE_KEY',
  'supabaseAvailableProvider',
  'initializeSupabaseIfConfigured',
  '.supabase.co',
];

/// The exact, complete set of permitted lines: the retired-key declarations.
const permittedDeclarations = {
  'lib/core/storage/legacy_telemetry_retirement.dart': [
    "const legacyTelemetryConsentKey = 'analytics_consent_v1';",
    "const legacyTelemetryIdentifierKey = 'analytics_tester_id';",
    "const legacyTelemetryLabelKey = 'analytics_cohort';",
  ],
};

/// One finding: `path:line: token`.
typedef Finding = String;

/// Scans [files] (path → text) for [tokens]. A line is exempt only if it is,
/// trimmed, exactly one of [permitted]'s lines for that same path.
List<Finding> scan(
  Map<String, String> files,
  List<String> tokens, {
  Map<String, List<String>> permitted = const {},
}) {
  final findings = <Finding>[];
  for (final MapEntry(key: path, value: text) in files.entries) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final exempt = (permitted[path] ?? const []).contains(line.trim());
      for (final token in tokens) {
        if (line.contains(token) && !exempt) {
          findings.add('$path:${i + 1}: $token');
        }
      }
    }
  }
  return findings;
}

Map<String, String> _libFiles() => {
  for (final f in Directory('lib').listSync(recursive: true))
    if (f is File && f.path.endsWith('.dart'))
      f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
};

void main() {
  final files = _libFiles();

  test('the scan reads the whole application code', () {
    expect(files.length, greaterThan(150));
    expect(files.keys, contains('lib/main.dart'));
    expect(
      files.keys,
      contains('lib/core/storage/legacy_telemetry_retirement.dart'),
    );
  });

  test('I-01: no legacy telemetry symbol, wire name or key in lib/, except '
      'the three exact retired-key declarations', () {
    final findings = scan(
      files,
      legacyTelemetryTokens,
      permitted: permittedDeclarations,
    );
    expect(findings, isEmpty, reason: findings.join('\n'));
  });

  test('I-01: each permitted declaration exists exactly once, in its one '
      'file — the exception can\'t silently widen', () {
    for (final MapEntry(key: path, value: lines)
        in permittedDeclarations.entries) {
      final text = files[path]!.replaceAll('\r\n', '\n').split('\n');
      for (final line in lines) {
        expect(
          text.where((l) => l.trim() == line),
          hasLength(1),
          reason: '$path: $line',
        );
      }
    }
  });

  test('I-01: the legacy telemetry package directory no longer exists', () {
    final dir = Directory('lib/core/analytics');
    expect(
      dir.existsSync() && dir.listSync().isNotEmpty,
      isFalse,
      reason: 'lib/core/analytics/ must hold nothing',
    );
  });

  test('I-02: the app never initialises Supabase, never reads the legacy '
      'Supabase defines, and has no Supabase client import or host', () {
    final findings = scan(files, legacySupabaseTokens);
    expect(findings, isEmpty, reason: findings.join('\n'));
  });

  group('the guard itself is tested: it detects what it must', () {
    for (final token in [...legacyTelemetryTokens, ...legacySupabaseTokens]) {
      test('detects "$token" in code and in a comment', () {
        final planted = {
          'lib/x.dart': 'final a = $token;\n',
          'lib/y.dart': '/// see $token\n',
        };
        expect(
          scan(planted, [...legacyTelemetryTokens, ...legacySupabaseTokens]),
          hasLength(greaterThanOrEqualTo(2)),
        );
      });
    }

    test('a permitted declaration is exempt only in its own file, only '
        'exactly as written', () {
      const line = "const legacyTelemetryConsentKey = 'analytics_consent_v1';";
      final tokens = legacyTelemetryTokens;
      // Its own file, exactly: exempt.
      expect(
        scan(
          {'lib/core/storage/legacy_telemetry_retirement.dart': '$line\n'},
          tokens,
          permitted: permittedDeclarations,
        ),
        isEmpty,
      );
      // The same line in another file: found.
      expect(
        scan(
          {'lib/other.dart': '$line\n'},
          tokens,
          permitted: permittedDeclarations,
        ),
        isNotEmpty,
      );
      // An altered line in its own file: found.
      for (final altered in [
        "const legacyTelemetryConsentKey = 'analytics_consent_v1'; // x",
        "final legacyTelemetryConsentKey = 'analytics_consent_v1';",
        "const legacyTelemetryConsentKey = 'analytics_consent_v1'; "
            "send('analytics_events');",
      ]) {
        expect(
          scan(
            {'lib/core/storage/legacy_telemetry_retirement.dart': '$altered\n'},
            tokens,
            permitted: permittedDeclarations,
          ),
          isNotEmpty,
          reason: altered,
        );
      }
      // A reuse of the retired value elsewhere in its own file: found.
      expect(
        scan(
          {
            'lib/core/storage/legacy_telemetry_retirement.dart':
                "$line\nfinal id = prefs.get('analytics_tester_id');\n",
          },
          tokens,
          permitted: permittedDeclarations,
        ),
        hasLength(1),
      );
    });
  });
}
