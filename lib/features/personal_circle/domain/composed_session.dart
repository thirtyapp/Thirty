/// Today's composed Circle (V2 Phase D2, ADR-023 §4–§5): a Personal Guided
/// Circle the composer made, or a Circle the user kept and chose to use
/// today. Persisted with today's Circle so a restart restores exactly what
/// was offered — never recomposed.
library;

import '../../../core/l10n/content_locale.dart';
import '../../home/application/activity_catalog.dart';
import '../../home/domain/recommendation_engine.dart';
import '../../plans/domain/plan_stage_provenance.dart';
import 'circle_composer.dart';
import 'circle_elements.dart';

/// The words a composed Circle uses, in one place (founder-reviewable in
/// the D2 content pack).
abstract final class ComposedCopy {
  /// The Today card's label, and the journal's title for a composed Circle.
  static const title = 'Your Circle';

  /// The greeting's line before Start, on a composed day.
  static const greetingSubline = 'Here’s your Circle for today.';

  /// The ending after the last part.
  static const ending = 'That’s your Circle. Take a moment before you move on.';

  /// The heading while a voiced Circle's opening is spoken, at Start — the
  /// same words as the closed Circle's heading.
  static const opening = 'Your Circle for today.';

  /// What the voice says after Close — the closed Circle's own line.
  static const nextCircle = 'Your next Circle opens tomorrow.';

  /// The one line under a composed Circle — only what is true.
  static String basisLine(CompositionBasis basis, TimeWindow window) =>
      switch (basis) {
        CompositionBasis.foundUseful =>
          'Built from things you’ve found useful, to fit '
              '${_keepTogether('your ${window.maxMinutes} minutes.')}',
        CompositionBasis.sized =>
          'Small parts, one after another, to fit '
              '${_keepTogether('your ${window.maxMinutes} minutes.')}',
      };

  /// [words] kept on one line: never an orphaned "minutes." (S25, D2).
  static String _keepTogether(String words) => words.replaceAll(' ', ' ');

  /// The line under a kept Circle the user chose for today.
  static const keptLine = 'A Circle you kept.';

  /// A Premium day when no honest composition existed (ADR-023 §4).
  static const fallbackLine = 'Today, one activity fits better than a mix.';

  /// How a composed Circle runs, said once in its how-to.
  static const howItRuns =
      'A few small parts, one after another. When a part’s time is up, the '
      'next one begins, or you can move on whenever you’re ready.';

  /// The running Circle's line under a part: where it sits, and what comes
  /// next — context, never a countdown.
  static String partDetail(int position, int count, String? next) =>
      next == null
      ? 'Part ${position + 1} of $count · the last part'
      : 'Part ${position + 1} of $count · next: $next';

  /// "Skip this step" — the running card's quiet control and its sheet.
  static const skip = 'Skip';
  static const skipTitle = 'Skip this part?';
  static const skipToday = 'Skip it for today';
  static const skipTodayDetail =
      'The next part begins. Nothing is recorded against this one.';

  /// The same, when later parts build on this one ([CirclePlan.
  /// partsBuildingOn]): they are skipped with it, and the sheet says so.
  static String skipTodayDetailFor(List<String> buildingOn) =>
      switch (buildingOn) {
        [] => skipTodayDetail,
        [final one] =>
          '“$one” builds on this part, so it’s skipped too. Nothing is '
              'recorded against either.',
        _ =>
          '${buildingOn.map((name) => '“$name”').join(' and ')} build on '
              'this part, so they’re skipped too. Nothing is recorded '
              'against any of them.',
      };
  static const leaveOut = 'Leave it out next time';
  static const leaveOutDetail =
      'THIRTY won’t put it in your Circles again. You can bring it back in '
      'What THIRTY remembers.';
  static const keepGoing = 'Keep going';

  /// How long a part takes, as its cue.
  /// A kept part whose saved words were corrected for safety (founder
  /// copy, audit remediation R4.1).
  static const correctedForSafety =
      'This part has updated guidance for safety. Your saved Circle is '
      'unchanged.';

  /// A kept part THIRTY's voice can't say, because its saved words differ
  /// from the recording (audit remediation R4.1). Proposed copy.
  /// A saved Circle THIRTY's voice doesn't guide (audit remediation R6):
  /// some of its saved words aren't the recorded ones. Founder-approved copy
  /// (2026-11-03); replaces R4.1's per-part "Spoken guidance isn’t available
  /// for this part." The reason stays internal.
  static const notSpokenCircle =
      'Spoken guidance isn’t available for this saved Circle. You can still '
      'follow each part.';

  /// A saved Circle already under way whose own instructions couldn't be
  /// recovered, so today's are shown (R8.1 RL-2) — founder-approved copy
  /// (2026-11-05), shown with every part, never voiced.
  static const unverifiedWordingTitle =
      'Some saved instructions are unavailable.';

  /// See [unverifiedWordingTitle] — founder-approved copy (2026-11-05).
  static const unverifiedWordingBody =
      'THIRTY is showing the current instructions, which may differ from '
      'what you saved. Spoken guidance isn’t available for this Circle.';

  static String partCue(int minutes) =>
      minutes == 1 ? 'About 1 minute' : 'About $minutes minutes';
}

/// Today's composed Circle.
class ComposedSession {
  const ComposedSession({
    required this.plan,
    this.basis,
    this.keptCircleId,
    this.keptName,
    this.stage,
    this.wording,
    this.wordingUnverified = false,
  });

  final CirclePlan plan;

  /// What the composer may say about it; `null` for a kept Circle.
  final CompositionBasis? basis;

  /// The kept Circle the user chose ("Use it today"), when it is one.
  final String? keptCircleId;
  final String? keptName;

  /// ADR-024 B3: the Circle Plan stage it was composed for, when it is a
  /// stage Circle.
  final PlanStageProvenance? stage;

  /// A kept Circle's saved words, one per part (audit remediation R4):
  /// what it runs with, never today's catalogue's. `null` otherwise.
  final List<PartWording>? wording;

  /// A kept Circle whose saved words were stored damaged — present, but not
  /// one readable wording per part — and couldn't be restored from the kept
  /// Circle itself (R8.1, Astra N06). Its words can't be shown to be its
  /// own, so THIRTY's voice never speaks it ([voiced]), and [wording] holds
  /// none; Today never offers such a Circle to start.
  final bool wordingUnverified;

  /// Whether the stored [raw] session names a kept Circle whose saved words
  /// are present but damaged (R8.1, Astra N06) — never read as "no words".
  static bool hasDamagedWording(Object? raw) {
    if (raw is! Map<String, Object?> || raw['keptCircleId'] is! String) {
      return false;
    }
    if (!raw.containsKey('wording')) return false;
    final plan = CirclePlan.fromSaved(raw['parts']);
    return plan == null ||
        PartWording.listFromJson(raw['wording'], plan.parts.length) == null;
  }

  /// This kept Circle, running with [words] — its own saved words, read from
  /// the kept Circle itself (R8.1, Astra N06).
  ComposedSession withWording(List<PartWording>? words) => ComposedSession(
    plan: plan,
    basis: basis,
    keptCircleId: keptCircleId,
    keptName: keptName,
    stage: stage,
    wording: words,
  );

  bool get isKept => keptCircleId != null;

  /// The words the part at [position] runs with ([partWordingFor]).
  PartWording wordingAt(int position) =>
      partWordingFor(plan.parts[position], wording?[position]);

  /// Whether THIRTY's voice may speak the part at [position], in English
  /// ([voicedAtIn]).
  bool voicedAt(int position) => voicedAtIn(position, ContentLocale.english);

  /// Whether THIRTY's voice may speak this Circle at all, in English
  /// ([voicedIn]).
  bool get voiced => voicedIn(ContentLocale.english);

  /// Whether THIRTY's voice may speak the part at [position] in [locale]:
  /// [locale] has approved words for its element, and the words the part
  /// runs with are exactly those ([elementWordingIn]) — so a kept part whose
  /// saved words differ runs on screen and paced instead, and the voice
  /// never says something else than the screen shows.
  ///
  /// The comparison is an audio-integrity check and nothing else (ADR-026
  /// A-5): it only withholds the voice. It never tells a record's language
  /// or owner, never translates, rewrites or normalises saved words, and a
  /// language without approved words is never voiced through another's.
  bool voicedAtIn(int position, ContentLocale locale) {
    if (wordingUnverified) return false;
    final recorded = elementWordingIn(plan.parts[position].definition, locale);
    return recorded != null && wordingAt(position) == recorded;
  }

  /// Whether THIRTY's voice may speak this Circle at all in [locale] (audit
  /// remediation R6, founder decision 2026-11-03): only when every part is
  /// [voicedAtIn]. A kept Circle with any part whose saved words differ from
  /// the recorded ones runs whole on screen and paced — never partly voiced.
  bool voicedIn(ContentLocale locale) {
    for (var position = 0; position < plan.parts.length; position++) {
      if (!voicedAtIn(position, locale)) return false;
    }
    return true;
  }

  /// What the running part at [position] says about its own guidance, if
  /// anything (audit remediation R4.1, R6): that its words were corrected
  /// for safety; or — when THIRTY's voice would otherwise speak
  /// ([voiceAvailable]) — that it doesn't guide this saved Circle ([voiced]).
  /// Nothing past the last part, when the ending is on show.
  ///
  /// R8.1 RL-2: a Circle whose saved words couldn't be recovered
  /// ([wordingUnverified]) says so on every part instead — whether or not
  /// THIRTY's voice is available, since it is about the words on screen.
  String? partNote(int position, {required bool voiceAvailable}) {
    if (position < 0 || position >= plan.parts.length) return null;
    if (wordingUnverified) {
      return '${ComposedCopy.unverifiedWordingTitle} '
          '${ComposedCopy.unverifiedWordingBody}';
    }
    final part = plan.parts[position];
    if (partWordingCorrectedForSafety(part, wording?[position])) {
      return ComposedCopy.correctedForSafety;
    }
    if (voiceAvailable && !voiced) return ComposedCopy.notSpokenCircle;
    return null;
  }

  /// What it is called: "Your Circle", or the kept Circle's name.
  String get title => keptName ?? ComposedCopy.title;

  Map<String, Object?> toJson() => {
    'parts': plan.toWire(),
    'basis': basis?.name,
    'keptCircleId': keptCircleId,
    'keptName': keptName,
    'stage': ?stage?.toJson(),
    if (wording case final wording?)
      'wording': [for (final w in wording) w.toJson()],
  };

  static ComposedSession? fromJson(Object? raw) {
    if (raw is! Map<String, Object?>) return null;
    final keptCircleId = raw['keptCircleId'];
    // A kept Circle runs as it was kept, at the lengths it was kept with
    // (audit remediation R4); one THIRTY composed, as authored today.
    final plan = keptCircleId is String
        ? CirclePlan.fromSaved(raw['parts'])
        : CirclePlan.fromWire(raw['parts']);
    if (plan == null) return null;
    final keptName = raw['keptName'];
    final basis = CompositionBasis.values.asNameMap()[raw['basis']];
    // A composed Circle is restored whole: one the composer made says what
    // it may claim; a kept one is named.
    if (keptCircleId is! String && basis == null) return null;
    return ComposedSession(
      plan: plan,
      basis: basis,
      keptCircleId: keptCircleId is String ? keptCircleId : null,
      keptName: keptName is String && keptName.trim().isNotEmpty
          ? keptName
          : null,
      stage: PlanStageProvenance.fromJson(raw['stage']),
      wording: keptCircleId is String
          ? PartWording.listFromJson(raw['wording'], plan.parts.length)
          : null,
      wordingUnverified: hasDamagedWording(raw),
    );
  }
}

/// The Guided-shaped session [plan] runs as in the Circle: one part a time,
/// each a step with its authored instruction and length, then the composed
/// ending. Phase C's shell runs it; the composed body times the parts.
///
/// A kept Circle's parts run with its saved [wording] (audit remediation R4,
/// [partWordingFor]).
ActivityDefinition sessionForPlan(
  CirclePlan plan, {
  required String title,
  List<PartWording>? wording,
}) {
  PartWording words(int position) =>
      partWordingFor(plan.parts[position], wording?[position]);
  final main = plan.main.definition;
  final settings = {for (final p in plan.parts) p.definition.setting};
  final efforts = {for (final p in plan.parts) p.definition.effort};
  final sources = [
    for (final p in plan.parts)
      if (p.definition.from case final from?) activityDefinition(from),
  ];
  return ActivityDefinition(
    title: title,
    fit: {
      for (final need in Intention.values)
        need: plan.parts.every((p) => p.definition.fits(need))
            ? NeedFit.primary
            : NeedFit.none,
    },
    minMinutes: plan.minutes,
    typicalMinutes: plan.minutes,
    mode: CircleMode.guidedSteps,
    status: ActivityStatus.live,
    v1Learning: LearningCompatibility.reset,
    reasons: {
      for (final need in Intention.values) need: ComposedCopy.howItRuns,
    },
    firstAction: words(0).instruction,
    preparation: main.from == null
        ? null
        : activityDefinition(main.from!).preparation,
    steps: [
      for (final (position, part) in plan.parts.indexed)
        GuidedStep(
          name: words(position).name,
          instruction: words(position).instruction,
          cue: ComposedCopy.partCue(part.minutes),
        ),
    ],
    // The pieces' own comfort and stop guidance, where they have it.
    safetyNote: sources
        .map((source) => source.safetyNote)
        .whereType<String>()
        .firstOrNull,
    ending: ComposedCopy.ending,
    family: activityFamily(main.art),
    category: activityCategory(main.art),
    worldRole: activityWorldRole(main.art),
    setting: settings.contains(ActivitySetting.outdoor)
        ? ActivitySetting.outdoor
        : settings.contains(ActivitySetting.indoor)
        ? ActivitySetting.indoor
        : ActivitySetting.either,
    effort: efforts.contains(ActivityEffort.moderate)
        ? ActivityEffort.moderate
        : ActivityEffort.low,
  );
}

/// Where a composed Circle is: the part on show and how far into it.
class PartMoment {
  const PartMoment({
    required this.position,
    required this.partElapsed,
    required this.partLength,
    required this.parts,
  });

  /// `0 … parts - 1`: a part; [parts]: past the last one ("To finish").
  final int position;
  final Duration partElapsed;
  final Duration partLength;
  final int parts;

  bool get finished => position >= parts;
}

/// The part on show [elapsed] into a composed Circle (ADR-023 §5). THIRTY
/// holds the structure: when a part's authored time is up the next one
/// takes over by itself, counted from the last place the user put the
/// Circle — [anchorPosition], [anchorElapsed] into it (Start, Next, Back
/// or Skip). Pure, from stored facts, like every Phase C runtime value: a
/// resume or a restart lands exactly here. Moving on is orientation only;
/// it never records that a part was done.
PartMoment partMomentFor(
  CirclePlan plan, {
  required int anchorPosition,
  required Duration anchorElapsed,
  required Duration elapsed,
}) {
  final count = plan.parts.length;
  var position = anchorPosition.clamp(0, count);
  var start = anchorElapsed > elapsed ? elapsed : anchorElapsed;
  while (position < count) {
    final length = Duration(minutes: plan.parts[position].minutes);
    final into = elapsed - start;
    if (into < length) {
      return PartMoment(
        position: position,
        partElapsed: into,
        partLength: length,
        parts: count,
      );
    }
    start += length;
    position++;
  }
  return PartMoment(
    position: count,
    partElapsed: Duration.zero,
    partLength: Duration.zero,
    parts: count,
  );
}
