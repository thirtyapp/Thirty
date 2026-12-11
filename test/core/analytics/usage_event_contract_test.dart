import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_event.dart';
import 'package:thirty/core/analytics/usage_event_contract.dart';
import 'package:thirty/core/premium/entitlement_status.dart';
import 'package:thirty/features/home/domain/recommendation_engine.dart';
import 'package:thirty/features/personal_circle/domain/spoken_cues.dart';

/// The frozen 18-event contract (`04_…` Revision 2), I-2's parts of E-01…E-05,
/// E-11, E-13 and E-24. Cross-layer parity with the SQL and Edge copies
/// (the rest of E-02) is I-4's: they don't exist yet.

/// One instance of every event, in contract order.
const all18 = <UsageEvent>[
  SharingStarted(),
  AppOpened(),
  CircleOffered(UsageTimeWindow.upTo30, UsageCircleKind.stage),
  CircleReplaced(),
  CircleStarted(UsageCircleKind.kept),
  CircleClosed(UsageCircleKind.composed),
  ReflectionAnswered(),
  PremiumOfferViewed(UsageOfferEntry.insights),
  PurchaseResult(UsagePurchaseOutcome.userCancelled),
  RestoreResult(UsageRestoreOutcome.notFound),
  PlanStarted(),
  InsightsViewed(),
  InsightApplied(),
  VoicePreviewed(UsageVoice.heather),
  VoiceSelected(UsageVoice.locke),
  VoiceChanged(UsageVoice.milo, UsageVoice.brittney),
  GuidedCircleStarted(UsageGuidedVoice.none),
  GuidedCircleCompleted(UsageGuidedVoice.milo),
];

const envelope = UsageEnvelope(
  eventId: '0f8fad5b-d9cb-469f-a165-70867728950e',
  localDate: '2027-01-10',
  appVersion: '1.7.0+14',
  buildChannel: UsageBuildChannel.closedTest,
  premiumState: UsagePremiumState.unknown,
);

const goldenDir = 'test/core/analytics/goldens';

void main() {
  test('E-24: the names, key sets and envelope equal the frozen Revision 1 '
      'list exactly — 18 names, no added key', () {
    final golden = jsonDecode(
      File('$goldenDir/usage_event_contract_v1.json').readAsStringSync(),
    );
    expect(golden['envelope'], usageEnvelopeFields);
    expect(golden['events'], {
      for (final MapEntry(:key, :value) in usageEventContract.entries)
        key: value,
    });
    expect(usageEventContract, hasLength(18));
    expect(golden['values'], {
      for (final MapEntry(:key, :value) in usageFieldValues.entries)
        key: (value.toList()..sort()),
      'voice_id (guided)': [for (final v in UsageGuidedVoice.values) v.wire]
        ..sort(),
      'premium_state': [for (final v in UsagePremiumState.values) v.wire]
        ..sort(),
      'build_channel': [for (final v in UsageBuildChannel.values) v.wire]
        ..sort(),
    });
  });

  test('E-01: the 18 serialized bodies are byte-equal to their goldens, '
      'each exactly the envelope plus its contract keys', () {
    final golden = File(
      '$goldenDir/usage_event_bodies_v1.json',
    ).readAsStringSync();
    final bodies = [for (final e in all18) usageEventBody(e, envelope)];
    expect('${const JsonEncoder.withIndent('  ').convert(bodies)}\n', golden);
    for (final body in bodies) {
      final name = body['event_name']! as String;
      expect(body.keys.toSet(), {
        ...usageEnvelopeFields,
        ...usageEventContract[name]!,
      });
      expect(isValidUsageEventBody(body), isTrue, reason: name);
    }
  });

  test('E-02 (Dart half): the sealed model and the contract name the same '
      '18 events with the same keys', () {
    expect({for (final e in all18) e.name}, usageEventContract.keys.toSet());
    for (final e in all18) {
      expect(
        e.fields.keys.toList(),
        usageEventContract[e.name],
        reason: e.name,
      );
    }
    // Every subclass of the sealed type appears in all18 (the source has
    // exactly 18 `final class … extends UsageEvent`).
    final source = File(
      'lib/core/analytics/usage_event.dart',
    ).readAsStringSync();
    final classes = RegExp(
      r'^final class (\w+) extends UsageEvent',
      multiLine: true,
    ).allMatches(source).map((m) => m.group(1)).toSet();
    expect(classes, {for (final e in all18) e.runtimeType.toString()});
  });

  test('E-05: no event class has a String, int, double, num, bool, Map, '
      'List, Object or dynamic field — closed enums only', () {
    final source = File(
      'lib/core/analytics/usage_event.dart',
    ).readAsStringSync();
    final fields = RegExp(
      r'^\s+final (\S+) \w+;',
      multiLine: true,
    ).allMatches(source).map((m) => m.group(1)!).toSet();
    expect(fields, {
      'UsageTimeWindow',
      'UsageCircleKind',
      'UsageOfferEntry',
      'UsagePurchaseOutcome',
      'UsageRestoreOutcome',
      'UsageVoice',
      'UsageGuidedVoice',
      'String', // only the enums' own `wire` constant
    });
    // The only String fields are the enums' `wire` values.
    expect(
      RegExp(
        r'final String (\w+);',
      ).allMatches(source).map((m) => m.group(1)).toSet(),
      {'wire'},
    );
  });

  test('the validator rejects every deviation from the contract', () {
    final good = usageEventBody(all18[2], envelope);
    Map<String, Object> with_(String k, Object v) => {...good, k: v};
    Map<String, Object> without(String k) => {...good}..remove(k);
    for (final bad in <Object?>[
      null,
      'circle_offered',
      with_('intention', 'calm'),
      with_('activity_id', 'walk'),
      with_('tester_id', 'x'),
      without('circle_kind'),
      without('event_id'),
      with_('time_window', 'about45'),
      with_('circle_kind', 'paced'),
      with_('schema_version', 2),
      with_('schema_version', '1'),
      with_('local_date', '2027-02-30'),
      with_('local_date', '2027-01-10T10:00'),
      with_('app_version', 'dev'),
      with_('build_channel', 'debug'),
      with_('premium_state', 'free'),
      with_('event_id', 'not-a-uuid'),
      with_('event_name', 'recommendation_shown'),
      with_('event_name', 'insight_shown'),
      usageEventBody(
        const VoiceChanged(UsageVoice.milo, UsageVoice.milo),
        envelope,
      ),
      {...usageEventBody(all18[13], envelope), 'voice_id': 'none'},
    ]) {
      expect(isValidUsageEventBody(bad), isFalse, reason: '$bad');
    }
    expect(
      isValidUsageEventBody(usageEventBody(all18[16], envelope)),
      isTrue,
      reason: 'guided events allow none',
    );
  });

  test('E-11: premium_state — initializing and unavailable are unknown, '
      'never Free', () {
    expect(
      usagePremiumState(EntitlementStatus.active),
      UsagePremiumState.active,
    );
    expect(
      usagePremiumState(EntitlementStatus.inactive),
      UsagePremiumState.inactive,
    );
    expect(
      usagePremiumState(EntitlementStatus.initializing),
      UsagePremiumState.unknown,
    );
    expect(
      usagePremiumState(EntitlementStatus.unavailable),
      UsagePremiumState.unknown,
    );
  });

  test('outcome mappings are exactly PurchaseOutcome and RestoreOutcome', () {
    expect({
      for (final o in PurchaseOutcome.values) usagePurchaseOutcome(o),
    }, UsagePurchaseOutcome.values.toSet());
    expect({
      for (final o in RestoreOutcome.values) usageRestoreOutcome(o),
    }, UsageRestoreOutcome.values.toSet());
  });

  test('wire values match the product\'s own: TimeWindow names and the four '
      'shipped voice IDs', () {
    expect(
      [for (final w in UsageTimeWindow.values) w.wire],
      [for (final w in TimeWindow.values) w.name],
    );
    expect(
      [for (final v in UsageVoice.values) v.wire],
      [for (final v in ThirtyVoice.values) v.id],
    );
  });

  group('import guards (E-03, E-04) and legacy names (E-13)', () {
    final files = {
      for (final f in Directory('lib/core/analytics').listSync())
        if (f is File) f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
    };

    test('E-03: no analytics file imports a product domain that could leak a '
        'need, activity, Plan, Insight, journal or name', () {
      const forbidden = [
        'activity_catalog.dart',
        'circle_plan.dart',
        'insight.dart',
        'circle_journal.dart',
        'first_name_provider.dart',
        'suggestion_preferences.dart',
        'recommendation_engine.dart',
        'recommendation_provider.dart',
        'spoken_cues.dart',
        'features/',
      ];
      for (final MapEntry(key: path, value: text) in files.entries) {
        for (final line
            in text.split('\n').where((l) => l.startsWith('import '))) {
          for (final f in forbidden) {
            expect(line.contains(f), isFalse, reason: '$path: $line');
          }
        }
      }
    });

    test('E-04: no billing SDK import, and no billing identifiers', () {
      for (final MapEntry(key: path, value: text) in files.entries) {
        expect(text, isNot(contains('purchases_flutter')), reason: path);
        expect(text.toLowerCase(), isNot(contains('revenuecat')), reason: path);
        for (final id in [
          'appUserID',
          'orderId',
          'purchaseToken',
          'productIdentifier',
        ]) {
          expect(text, isNot(contains(id)), reason: path);
        }
      }
    });

    test('E-13: no legacy event name can be produced', () {
      const legacy = [
        'recommendation_shown',
        'circle_attempt_reported',
        'circle_usefulness_reported',
        'onboarding_completed',
        'stage_guided',
        'plan_review_seen',
        'insight_shown',
      ];
      for (final name in legacy) {
        expect(usageEventContract.containsKey(name), isFalse);
        for (final MapEntry(key: path, value: text) in files.entries) {
          expect(text, isNot(contains("'$name'")), reason: path);
        }
      }
    });
  });
}
