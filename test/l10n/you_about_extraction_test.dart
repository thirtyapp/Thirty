import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:thirty/core/config/release_info.dart';
import 'package:thirty/core/l10n/thirty_locales.dart';
import 'package:thirty/core/theme/design_tokens.dart';
import 'package:thirty/features/settings/presentation/widgets/you_about_card.dart';
import 'package:thirty/l10n/gen/app_localizations.dart';
import 'package:thirty/l10n/gen/app_localizations_en.dart';

import 'support/p3_1_disclaimer_keys.dart';

/// G-02 / L-CNT-EN / Batch 1 (You → About): the About words come from
/// THIRTY's English catalogue — `youAboutSectionTitle`, `youAboutVersion`
/// (with the version from [ReleaseInfo.appVersion]) and the existing
/// `brandName` — and say exactly what they said before. The rendered page
/// itself is pinned against the baseline by `you_about_en_golden_test.dart`.
///
/// P3-1 (founder decision, 2026-12-06) adds the wellbeing disclaimer under
/// them: `youAboutWellbeingTitle`, `youAboutWellbeingBody` and
/// `youAboutWellbeingConsult`, read from the same catalogue, in English on
/// every device language, and held to the founder-approved text pinned in
/// `support/p3_1_disclaimer_keys.dart` (group "P3-1" below).
void main() {
  const arbPath = 'lib/l10n/arb/app_en.arb';
  Map<String, Object?> arb() =>
      jsonDecode(File(arbPath).readAsStringSync()) as Map<String, Object?>;

  group('the English catalogue', () {
    test('holds the About words with their exact English values', () {
      final c = arb();
      expect(c['youAboutSectionTitle'], 'About');
      expect(c['youAboutVersion'], 'Version {version}');
      expect(c['brandName'], 'THIRTY');
    });

    test('describes each key, and declares the version placeholder as a '
        'String used exactly once', () {
      final c = arb();
      for (final key in [
        'brandName',
        'youAboutSectionTitle',
        'youAboutVersion',
      ]) {
        final meta = c['@$key']! as Map<String, Object?>;
        expect(
          (meta['description']! as String).length,
          greaterThan(60),
          reason: '$key needs a description a translator can act on',
        );
      }
      expect((c['@youAboutSectionTitle']! as Map)['placeholders'], isNull);
      expect((c['@youAboutVersion']! as Map)['placeholders'], {
        'version': {'type': 'String'},
      });
      expect(
        RegExp(r'\{version\}').allMatches(c['youAboutVersion']! as String),
        hasLength(1),
      );
    });

    test('never holds the version itself, and THIRTY has one key '
        '(brandName, reused)', () {
      final raw = File(arbPath).readAsStringSync();
      expect(raw, isNot(contains(ReleaseInfo.appVersion)));
      expect(RegExp(r'\d+\.\d+\.\d+').hasMatch(raw), isFalse);
      final values = [
        for (final MapEntry(:key, :value) in arb().entries)
          if (!key.startsWith('@')) value,
      ];
      expect(values.where((v) => v == 'THIRTY'), hasLength(1));
    });
  });

  group('lookup', () {
    final en = lookupAppLocalizations(const Locale('en'));

    test('the generated English catalogue gives the baseline words', () {
      expect(en, isA<AppLocalizationsEn>());
      expect(en.youAboutSectionTitle, 'About');
      expect(en.brandName, 'THIRTY');
      expect(
        en.youAboutVersion(ReleaseInfo.appVersion),
        'Version ${ReleaseInfo.appVersion}',
      );
    });

    test('the version is inserted verbatim: no space, padding, trimming or '
        'number formatting', () {
      for (final v in ['1.7.0+14', '10.12.0+120', '2.0.0', '1.0.0-rc.1+3']) {
        expect(en.youAboutVersion(v), 'Version $v');
      }
      final shown = en.youAboutVersion(ReleaseInfo.appVersion);
      expect(shown.length, 'Version '.length + ReleaseInfo.appVersion.length);
      expect(shown, isNot(contains('  ')));
      expect(shown.trim(), shown);
    });

    test('every device language gets the same English words (G-5C)', () {
      for (final locale in const [
        Locale('fr'),
        Locale('fr', 'BE'),
        Locale('nl'),
        Locale('es', 'MX'),
        Locale('de'),
        Locale('it'),
        Locale('pt', 'BR'),
        Locale('ja'),
        Locale('ar'),
      ]) {
        final l = thirtyLocalizationsFor(locale);
        expect(l, isA<AppLocalizationsEn>(), reason: '$locale');
        expect(l.youAboutSectionTitle, 'About', reason: '$locale');
        expect(l.brandName, 'THIRTY', reason: '$locale');
        expect(
          l.youAboutVersion(ReleaseInfo.appVersion),
          'Version ${ReleaseInfo.appVersion}',
          reason: '$locale',
        );
      }
    });
  });

  testWidgets('the About card reads brandName and youAboutVersion, as one '
      'merged node with no action', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.platformDispatcher.localesTestValue = const [Locale('de', 'DE')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: thirtyLocalizationsDelegates,
        supportedLocales: thirtyReleaseLocales,
        localeListResolutionCallback: thirtyLocaleListResolution,
        home: const Scaffold(body: YouAboutCard()),
      ),
    );
    final l10n = AppLocalizations.of(tester.element(find.byType(YouAboutCard)));
    expect(l10n, isA<AppLocalizationsEn>());
    expect(find.text(l10n.brandName), findsOneWidget);
    expect(
      find.text(l10n.youAboutVersion(ReleaseInfo.appVersion)),
      findsOneWidget,
    );
    final node = tester.getSemantics(
      find.text('Version ${ReleaseInfo.appVersion}'),
    );
    expect(node.label, 'THIRTY\nVersion ${ReleaseInfo.appVersion}');
    expect(node.getSemanticsData().actions, 0);
    semantics.dispose();
  });

  test('the generated code declares the keys with the String placeholder, '
      'and still supports English only', () {
    final generated = File(
      'lib/l10n/gen/app_localizations.dart',
    ).readAsStringSync();
    final english = File(
      'lib/l10n/gen/app_localizations_en.dart',
    ).readAsStringSync();
    expect(generated, contains('String get youAboutSectionTitle;'));
    expect(generated, contains('String youAboutVersion(String version);'));
    expect(english, contains("String get youAboutSectionTitle => 'About';"));
    expect(english, contains("return 'Version \$version';"));
    expect(AppLocalizations.supportedLocales, const [Locale('en')]);
  });

  group('P3-1: the wellbeing disclaimer', () {
    test('the catalogue holds the three messages last, with exactly the '
        'founder-approved English, a description each and no placeholder', () {
      final c = arb();
      final keys = [
        for (final k in c.keys)
          if (!k.startsWith('@')) k,
      ];
      expect(keys.skip(keys.length - 3).toList(), p31DisclaimerKeys);
      expect(p31DisclaimerEnglish.keys.toList(), p31DisclaimerKeys);
      for (final MapEntry(:key, :value) in p31DisclaimerEnglish.entries) {
        expect(c[key], value, reason: key);
        final meta = c['@$key']! as Map<String, Object?>;
        expect(meta.keys, ['description'], reason: key);
        expect(
          (meta['description']! as String).length,
          greaterThan(60),
          reason: '$key needs a description a translator can act on',
        );
        expect(value, isNot(contains('{')), reason: key);
      }
      // The earlier About words are untouched.
      expect(c['youAboutSectionTitle'], 'About');
      expect(c['youAboutVersion'], 'Version {version}');
      expect(c['brandName'], 'THIRTY');
    });

    test('every device language gets the same English words (G-5C)', () {
      for (final locale in const [
        Locale('en'),
        Locale('en', 'GB'),
        Locale('fr'),
        Locale('nl', 'BE'),
        Locale('es', 'ES'),
        Locale('de'),
        Locale('it'),
        Locale('ja'),
        Locale('ar'),
      ]) {
        final l = thirtyLocalizationsFor(locale);
        expect(l, isA<AppLocalizationsEn>(), reason: '$locale');
        expect(
          l.youAboutWellbeingTitle,
          p31DisclaimerEnglish['youAboutWellbeingTitle'],
          reason: '$locale',
        );
        expect(
          l.youAboutWellbeingBody,
          p31DisclaimerEnglish['youAboutWellbeingBody'],
          reason: '$locale',
        );
        expect(
          l.youAboutWellbeingConsult,
          p31DisclaimerEnglish['youAboutWellbeingConsult'],
          reason: '$locale',
        );
      }
    });

    testWidgets('the card reads the three from the catalogue, each its own '
        'node after the brand and version, the title a heading, none '
        'actionable', (tester) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.localesTestValue = const [Locale('fr', 'FR')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: thirtyLocalizationsDelegates,
          supportedLocales: thirtyReleaseLocales,
          localeListResolutionCallback: thirtyLocaleListResolution,
          home: const Scaffold(body: YouAboutCard()),
        ),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(YouAboutCard)),
      );
      expect(l10n, isA<AppLocalizationsEn>());
      for (final text in [
        l10n.youAboutWellbeingTitle,
        l10n.youAboutWellbeingBody,
        l10n.youAboutWellbeingConsult,
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
        final node = tester.getSemantics(find.text(text));
        expect(node.label, text, reason: text);
        expect(node.getSemanticsData().actions, 0, reason: text);
      }
      expect(
        tester
            .getSemantics(find.text(l10n.youAboutWellbeingTitle))
            .getSemanticsData()
            .flagsCollection
            .isHeader,
        isTrue,
      );
      // The brand and version are still one merged node, first.
      expect(
        tester
            .getSemantics(find.text('Version ${ReleaseInfo.appVersion}'))
            .label,
        'THIRTY\nVersion ${ReleaseInfo.appVersion}',
      );
      semantics.dispose();
    });

    test('the generated code declares the three getters, with the approved '
        'English', () {
      final generated = File(
        'lib/l10n/gen/app_localizations.dart',
      ).readAsStringSync();
      final english = File(
        'lib/l10n/gen/app_localizations_en.dart',
      ).readAsStringSync();
      for (final key in p31DisclaimerKeys) {
        expect(generated, contains('String get $key;'), reason: key);
        expect(english, contains('String get $key =>'), reason: key);
      }
      final en = lookupAppLocalizations(const Locale('en'));
      expect(en.youAboutWellbeingTitle, 'About your wellbeing');
      expect(
        en.youAboutWellbeingBody,
        p31DisclaimerEnglish['youAboutWellbeingBody'],
      );
      expect(
        en.youAboutWellbeingConsult,
        p31DisclaimerEnglish['youAboutWellbeingConsult'],
      );
    });
  });
}
