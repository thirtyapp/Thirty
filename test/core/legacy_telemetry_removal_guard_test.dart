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

/// I-2: the exact files of the Option A core (P1 Option A, slice I-2).
const optionACoreFiles = {
  'usage_access.dart',
  'usage_erase_code.dart',
  'usage_event.dart',
  'usage_event_contract.dart',
  'usage_identity.dart',
  'usage_outbox.dart',
  'usage_sha256.dart',
  'usage_sharing.dart',
  'usage_state.dart',
  'usage_state_store.dart',
  'usage_transport.dart',
};

/// The files of `lib/core/analytics/` that are not the Option A core — the
/// removed legacy ones included.
List<String> unexpectedAnalyticsFiles(Iterable<String> names) => [
  for (final n in names)
    if (!optionACoreFiles.contains(n)) n,
];

/// I-02 narrowed for I-2: a concrete Supabase project host anywhere, or the
/// endpoint shape rule anywhere but its one line in its one file.
List<Finding> scanSupabaseHosts(Map<String, String> files) {
  final concreteHost = RegExp(r'[a-z0-9]{20}\.supabase\.(co|in)\b');
  final shapeRule = RegExp(r'supabase\\?\.(co|in)', caseSensitive: false);
  const ruleFile = 'lib/core/config/telemetry_config.dart';
  final findings = <Finding>[];
  var rules = 0;
  for (final MapEntry(key: path, value: text) in files.entries) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (concreteHost.hasMatch(line)) {
        findings.add('$path:${i + 1}: concrete Supabase host');
      }
      if (shapeRule.hasMatch(line)) {
        if (path == ruleFile) {
          rules++;
        } else {
          findings.add('$path:${i + 1}: Supabase host outside $ruleFile');
        }
      }
    }
  }
  if (rules > 1) findings.add('$ruleFile: more than one Supabase host rule');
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

  // I-2 adaptation (P1 Option A, slice I-2, 2026-12-10): the directory may
  // now hold the Option A core, and only it — the exact file list below.
  // The legacy files can't come back, and the token scans above and below
  // still read every file in it, new ones included, with no exemption.
  test('I-01: lib/core/analytics/ holds exactly the Option A core and no '
      'legacy telemetry file', () {
    final dir = Directory('lib/core/analytics');
    final names = dir.existsSync()
        ? [
            for (final f in dir.listSync())
              f.path.replaceAll(r'\', '/').split('/').last,
          ]
        : <String>[];
    expect(unexpectedAnalyticsFiles(names), isEmpty);
    expect(names.toSet(), optionACoreFiles);
  });

  test('I-01: every new core file is scanned like any other file', () {
    for (final name in optionACoreFiles) {
      expect(files.keys, contains('lib/core/analytics/$name'));
    }
  });

  // I-2 adaptation: the core validates a usage endpoint's exact shape. The
  // literal '.supabase.co' prohibition above still holds — the one shape
  // rule is written with escaped dots — and this narrower rule keeps the
  // isolation objective: no concrete Supabase project host anywhere in
  // lib/, and the shape rule exists exactly once, in its one file.
  test('I-02 (narrowed for I-2): no concrete Supabase host in lib/; the one '
      'endpoint shape rule lives only in telemetry_config.dart', () {
    final findings = scanSupabaseHosts(files);
    expect(findings, isEmpty, reason: findings.join('\n'));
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

    // I-2 mutation evidence: reintroduced legacy telemetry or legacy
    // initialisation is caught inside the new core's own files too.
    test('legacy code planted in a new core file is detected', () {
      for (final planted in [
        "await client.from('analytics_events').insert(row);",
        'await Supabase.initialize(url: url, anonKey: key);',
        "import 'package:supabase_flutter/supabase_flutter.dart';",
        "const url = String.fromEnvironment('SUPABASE_URL');",
        "body['tester_id'] = id;",
        "track(AnalyticsEventType.recommendationShown);",
        "final h = 'abcdefghijklmnopqrst.supabase.co';",
      ]) {
        final mutated = {
          ...files,
          'lib/core/analytics/usage_sharing.dart':
              '${files['lib/core/analytics/usage_sharing.dart']}\n$planted\n',
        };
        expect(
          [
            ...scan(mutated, [
              ...legacyTelemetryTokens,
              ...legacySupabaseTokens,
            ], permitted: permittedDeclarations),
            ...scanSupabaseHosts(mutated),
          ],
          isNotEmpty,
          reason: planted,
        );
      }
    });

    test('a legacy or unlisted file in lib/core/analytics/ is detected', () {
      for (final name in [
        'analytics_service.dart',
        'analytics_consent.dart',
        'analytics_event_type.dart',
        'tester_identity_provider.dart',
        'cohort.dart',
        'usage_extra.dart',
      ]) {
        expect(unexpectedAnalyticsFiles([...optionACoreFiles, name]), [name]);
      }
    });

    test('the narrowed host rule: a second shape rule, or one elsewhere, '
        'is detected; the real one alone is not', () {
      const ruleFile = 'lib/core/config/telemetry_config.dart';
      expect(scanSupabaseHosts({ruleFile: files[ruleFile]!}), isEmpty);
      expect(
        scanSupabaseHosts({
          ruleFile:
              '${files[ruleFile]!}\nfinal b = RegExp(r"x\\.supabase\\.co");\n',
        }),
        isNotEmpty,
      );
      expect(
        scanSupabaseHosts({
          'lib/core/analytics/usage_transport.dart': "r'supabase\\.co'",
        }),
        isNotEmpty,
      );
    });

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
