import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/branding/thirty_brand_lockup.dart';
import 'package:thirty/core/routing/app_router.dart';
import 'package:thirty/core/routing/app_shell.dart';
import 'package:thirty/core/storage/legacy_telemetry_retirement.dart';
import 'package:thirty/core/widgets/thirty_button.dart';
import 'package:thirty/features/home/application/phase_d_retirement.dart';
import 'package:thirty/features/home/application/v1_premium_retirement.dart';
import 'package:thirty/features/home/presentation/home_page.dart';
import 'package:thirty/features/home/presentation/widgets/daily_intention_prompt.dart';
import 'package:thirty/features/onboarding/application/onboarding_keys.dart';
import 'package:thirty/features/onboarding/application/persisted_key_registry.dart';
import 'package:thirty/features/onboarding/presentation/welcome_page.dart';
import 'package:thirty/features/settings/application/first_name_provider.dart';
import 'package:thirty/features/settings/presentation/first_name_question_page.dart';
import 'package:thirty/features/settings/presentation/widgets/first_use_world_window.dart';

import '../../l10n/support/onboarding_g01_keys.dart';
import '../../support/r8_fault_disk.dart';
import 'support/onboarding_harness.dart';

/// G-01 acceptance (pre-release product gap register §2 G-01; task tests
/// 1–9, 11, 14–16): the Welcome on a first start only, then the optional
/// name question, then Today — resumed correctly after a kill, never shown
/// to someone already using THIRTY, and never touching their records.

final _heading = onboardingG01English['welcomeHeading']!;
final _body = onboardingG01English['welcomeBody']!;

Finder get _welcome => find.byType(WelcomePage);
Finder get _question => find.byType(FirstNameQuestionPage);
Finder get _welcomeContinue => find.descendant(
  of: _welcome,
  matching: find.widgetWithText(ThirtyButton, 'Continue'),
);

/// The bootstrap's two markers, as every install has them once it ran.
const _bootstrapped = <String, Object>{
  v1PremiumRetiredKey: true,
  phaseDPremiumRetiredKey: true,
};

/// Every non-empty label TalkBack would reach, in its reading order.
List<String> _readingOrder(WidgetTester tester, Finder page) {
  final root = tester
      .renderObject(page)
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  final out = <String>[];
  void visit(SemanticsNode node) {
    final label = node.getSemanticsData().label;
    if (label.isNotEmpty) out.add(label);
    for (final child in node.debugListChildrenInOrder(
      DebugSemanticsDumpOrder.traversalOrder,
    )) {
      visit(child);
    }
  }

  visit(root);
  return out;
}

void _expectWelcomeOnly() {
  expect(_welcome, findsOneWidget);
  expect(_question, findsNothing);
  expect(find.byType(HomePage), findsNothing);
  expect(find.byType(AppShell), findsNothing);
}

void _expectNoWelcome() {
  expect(_welcome, findsNothing);
  expect(find.text(_heading), findsNothing);
}

/// A class A or B key of [persistedKeyRegistry].
bool _isEvidence(String key) => switch (persistedKeyRegistry[key]) {
  PersistedKeyClass.userRecord || PersistedKeyClass.priorUse => true,
  _ => false,
};

void main() {
  setUpAll(loadRealFonts);

  group('firstUseRedirect with the Welcome (pure)', () {
    test('outstanding: every location leads to the Welcome, whatever the '
        'name question\'s state', () {
      for (final promptSeen in [false, true]) {
        for (final location in [
          '/',
          '/plans',
          '/insights',
          '/settings',
          '/premium',
          firstNameQuestionLocation,
        ]) {
          expect(
            firstUseRedirect(
              welcomeOutstanding: true,
              promptSeen: promptSeen,
              location: location,
            ),
            WelcomePage.location,
          );
        }
        expect(
          firstUseRedirect(
            welcomeOutstanding: true,
            promptSeen: promptSeen,
            location: WelcomePage.location,
          ),
          isNull,
        );
      }
    });

    test('passed: the Welcome\'s location leads on — to the name question '
        'until it is resolved, then to Today; nothing else changes', () {
      expect(
        firstUseRedirect(promptSeen: false, location: WelcomePage.location),
        firstNameQuestionLocation,
      );
      expect(
        firstUseRedirect(promptSeen: true, location: WelcomePage.location),
        '/',
      );
      for (final location in ['/', '/plans', '/settings', '/premium']) {
        expect(
          firstUseRedirect(promptSeen: false, location: location),
          firstNameQuestionLocation,
        );
        expect(firstUseRedirect(promptSeen: true, location: location), isNull);
      }
    });
  });

  group('a fresh install, through the real bootstrap', () {
    testWidgets('1. the Welcome comes first: the bootstrap writes only its '
        'two markers, which are never evidence, and the start writes no '
        'user record', (tester) async {
      final run = await launch(tester);
      expect(run.welcomeNeeded, isTrue);
      _expectWelcomeOnly();
      expect(find.text(_heading), findsOneWidget);
      expect(find.text(_body), findsOneWidget);
      expect(find.byType(FirstUseWorldWindow), findsOneWidget);
      final stored = await persisted(run.disk);
      expect(stored.keys, containsAll(_bootstrapped.keys));
      expect(stored.keys.where(_isEvidence), isEmpty);
      expect(stored.containsKey(onboardingWelcomeSeenKey), isFalse);
    });

    testWidgets('2–3. Continue → the optional name question → Skip → Today, '
        'where the first Circle can be begun at once', (tester) async {
      final run = await launch(tester);
      await tester.tap(_welcomeContinue);
      await tester.pumpAndSettle();
      expect(_welcome, findsNothing);
      expect(_question, findsOneWidget);
      expect(find.text('Skip for now'), findsOneWidget);

      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      expect(_question, findsNothing);
      expect(find.byType(HomePage), findsOneWidget);
      expect(run.container.read(firstNameProvider), isNull);

      await tester.tap(find.bySemanticsLabel('Begin today’s Circle'));
      await tester.pumpAndSettle();
      expect(find.byType(DailyIntentionPrompt), findsOneWidget);
      expect(find.text('What would help most today?'), findsOneWidget);

      final stored = await persisted(run.disk);
      expect(stored[onboardingWelcomeSeenKey], isTrue);
      expect(stored[firstNamePromptSeenKey], isTrue);
      expect(stored.containsKey(firstNameKey), isFalse);
    });

    testWidgets('Continue → a name saved through the existing question, '
        'unchanged', (tester) async {
      final run = await launch(tester);
      await tester.tap(_welcomeContinue);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '  Sam ');
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: _question,
          matching: find.widgetWithText(ThirtyButton, 'Continue'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);
      expect((await persisted(run.disk))[firstNameKey], 'Sam');
    });

    testWidgets('4. a kill before Continue: the Welcome again, from exactly '
        'the store the first start left', (tester) async {
      final first = await launch(tester);
      _expectWelcomeOnly();
      final left = await persisted(first.disk);

      final second = await launch(tester, values: left);
      expect(second.welcomeNeeded, isTrue);
      _expectWelcomeOnly();
      expect(await persisted(second.disk), left);
    });

    testWidgets('5. a kill after Continue: never the Welcome again — the name '
        'question, then after Skip, Today', (tester) async {
      final first = await launch(tester);
      await tester.tap(_welcomeContinue);
      await tester.pumpAndSettle();
      expect(_question, findsOneWidget);

      final second = await launch(tester, values: await persisted(first.disk));
      expect(second.welcomeNeeded, isFalse);
      _expectNoWelcome();
      expect(_question, findsOneWidget);
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();

      final third = await launch(tester, values: await persisted(second.disk));
      expect(third.welcomeNeeded, isFalse);
      _expectNoWelcome();
      expect(_question, findsNothing);
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('Continue the store refuses: not claimed — the user goes on '
        'now, and the Welcome shows again on the next start', (tester) async {
      final disk = FaultDisk()
        ..fail(onboardingWelcomeSeenKey, DiskFault.returnsFalse);
      final first = await launch(tester, disk: disk);
      await tester.tap(_welcomeContinue);
      await tester.pumpAndSettle();
      expect(_question, findsOneWidget);
      expect(first.prefs.containsKey(onboardingWelcomeSeenKey), isFalse);

      final second = await launch(tester, values: await persisted(disk));
      expect(second.welcomeNeeded, isTrue);
      _expectWelcomeOnly();
    });

    testWidgets('the Welcome replaces the stack: Back from the name question '
        'or Today never returns to it', (tester) async {
      final run = await launch(tester);
      expect(run.router.canPop(), isFalse);
      await tester.tap(_welcomeContinue);
      await tester.pumpAndSettle();
      expect(run.router.canPop(), isFalse);
      run.router.go(WelcomePage.location);
      await tester.pumpAndSettle();
      expect(_welcome, findsNothing);
      expect(_question, findsOneWidget);
    });

    testWidgets('while outstanding, no other location is reachable', (
      tester,
    ) async {
      final run = await launch(tester);
      for (final location in ['/settings', '/plans', '/premium', '/history']) {
        run.router.go(location);
        await tester.pumpAndSettle();
        _expectWelcomeOnly();
      }
    });

    testWidgets('11. onboarding fabricates nothing: after the Welcome and a '
        'skipped name, the store holds only the bootstrap\'s and analytics\' '
        'housekeeping and the two first-use flags', (tester) async {
      final run = await launch(tester);
      await tester.tap(_welcomeContinue);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      final stored = await persisted(run.disk);
      for (final key in stored.keys) {
        expect(
          persistedKeyRegistry[key] == PersistedKeyClass.internal ||
              key == onboardingWelcomeSeenKey ||
              key == firstNamePromptSeenKey,
          isTrue,
          reason: key,
        );
      }
    });
  });

  group('someone already using THIRTY never sees the Welcome', () {
    testWidgets('6. an existing user who skipped the name question: Today, '
        'and nothing about them changes', (tester) async {
      final values = {..._bootstrapped, firstNamePromptSeenKey: true};
      final run = await launch(tester, values: values);
      expect(run.welcomeNeeded, isFalse);
      _expectNoWelcome();
      expect(find.byType(HomePage), findsOneWidget);
      final stored = await persisted(run.disk);
      expect(stored[firstNamePromptSeenKey], isTrue);
      expect(stored.containsKey(onboardingWelcomeSeenKey), isFalse);
      // No class A or B key was written or removed by this start.
      expect(
        writesTo(
          run.disk,
        ).where((w) => _isEvidence(w.substring(w.indexOf(' ') + 1))),
        isEmpty,
      );
    });

    // 7–8. Each record alone — corrupt, of the wrong type, or set aside as
    // unreadable — is evidence by its presence alone, and no byte of it
    // changes: the start-up decision writes nothing at all.
    for (final MapEntry(:key, :value) in persistedKeyRegistry.entries) {
      if (value != PersistedKeyClass.userRecord &&
          value != PersistedKeyClass.priorUse) {
        continue;
      }
      // I-1: the retired usage-data choice is removed at start-up, so the
      // Welcome is recorded instead; its own case follows this loop.
      if (retiredLegacyTelemetryKeys.contains(key)) continue;
      for (final (shape, stored) in [
        ('corrupt text', '{not json'),
        ('the wrong type', 7),
      ]) {
        testWidgets('$key alone ($shape): no Welcome, and the start-up '
            'decision writes nothing', (tester) async {
          final values = {..._bootstrapped, key: stored};
          final run = await launch(tester, values: values, settle: false);
          expect(run.welcomeNeeded, isFalse, reason: key);
          await tester.pumpAndSettle();
          _expectNoWelcome();
          final after = await persisted(run.disk);
          expect(after.containsKey(onboardingWelcomeSeenKey), isFalse);
          // The bootstrap is a no-op here (its markers are set), so the
          // record is exactly as stored — retired V1 records aside, which
          // only ever exist before their own retirement.
          if (!retiredV1PremiumKeys.contains(key)) {
            expect(after[key], stored, reason: key);
          }
        });
      }
    }
  });

  group('I-1: the retired usage-data choice alone', () {
    for (final (shape, stored) in [
      ('corrupt text', '{not json'),
      ('the wrong type', 7),
      ('on', true),
    ]) {
      testWidgets('($shape): no Welcome; the choice is retired unread and '
          'the Welcome recorded as passed', (tester) async {
        final values = {..._bootstrapped, legacyTelemetryConsentKey: stored};
        final run = await launch(tester, values: values, settle: false);
        expect(run.welcomeNeeded, isFalse);
        await tester.pumpAndSettle();
        _expectNoWelcome();
        final after = await persisted(run.disk);
        expect(after.containsKey(legacyTelemetryConsentKey), isFalse);
        expect(after[onboardingWelcomeSeenKey], isTrue);
      });
    }
  });

  group('class C and D keys alone are never evidence', () {
    testWidgets('9. bootstrap markers, analytics housekeeping, the first-'
        'breath date, QA keys and unknown SDK keys: the Welcome', (
      tester,
    ) async {
      final values = <String, Object>{
        for (final MapEntry(:key, :value) in persistedKeyRegistry.entries)
          if (value == PersistedKeyClass.internal) key: 'x',
        v1PremiumRetiredKey: true,
        phaseDPremiumRetiredKey: true,
        'sb-project-auth-token': '{}',
        'scheduled_notifications': '[]',
        'some_future_sdk_key': 3,
      };
      final run = await launch(tester, values: values);
      expect(run.welcomeNeeded, isTrue);
      _expectWelcomeOnly();
    });
  });

  test('detection reads presence only: the decision\'s own code holds no '
      'value read, parse or write', () {
    final registry = File(
      'lib/features/onboarding/application/persisted_key_registry.dart',
    ).readAsStringSync();
    final detection = registry.substring(
      registry.indexOf('bool hasExistingUserEvidence('),
    );
    expect(detection, contains('prefs.containsKey(key)'));
    expect(
      detection,
      isNot(matches(RegExp(r'prefs\.(get|set|remove|reload|clear)'))),
    );
    final provider = File(
      'lib/features/onboarding/application/onboarding_provider.dart',
    ).readAsStringSync();
    final needed = provider.substring(
      provider.indexOf('bool welcomeNeeded('),
      provider.indexOf('final welcomeNeededAtStartupProvider'),
    );
    expect(
      needed,
      isNot(matches(RegExp(r'prefs\.(get|set|remove|reload|clear)'))),
    );
  });

  group('the Welcome itself', () {
    testWidgets('14. one pass-through screen: no language control, no '
        'account, Premium, permission or voice question, no medical line, '
        'and English only', (tester) async {
      await launch(tester);
      expect(find.byType(ThirtyButton), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(DropdownButton<Locale>), findsNothing);
      expect(find.byType(PopupMenuButton<Locale>), findsNothing);
      expect(find.byType(Switch), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      final words = [
        for (final t in tester.widgetList<Text>(
          find.descendant(of: _welcome, matching: find.byType(Text)),
        ))
          t.data ?? t.textSpan?.toPlainText() ?? '',
      ].join(' ');
      for (final forbidden in [
        RegExp('language', caseSensitive: false),
        RegExp('premium', caseSensitive: false),
        RegExp('account|sign in|log in', caseSensitive: false),
        RegExp('notification|remind', caseSensitive: false),
        RegExp('voice', caseSensitive: false),
        RegExp('medical|doctor|advice', caseSensitive: false),
        RegExp('analytics|usage data', caseSensitive: false),
        RegExp(r'\bage\b|years old', caseSensitive: false),
      ]) {
        expect(words, isNot(contains(forbidden)), reason: '$forbidden');
      }
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.supportedLocales, [const Locale('en')]);
    });

    testWidgets('15. TalkBack reads it in order: THIRTY, the heading (a '
        'heading), the body, then Continue (a button of at least 48dp)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await launch(tester);
      // The lockup is one stop — the name, then its tagline — exactly as on
      // the name question that follows.
      expect(_readingOrder(tester, _welcome), [
        'THIRTY\n${ThirtyBrandLockup.tagline}',
        _heading,
        _body,
        'Continue',
      ]);
      expect(
        tester.getSemantics(find.text(_heading)),
        matchesSemantics(label: _heading, isHeader: true),
      );
      expect(
        tester.getSemantics(_welcomeContinue),
        isSemantics(
          label: 'Continue',
          isButton: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
        ),
      );
      expect(tester.getSize(_welcomeContinue).height, greaterThanOrEqualTo(48));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });

    for (final (name, size) in [
      ('a 360×740 phone', const Size(360, 740)),
      ('a Galaxy S25 (411×891)', const Size(411, 891)),
    ]) {
      testWidgets('16. 200% text on $name: nothing clips or overflows, and '
          'Continue is reached and works', (tester) async {
        await launch(tester, size: size, textScale: 2);
        expect(tester.takeException(), isNull);
        expect(find.text(_heading), findsOneWidget);
        expect(find.text(_body), findsOneWidget);
        // Built lazily below the first screen at this size: scrolled to, as
        // a finger or TalkBack would, then brought fully into view.
        await tester.scrollUntilVisible(
          _welcomeContinue,
          100,
          scrollable: find
              .descendant(of: _welcome, matching: find.byType(Scrollable))
              .first,
        );
        await tester.ensureVisible(_welcomeContinue);
        await tester.pumpAndSettle();
        final screen = Offset.zero & tester.view.physicalSize;
        final button = tester.getRect(_welcomeContinue);
        expect(screen.contains(button.topCenter), isTrue);
        expect(
          screen.contains(button.bottomCenter - const Offset(0, 1)),
          isTrue,
        );
        await tester.tap(_welcomeContinue);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(_question, findsOneWidget);
      });
    }

    testWidgets('16. reduced motion: the Welcome is still — no animation '
        'runs, and nothing waits on one', (tester) async {
      await launch(tester, disableAnimations: true, settle: false);
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text(_heading), findsOneWidget);
      await tester.tap(_welcomeContinue);
      await tester.pumpAndSettle();
      expect(_question, findsOneWidget);
    });
  });
}
