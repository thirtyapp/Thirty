import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../features/b8/b8_live_copy_guard_test.dart' show guards;
import 'support/p3_1_disclaimer_keys.dart';

/// ADR-025 §6 G-ARB-CONTENT (L-INF, test S-9): the words in THIRTY's ARB
/// catalogues obey the same frozen content rules as the copy in Dart — the
/// B8 guards (retired products, false completion, streak or guilt, health
/// claims, hidden inference, Premium drift, AI positioning), read from
/// `b8_live_copy_guard_test.dart` itself so the two never diverge.
///
/// Generated code (`lib/l10n/gen/`) is excluded from the B8 Dart scan
/// (`support/live_copy.dart`); its words are these catalogue values.
///
/// **One exception, and only one** ([s9Exempt]). The founder approved the
/// English wellbeing disclaimer in You → About verbatim (P3-1, 2026-12-06).
/// Its body and consultation statement must name what THIRTY does *not* do
/// ("does not diagnose, treat, cure…"; "for medical advice, diagnosis or
/// treatment, please consult…"), and those words are exactly what the
/// "unsupported health claim" guard exists to catch. A disclaimer is the
/// opposite of a claim, so the founder authorised a tightly scoped
/// exception rather than different wording. It skips ONE guard, for ONE
/// file, ONE locale, TWO keys, and only for those keys' exact approved
/// text:
///
/// - the file is exactly `app_en.arb` and its `@@locale` exactly `en`;
/// - the guard is exactly "unsupported health claim" — every other guard
///   still reads both entries;
/// - the key is exactly `youAboutWellbeingBody` or
///   `youAboutWellbeingConsult` — not the title, not a prefix;
/// - the whole decoded value equals the approved English pinned in
///   [p31ApprovedHealthClaimException] below, written out here and never
///   read from the catalogue under test. Any other text, even one more
///   character, is checked as usual.
///
/// There is no word allowlist, no file- or locale-wide exemption, and the
/// guard's own pattern is unchanged. The B8 Dart guards have no such
/// exception: this one applies to these two catalogue messages only.
List<String> arbViolations(String dir) {
  final out = <String>[];
  for (final f in Directory(dir).listSync().whereType<File>()) {
    if (!f.path.endsWith('.arb')) continue;
    final file = f.uri.pathSegments.last;
    final raw = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    final locale = raw['@@locale'];
    for (final MapEntry(:key, :value) in raw.entries) {
      if (key.startsWith('@')) continue;
      for (final guard in guards) {
        if (!guard.rx.hasMatch('$value')) continue;
        if (s9Exempt(
          file: file,
          locale: locale,
          guard: guard.name,
          key: key,
          value: value,
        )) {
          continue;
        }
        out.add('$file "$key": ${guard.name}: $value');
      }
    }
  }
  return out;
}

/// The founder-approved English (P3-1, 2026-12-06) of the only two
/// catalogue messages exempt from one S-9 guard. Pinned here, independently
/// of `app_en.arb`: the catalogue is what this guard checks, so it can never
/// be what decides the exception.
const p31ApprovedHealthClaimException = <String, String>{
  'youAboutWellbeingBody':
      'THIRTY is designed for everyday wellbeing for adults aged 18 and '
      'over. It is not a medical device and does not diagnose, treat, cure '
      'or prevent any medical condition.',
  'youAboutWellbeingConsult':
      'For medical advice, diagnosis or treatment, please consult a '
      'qualified healthcare professional.',
};

/// Whether one guard hit is the P3-1 exception: all five conditions at
/// once, each an exact comparison.
bool s9Exempt({
  required String file,
  required Object? locale,
  required String guard,
  required String key,
  required Object? value,
}) =>
    file == 'app_en.arb' &&
    locale == 'en' &&
    guard == 'unsupported health claim' &&
    p31ApprovedHealthClaimException.containsKey(key) &&
    value is String &&
    value == p31ApprovedHealthClaimException[key];

void main() {
  test('S-9: the real catalogues carry no forbidden concept', () {
    expect(arbViolations('lib/l10n/arb'), isEmpty);
  });

  group('S-9: the guard fails on forbidden concepts in a catalogue', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('thirty_arb_c_'));
    tearDown(() => dir.deleteSync(recursive: true));

    for (final (text, guard) in [
      ('[fixture] Keep your streak going', 'streak / guilt'),
      ('[fixture] You finished your Circle', 'false completion'),
      ('[fixture] Boost your energy', 'unsupported health claim'),
      ('[fixture] Open your Toolkit', 'retired product'),
      ('[fixture] Start a free trial', 'Premium drift'),
      ('[fixture] Your AI coach', 'AI positioning'),
    ]) {
      test('"$text" → $guard', () {
        File('${dir.path}/app_en.arb').writeAsStringSync(
          jsonEncode({
            '@@locale': 'en',
            'x': text,
            '@x': {'description': 'fixture'},
          }),
        );
        expect(arbViolations(dir.path).join('\n'), contains(guard));
      });
    }
  });

  group('S-9, P3-1: the wellbeing disclaimer exception is exact', () {
    const health = 'unsupported health claim';
    const body = 'youAboutWellbeingBody';
    const consult = 'youAboutWellbeingConsult';
    const title = 'youAboutWellbeingTitle';
    final approvedBody = p31ApprovedHealthClaimException[body]!;
    final approvedConsult = p31ApprovedHealthClaimException[consult]!;

    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('thirty_arb_p31_'));
    tearDown(() => dir.deleteSync(recursive: true));

    /// Writes one fixture catalogue and returns S-9's findings for the
    /// directory.
    List<String> check(
      Map<String, Object?> messages, {
      String file = 'app_en.arb',
      Object? locale = 'en',
      bool writeLocale = true,
    }) {
      File('${dir.path}/$file').writeAsStringSync(
        jsonEncode({
          if (writeLocale) '@@locale': locale,
          for (final MapEntry(:key, :value) in messages.entries) ...{
            key: value,
            '@$key': {'description': 'fixture'},
          },
        }),
      );
      return arbViolations(dir.path);
    }

    /// The findings for [key] under [guard] only.
    Iterable<String> hits(List<String> found, String key, String guard) =>
        found.where((v) => v.contains('"$key": $guard: '));

    // A — the approved text passes.
    test('A: the exact approved body and consultation statement pass S-9 in '
        'app_en.arb (en)', () {
      expect(check({body: approvedBody, consult: approvedConsult}), isEmpty);
    });

    test('A: decoding is what is compared: the same text written with JSON '
        'escapes is the same string and passes', () {
      final escaped = jsonEncode({
        '@@locale': 'en',
        body: approvedBody,
        consult: approvedConsult,
      }).replaceAll('THIRTY', r'THIRTY').replaceAll('For', r'For');
      expect(escaped, contains(r'THIRTY'));
      File('${dir.path}/app_en.arb').writeAsStringSync(escaped);
      expect(arbViolations(dir.path), isEmpty);
    });

    test('A: each approved text does trip the health-claim guard, and only '
        'that guard, so the exception is needed and has nothing else to '
        'hide', () {
      for (final text in [approvedBody, approvedConsult]) {
        expect(
          [
            for (final g in guards)
              if (g.rx.hasMatch(text)) g.name,
          ],
          [health],
          reason: text,
        );
      }
    });

    // B — the production catalogue holds exactly the pinned text.
    test('B: both approved entries exist in the production English '
        'catalogue and equal the independently pinned approved values', () {
      final raw =
          jsonDecode(File('lib/l10n/arb/app_en.arb').readAsStringSync())
              as Map<String, Object?>;
      expect(raw['@@locale'], 'en');
      expect(raw[body], approvedBody);
      expect(raw[consult], approvedConsult);
      // The guard's pins and the shared P3-1 pins are written out
      // separately; they must agree with each other as well.
      expect(p31DisclaimerEnglish[body], approvedBody);
      expect(p31DisclaimerEnglish[consult], approvedConsult);
      expect(
        p31ApprovedHealthClaimException.keys,
        unorderedEquals([body, consult]),
      );
    });

    // C — modified wording fails.
    for (final (key, text) in [
      (
        body,
        'THIRTY is designed for everyday wellbeing for adults aged 18 and '
            'over. It is a medical device and can diagnose, treat, cure or '
            'prevent any medical condition.',
      ),
      (
        body,
        'THIRTY is designed for everyday wellbeing. It does not diagnose, '
            'treat, cure or prevent any medical condition.',
      ),
      (consult, 'THIRTY gives medical advice, diagnosis or treatment.'),
      (
        consult,
        'For medical advice, diagnosis or treatment, THIRTY can help you '
            'recover.',
      ),
    ]) {
      test('C: modified wording under $key fails: "$text"', () {
        expect(hits(check({key: text}), key, health), isNotEmpty);
      });
    }

    test('C: the smallest changes to either text are no longer the '
        'approved text and fail', () {
      for (final key in [body, consult]) {
        final approved = p31ApprovedHealthClaimException[key]!;
        for (final variant in [
          '$approved ',
          ' $approved',
          approved.substring(0, approved.length - 1),
          approved.toUpperCase(),
          approved.toLowerCase(),
          approved.replaceFirst(' ', ' '),
          approved.replaceFirst(' ', '  '),
          '$approved\n',
        ]) {
          expect(
            hits(check({key: variant}), key, health),
            isNotEmpty,
            reason: '$key: ${jsonEncode(variant)}',
          );
        }
      }
    });

    // D — the same text under any other key fails.
    for (final (key, text) in [
      (title, 'approved body'),
      (title, 'approved consultation'),
      ('welcomeBody', 'approved body'),
      ('x', 'approved consultation'),
      ('youAboutWellbeingBodyExtra', 'approved body'),
      ('youAboutWellbeing', 'approved body'),
      ('YouAboutWellbeingBody', 'approved body'),
      (' youAboutWellbeingBody', 'approved body'),
      (body, 'approved consultation'),
      (consult, 'approved body'),
    ]) {
      test('D: the $text under "$key" fails', () {
        final value = text == 'approved body' ? approvedBody : approvedConsult;
        expect(hits(check({key: value}), key, health), isNotEmpty);
      });
    }

    // E — the same text in another file or locale fails.
    for (final (file, locale, writeLocale) in <(String, Object?, bool)>[
      ('app_fr.arb', 'fr', true),
      ('app_nl.arb', 'nl', true),
      ('app_en_GB.arb', 'en_GB', true),
      ('app_en_US.arb', 'en_US', true),
      ('app_en.arb', 'en_GB', true),
      ('app_en.arb', 'EN', true),
      ('app_en.arb', 'fr', true),
      ('app_en.arb', null, true),
      ('app_en.arb', null, false),
      ('app_fr.arb', 'en', true),
      ('my_app_en.arb', 'en', true),
      ('App_en.arb', 'en', true),
    ]) {
      final where = writeLocale
          ? '$file with @@locale ${jsonEncode(locale)}'
          : '$file with no @@locale';
      test('E: the approved texts in $where fail', () {
        final found = check(
          {body: approvedBody, consult: approvedConsult},
          file: file,
          locale: locale,
          writeLocale: writeLocale,
        );
        expect(hits(found, body, health), hasLength(1));
        expect(hits(found, consult, health), hasLength(1));
      });
    }

    // F — anything added to an approved text fails.
    for (final key in [body, consult]) {
      for (final (added, guard) in [
        (' It can heal you.', health),
        (' Clinically proven.', health),
        (' It helps you recover.', health),
        (' Keep your streak going.', 'streak / guilt'),
        (' Ask our AI coach.', 'AI positioning'),
      ]) {
        test('F: $key with "${added.trim()}" appended fails ($guard)', () {
          final value = '${p31ApprovedHealthClaimException[key]!}$added';
          final found = check({key: value});
          expect(hits(found, key, guard), isNotEmpty);
          // No longer the approved text: the health guard reads it too.
          expect(hits(found, key, health), isNotEmpty);
        });
      }
      test('F: $key with a forbidden concept put in front fails', () {
        final value =
            'Clinically proven. ${p31ApprovedHealthClaimException[key]!}';
        expect(hits(check({key: value}), key, health), isNotEmpty);
      });
    }

    // G — the title is not exempt.
    test('G: the title has no exception — a health claim in it fails, in '
        'app_en.arb (en), beside the approved body and consultation', () {
      expect(
        s9Exempt(
          file: 'app_en.arb',
          locale: 'en',
          guard: health,
          key: title,
          value: 'About your wellbeing',
        ),
        isFalse,
      );
      for (final text in [
        'About your wellbeing and treatment',
        'Diagnosis and your wellbeing',
        'About your wellbeing: no cure',
      ]) {
        final found = check({
          title: text,
          body: approvedBody,
          consult: approvedConsult,
        });
        expect(found, hasLength(1), reason: text);
        expect(hits(found, title, health), hasLength(1), reason: text);
      }
    });

    test('G: the approved title itself trips no guard: it needs no '
        'exception', () {
      final approvedTitle = p31DisclaimerEnglish[title]!;
      expect(approvedTitle, 'About your wellbeing');
      expect(guards.where((g) => g.rx.hasMatch(approvedTitle)), isEmpty);
    });

    // H — every other guard still reads both entries.
    test('H: the exception covers the health-claim guard only — for the '
        'exact approved text, every other guard is not exempt', () {
      final others = [for (final g in guards) g.name]..remove(health);
      expect(others, hasLength(guards.length - 1));
      expect(others, isNotEmpty);
      for (final key in [body, consult]) {
        for (final guard in others) {
          expect(
            s9Exempt(
              file: 'app_en.arb',
              locale: 'en',
              guard: guard,
              key: key,
              value: p31ApprovedHealthClaimException[key],
            ),
            isFalse,
            reason: '$key / $guard',
          );
        }
        // And the one exempt combination, for contrast.
        expect(
          s9Exempt(
            file: 'app_en.arb',
            locale: 'en',
            guard: health,
            key: key,
            value: p31ApprovedHealthClaimException[key],
          ),
          isTrue,
        );
      }
    });

    for (final key in [body, consult]) {
      for (final (text, guard) in [
        ('[fixture] Keep your streak going', 'streak / guilt'),
        ('[fixture] You finished your Circle', 'false completion'),
        ('[fixture] Open your Toolkit', 'retired product'),
        ('[fixture] Start a free trial', 'Premium drift'),
        ('[fixture] Your AI coach', 'AI positioning'),
        ('[fixture] Because you are tired', 'hidden inference'),
        ('[fixture] Boost your energy', health),
      ]) {
        test('H: "$text" under $key still fails → $guard', () {
          expect(hits(check({key: text}), key, guard), hasLength(1));
        });
      }
    }

    test('H: a value that is not a string never matches the approved text', () {
      for (final value in [
        null,
        42,
        [approvedBody],
        {'text': approvedBody},
      ]) {
        expect(
          s9Exempt(
            file: 'app_en.arb',
            locale: 'en',
            guard: health,
            key: body,
            value: value,
          ),
          isFalse,
          reason: '$value',
        );
      }
    });

    // I — the unrelated negative fixtures still fail for their own reason.
    test('I: the unrelated fixtures still fail, each for its own guard, '
        'even beside the approved disclaimer in app_en.arb (en)', () {
      for (final (text, guard) in [
        ('[fixture] Keep your streak going', 'streak / guilt'),
        ('[fixture] You finished your Circle', 'false completion'),
        ('[fixture] Boost your energy', health),
        ('[fixture] Open your Toolkit', 'retired product'),
        ('[fixture] Start a free trial', 'Premium drift'),
        ('[fixture] Your AI coach', 'AI positioning'),
      ]) {
        final found = check({
          'x': text,
          body: approvedBody,
          consult: approvedConsult,
        });
        expect(found, hasLength(1), reason: text);
        expect(hits(found, 'x', guard), hasLength(1), reason: text);
      }
    });

    // J — the real catalogue passes the whole of S-9, and needs the
    // exception for exactly its two entries.
    test('J: the real catalogue passes S-9, and without the exception it '
        'would fail on exactly the two approved entries', () {
      expect(arbViolations('lib/l10n/arb'), isEmpty);
      final raw =
          jsonDecode(File('lib/l10n/arb/app_en.arb').readAsStringSync())
              as Map<String, Object?>;
      final unexempted = [
        for (final MapEntry(:key, :value) in raw.entries)
          if (!key.startsWith('@'))
            for (final g in guards)
              if (g.rx.hasMatch('$value')) '$key: ${g.name}',
      ];
      expect(
        unexempted,
        unorderedEquals(['$body: $health', '$consult: $health']),
      );
    });
  });
}
