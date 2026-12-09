import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app/thirty_app.dart';
import 'core/premium/premium_access.dart';
import 'core/providers/shared_preferences_provider.dart';
import 'core/qa/qa_premium_gate.dart';
import 'core/qa/qa_premium_harness.dart';
import 'core/storage/legacy_telemetry_retirement.dart';
import 'features/personal_circle/application/guidance_conductor.dart';
import 'features/personal_circle/application/guidance_voice.dart';
import 'features/reminder/application/reminder_provider.dart';
import 'features/home/application/circle_history_deletion.dart';
import 'features/home/application/phase_d_retirement.dart';
import 'features/home/application/v1_premium_retirement.dart';
import 'features/onboarding/application/onboarding_provider.dart';

/// The local store's start-up sequence, before anything else reads it —
/// then whether this start opens on the Welcome (G-01, [welcomeNeeded]).
///
/// The Welcome is decided only after the bootstrap, and by key presence
/// alone: the bootstrap's own markers are written on every install, a clean
/// one included, and are never taken as evidence of an earlier user. V1's
/// records, which the bootstrap retires, and a pending Delete Circle
/// history, which it finishes, are taken into account first (G01-01,
/// [keepEvidenceRetiredAtStartup]; G01-02,
/// [keepEvidenceAcrossPendingDeletion]). So is the retired telemetry's
/// usage-data choice, which the bootstrap removes last, and only once the
/// earlier use it shows is safe without it (I-1, I1-W1,
/// [retireLegacyTelemetryChoiceKeepingEvidence]).
Future<bool> bootstrapLocalStore(SharedPreferences sharedPreferences) async {
  // I1-W1: what the store held before anything below runs.
  final priorUse = PriorUseAtStartup.of(sharedPreferences);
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
  // I-1: the retired telemetry's identifier and label are removed locally,
  // never read or sent (idempotent; nothing writes them any more) — always,
  // whatever else this start manages to write (I1-W1).
  await retireLegacyTelemetryHousekeeping(sharedPreferences);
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
  // I1-W1: the retired usage-data choice goes last — after every other
  // retirement and deletion above — and only once the earlier use it shows
  // survives without it; otherwise it stays, unread, for the next start.
  await retireLegacyTelemetryChoiceKeepingEvidence(sharedPreferences, priorUse);
  return welcomeNeeded(
    sharedPreferences,
    evidenceBeforeBootstrap: evidenceBeforeBootstrap || priorUse.retiredChoice,
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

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
        guidanceVoices: guidanceVoices,
      ),
    );
    return;
  }

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sharedPreferences),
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
