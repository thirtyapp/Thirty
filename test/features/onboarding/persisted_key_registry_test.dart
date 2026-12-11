import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/features/home/application/v1_premium_retirement.dart';
import 'package:thirty/features/onboarding/application/onboarding_keys.dart';
import 'package:thirty/features/onboarding/application/persisted_key_registry.dart';

/// G-01 acceptance test 9 (pre-release product gap register §2): one
/// registry classifies every key THIRTY persists, so a future user-data key
/// can never fall into class D unnoticed.
///
/// A persisted key is declared in `lib/` as a top-level `const …Key = '…'`
/// (private ones included), or in a top-level `const …Keys = [ … ]` list of
/// literals. A key read or written as a bare literal at the call site would
/// escape this scan: none exists today (the second test below checks).

/// Every persisted key declared in `lib/`: its value, and where.
Map<String, String> declaredPersistedKeys() {
  final single = RegExp(r"^const (_?\w*Key)\s*=\s*'([^']+)';", multiLine: true);
  final list = RegExp(
    r'^const (_?\w*Keys)\s*=\s*(?:<String>)?\[([^\]]*)\];',
    multiLine: true,
  );
  final literal = RegExp(r"'([^']+)'");
  final found = <String, String>{};
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    final path = file.path.replaceAll(r'\', '/');
    if (path.startsWith('lib/l10n/gen/')) continue;
    final source = file.readAsStringSync();
    for (final m in single.allMatches(source)) {
      found[m[2]!] = '$path ${m[1]}';
    }
    for (final m in list.allMatches(source)) {
      for (final l in literal.allMatches(m[2]!)) {
        found[l[1]!] = '$path ${m[1]}';
      }
    }
  }
  return found;
}

void main() {
  final declared = declaredPersistedKeys();

  test('every persisted key declared in lib/ is classified, and the '
      'registry holds no key that lib/ no longer declares', () {
    expect(
      declared.keys.where((k) => !persistedKeyRegistry.containsKey(k)),
      isEmpty,
      reason: 'unclassified keys fall into class D (never evidence)',
    );
    expect(
      persistedKeyRegistry.keys.where((k) => !declared.containsKey(k)),
      isEmpty,
      reason: 'a registry entry with no declaration in lib/',
    );
    // The scan sees what it must: the bootstrap markers, a record, a
    // private QA key, the retired V1 list and onboarding's own flags.
    expect(
      declared.keys,
      containsAll([
        v1PremiumRetiredKey,
        'phase_d_premium_retired',
        'circle_journal_v1',
        'qa_paced_started_at',
        ...retiredV1PremiumKeys,
        onboardingWelcomeSeenKey,
      ]),
    );
    expect(declared, hasLength(persistedKeyRegistry.length));
  });

  test('no production file reads or writes SharedPreferences through a bare '
      'key literal the scan would miss', () {
    final call = RegExp(
      r'\b(?:prefs|preferences|sharedPreferences|store)\s*\.\s*'
      r'(?:get\w*|set\w*|remove|containsKey)\(\s*'
      "'",
    );
    final hits = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      if (call.hasMatch(source)) hits.add(file.path);
    }
    expect(hits, isEmpty);
  });

  test('class A is exactly the register\'s durable user-owned records, '
      'readable or set aside, plus V1\'s retired ones', () {
    expect(
      {
        for (final MapEntry(:key, :value) in persistedKeyRegistry.entries)
          if (value == PersistedKeyClass.userRecord) key,
      },
      {
        'circle_journal_v1',
        'circle_journal_preserved_v1',
        'circle_history_deletion_pending',
        'toolkit_v1',
        'toolkit_v1_unreadable',
        'circle_plans_v2',
        'circle_plans_v2_unreadable',
        'insights_v2',
        'insights_v2_unreadable',
        'suggestion_preferences_v1',
        ...retiredV1PremiumKeys,
      },
    );
  });

  test('class B holds the first-use evidence and every explicit choice the '
      'register names, the skipped name question included', () {
    final b = {
      for (final MapEntry(:key, :value) in persistedKeyRegistry.entries)
        if (value == PersistedKeyClass.priorUse) key,
    };
    expect(
      b,
      containsAll([
        'first_name_prompt_seen_v1',
        'user_first_name_v1',
        'reminder_invitation_shown_v1',
        'premium_offer_invitation_shown_v1',
        'reminder_enabled_v1',
        'reminder_hour_v1',
        'reminder_minute_v1',
        'theme_mode_v1',
        'spoken_guidance_enabled_v1',
        'spoken_guidance_voice_v1',
        'analytics_consent_v1',
      ]),
    );
    // Every other class B key is one of Today's Circle keys.
    expect(b.where((k) => !k.startsWith('recommendation_')), hasLength(11));
  });

  test('class C is the bootstrap markers, the retired telemetry\'s '
      'housekeeping (removed at start-up, I-1), '
      'the first-breath date, debug QA keys and the usage-data outbox (I-2); '
      'onboarding\'s flag is its own class', () {
    Set<String> keysOf(PersistedKeyClass c) => {
      for (final MapEntry(:key, :value) in persistedKeyRegistry.entries)
        if (value == c) key,
    };
    expect(keysOf(PersistedKeyClass.internal), {
      'v1_premium_retired',
      'phase_d_premium_retired',
      'analytics_tester_id',
      'analytics_cohort',
      'first_breath_last_played_date',
      'qa_paced_started_at',
      'qa_paced_paused_at',
      'qa_paced_paused_ms',
      // I-2: never existence evidence.
      'usage_outbox_v2',
    });
    expect(keysOf(PersistedKeyClass.onboardingProgress), {
      'onboarding_welcome_seen',
    });
  });

  test('D-ON-3: no language preference is existence evidence — English-only '
      'stores none, and no registered locale or language key is in A or B', () {
    final languageLike = RegExp(r'locale|language|lang', caseSensitive: false);
    expect(declared.keys.where(languageLike.hasMatch), isEmpty);
    for (final MapEntry(:key, :value) in persistedKeyRegistry.entries) {
      if (!languageLike.hasMatch(key)) continue;
      expect(value, PersistedKeyClass.internal, reason: key);
    }
  });
}
