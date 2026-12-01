/// The words Circle Plans use, in one place (ADR-024 §4 — founder-approved
/// launch copy). Plans are counted in Circles on days the user chooses
/// their need: never days, streaks, scores or "completed".
///
/// G-02 Batch 9: the words themselves live in THIRTY's catalogue
/// (`lib/l10n/arb/app_en.arb`); this class keeps its names and types, so
/// every caller reads them exactly as before.
library;

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:intl/date_symbol_data_local.dart';

import '../../../core/l10n/thirty_locales.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../../home/application/activity_catalog.dart';
import '../../home/domain/recommendation_engine.dart';
import 'circle_plan.dart';
import 'plan_stage_provenance.dart';

/// The Plans words in the language THIRTY runs in, resolved from the
/// device's languages exactly as the app resolves them
/// ([resolveThirtyLocale], `thirty_locales.dart`) — English on every
/// device today (ADR-026 G-5C). Domain code has no `BuildContext`, so it
/// reads them here instead of through `context.l10n`.
AppLocalizations get planWords => lookupAppLocalizations(
  resolveThirtyLocale(PlatformDispatcher.instance.locales),
);

abstract final class PlanCopy {
  // The Plans page.
  static String get title => planWords.plansPageTitle;
  static String get subtitle => planWords.plansPageSubtitle;
  static String get intro => planWords.plansPageIntro;
  static String get yourPlan => planWords.plansYourPlanSectionTitle;
  static String get otherPlans => planWords.plansOtherPlansSectionTitle;
  static String get allPlans => planWords.plansAllPlansSectionTitle;
  static String get stagesHeading => planWords.planStagesSectionTitle;

  /// Free (ADR-024 §4).
  static String get free => planWords.plansFreeNote;

  /// Each Plan's purpose and card line (ADR-024 §4).
  static Map<String, String> get purpose {
    final w = planWords;
    return {
      'getting_going': w.planGettingGoingPurpose,
      'making_room': w.planMakingRoomPurpose,
      'slowing_down': w.planSlowingDownPurpose,
    };
  }

  static Map<String, String> get card {
    final w = planWords;
    return {
      'getting_going': w.planGettingGoingCard,
      'making_room': w.planMakingRoomCard,
      'slowing_down': w.planSlowingDownCard,
    };
  }

  /// Each stage's Today line (ADR-024 §4) — stage 5's is [stageFiveLine].
  static Map<String, String> get todayLine {
    final w = planWords;
    return {
      'getting_going.1': w.planGettingGoingStage1TodayLine,
      'getting_going.2': w.planGettingGoingStage2TodayLine,
      'getting_going.3': w.planGettingGoingStage3TodayLine,
      'getting_going.4': w.planGettingGoingStage4TodayLine,
      'making_room.1': w.planMakingRoomStage1TodayLine,
      'making_room.2': w.planMakingRoomStage2TodayLine,
      'making_room.3': w.planMakingRoomStage3TodayLine,
      'making_room.4': w.planMakingRoomStage4TodayLine,
      'slowing_down.1': w.planSlowingDownStage1TodayLine,
      'slowing_down.2': w.planSlowingDownStage2TodayLine,
      'slowing_down.3': w.planSlowingDownStage3TodayLine,
      'slowing_down.4': w.planSlowingDownStage4TodayLine,
    };
  }

  /// The stage-5 lines (ADR-024 §4, §7).
  static String get stageFiveMix => planWords.planStageFiveMixLine;
  static String stageFiveLed(String stage) =>
      planWords.planStageFiveLedLine(stage);
  static String get stageFiveTogether => planWords.planStageFiveTogetherLine;

  // Plan-page copy (ADR-024 §4).
  static String ready(Intention need) =>
      planWords.planReadyLine(intentionLabel(need));
  static String stageHeading(int number, String stage) =>
      planWords.planStageHeading(number, stage);
  static String next(Intention need) =>
      planWords.planNextLine(intentionLabel(need));
  static String get today => planWords.planTodayLine;
  static String waitingOtherNeed(Intention need) =>
      planWords.planWaitingOtherNeedLine(intentionLabel(need));
  static String get waitingFit => planWords.planWaitingFitLine;
  static String paused(int stage) => planWords.planPausedLine(stage);
  static String lapsed(int stage) => planWords.planLapsedLine(stage);
  static String reachedEnd(int guided, int setAside) => guided == 5
      ? planWords.planReachedEndAllGuidedLine
      : planWords.planReachedEndLine(guided, setAside);
  static String get endedWithoutRecord => planWords.planEndedWithoutRecordLine;
  static String left(int guided, int setAside) =>
      planWords.planLeftLine(guided, setAside);

  /// Every stage set aside (audit remediation R6c, founder direction
  /// 2026-11-03): THIRTY sets a stage aside for a part left out, asked not
  /// to be suggested, or resting after a Not useful — all three named.
  static String get allSetAside => planWords.planAllSetAsideLine;
  static String revisitPending(String stage) =>
      planWords.planRevisitPendingLine(stage);

  /// Set aside, and why — the user's own control, never blamed (ADR-024 §4).
  static String setAsideLeftOut(String part) =>
      planWords.planSetAsideLeftOutLine(part);
  static String setAsideResting(String part, String? since) => since == null
      ? planWords.planSetAsideRestingLine(part)
      : planWords.planSetAsideRestingSinceLine(part, since);
  static String setAsideNotSuggested(String part) =>
      planWords.planSetAsideNotSuggestedLine(part);

  // Actions.
  static String get start => planWords.planStartAction;
  static String get startWithPremium => planWords.planStartWithPremiumAction;
  static String get continueWithPremium =>
      planWords.planCarryOnWithPremiumAction;
  static String get carryOn => planWords.planCarryOnAction;
  static String get pause => planWords.planPauseAction;
  static String get leave => planWords.planLeaveAction;
  static String get goToToday => planWords.planGoToTodayAction;
  static String get openToday => planWords.planOpenTodayAction;
  static String get revisit => planWords.planRevisitAction;
  static String get seeReview => planWords.planSeeReviewAction;
  static String get leaveTitle => planWords.planLeaveDialogTitle;
  static String get leaveBody => planWords.planLeaveDialogBody;
  static String get leaveCancel => planWords.planLeaveDialogStayAction;

  /// The leave dialog's confirming action.
  static String get leaveConfirm => planWords.planLeaveDialogConfirmAction;
  static String switchBody(String starting, String pausing, int stage) =>
      planWords.planSwitchDialogBody(starting, pausing, stage);
  static String get switchTitle => planWords.planSwitchDialogTitle;
  static String get switchCancel => planWords.planSwitchDialogNotNowAction;

  // Stage status in the arc — never "done" or "completed".
  static String guidedOn(String date) =>
      planWords.planStageGuidedOnStatus(date);
  static String get setAside => planWords.planStageSetAsideStatus;
  static String get nextStage => planWords.planStageNextStatus;
  static String get againNext => planWords.planStageAgainNextStatus;

  // The review (ADR-024 §6–§7, C7).
  static String get reviewHeading => planWords.planReviewHeading;
  static String earlierReviewHeading(int cycle) =>
      planWords.planEarlierReviewHeading(cycle);

  // I2's setting (B6): a fact, and the way back.
  static String get gentlerNote => planWords.planGentlerNote;
  static String get usualPacing => planWords.planUsualPacingAction;
  static String get noAnswers => planWords.planReviewNoAnswersLine;
  static String onePositive(String stage) =>
      planWords.planReviewOnePositiveLine(stage);
  static String get othersUnanswered =>
      planWords.planReviewOthersUnansweredLine;
  static String wasNot(String stage) => planWords.planReviewWasNotLine(stage);
  static String severalPositive(List<String> stages) =>
      planWords.planReviewSeveralPositiveLine(_list(stages));
  static String get allRejected => planWords.planReviewAllRejectedLine;

  /// No last Circle when some stages were answered Not useful and THIRTY
  /// set the others aside (audit remediation R6, Audit #1 m1; founder
  /// direction 2026-11-03, worded for what set aside means: THIRTY set them
  /// aside, for parts left out, resting or not to be suggested).
  static String get someNotUsefulOthersSetAside =>
      planWords.planReviewSomeNotUsefulLine;
  static String answer(PastUsefulness? answer) => switch (answer) {
    PastUsefulness.veryUseful => planWords.planAnswerVeryUseful,
    PastUsefulness.somewhatUseful => planWords.planAnswerSomewhatUseful,
    PastUsefulness.notUseful => planWords.planAnswerNotUseful,
    null => planWords.planAnswerNone,
  };
  static String youSaid(PastUsefulness answer) =>
      planWords.planReviewYouSaid(answer.name);
  static String get comparedHeading => planWords.planComparedHeading;
  static String bothTimes(String stage, PastUsefulness answer) =>
      planWords.planReviewBothTimesLine(stage, answer.name);
  static String lastTimeThisTime(
    String stage,
    PastUsefulness last,
    PastUsefulness now,
  ) => planWords.planReviewLastTimeThisTimeLine(stage, last.name, now.name);
  static String skipped(List<String> parts) =>
      planWords.planSkippedLine(_commaList(parts));

  // Review actions (ADR-024 §4).
  static String get keepOne => planWords.planKeepOneAction;
  static String get goThroughAgain => planWords.planGoThroughAgainAction;
  static String get chooseAnother => planWords.planChooseAnotherAction;
  static String get enough => planWords.planEnoughAction;
  static String get keepTitle => planWords.planKeepSheetTitle;
  static String get keepNote => planWords.planKeepNote;
  static String get inYours => planWords.planInYoursStatus;

  /// The spoken label of the Keep list's background.
  static String get keepDismiss => planWords.planKeepSheetDismissLabel;

  // Today, after a Plan reached its end (no force-navigation).
  static String get endedToday => planWords.planEndedTodayLine;
  static String get reviewInPlans => planWords.planReviewInPlansAction;

  /// The Today card's label for a stage Circle: "Getting going · Stage 2 of
  /// 5", read as "Getting going, stage 2 of 5".
  static String todayLabel(PlanStageProvenance stage) =>
      planWords.planTodayStageLabel(
        circlePlanById[stage.planId]!.name,
        stage.stageNumber,
      );
  static String todaySpokenLabel(PlanStageProvenance stage) =>
      planWords.planTodayStageSpokenLabel(
        circlePlanById[stage.planId]!.name,
        stage.stageNumber,
      );

  // The Plans page and a Plan's page (presentation).

  /// Another Plan's line on the Plans page: its need and its card line.
  static String otherPlanLine(CirclePlanDefinition plan) =>
      planWords.plansOtherPlanLine(intentionLabel(plan.need), card[plan.id]!);

  /// What TalkBack reads for a Plan's card on the Plans page.
  static String catalogueCardLabel(CirclePlanDefinition plan) =>
      planWords.plansCatalogueCardSemanticsLabel(
        plan.name,
        intentionLabel(plan.need),
        card[plan.id]!,
        _commaList([for (final s in plan.stages) s.name]),
      );

  /// The start of what TalkBack reads for a stage in a Plan's arc.
  static String stageRowSpoken(int number, String stage) =>
      planWords.planStageRowSpokenTitle(number, stage);

  /// A Plan's page: its top bar's title, and a stage's title in its arc.
  static String get detailTitle => planWords.planDetailAppBarTitle;
  static String stageRowTitle(int number, String stage) =>
      planWords.planDetailStageRowTitle(number, stage);

  /// The Today card's line for a stage Circle: the stage's own line, or
  /// stage 5's — chosen from what this Circle combines and what the user
  /// said about those stages, so it never claims more than is true.
  static String todayStageLine(
    PlanStageProvenance stage, {
    required PlanCycle? cycle,
    required StageAnswers answers,
  }) {
    if (stage.stageNumber < 5) return todayLine[stage.stageId]!;
    final plan = circlePlanById[stage.planId]!;
    final positive = [
      for (final id in stage.drawsOn)
        if (cycle != null && _positive(plan, cycle, id, answers))
          plan.stages.firstWhere((s) => s.id == id).name,
    ];
    if (positive.length >= 2) return stageFiveTogether;
    if (positive.length == 1) return stageFiveLed(positive.single);
    return stageFiveMix;
  }

  static bool _positive(
    CirclePlanDefinition plan,
    PlanCycle cycle,
    String stageId,
    StageAnswers answers,
  ) {
    final stage = plan.stages.firstWhere((s) => s.id == stageId);
    final facts = cycleFacts(
      plan,
      cycle,
      answers,
    ).firstWhere((f) => f.stage.number == stage.number);
    return facts.answer == PastUsefulness.veryUseful ||
        facts.answer == PastUsefulness.somewhatUseful;
  }

  /// [_list] for other screens that name several things in one sentence
  /// (E1-A: a kept Circle's parts), so every list reads the same way.
  static String list(List<String> items) => _list(items);

  /// "a", "a and b", "a, b and c" — the catalogue's list patterns.
  static String _list(List<String> items) => switch (items) {
    [] => '',
    [final one] => one,
    [final first, final second] => planWords.planListTwo(first, second),
    [...final rest, final last] => planWords.planListEnd(
      _commaList(rest),
      last,
    ),
  };

  /// "a", "a, b", "a, b, c" — the catalogue's list separator.
  static String _commaList(List<String> items) => switch (items) {
    [] => '',
    [final one] => one,
    [final first, ...final rest] => planWords.planListComma(
      first,
      _commaList(rest),
    ),
  };
}

var _dateDataReady = false;

/// `DateFormat` needs the date data of the locale it formats in. The app's
/// Material localizations load it on start; domain code (and its tests)
/// may run before that, so this loads intl's own copy once. It is
/// synchronous in effect, and once data exists it changes nothing.
void _ensureDateData() {
  if (_dateDataReady) return;
  unawaited(initializeDateFormatting());
  _dateDataReady = true;
}

/// A `YYYY-MM-DD` local date as "12 Oct" (ADR-025 §5: `DateFormat` in the
/// resolved locale, with the explicit pattern of the catalogue's
/// `planShortDate`); anything else as stored. A stored day that does not
/// exist in its month (an irregular or legacy record) keeps its stored
/// number with the month's short name, as it always has.
String planShortDate(String localDate) {
  final parts = localDate.split('-');
  if (parts.length != 3) return localDate;
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (month == null || day == null || month < 1 || month > 12) {
    return localDate;
  }
  _ensureDateData();
  // A leap year, so 29 February is a real date whatever year was stored.
  final daysInMonth = DateTime(2000, month + 1, 0).day;
  if (day >= 1 && day <= daysInMonth) {
    return planWords.planShortDate(DateTime(2000, month, day));
  }
  return planWords.planShortDateIrregular(day, DateTime(2000, month));
}
