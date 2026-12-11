import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/copy_inventory.dart';

/// I2-W1-C (GPT-6 G-2 HOLD, 2026-12-10): S-8 may skip a compile-time
/// define's **name** — exactly the first argument of `String`/`bool`/
/// `int.fromEnvironment(` — and nothing else. Visible text on the same line,
/// in the same statement or next to a configuration declaration is still
/// found.
///
/// Uses only `dartCandidates`, so the very same bytes run against the
/// original I-2 candidate, whose broad contextual exclusion hid these.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('s8_w1c_'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// The S-8 candidates of a synthetic production file holding [source].
  Set<String> found(String source) {
    final file = File('${dir.path}/probe.dart')..writeAsStringSync(source);
    return {
      for (final c in dartCandidates([file.path])) c.text,
    };
  }

  test('a define name as the first fromEnvironment argument is not copy — '
      'on one line, or with the call opened on the line before', () {
    expect(
      found(
        "const a = String.fromEnvironment('THIRTY_PROBE_URL');\n"
        "const b = bool.fromEnvironment('THIRTY_PROBE_FLAG');\n"
        'const c = int.fromEnvironment("THIRTY_PROBE_N", defaultValue: 3);\n'
        'const d = String.fromEnvironment(\n'
        "  'THIRTY_PROBE_LONG_NAME',\n"
        ');\n',
      ),
      isEmpty,
    );
  });

  test('visible text on the same line as a define is found', () {
    expect(
      found(
        "final w = [String.fromEnvironment('THIRTY_PROBE_URL'), "
        "Text('Visible probe words')];\n",
      ),
      {'Visible probe words'},
    );
  });

  test('visible text on the line after a define is found', () {
    expect(
      found(
        "const a = String.fromEnvironment('THIRTY_PROBE_URL');\n"
        "final t = Text('Welcome back to the probe');\n",
      ),
      {'Welcome back to the probe'},
    );
  });

  test('a label or tooltip in the same statement as a define is found', () {
    final c = found(
      'final config = ProbeConfig(\n'
      "  url: String.fromEnvironment('THIRTY_PROBE_URL'),\n"
      "  label: 'Shown to people',\n"
      "  tooltip: 'Tap to open the probe',\n"
      ');\n',
    );
    expect(c, {'Shown to people', 'Tap to open the probe'});
  });

  test('a visible defaultValue of a define is found', () {
    expect(
      found(
        "const a = String.fromEnvironment('THIRTY_PROBE_URL', "
        "defaultValue: 'Hello there');\n",
      ),
      {'Hello there'},
    );
  });

  test(
    'define-shaped text that is not a fromEnvironment argument is found',
    () {
      expect(
        found(
          "const a = String.fromEnvironment('THIRTY_PROBE_URL');\n"
          "final t = Text('THIRTY_PROBE_URL');\n",
        ),
        {'THIRTY_PROBE_URL'},
      );
    },
  );

  test('unrelated rules are unchanged: diagnostics stay technical, plain '
      'text is copy', () {
    expect(
      found("void f() => throw StateError('Bad probe state');\n"),
      isEmpty,
    );
    expect(found("final t = Text('Plain probe copy');\n"), {
      'Plain probe copy',
    });
  });

  test('the production define names stay excluded', () {
    final names = {
      for (final c in dartCandidates([
        'lib/core/config/telemetry_config.dart',
        'lib/core/config/revenue_cat_config.dart',
        'lib/core/routing/app_router.dart',
      ]))
        c.text,
    };
    for (final define in [
      'THIRTY_TELEMETRY_URL',
      'THIRTY_BUILD_CHANNEL',
      'THIRTY_PRIVACY_POLICY_URL',
      'THIRTY_PRIVACY_CONTACT',
      'REVENUECAT_ANDROID_API_KEY',
      'REVENUECAT_ENTITLEMENT_ID',
      'THIRTY_DEBUG_ROUTE',
    ]) {
      expect(names, isNot(contains(define)), reason: define);
    }
  });
}
