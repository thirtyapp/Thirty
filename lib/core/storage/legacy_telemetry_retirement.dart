import 'package:shared_preferences/shared_preferences.dart';

/// The legacy usage-data choice of the retired telemetry (I-1, P1 Option A):
/// the "Share usage data" switch's stored answer.
const legacyTelemetryConsentKey = 'analytics_consent_v1';

/// The legacy telemetry's random per-install identifier.
const legacyTelemetryIdentifierKey = 'analytics_tester_id';

/// The legacy telemetry's V1 evaluation label.
const legacyTelemetryLabelKey = 'analytics_cohort';

/// Every key the retired telemetry ever wrote.
const retiredLegacyTelemetryKeys = [
  legacyTelemetryConsentKey,
  legacyTelemetryIdentifierKey,
  legacyTelemetryLabelKey,
];

/// The retired telemetry's housekeeping: never evidence of an earlier user.
const retiredLegacyTelemetryHousekeepingKeys = [
  legacyTelemetryIdentifierKey,
  legacyTelemetryLabelKey,
];

/// Removes the retired telemetry's identifier and label from the local
/// store, before anything reads it (`main.dart`, beside the other
/// retirements) — always, whatever else start-up manages to write.
///
/// **Nothing is read, migrated or sent.** Only key presence is checked: no
/// stored value is read, so the old identifier is never seen, reused or
/// carried into any later state. It is local only — no network is needed or
/// touched.
///
/// Idempotent and marker-free: nothing writes these keys any more, so
/// running it again finds nothing to remove and writes nothing; a clean
/// install never gains them. Safe if interrupted or refused: each removal is
/// independent, a removal the store refuses never stops THIRTY from
/// starting, and the next start removes whatever is left.
Future<void> retireLegacyTelemetryHousekeeping(SharedPreferences prefs) async {
  for (final key in retiredLegacyTelemetryHousekeepingKeys) {
    await _removeIfPresent(prefs, key);
  }
}

/// Removes the retired usage-data choice ([legacyTelemetryConsentKey]) with
/// the same guarantees as [retireLegacyTelemetryHousekeeping]: its value is
/// never read, and an earlier "on" never enables anything.
///
/// The choice is also evidence that this device used THIRTY before (G-01),
/// so start-up removes it only once that evidence is safe without it
/// (I1-W1, `retireLegacyTelemetryChoiceKeepingEvidence`).
Future<void> retireLegacyTelemetryChoice(SharedPreferences prefs) =>
    _removeIfPresent(prefs, legacyTelemetryConsentKey);

Future<void> _removeIfPresent(SharedPreferences prefs, String key) async {
  if (!prefs.containsKey(key)) return;
  try {
    await prefs.remove(key);
  } catch (_) {
    // Left for the next start; see above.
  }
}
