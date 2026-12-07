// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get brandName => 'THIRTY';

  @override
  String get youAboutSectionTitle => 'About';

  @override
  String youAboutVersion(String version) {
    return 'Version $version';
  }

  @override
  String get youPageTitle => 'You';

  @override
  String get youPageSubtitle => 'Your space in THIRTY.';

  @override
  String get youPersonalSectionTitle => 'Personal';

  @override
  String get youPreferencesSectionTitle => 'Preferences';

  @override
  String get youDataPrivacySectionTitle => 'Data & privacy';

  @override
  String get youPersonalMemoryTitle => 'What THIRTY remembers';

  @override
  String get youPersonalMemoryDetail => 'What you’ve told it, need by need';

  @override
  String get youPersonalHistoryTitle => 'Your Circles';

  @override
  String get youPersonalHistoryDetail => 'Every Circle, as it happened';

  @override
  String get youAppearanceTitle => 'Appearance';

  @override
  String get themeModeSystem => 'System';

  @override
  String get themeModeLight => 'Light';

  @override
  String get themeModeDark => 'Dark';

  @override
  String get youPersonalNameTitle => 'Your name';

  @override
  String get youPersonalNameAddPrompt => 'Add your name';

  @override
  String get firstNameEditorTitle => 'Your name';

  @override
  String get firstNameEditorSupporting =>
      'Used only to make THIRTY feel a little more personal.';

  @override
  String get firstNameEditorRemoveNameAction => 'Remove name';

  @override
  String get firstNameEditorSaveAction => 'Save';

  @override
  String get firstNameEditorCancelAction => 'Cancel';

  @override
  String get firstNameEditorDismissBarrierLabel => 'Cancel';

  @override
  String get planGettingGoingName => 'Getting going';

  @override
  String get planMakingRoomName => 'Making room';

  @override
  String get planSlowingDownName => 'Slowing down';

  @override
  String get planGettingGoingStage1Name => 'Loosen up';

  @override
  String get planGettingGoingStage2Name => 'On your feet';

  @override
  String get planGettingGoingStage3Name => 'Two together';

  @override
  String get planGettingGoingStage4Name => 'Fresh air';

  @override
  String get planGettingGoingStage5Name => 'Your mix';

  @override
  String get planMakingRoomStage1Name => 'Out of your head';

  @override
  String get planMakingRoomStage2Name => 'Room around you';

  @override
  String get planMakingRoomStage3Name => 'Down to one';

  @override
  String get planMakingRoomStage4Name => 'Less coming in';

  @override
  String get planMakingRoomStage5Name => 'Your way';

  @override
  String get planSlowingDownStage1Name => 'Slow hands';

  @override
  String get planSlowingDownStage2Name => 'Ease the body';

  @override
  String get planSlowingDownStage3Name => 'Something quiet';

  @override
  String get planSlowingDownStage4Name => 'Somewhere slower';

  @override
  String get planSlowingDownStage5Name => 'Your pace';

  @override
  String get plansPageTitle => 'Plans';

  @override
  String get plansPageSubtitle => 'Where your next few Circles are going.';

  @override
  String get plansPageIntro =>
      'A Plan guides a few Circles around one need. It waits on days you choose something else.';

  @override
  String get plansYourPlanSectionTitle => 'Your Plan';

  @override
  String get plansOtherPlansSectionTitle => 'Other Plans';

  @override
  String get plansAllPlansSectionTitle => 'Plans';

  @override
  String get planStagesSectionTitle => 'The five stages';

  @override
  String get plansFreeNote =>
      'Plans run with Premium. Each one is five Circles with a direction, on the days you choose its need.';

  @override
  String get planGettingGoingPurpose =>
      'A few Circles that try different ways of getting moving, at home and outside, and end with a mix of what suited you.';

  @override
  String get planGettingGoingCard =>
      'From a stretch at home to time outside, in five Circles.';

  @override
  String get planMakingRoomPurpose =>
      'A few Circles that make a little room: on paper, around you and in what you let in. They end with a mix of what suited you.';

  @override
  String get planMakingRoomCard =>
      'Paper, then a space, then one thing. Five Circles.';

  @override
  String get planSlowingDownPurpose =>
      'A few unhurried Circles: something in your hands, an easy stretch, something quiet and a slower place. They end with a mix of what suited you.';

  @override
  String get planSlowingDownCard =>
      'Hands, body, quiet, then a slower place. Five Circles.';

  @override
  String get planGettingGoingStage1TodayLine =>
      'Start small: a stretch at home.';

  @override
  String get planGettingGoingStage2TodayLine =>
      'One part that keeps you on your feet for a while.';

  @override
  String get planGettingGoingStage3TodayLine =>
      'Two kinds of moving, one after the other.';

  @override
  String get planGettingGoingStage4TodayLine =>
      'Take it outside: a walk, or air at an open door.';

  @override
  String get planMakingRoomStage1TodayLine =>
      'Everything on your mind onto paper. No sorting yet.';

  @override
  String get planMakingRoomStage2TodayLine => 'Clear one space around you.';

  @override
  String get planMakingRoomStage3TodayLine => 'Narrow it down to one thing.';

  @override
  String get planMakingRoomStage4TodayLine =>
      'Screens down, and just one thing coming in.';

  @override
  String get planSlowingDownStage1TodayLine =>
      'Something warm, or one small thing to look after.';

  @override
  String get planSlowingDownStage2TodayLine =>
      'An easy stretch, only as far as is comfortable.';

  @override
  String get planSlowingDownStage3TodayLine =>
      'One quiet thing to listen to or read.';

  @override
  String get planSlowingDownStage4TodayLine =>
      'Somewhere slower: outside, or by an open door.';

  @override
  String get planStageFiveMixLine => 'A mix of this Plan’s earlier stages.';

  @override
  String planStageFiveLedLine(String stage) {
    return 'Built around $stage, which you said was useful.';
  }

  @override
  String get planStageFiveTogetherLine =>
      'The stages you said were useful, together.';

  @override
  String planReadyLine(String need) {
    return 'Five Circles on days you choose $need. It waits on other days.';
  }

  @override
  String planStageHeading(int number, String stage) {
    return 'Stage $number of 5 · $stage';
  }

  @override
  String planNextLine(String need) {
    return 'Next time you choose $need, your Circle follows this stage.';
  }

  @override
  String get planTodayLine => 'Today’s Circle follows this stage.';

  @override
  String planWaitingOtherNeedLine(String need) {
    return 'Waiting for your next $need day.';
  }

  @override
  String get planWaitingFitLine =>
      'Today’s Circle couldn’t follow this stage. The stage will wait.';

  @override
  String planPausedLine(int stage) {
    return 'Paused at stage $stage. It stays here until you carry on.';
  }

  @override
  String planLapsedLine(int stage) {
    return 'Saved at stage $stage. It carries on with Premium.';
  }

  @override
  String get planReachedEndAllGuidedLine =>
      'This Plan has reached its end. All five stages guided.';

  @override
  String planReachedEndLine(int guided, int setAside) {
    String _temp0 = intl.Intl.pluralLogic(
      guided,
      locale: localeName,
      other: '$guided stages',
      one: '$guided stage',
    );
    String _temp1 = intl.Intl.pluralLogic(
      setAside,
      locale: localeName,
      other: '$setAside stages',
      one: '$setAside stage',
    );
    return 'This Plan has reached its end: $_temp0 guided, $_temp1 set aside.';
  }

  @override
  String get planEndedWithoutRecordLine => 'This Plan has reached its end.';

  @override
  String planLeftLine(int guided, int setAside) {
    String _temp0 = intl.Intl.pluralLogic(
      guided,
      locale: localeName,
      other: '$guided stages',
      one: '$guided stage',
    );
    String _temp1 = intl.Intl.pluralLogic(
      setAside,
      locale: localeName,
      other: '$setAside stages',
      one: '$setAside stage',
    );
    return 'You left this Plan: $_temp0 guided, $_temp1 set aside.';
  }

  @override
  String get planAllSetAsideLine =>
      'Every stage of this Plan uses parts you’ve left out, parts you’ve asked THIRTY not to suggest, or parts that are resting for now.';

  @override
  String planRevisitPendingLine(String stage) {
    return '$stage again next time.';
  }

  @override
  String planSetAsideLeftOutLine(String part) {
    return 'Set aside this time: it’s built around $part, which you’ve asked THIRTY to leave out.';
  }

  @override
  String planSetAsideRestingLine(String part) {
    return 'Set aside this time: it’s built around $part, which is resting after you said it wasn’t useful.';
  }

  @override
  String planSetAsideRestingSinceLine(String part, String since) {
    return 'Set aside this time: it’s built around $part, which is resting after you said it wasn’t useful on $since.';
  }

  @override
  String planSetAsideNotSuggestedLine(String part) {
    return 'Set aside this time: it’s built around $part, which you asked THIRTY not to suggest.';
  }

  @override
  String get planStartAction => 'Start this Plan';

  @override
  String get planStartWithPremiumAction => 'Start with Premium';

  @override
  String get planCarryOnWithPremiumAction => 'Carry on with Premium';

  @override
  String get planCarryOnAction => 'Carry on';

  @override
  String get planPauseAction => 'Pause';

  @override
  String get planLeaveAction => 'Leave this Plan';

  @override
  String get planGoToTodayAction => 'Go to Today';

  @override
  String get planOpenTodayAction => 'Open today’s Circle';

  @override
  String get planRevisitAction => 'This stage again next time';

  @override
  String get planSeeReviewAction => 'See what you told THIRTY';

  @override
  String get planLeaveDialogTitle => 'Leave this Plan?';

  @override
  String get planLeaveDialogBody =>
      'Its Circles stay in your history. You can start it again from stage 1.';

  @override
  String get planLeaveDialogStayAction => 'Stay';

  @override
  String get planLeaveDialogConfirmAction => 'Leave';

  @override
  String get planSwitchDialogTitle => 'Start another Plan?';

  @override
  String planSwitchDialogBody(String starting, String pausing, int stage) {
    return 'Starting $starting will pause $pausing at stage $stage. You can come back to it later.';
  }

  @override
  String get planSwitchDialogNotNowAction => 'Not now';

  @override
  String planStageGuidedOnStatus(String date) {
    return 'Guided $date';
  }

  @override
  String get planStageSetAsideStatus => 'Set aside';

  @override
  String get planStageNextStatus => 'Next';

  @override
  String get planStageAgainNextStatus => 'Again next time';

  @override
  String get planReviewHeading => 'What you told THIRTY';

  @override
  String planEarlierReviewHeading(int cycle) {
    return 'What you told THIRTY · cycle $cycle';
  }

  @override
  String get planGentlerNote => 'Circles in this cycle are being kept gentler.';

  @override
  String get planUsualPacingAction => 'Use usual pacing';

  @override
  String get planReviewNoAnswersLine =>
      'You didn’t answer after these Circles, so THIRTY can’t say which stages suited you.';

  @override
  String planReviewOnePositiveLine(String stage) {
    return 'You said $stage was useful.';
  }

  @override
  String get planReviewOthersUnansweredLine =>
      'You didn’t answer after the others.';

  @override
  String planReviewWasNotLine(String stage) {
    return 'You said $stage wasn’t.';
  }

  @override
  String planReviewSeveralPositiveLine(String stages) {
    return 'You said these stages were useful: $stages.';
  }

  @override
  String get planReviewAllRejectedLine =>
      'You said none of these stages was useful, so THIRTY hasn’t made a last Circle from them.';

  @override
  String get planReviewSomeNotUsefulLine =>
      'Some stages didn’t feel useful, and THIRTY set the others aside. It hasn’t made a last Circle from them.';

  @override
  String get planAnswerVeryUseful => 'Very useful';

  @override
  String get planAnswerSomewhatUseful => 'Somewhat useful';

  @override
  String get planAnswerNotUseful => 'Not useful';

  @override
  String get planAnswerNone => 'No answer';

  @override
  String planReviewYouSaid(String answer) {
    String _temp0 = intl.Intl.selectLogic(answer, {
      'veryUseful': 'very useful',
      'somewhatUseful': 'somewhat useful',
      'notUseful': 'not useful',
      'other': 'no answer',
    });
    return 'You said $_temp0';
  }

  @override
  String get planComparedHeading => 'Compared with last time';

  @override
  String planReviewBothTimesLine(String stage, String answer) {
    String _temp0 = intl.Intl.selectLogic(answer, {
      'veryUseful': 'Very useful',
      'somewhatUseful': 'Somewhat useful',
      'notUseful': 'Not useful',
      'other': 'No answer',
    });
    return '$stage · $_temp0 both times.';
  }

  @override
  String planReviewLastTimeThisTimeLine(String stage, String last, String now) {
    String _temp0 = intl.Intl.selectLogic(last, {
      'veryUseful': 'Very useful',
      'somewhatUseful': 'Somewhat useful',
      'notUseful': 'Not useful',
      'other': 'No answer',
    });
    String _temp1 = intl.Intl.selectLogic(now, {
      'veryUseful': 'very useful',
      'somewhatUseful': 'somewhat useful',
      'notUseful': 'not useful',
      'other': 'no answer',
    });
    return '$stage · $_temp0 last time, $_temp1 this time.';
  }

  @override
  String planSkippedLine(String parts) {
    return 'Skipped: $parts';
  }

  @override
  String get planKeepOneAction => 'Keep one of these Circles';

  @override
  String get planKeepSheetTitle => 'Keep one of these Circles';

  @override
  String get planGoThroughAgainAction => 'Go through it again';

  @override
  String get planChooseAnotherAction => 'Choose another Plan';

  @override
  String get planEnoughAction => 'That’s enough for now';

  @override
  String get planKeepNote =>
      'Kept Circles stay yours, with or without Premium. You’ll find this one in Yours, under You.';

  @override
  String get planInYoursStatus => 'In Yours';

  @override
  String get planKeepSheetDismissLabel => 'Close';

  @override
  String get planEndedTodayLine => 'Your Plan has reached its end.';

  @override
  String get planReviewInPlansAction => 'Review in Plans';

  @override
  String planTodayStageLabel(String plan, int number) {
    return '$plan · Stage $number of 5';
  }

  @override
  String planTodayStageSpokenLabel(String plan, int number) {
    return '$plan, stage $number of 5';
  }

  @override
  String planListTwo(String first, String second) {
    return '$first and $second';
  }

  @override
  String planListEnd(String rest, String last) {
    return '$rest and $last';
  }

  @override
  String planListComma(String first, String rest) {
    return '$first, $rest';
  }

  @override
  String planShortDate(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat('d MMM', localeName);
    final String dateString = dateDateFormat.format(date);

    return '$dateString';
  }

  @override
  String planShortDateIrregular(int day, DateTime month) {
    final intl.DateFormat monthDateFormat = intl.DateFormat.MMM(localeName);
    final String monthString = monthDateFormat.format(month);

    return '$day $monthString';
  }

  @override
  String plansOtherPlanLine(String need, String card) {
    return '$need · $card';
  }

  @override
  String plansCatalogueCardSemanticsLabel(
    String plan,
    String need,
    String card,
    String stages,
  ) {
    return '$plan. $need. $card Stages: $stages.';
  }

  @override
  String planStageRowSpokenTitle(int number, String stage) {
    return 'Stage $number, $stage';
  }

  @override
  String get planDetailAppBarTitle => 'Plan';

  @override
  String planDetailStageRowTitle(int number, String stage) {
    return '$number · $stage';
  }

  @override
  String get welcomeHeading => 'One thing for today.';

  @override
  String get welcomeBody =>
      'THIRTY helps you choose one small thing for today. That’s your Circle. It can take up to 30 minutes, and you can close it whenever you like.';

  @override
  String get welcomeContinueAction => 'Continue';

  @override
  String get youAboutWellbeingTitle => 'About your wellbeing';

  @override
  String get youAboutWellbeingBody =>
      'THIRTY is designed for everyday wellbeing for adults aged 18 and over. It is not a medical device and does not diagnose, treat, cure or prevent any medical condition.';

  @override
  String get youAboutWellbeingConsult =>
      'For medical advice, diagnosis or treatment, please consult a qualified healthcare professional.';
}
