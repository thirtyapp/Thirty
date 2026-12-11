import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/copy_inventory.dart';

/// I2-W2-C (GPT-6 independent review of I2-W1, 2026-12-11): S-8's
/// configuration-name exemption is bound to the exact lexical occurrence —
/// the literal that **is** the first argument of `String`/`bool`/
/// `int.fromEnvironment(` — not to its value and line. A visible literal with
/// the same value on the same physical line is still copy.
///
/// Runs the production inventory function (`dartCandidates`) on files written
/// to disk, and on a copy of a real production file with the counterexample
/// added. Uses only `dartCandidates`, so the very same bytes run against the
/// I2-W1 candidate, whose same-line check excluded both occurrences.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('s8_w2c_'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// Every S-8 candidate of a synthetic production file holding [source], as
  /// a multiset: text → how many occurrences.
  Map<String, int> found(String source, {String name = 'probe.dart'}) {
    final file = File('${dir.path}/$name')..writeAsStringSync(source);
    final out = <String, int>{};
    for (final c in dartCandidates([file.path])) {
      out[c.text] = (out[c.text] ?? 0) + 1;
    }
    return out;
  }

  test('the counterexample: a define and a Text with the same value on one '
      'physical line — exactly one visible copy candidate survives', () {
    expect(
      found(
        "final w = [String.fromEnvironment('THIRTY_PROBE_URL'), "
        "Text('THIRTY_PROBE_URL')];\n",
      ),
      {'THIRTY_PROBE_URL': 1},
    );
  });

  test('the same, with the Text first on the line', () {
    expect(
      found(
        "final w = [Text('THIRTY_PROBE_URL'), "
        "String.fromEnvironment('THIRTY_PROBE_URL')];\n",
      ),
      {'THIRTY_PROBE_URL': 1},
    );
  });

  test('an identical defaultValue literal is not exempted', () {
    expect(
      found(
        "const a = String.fromEnvironment('THIRTY_PROBE_URL', "
        "defaultValue: 'THIRTY_PROBE_URL');\n",
      ),
      {'THIRTY_PROBE_URL': 1},
    );
  });

  test('identical label and tooltip literals on the define\'s line are '
      'still found, as accessibility copy', () {
    final file = File('${dir.path}/probe.dart')
      ..writeAsStringSync(
        "final c = ProbeConfig(url: bool.fromEnvironment('THIRTY_PROBE_FLAG'), "
        "label: 'THIRTY_PROBE_FLAG', tooltip: 'THIRTY_PROBE_FLAG');\n",
      );
    final cs = dartCandidates([file.path]);
    expect(cs.map((c) => c.text), ['THIRTY_PROBE_FLAG', 'THIRTY_PROBE_FLAG']);
    expect(cs.map((c) => c.kind).toSet(), {'a11y'});
  });

  test('a call opened on the line before: the name is exempt, an identical '
      'defaultValue on the same argument line is not', () {
    expect(
      found(
        'const d = int.fromEnvironment(\n'
        "  'THIRTY_PROBE_N', defaultValue: 'THIRTY_PROBE_N',\n"
        ');\n',
      ),
      {'THIRTY_PROBE_N': 1},
    );
  });

  test('two real define arguments with one value on one line are both '
      'exempt; nothing else on the line is', () {
    expect(
      found(
        "const p = [String.fromEnvironment('THIRTY_PROBE_URL'), "
        "String.fromEnvironment('THIRTY_PROBE_URL')];\n",
      ),
      isEmpty,
    );
    expect(
      found(
        "const p = [String.fromEnvironment('THIRTY_PROBE_URL'), "
        "String.fromEnvironment('THIRTY_PROBE_URL'), "
        "Text('THIRTY_PROBE_URL')];\n",
      ),
      {'THIRTY_PROBE_URL': 1},
    );
  });

  test('a real production file with the counterexample added on disk: the '
      'seven production define names stay excluded, and the visible '
      'duplicate is found exactly once', () {
    const sources = [
      'lib/core/config/telemetry_config.dart',
      'lib/core/config/revenue_cat_config.dart',
      'lib/core/routing/app_router.dart',
    ];
    const defines = [
      'THIRTY_TELEMETRY_URL',
      'THIRTY_BUILD_CHANNEL',
      'THIRTY_PRIVACY_POLICY_URL',
      'THIRTY_PRIVACY_CONTACT',
      'REVENUECAT_ANDROID_API_KEY',
      'REVENUECAT_ENTITLEMENT_ID',
      'THIRTY_DEBUG_ROUTE',
    ];
    final copies = [
      for (final (i, path) in sources.indexed)
        File('${dir.path}/copy_$i.dart')
          ..writeAsStringSync(File(path).readAsStringSync()),
    ];
    final before = dartCandidates([for (final f in copies) f.path]).length;
    copies.first.writeAsStringSync(
      "final w = [String.fromEnvironment('THIRTY_TELEMETRY_URL'), "
      "Text('THIRTY_TELEMETRY_URL')];\n",
      mode: FileMode.append,
    );
    final after = dartCandidates([for (final f in copies) f.path]);
    expect(after.length, before + 1);
    final texts = [for (final c in after) c.text];
    for (final define in defines.skip(1)) {
      expect(texts, isNot(contains(define)), reason: define);
    }
    expect(texts.where((t) => t == 'THIRTY_TELEMETRY_URL'), hasLength(1));
  });
}
