import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/widgets/thirty_button.dart';
import 'package:thirty/features/home/application/activity_catalog.dart';
import 'package:thirty/features/home/application/first_breath_provider.dart';
import 'package:thirty/features/home/application/phase_d_retirement.dart';
import 'package:thirty/features/home/application/recommendation_provider.dart';
import 'package:thirty/features/home/application/v1_premium_retirement.dart';
import 'package:thirty/features/home/presentation/home_page.dart';
import 'package:thirty/features/home/presentation/widgets/circle_hero.dart';
import 'package:thirty/features/onboarding/application/onboarding_keys.dart';
import 'package:thirty/features/onboarding/application/persisted_key_registry.dart';
import 'package:thirty/features/settings/application/first_name_provider.dart';

import '../../l10n/support/onboarding_g01_keys.dart';
import 'support/onboarding_harness.dart';

/// G-01 as amended by the founder on 2026-11-29 (D-ON-2, Option 4): there
/// is **no separate first-Circle cue for T2**. A new user's first running
/// Circle is exactly an existing user's — same layout, same controls, no
/// SnackBar, banner, dialog or inline line — and every control on the
/// first screen stays reachable. The Welcome carries the message that a
/// Circle can be closed whenever the user likes.

final _now = DateTime(2026, 9, 30, 8);

/// Today's Circle under way since 07:55, for [activity] offered on [need].
Map<String, Object> _running(Intention need, ActivityId activity) => {
  v1PremiumRetiredKey: true,
  phaseDPremiumRetiredKey: true,
  firstNamePromptSeenKey: true,
  recommendationDayKey: '2026-09-30',
  recommendationIntentionKey: need.name,
  recommendationActivityIdKey: activity.name,
  firstBreathLastPlayedDateKey: '2026-09-30',
  recommendationStatusKey: 'started',
  recommendationStartedAtKey: DateTime(2026, 9, 30, 7, 55).toIso8601String(),
};

/// Two live activities per need — the cases the SnackBar was measured on.
final _cases = [
  for (final need in Intention.values)
    for (final activity in legacySelectorPool(
      need,
      allowSafetyPending: false,
    ).take(2))
      (need, activity),
];

const _viewports = [
  ('a Galaxy S25 (411×804 usable)', Size(411, 804), 1.0),
  ('a 360×680 phone', Size(360, 680), 1.0),
  ('a Galaxy S25 at 200% text', Size(411, 804), 2.0),
];

Finder get _controls => find.descendant(
  of: find.byType(HomePage),
  matching: find.byWidgetPredicate(
    (w) => w is ButtonStyleButton || w is IconButton || w is ThirtyButton,
  ),
);

/// Every control whose centre is inside Home's scroll viewport: its rect.
List<Rect> _onScreenControls(WidgetTester tester) {
  final viewport = tester.getRect(
    find
        .descendant(
          of: find.byType(HomePage),
          matching: find.byType(SingleChildScrollView),
        )
        .first,
  );
  return [
    for (final element in _controls.evaluate())
      if (viewport.contains(
        tester.getRect(find.byElementPredicate((e) => e == element)).center,
      ))
        tester.getRect(find.byElementPredicate((e) => e == element)),
  ];
}

/// Whether a tap at [element]'s centre reaches [element] itself — nothing
/// laid over it intercepts it.
bool _reachable(WidgetTester tester, Element element) {
  final box = element.renderObject! as RenderBox;
  final centre = box.localToGlobal(box.size.center(Offset.zero));
  final result = tester.hitTestOnBinding(centre);
  bool within(Object target) {
    if (target is! RenderObject) return false;
    for (RenderObject? node = target; node != null; node = node.parent) {
      if (identical(node, box)) return true;
    }
    return false;
  }

  return result.path.any((entry) => within(entry.target));
}

void main() {
  setUpAll(loadRealFonts);

  test('the catalogue and the registry hold no first-Circle cue: no message, '
      'no persisted flag', () {
    final arb =
        jsonDecode(File('lib/l10n/arb/app_en.arb').readAsStringSync())
            as Map<String, Object?>;
    expect(
      arb.keys.where((k) => k.toLowerCase().contains('cue')),
      isEmpty,
      reason: 'G-01 adds only the Welcome\'s three messages',
    );
    expect(arb.keys.where((k) => k.startsWith('welcome')), onboardingG01Keys);
    expect(persistedKeyRegistry.keys.where((k) => k.contains('cue')), isEmpty);
    expect(
      persistedKeyRegistry.entries
          .where((e) => e.value == PersistedKeyClass.onboardingProgress)
          .map((e) => e.key),
      [onboardingWelcomeSeenKey],
    );
  });

  test('the Welcome still says a Circle can be closed whenever you like', () {
    expect(
      onboardingG01English['welcomeBody'],
      contains('you can close it whenever you like'),
    );
  });

  for (final (name, size, textScale) in _viewports) {
    for (final (need, activity) in _cases) {
      testWidgets('${need.name}/${activity.name} on $name: a new user\'s first '
          'running Circle is an existing user\'s — no cue or overlay, the '
          'same layout, every on-screen control reachable', (tester) async {
        // An existing user: Today's Circle under way, no onboarding flag.
        final existing = await launch(
          tester,
          values: _running(need, activity),
          size: size,
          textScale: textScale,
          now: _now,
        );
        expect(existing.welcomeNeeded, isFalse);
        final circle = tester.getRect(find.byType(CircleHero));
        final close = tester.getRect(
          find.widgetWithText(ThirtyButton, 'Close Circle'),
        );
        final controls = _onScreenControls(tester);

        // A new user who passed the Welcome, on their first Circle.
        final first = await launch(
          tester,
          values: {..._running(need, activity), onboardingWelcomeSeenKey: true},
          size: size,
          textScale: textScale,
          now: _now,
        );
        expect(first.welcomeNeeded, isFalse);
        // Long enough for any SnackBar or visibility dwell to have shown.
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();

        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(MaterialBanner), findsNothing);
        expect(find.byType(Dialog), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        expect(tester.takeException(), isNull);

        expect(tester.getRect(find.byType(CircleHero)), circle);
        expect(
          tester.getRect(find.widgetWithText(ThirtyButton, 'Close Circle')),
          close,
        );
        expect(_onScreenControls(tester), controls);
        // At default text size Close and the card's controls are on the
        // first screen; at 200 % they sit below it, for everyone alike.
        if (textScale == 1) expect(controls, isNotEmpty);
        for (final element in _controls.evaluate()) {
          final rect = tester.getRect(
            find.byElementPredicate((e) => e == element),
          );
          if (!controls.contains(rect)) continue;
          expect(_reachable(tester, element), isTrue, reason: '$rect');
        }

        // Scrolled to, Close is reachable and nothing lies over it.
        final closeButton = find.widgetWithText(ThirtyButton, 'Close Circle');
        await tester.ensureVisible(closeButton);
        await tester.pumpAndSettle();
        expect(_reachable(tester, closeButton.evaluate().single), isTrue);

        final stored = await persisted(first.disk);
        expect(stored.keys.where((k) => k.contains('cue')), isEmpty);
        expect(
          writesTo(first.disk).where((w) => w.contains('onboarding')),
          isEmpty,
          reason: 'onboarding writes nothing on Today',
        );
      });
    }
  }
}
