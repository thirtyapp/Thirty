import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app/thirty_app.dart';
import 'core/config/supabase_config.dart';
import 'core/premium/premium_access.dart';
import 'core/providers/shared_preferences_provider.dart';
import 'core/providers/supabase_availability_provider.dart';
import 'core/qa/qa_premium_gate.dart';
import 'core/qa/qa_premium_harness.dart';
import 'features/personal_circle/application/guidance_conductor.dart';
import 'features/personal_circle/application/guidance_voice.dart';
import 'features/reminder/application/reminder_provider.dart';
import 'features/home/application/circle_history_deletion.dart';
import 'features/home/application/phase_d_retirement.dart';
import 'features/home/application/v1_premium_retirement.dart';
import 'features/onboarding/application/onboarding_provider.dart';

/// ADR-013 §8 — optional analytics must never own the local product's own
/// startup availability. Missing configuration (`!config.isConfigured`)
/// and a reachability/network failure inside `Supabase.initialize` itself
/// (e.g. no connectivity at cold start) are both non-fatal for the same
/// reason: Supabase backs only the one narrow, consent-gated analytics path
/// (`analytics_service.dart`), never the Free product. Either way this
/// resolves to `false` and `runApp` still runs — never throws.
Future<bool> initializeSupabaseIfConfigured(SupabaseConfig config) async {
  if (!config.isConfigured) return false;
  try {
    await Supabase.initialize(
      url: config.url,
      publishableKey: config.publishableKey,
    );
    return true;
  } catch (_) {
    return false;
  }
}

/// The local store's start-up sequence, before anything else reads it —
/// then whether this start opens on the Welcome (G-01, [welcomeNeeded]).
///
/// The Welcome is decided only after the bootstrap, and by key presence
/// alone: the bootstrap's own markers are written on every install, a clean
/// one included, and are never taken as evidence of an earlier user. V1's
/// records, which the bootstrap retires, and a pending Delete Circle
/// history, which it finishes, are taken into account first (G01-01,
/// [keepEvidenceRetiredAtStartup]; G01-02,
/// [keepEvidenceAcrossPendingDeletion]).
Future<bool> bootstrapLocalStore(SharedPreferences sharedPreferences) async {
  final retiredEvidence = await keepEvidenceRetiredAtStartup(sharedPreferences);
  final deletionRecorded = await keepEvidenceAcrossPendingDeletion(
    sharedPreferences,
  );
  final evidenceBeforeBootstrap = retiredEvidence || deletionRecorded;
  // V2 Phase D: V1 Plans and Insights are retired before anything reads
  // the store (once; idempotent).
  await retireV1Premium(sharedPreferences);
  // ADR-024: Phase D's Paths, routines and maintenance are retired before
  // public release — kept Circles stay exactly as kept (once; idempotent).
  await retirePhaseDPremium(sharedPreferences);
  // Audit remediation R3: a Delete Circle history the app stopped in the
  // middle of is finished before anything reads the store. If it still
  // can't be, its intent stays recorded: no new Circle begins until it is
  // finished (`CircleHistoryDeletion.resolvePending`).
  try {
    await completeInterruptedHistoryDeletion(sharedPreferences);
  } catch (_) {
    // Kept pending; retried before the next Circle.
  }
  if (evidenceBeforeBootstrap) {
    await keepEvidenceRetiredAtStartupAfter(sharedPreferences);
  }
  return welcomeNeeded(
    sharedPreferences,
    evidenceBeforeBootstrap: evidenceBeforeBootstrap,
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const config = SupabaseConfig.fromEnvironment;
  final supabaseAvailable = await initializeSupabaseIfConfigured(config);

  final sharedPreferences = await SharedPreferences.getInstance();
  final showWelcome = await bootstrapLocalStore(sharedPreferences);
  // V2 Phase D2: which of THIRTY's voices this build bundles.
  final guidanceVoices = await bundledGuidanceVoices(rootBundle);

  // QA-1: a debug build launched with THIRTY_QA_PREMIUM=true runs the
  // Premium QA harness instead. Compile-time false in profile and release.
  if (kQaPremiumHarnessEnabled) {
    runApp(
      QaPremiumHarnessApp(
        genuinePreferences: sharedPreferences,
        supabaseAvailable: supabaseAvailable,
        guidanceVoices: guidanceVoices,
      ),
    );
    return;
  }

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sharedPreferences),
      supabaseAvailableProvider.overrideWithValue(supabaseAvailable),
      bundledGuidanceVoicesProvider.overrideWithValue(guidanceVoices),
      welcomeNeededAtStartupProvider.overrideWithValue(showWelcome),
    ],
  );

  // Fire-and-forget: Free must stay immediately usable regardless of
  // billing/network state (frozen architecture §7), so entitlement
  // resolution never blocks the first frame. `EntitlementNotifier`
  // resolves to `unavailable` on any configuration/SDK failure rather
  // than throwing, so this is never an unhandled error either.
  unawaited(container.read(entitlementStatusProvider.notifier).initialize());
  // Same fire-and-forget discipline: a reminder-scheduling failure must
  // never block the first frame or affect the rest of the app (parent
  // §27's own failure behavior — see `ReminderGateway`'s doc comment).
  unawaited(container.read(reminderProvider.notifier).initialize());
  // V2 Phase D2: a voiced Circle is spoken whatever screen is built, and
  // out of sight (ADR-023 §6).
  keepGuidanceConducting(container);

  runApp(
    UncontrolledProviderScope(container: container, child: const ThirtyApp()),
  );
}
