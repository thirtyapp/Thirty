import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'gen/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// The product name: the app title (MaterialApp.onGenerateTitle) and the name shown in the You tab's About card. A brand: never translated in any language.
  ///
  /// In en, this message translates to:
  /// **'THIRTY'**
  String get brandName;

  /// You tab: the heading of the About section, above the informational card that shows the product name and the running version. A short section heading; the section has no links or actions.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get youAboutSectionTitle;

  /// You tab, About card: the line under the product name that shows which build is running. {version} is the app's version string exactly as the build reports it (digits, dots and a plus sign, e.g. major.minor.patch+build): inserted verbatim, never translated, reformatted or padded.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String youAboutVersion(String version);

  /// You tab: the page's main heading, shown in the editorial serif under the THIRTY wordmark at the top of the page and announced as a heading. It names the tab (the same word as the tab's name in the bottom navigation): the person's own space in the app, not an account or profile.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get youPageTitle;

  /// You tab: the one-line subtitle directly under the page heading. A calm description of the page as the person's own space in the app (their experience, preferences and data), not an account. THIRTY is the product name (see brandName) and is never translated. Ends with a full stop.
  ///
  /// In en, this message translates to:
  /// **'Your space in THIRTY.'**
  String get youPageSubtitle;

  /// You tab: the heading of the Personal section, above the card with what is the person's own and stays on this device: their optional first name, what THIRTY remembers, the Circles they kept and their Circle history. A short section heading, announced as a heading.
  ///
  /// In en, this message translates to:
  /// **'Personal'**
  String get youPersonalSectionTitle;

  /// You tab: the heading of the Preferences section, above the card with the app's settings: the daily reminder, appearance (theme) and, in builds that include it, spoken guidance. A short section heading, announced as a heading.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get youPreferencesSectionTitle;

  /// You tab: the heading of the Data & privacy section, above the card with the privacy and data controls: the usage-data choice, copying the Circle history as text, and deleting the Circle history. A short section heading, announced as a heading; the ampersand is part of the heading.
  ///
  /// In en, this message translates to:
  /// **'Data & privacy'**
  String get youDataPrivacySectionTitle;

  /// You tab, Personal section: the title of the row that opens the What THIRTY remembers page, where the person sees what they have told THIRTY after their Circles, need by need. The row is one button: a screen reader reads this title, a comma and the line under it (youPersonalMemoryDetail) together as one label. The same words also name that page and appear elsewhere in the app; this key is only the row on You. THIRTY is the product name (see brandName) and is never translated.
  ///
  /// In en, this message translates to:
  /// **'What THIRTY remembers'**
  String get youPersonalMemoryTitle;

  /// You tab, Personal section: the supporting line under youPersonalMemoryTitle, saying what that page holds: what the person has told THIRTY ("it"), grouped need by need. Shown in smaller secondary text under youPersonalMemoryTitle; a screen reader reads it after the title and a comma, as part of the row's one label. It describes the row and is not a separate instruction or hint. Uses a typographic apostrophe (’).
  ///
  /// In en, this message translates to:
  /// **'What you’ve told it, need by need'**
  String get youPersonalMemoryDetail;

  /// You tab, Personal section: the title of the row that opens the person's Circle history, the dated record of their Circles kept on this device. The row is one button: a screen reader reads this title, a comma and the line under it (youPersonalHistoryDetail) together as one label. It is not the Yours row (the Circles the person chose to keep) and not the Insights heading that uses the same words; this key is only the row on You.
  ///
  /// In en, this message translates to:
  /// **'Your Circles'**
  String get youPersonalHistoryTitle;

  /// You tab, Personal section: the supporting line under youPersonalHistoryTitle, saying what the Circle history holds: each of the person's Circles, recorded as it happened. Shown in smaller secondary text under youPersonalHistoryTitle; a screen reader reads it after the title and a comma, as part of the row's one label. It describes the row and is not a separate instruction or hint.
  ///
  /// In en, this message translates to:
  /// **'Every Circle, as it happened'**
  String get youPersonalHistoryDetail;

  /// You tab, Preferences section: the title of the appearance row, shown above the choice of theme (themeModeSystem, themeModeLight, themeModeDark). A short row title.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get youAppearanceTitle;

  /// You tab, appearance row: the theme choice that follows the device's own light or dark setting. One of the three theme choices under youAppearanceTitle, always in the order themeModeSystem, themeModeLight, themeModeDark. The three share one row as a segmented control when every label fits its third of the width on one line; otherwise they stack as three rows. A screen reader reads this word as the choice's label, with its selected state, inside the group announced as Theme. A single short word.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeModeSystem;

  /// You tab, appearance row: the theme choice that always shows THIRTY in its light colours. One of the three theme choices under youAppearanceTitle, always in the order themeModeSystem, themeModeLight, themeModeDark. The three share one row as a segmented control when every label fits its third of the width on one line; otherwise they stack as three rows. A screen reader reads this word as the choice's label, with its selected state, inside the group announced as Theme. A single short word.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeModeLight;

  /// You tab, appearance row: the theme choice that always shows THIRTY in its dark colours. One of the three theme choices under youAppearanceTitle, always in the order themeModeSystem, themeModeLight, themeModeDark. The three share one row as a segmented control when every label fits its third of the width on one line; otherwise they stack as three rows. A screen reader reads this word as the choice's label, with its selected state, inside the group announced as Theme. A single short word.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeModeDark;

  /// You tab, Personal section: the title of the first-name row, shown above the line under it: the person's saved first name when they have saved one (it is optional), otherwise the prompt youPersonalNameAddPrompt. The row is one button that opens the first-name editor: a screen reader reads this title, a comma and the line shown under it (the saved first name or youPersonalNameAddPrompt) together as one label. It labels the person's name and is never the name itself. The first-name editor has its own separate title with the same words; this key is only the row on You. A short row title.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get youPersonalNameTitle;

  /// You tab, Personal section: the supporting prompt under youPersonalNameTitle, shown only when no first name has been saved; once the person saves a first name, it is replaced by their name exactly as they entered it. Shown in smaller accent-coloured text under youPersonalNameTitle; a screen reader reads it after the title and a comma, as part of the row's one label, and it is never announced on its own. It invites the person to add their optional first name: it is not the person's stored first name, is never saved as one and never appears in stored data.
  ///
  /// In en, this message translates to:
  /// **'Add your name'**
  String get youPersonalNameAddPrompt;

  /// First-name editor (the dialog that opens from the Your name row on You): the dialog's title. It is shown at the top of the dialog, above firstNameEditorSupporting and the one editable first-name field, which has its own separate label. It names what the dialog lets the person edit, their optional first name; it is never the name itself and never contains what the person types. A screen reader reads it as the dialog's title. In English it has the same words as youPersonalNameTitle, the title of the Personal name row on You, but it is a different key with its own owner: translate it as the title of this dialog. A short title.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get firstNameEditorTitle;

  /// First-name editor (the dialog that opens from the Your name row on You): the supporting line shown immediately below the dialog's title, firstNameEditorTitle, and above the first-name field. It explains, calmly and without technical words, why THIRTY optionally uses a first name: only to make the app feel a little more personal. It must not suggest an account, an online profile or sign-in, or that the name is sent to or stored on a server. It is always shown while the dialog is open and never changes with what the person types: it is not a validation or error message. THIRTY is the product name and stays as it is.
  ///
  /// In en, this message translates to:
  /// **'Used only to make THIRTY feel a little more personal.'**
  String get firstNameEditorSupporting;

  /// First-name editor (the dialog that opens from the Your name row on You): the label of the quiet text button shown under the first-name field. It is displayed only when a first name already exists, that is when one is already saved on this device. Tapping it clears that optional first name stored on the device, and nothing else: it does not delete Circle history, kept Circles or any other preference. It is intentionally a quiet, non-destructive-looking preference action, never shown in a warning colour, and it has no destructive confirmation dialog: the person can add a name again at any time. It is different from the broader data-deletion actions elsewhere in THIRTY, such as deleting Circle history, and must not be translated like them. It must not be confused with youPersonalNameAddPrompt, the Personal name-row prompt that invites the person to add a name. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Remove name'**
  String get firstNameEditorRemoveNameAction;

  /// First-name editor (the dialog that opens from the Your name row on You): the label of the action that saves the edited optional first name. It appears inside the first-name editor dialog, as its last action, after Cancel. The action is disabled when the entered value is blank (or only spaces) or otherwise invalid, such as longer than the allowed length, and enabled only for a valid name. Saving uses the existing name-storage behaviour: the name stays on this device, exactly as typed once trimmed; the keyboard Done key saves the same way. It is not the first-use onboarding action, which is separately labelled Continue. It is a short button label, not a status message or a confirmation that something was saved, and it should remain understandable whether the button is enabled or disabled, without any change to what the button does. A screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get firstNameEditorSaveAction;

  /// First-name editor (the dialog that opens from the Your name row on You): the label of the visible Cancel button in the actions of the dialog. It belongs only to this dialog and is placed before Save in the dialog actions. Tapping it closes the dialog without saving any edits: it does not remove or change the first name already stored on this device. It stays available when Save is disabled, for example while the field is blank or the name is too long. A short action label; a screen reader announces it as a button. It is not the accessibility label of the dialog background (the barrier), which has its own key, firstNameEditorDismissBarrierLabel. The two English strings currently match, but they must remain independently translatable.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get firstNameEditorCancelAction;

  /// First-name editor (the dialog that opens from the Your name row on You): the accessibility label of the modal dialog barrier, the dimmed background outside the visible content of the dialog. It is an accessibility label, not an additional visible button, and it is never shown as text. It describes the action of dismissing the modal dialog: tapping or activating the barrier closes the editor without saving any edits. It must not suggest deleting, removing or clearing the stored name. A screen reader encounters it as a separate dismissal target, after the content and actions of the dialog. It is separate from the visible Cancel button, which uses firstNameEditorCancelAction. The translation should describe the dismiss function of the barrier, even if a future language uses different wording from the visible button.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get firstNameEditorDismissBarrierLabel;

  /// Plans: the name of the launch Plan for More Energy (Plan id getting_going). Shown as the Plan's title on the Plans page and its own page, in Today's stage label and in Insights. A short proper name. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Getting going'**
  String get planGettingGoingName;

  /// Plans: the name of the launch Plan for Clearer Head (Plan id making_room). Shown as the Plan's title on the Plans page and its own page, in Today's stage label and in Insights. A short proper name. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Making room'**
  String get planMakingRoomName;

  /// Plans: the name of the launch Plan for Gentler Pace (Plan id slowing_down). Shown as the Plan's title on the Plans page and its own page, in Today's stage label and in Insights. A short proper name. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Slowing down'**
  String get planSlowingDownName;

  /// Plans: the name of stage 1 of 5 of the Getting going Plan (stage id getting_going.1; its role in the arc: begin). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Loosen up'**
  String get planGettingGoingStage1Name;

  /// Plans: the name of stage 2 of 5 of the Getting going Plan (stage id getting_going.2; its role in the arc: develop). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'On your feet'**
  String get planGettingGoingStage2Name;

  /// Plans: the name of stage 3 of 5 of the Getting going Plan (stage id getting_going.3; its role in the arc: apply). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Two together'**
  String get planGettingGoingStage3Name;

  /// Plans: the name of stage 4 of 5 of the Getting going Plan (stage id getting_going.4; its role in the arc: apply in a new setting). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Fresh air'**
  String get planGettingGoingStage4Name;

  /// Plans: the name of stage 5 of 5 of the Getting going Plan (stage id getting_going.5; its role in the arc: consolidate). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Your mix'**
  String get planGettingGoingStage5Name;

  /// Plans: the name of stage 1 of 5 of the Making room Plan (stage id making_room.1; its role in the arc: begin). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Out of your head'**
  String get planMakingRoomStage1Name;

  /// Plans: the name of stage 2 of 5 of the Making room Plan (stage id making_room.2; its role in the arc: develop). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Room around you'**
  String get planMakingRoomStage2Name;

  /// Plans: the name of stage 3 of 5 of the Making room Plan (stage id making_room.3; its role in the arc: apply). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Down to one'**
  String get planMakingRoomStage3Name;

  /// Plans: the name of stage 4 of 5 of the Making room Plan (stage id making_room.4; its role in the arc: protect). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Less coming in'**
  String get planMakingRoomStage4Name;

  /// Plans: the name of stage 5 of 5 of the Making room Plan (stage id making_room.5; its role in the arc: consolidate). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Your way'**
  String get planMakingRoomStage5Name;

  /// Plans: the name of stage 1 of 5 of the Slowing down Plan (stage id slowing_down.1; its role in the arc: begin). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Slow hands'**
  String get planSlowingDownStage1Name;

  /// Plans: the name of stage 2 of 5 of the Slowing down Plan (stage id slowing_down.2; its role in the arc: develop). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Ease the body'**
  String get planSlowingDownStage2Name;

  /// Plans: the name of stage 3 of 5 of the Slowing down Plan (stage id slowing_down.3; its role in the arc: apply). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Something quiet'**
  String get planSlowingDownStage3Name;

  /// Plans: the name of stage 4 of 5 of the Slowing down Plan (stage id slowing_down.4; its role in the arc: apply in a new setting). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Somewhere slower'**
  String get planSlowingDownStage4Name;

  /// Plans: the name of stage 5 of 5 of the Slowing down Plan (stage id slowing_down.5; its role in the arc: consolidate). Shown in the Plan's stage list and headings, its review, the Plans card and Today's line; a short name, never a sentence. A display name only: THIRTY identifies it by its id, never by this text, so translating it changes no stored record. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Your pace'**
  String get planSlowingDownStage5Name;

  /// Plans tab: the page's main heading, in the editorial serif at the top of the page and announced as a heading. It names the tab (the same word as the tab's name in the bottom navigation). Not the heading of the list of all Plans, which has its own key (plansAllPlansSectionTitle).
  ///
  /// In en, this message translates to:
  /// **'Plans'**
  String get plansPageTitle;

  /// Plans tab: the one-line subtitle under the page heading. A calm description of what Plans are for. Ends with a full stop.
  ///
  /// In en, this message translates to:
  /// **'Where your next few Circles are going.'**
  String get plansPageSubtitle;

  /// Plans tab: the short note at the top of the page explaining a Plan: it steers the next few Circles for one need and waits on other days. Plans count Circles on the days the person chooses this need; never days, streaks, scores, "done" or "completed". Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'A Plan guides a few Circles around one need. It waits on days you choose something else.'**
  String get plansPageIntro;

  /// Plans tab: the heading of the section with the person's own Plan (the active one, else a paused one, else the latest one that reached its end). A short section heading.
  ///
  /// In en, this message translates to:
  /// **'Your Plan'**
  String get plansYourPlanSectionTitle;

  /// Plans tab: the heading of the list of the other launch Plans, shown under Your Plan. A short section heading.
  ///
  /// In en, this message translates to:
  /// **'Other Plans'**
  String get plansOtherPlansSectionTitle;

  /// Plans tab: the heading of the list of all three launch Plans, shown when the person has no Plan of their own yet. In English the same word as the page heading (plansPageTitle), but a separate key with its own owner: translate it as a section heading.
  ///
  /// In en, this message translates to:
  /// **'Plans'**
  String get plansAllPlansSectionTitle;

  /// A Plan's page: the heading above the Plan's five stages (its arc). A short section heading.
  ///
  /// In en, this message translates to:
  /// **'The five stages'**
  String get planStagesSectionTitle;

  /// Plans tab and a Plan's page, without Premium: the calm note that Plans run with Premium, above the action to start with Premium. A fact, never pressure or urgency. Plans count Circles on the days the person chooses this need; never days, streaks, scores, "done" or "completed". Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Plans run with Premium. Each one is five Circles with a direction, on the days you choose its need.'**
  String get plansFreeNote;

  /// A Plan's page: the purpose of the Getting going Plan (Plan id getting_going), under its name. One sentence. Plans count Circles on the days the person chooses this need; never days, streaks, scores, "done" or "completed". Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'A few Circles that try different ways of getting moving, at home and outside, and end with a mix of what suited you.'**
  String get planGettingGoingPurpose;

  /// Plans tab: the Getting going Plan's one-line card text (Plan id getting_going), under its name; also part of the card's spoken label. One short sentence. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'From a stretch at home to time outside, in five Circles.'**
  String get planGettingGoingCard;

  /// A Plan's page: the purpose of the Making room Plan (Plan id making_room), under its name. Two sentences. Plans count Circles on the days the person chooses this need; never days, streaks, scores, "done" or "completed". Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'A few Circles that make a little room: on paper, around you and in what you let in. They end with a mix of what suited you.'**
  String get planMakingRoomPurpose;

  /// Plans tab: the Making room Plan's one-line card text (Plan id making_room), under its name; also part of the card's spoken label. One short line. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Paper, then a space, then one thing. Five Circles.'**
  String get planMakingRoomCard;

  /// A Plan's page: the purpose of the Slowing down Plan (Plan id slowing_down), under its name. Two sentences. Plans count Circles on the days the person chooses this need; never days, streaks, scores, "done" or "completed". Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'A few unhurried Circles: something in your hands, an easy stretch, something quiet and a slower place. They end with a mix of what suited you.'**
  String get planSlowingDownPurpose;

  /// Plans tab: the Slowing down Plan's one-line card text (Plan id slowing_down), under its name; also part of the card's spoken label. One short line. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Hands, body, quiet, then a slower place. Five Circles.'**
  String get planSlowingDownCard;

  /// Today and a Plan's page: the line for stage 1 of the Getting going Plan (stage id getting_going.1, "Loosen up"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Start small: a stretch at home.'**
  String get planGettingGoingStage1TodayLine;

  /// Today and a Plan's page: the line for stage 2 of the Getting going Plan (stage id getting_going.2, "On your feet"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'One part that keeps you on your feet for a while.'**
  String get planGettingGoingStage2TodayLine;

  /// Today and a Plan's page: the line for stage 3 of the Getting going Plan (stage id getting_going.3, "Two together"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Two kinds of moving, one after the other.'**
  String get planGettingGoingStage3TodayLine;

  /// Today and a Plan's page: the line for stage 4 of the Getting going Plan (stage id getting_going.4, "Fresh air"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Take it outside: a walk, or air at an open door.'**
  String get planGettingGoingStage4TodayLine;

  /// Today and a Plan's page: the line for stage 1 of the Making room Plan (stage id making_room.1, "Out of your head"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Everything on your mind onto paper. No sorting yet.'**
  String get planMakingRoomStage1TodayLine;

  /// Today and a Plan's page: the line for stage 2 of the Making room Plan (stage id making_room.2, "Room around you"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Clear one space around you.'**
  String get planMakingRoomStage2TodayLine;

  /// Today and a Plan's page: the line for stage 3 of the Making room Plan (stage id making_room.3, "Down to one"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Narrow it down to one thing.'**
  String get planMakingRoomStage3TodayLine;

  /// Today and a Plan's page: the line for stage 4 of the Making room Plan (stage id making_room.4, "Less coming in"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Screens down, and just one thing coming in.'**
  String get planMakingRoomStage4TodayLine;

  /// Today and a Plan's page: the line for stage 1 of the Slowing down Plan (stage id slowing_down.1, "Slow hands"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Something warm, or one small thing to look after.'**
  String get planSlowingDownStage1TodayLine;

  /// Today and a Plan's page: the line for stage 2 of the Slowing down Plan (stage id slowing_down.2, "Ease the body"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'An easy stretch, only as far as is comfortable.'**
  String get planSlowingDownStage2TodayLine;

  /// Today and a Plan's page: the line for stage 3 of the Slowing down Plan (stage id slowing_down.3, "Something quiet"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'One quiet thing to listen to or read.'**
  String get planSlowingDownStage3TodayLine;

  /// Today and a Plan's page: the line for stage 4 of the Slowing down Plan (stage id slowing_down.4, "Somewhere slower"): what today's Circle in this stage is about. One short line, an invitation, never an instruction to exert or a promised outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Somewhere slower: outside, or by an open door.'**
  String get planSlowingDownStage4TodayLine;

  /// Today and a Plan's page: stage 5's line when the person said no earlier stage was useful (or did not answer): the last Circle mixes the Plan's earlier stages. Uses a typographic apostrophe (’). Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'A mix of this Plan’s earlier stages.'**
  String get planStageFiveMixLine;

  /// Today and a Plan's page: stage 5's line when the person said exactly one earlier stage was useful. {stage} is that stage's name (e.g. Fresh air), inserted as shown in the stage list. Never claims the stage worked or helped: only what the person said. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Built around {stage}, which you said was useful.'**
  String planStageFiveLedLine(String stage);

  /// Today and a Plan's page: stage 5's line when the person said two or more earlier stages were useful: the last Circle combines them. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'The stages you said were useful, together.'**
  String get planStageFiveTogetherLine;

  /// A Plan's page, before it starts: what the Plan does. {need} is the need's display name (More Energy, Clearer Head or Gentler Pace), inserted as shown elsewhere in the app. Plans count Circles on the days the person chooses this need; never days, streaks, scores, "done" or "completed". Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Five Circles on days you choose {need}. It waits on other days.'**
  String planReadyLine(String need);

  /// A Plan's page and Insights: the heading of the stage the Plan is at. {number} is the stage number (1–5) as digits; {stage} is its name. The middle dot separates number and name. Never "completed".
  ///
  /// In en, this message translates to:
  /// **'Stage {number} of 5 · {stage}'**
  String planStageHeading(int number, String stage);

  /// A Plan's page: what happens next when today's Circle is not yet in this stage. {need} is the need's display name (More Energy, Clearer Head or Gentler Pace), inserted as shown elsewhere in the app. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Next time you choose {need}, your Circle follows this stage.'**
  String planNextLine(String need);

  /// A Plan's page: today's Circle is in this stage. Uses a typographic apostrophe (’). Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Today’s Circle follows this stage.'**
  String get planTodayLine;

  /// A Plan's page: today the person chose another need, so the Plan waits. {need} is the need's display name (More Energy, Clearer Head or Gentler Pace), inserted as shown elsewhere in the app. Calm, never a reminder or pressure. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your next {need} day.'**
  String planWaitingOtherNeedLine(String need);

  /// A Plan's page: today's Circle could not be built from this stage within today's time and the person's choices, so the stage waits. Typographic apostrophes (’). Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Today’s Circle couldn’t follow this stage. The stage will wait.'**
  String get planWaitingFitLine;

  /// A Plan's page and Plans tab: a Plan the person paused. {stage} is the stage number (1–5) as digits. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Paused at stage {stage}. It stays here until you carry on.'**
  String planPausedLine(int stage);

  /// A Plan's page and Plans tab, after Premium ended: the Plan's place is kept. {stage} is the stage number (1–5) as digits. A fact, never pressure. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Saved at stage {stage}. It carries on with Premium.'**
  String planLapsedLine(int stage);

  /// A Plan's page: the Plan's cycle reached its end and THIRTY guided all five stages. "Guided" means THIRTY guided a Circle in that stage, never that the person completed it. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'This Plan has reached its end. All five stages guided.'**
  String get planReachedEndAllGuidedLine;

  /// A Plan's page: the Plan's cycle reached its end with some stages set aside. {guided} and {setAside} are counts of stages (0–5) as digits: how many THIRTY guided and how many it set aside. "Guided" never means completed. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'This Plan has reached its end: {guided, plural, one{{guided} stage} other{{guided} stages}} guided, {setAside, plural, one{{setAside} stage} other{{setAside} stages}} set aside.'**
  String planReachedEndLine(int guided, int setAside);

  /// A Plan's page and Insights: the Plan reached its end but its stage records are gone (the history was deleted). Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'This Plan has reached its end.'**
  String get planEndedWithoutRecordLine;

  /// A Plan's page: the person left this Plan. {guided} and {setAside} are counts of stages (0–5) as digits: how many THIRTY guided and how many it set aside. "Guided" never means completed. Never blames the person. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'You left this Plan: {guided, plural, one{{guided} stage} other{{guided} stages}} guided, {setAside, plural, one{{setAside} stage} other{{setAside} stages}} set aside.'**
  String planLeftLine(int guided, int setAside);

  /// A Plan's page: every stage was set aside, and why: the three ways a part can be unavailable, all named (left out, not to be suggested, resting). Never blames the person. THIRTY is the product name. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Every stage of this Plan uses parts you’ve left out, parts you’ve asked THIRTY not to suggest, or parts that are resting for now.'**
  String get planAllSetAsideLine;

  /// A Plan's page: the person asked for this stage again next time. {stage} is the stage's name. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'{stage} again next time.'**
  String planRevisitPendingLine(String stage);

  /// A Plan's page: a stage set aside because its main part is one the person asked THIRTY to leave out. {part} is the name of a part of a Circle (e.g. A brisk walk), inserted as shown elsewhere. The person's own control, never blamed. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Set aside this time: it’s built around {part}, which you’ve asked THIRTY to leave out.'**
  String planSetAsideLeftOutLine(String part);

  /// A Plan's page: a stage set aside because its main part is resting after the person said it wasn't useful, when the date is not known. {part} is the name of a part of a Circle (e.g. A brisk walk), inserted as shown elsewhere. The date variant is planSetAsideRestingSinceLine. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Set aside this time: it’s built around {part}, which is resting after you said it wasn’t useful.'**
  String planSetAsideRestingLine(String part);

  /// A Plan's page: as planSetAsideRestingLine, with the date the person said it. {part} is the name of a part of a Circle (e.g. A brisk walk), inserted as shown elsewhere; {since} is that date already formatted for display (e.g. 12 Oct). Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Set aside this time: it’s built around {part}, which is resting after you said it wasn’t useful on {since}.'**
  String planSetAsideRestingSinceLine(String part, String since);

  /// A Plan's page: a stage set aside because its main part is one the person asked THIRTY not to suggest. {part} is the name of a part of a Circle (e.g. A brisk walk), inserted as shown elsewhere. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Set aside this time: it’s built around {part}, which you asked THIRTY not to suggest.'**
  String planSetAsideNotSuggestedLine(String part);

  /// A Plan's page and the switch dialog: starts this Plan at stage 1 (it does not start today's Circle). A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Start this Plan'**
  String get planStartAction;

  /// Plans tab and a Plan's page, without Premium: opens the Premium offer. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Start with Premium'**
  String get planStartWithPremiumAction;

  /// A Plan's page after Premium ended: opens the Premium offer to carry on from the saved stage. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Carry on with Premium'**
  String get planCarryOnWithPremiumAction;

  /// A Plan's page and the switch dialog: carries on a paused Plan from its stage. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Carry on'**
  String get planCarryOnAction;

  /// A Plan's page: pauses the Plan at its stage. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get planPauseAction;

  /// A Plan's page: opens the confirmation to leave the Plan. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Leave this Plan'**
  String get planLeaveAction;

  /// A Plan's page: goes to the Today tab. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Go to Today'**
  String get planGoToTodayAction;

  /// A Plan's page: opens today's Circle, which follows this stage. Uses a typographic apostrophe (’). A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Open today’s Circle'**
  String get planOpenTodayAction;

  /// A Plan's page: asks for this stage again the next time. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'This stage again next time'**
  String get planRevisitAction;

  /// A Plan's page and Plans tab: opens the Plan's review of what the person said after its Circles. THIRTY is the product name. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'See what you told THIRTY'**
  String get planSeeReviewAction;

  /// The leave dialog, opened by Leave this Plan on a Plan's page: its title, a question. Leaving keeps the Plan's Circles in history.
  ///
  /// In en, this message translates to:
  /// **'Leave this Plan?'**
  String get planLeaveDialogTitle;

  /// The leave dialog: what leaving means. Nothing is deleted. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Its Circles stay in your history. You can start it again from stage 1.'**
  String get planLeaveDialogBody;

  /// The leave dialog: keeps the Plan and closes the dialog. Also the spoken label of the dialog's background (tapping outside closes it the same way). A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Stay'**
  String get planLeaveDialogStayAction;

  /// The leave dialog: leaves the Plan (its Circles stay in history). A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get planLeaveDialogConfirmAction;

  /// The switch dialog, when another Plan is active: its title, a question.
  ///
  /// In en, this message translates to:
  /// **'Start another Plan?'**
  String get planSwitchDialogTitle;

  /// The switch dialog: what starting this Plan does to the active one. {starting} is the name of the Plan being started, {pausing} the name of the active Plan, {stage} the active Plan's stage number (1–5) as digits. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Starting {starting} will pause {pausing} at stage {stage}. You can come back to it later.'**
  String planSwitchDialogBody(String starting, String pausing, int stage);

  /// The switch dialog: closes it without changing either Plan. Also the spoken label of the dialog's background. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get planSwitchDialogNotNowAction;

  /// A Plan's page, the stage list: a stage THIRTY guided a Circle in, with its date. {date} is the date already formatted for display (e.g. 12 Oct). "Guided" never means done or completed.
  ///
  /// In en, this message translates to:
  /// **'Guided {date}'**
  String planStageGuidedOnStatus(String date);

  /// A Plan's page, the stage list: a stage set aside this time. A short status.
  ///
  /// In en, this message translates to:
  /// **'Set aside'**
  String get planStageSetAsideStatus;

  /// A Plan's page, the stage list: the stage the Plan is at. A short status.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get planStageNextStatus;

  /// A Plan's page, the stage list: a stage the person asked for again next time. A short status.
  ///
  /// In en, this message translates to:
  /// **'Again next time'**
  String get planStageAgainNextStatus;

  /// A Plan's page: the heading of the review of what the person said after the Plan's Circles. Shown in capitals by the design. THIRTY is the product name.
  ///
  /// In en, this message translates to:
  /// **'What you told THIRTY'**
  String get planReviewHeading;

  /// A Plan's page: the heading of an earlier cycle's review. {cycle} is the cycle number (1, 2, …) as digits.
  ///
  /// In en, this message translates to:
  /// **'What you told THIRTY · cycle {cycle}'**
  String planEarlierReviewHeading(int cycle);

  /// A Plan's page: the fact that the person applied an Insight that keeps this cycle's Circles gentler. A fact, never a health claim.
  ///
  /// In en, this message translates to:
  /// **'Circles in this cycle are being kept gentler.'**
  String get planGentlerNote;

  /// A Plan's page: undoes the gentler setting for this cycle. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Use usual pacing'**
  String get planUsualPacingAction;

  /// A Plan's review: the person gave no answers. Never blames the person. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'You didn’t answer after these Circles, so THIRTY can’t say which stages suited you.'**
  String get planReviewNoAnswersLine;

  /// A Plan's review: exactly one stage was answered useful. {stage} is its name. Only what the person said, never an outcome. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'You said {stage} was useful.'**
  String planReviewOnePositiveLine(String stage);

  /// A Plan's review: after planReviewOnePositiveLine, the other stages have no answer. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'You didn’t answer after the others.'**
  String get planReviewOthersUnansweredLine;

  /// A Plan's review: a stage the person said was not useful ("wasn’t" refers back to "useful" in the line before). {stage} is its name. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'You said {stage} wasn’t.'**
  String planReviewWasNotLine(String stage);

  /// A Plan's review: two or more stages were answered useful. {stages} is their names as one list, already joined with planListTwo / planListEnd (e.g. Loosen up, On your feet and Two together). Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'You said these stages were useful: {stages}.'**
  String planReviewSeveralPositiveLine(String stages);

  /// A Plan's review: every stage was answered not useful, so there is no stage-5 Circle. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'You said none of these stages was useful, so THIRTY hasn’t made a last Circle from them.'**
  String get planReviewAllRejectedLine;

  /// A Plan's review: some stages were answered not useful and THIRTY set the others aside, so there is no stage-5 Circle. Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Some stages didn’t feel useful, and THIRTY set the others aside. It hasn’t made a last Circle from them.'**
  String get planReviewSomeNotUsefulLine;

  /// A Plan's review: the answer "Very useful" the person gave after a stage's Circle, shown beside the stage. A short label.
  ///
  /// In en, this message translates to:
  /// **'Very useful'**
  String get planAnswerVeryUseful;

  /// A Plan's review: the answer "Somewhat useful", shown beside the stage. A short label.
  ///
  /// In en, this message translates to:
  /// **'Somewhat useful'**
  String get planAnswerSomewhatUseful;

  /// A Plan's review: the answer "Not useful", shown beside the stage. A short label.
  ///
  /// In en, this message translates to:
  /// **'Not useful'**
  String get planAnswerNotUseful;

  /// A Plan's review: a stage after which the person gave no answer. A short label; never a reproach.
  ///
  /// In en, this message translates to:
  /// **'No answer'**
  String get planAnswerNone;

  /// A Plan's review, the Keep list: the answer the person gave after that Circle, as a short phrase. {answer} is the answer's id (veryUseful, somewhatUseful or notUseful), never display text; each case is that answer's words, in lower case after "You said". No full stop.
  ///
  /// In en, this message translates to:
  /// **'You said {answer, select, veryUseful{very useful} somewhatUseful{somewhat useful} notUseful{not useful} other{no answer}}'**
  String planReviewYouSaid(String answer);

  /// A Plan's review: the heading of the comparison with the cycle before. A short heading.
  ///
  /// In en, this message translates to:
  /// **'Compared with last time'**
  String get planComparedHeading;

  /// A Plan's review, compared with last time: the person gave the same answer about this stage both times. {stage} is the stage's name; {answer} is the answer's id (veryUseful, somewhatUseful or notUseful), never display text; each case is that answer's words, capitalised after the middle dot.
  ///
  /// In en, this message translates to:
  /// **'{stage} · {answer, select, veryUseful{Very useful} somewhatUseful{Somewhat useful} notUseful{Not useful} other{No answer}} both times.'**
  String planReviewBothTimesLine(String stage, String answer);

  /// A Plan's review, compared with last time: the person's answers about this stage last time and this time. {stage} is the stage's name; {last} and {now} are answer ids (veryUseful, somewhatUseful or notUseful), never display text: the first capitalised after the middle dot, the second in lower case.
  ///
  /// In en, this message translates to:
  /// **'{stage} · {last, select, veryUseful{Very useful} somewhatUseful{Somewhat useful} notUseful{Not useful} other{No answer}} last time, {now, select, veryUseful{very useful} somewhatUseful{somewhat useful} notUseful{not useful} other{no answer}} this time.'**
  String planReviewLastTimeThisTimeLine(String stage, String last, String now);

  /// A Plan's review: the parts of a stage's Circle the person skipped. {parts} is their names as one list, already joined with planListComma (e.g. A brisk walk, Write it down). No full stop.
  ///
  /// In en, this message translates to:
  /// **'Skipped: {parts}'**
  String planSkippedLine(String parts);

  /// A Plan's review: opens the list to keep one of this cycle's guided Circles. Kept Circles are the person's own, with or without Premium. Not the list's title, which has its own key (planKeepSheetTitle). A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Keep one of these Circles'**
  String get planKeepOneAction;

  /// The Keep list (a sheet over a Plan's page): its title. In English the same words as planKeepOneAction, but a separate key with its own owner: translate it as a title.
  ///
  /// In en, this message translates to:
  /// **'Keep one of these Circles'**
  String get planKeepSheetTitle;

  /// A Plan's review: starts a new cycle of the same Plan. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Go through it again'**
  String get planGoThroughAgainAction;

  /// A Plan's review: goes to the Plans tab to choose another Plan. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Choose another Plan'**
  String get planChooseAnotherAction;

  /// A Plan's review: ends without a new cycle. Calm, never a failure. Uses a typographic apostrophe (’). A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'That’s enough for now'**
  String get planEnoughAction;

  /// The Keep list: where a kept Circle goes and that it stays the person's own. Yours and You are names in the app (the Yours list under the You tab). Frozen launch copy (ADR-024 §4): keep its meaning exactly.
  ///
  /// In en, this message translates to:
  /// **'Kept Circles stay yours, with or without Premium. You’ll find this one in Yours, under You.'**
  String get planKeepNote;

  /// The Keep list: a Circle the person already kept (it is in Yours, under You). A short status.
  ///
  /// In en, this message translates to:
  /// **'In Yours'**
  String get planInYoursStatus;

  /// The Keep list: the spoken label of the sheet's background, the dimmed area outside it. Tapping it closes the list without keeping anything. An accessibility label, never shown as text.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get planKeepSheetDismissLabel;

  /// Today, after a Plan's last stage closed: a calm line, beside the way to its review. Never "completed".
  ///
  /// In en, this message translates to:
  /// **'Your Plan has reached its end.'**
  String get planEndedTodayLine;

  /// Today, after a Plan reached its end: opens its review in the Plans tab. A short button label; a screen reader reads it as a button.
  ///
  /// In en, this message translates to:
  /// **'Review in Plans'**
  String get planReviewInPlansAction;

  /// Today: the label of a Circle that is a Plan's stage. {plan} is the Plan's name; {number} the stage number (1–5) as digits. The spoken form is planTodayStageSpokenLabel.
  ///
  /// In en, this message translates to:
  /// **'{plan} · Stage {number} of 5'**
  String planTodayStageLabel(String plan, int number);

  /// Today: what a screen reader reads for planTodayStageLabel: the same words with a comma instead of the middle dot. {plan} is the Plan's name; {number} the stage number (1–5) as digits.
  ///
  /// In en, this message translates to:
  /// **'{plan}, stage {number} of 5'**
  String planTodayStageSpokenLabel(String plan, int number);

  /// Plans: a list of exactly two names (stages), as in "Loosen up and On your feet". {first} and {second} are the names. Used inside planReviewSeveralPositiveLine.
  ///
  /// In en, this message translates to:
  /// **'{first} and {second}'**
  String planListTwo(String first, String second);

  /// Plans: the end of a list of three or more names: {rest} is the earlier names already joined with planListComma, {last} the last name (e.g. "Loosen up, On your feet and Two together").
  ///
  /// In en, this message translates to:
  /// **'{rest} and {last}'**
  String planListEnd(String rest, String last);

  /// Plans: joins one name to the rest of a list with the list separator ("Loosen up, On your feet"); applied repeatedly for longer lists. {first} is a name, {rest} the remaining names already joined. Used for the start of longer lists (planListEnd), the skipped parts (planSkippedLine) and the stages in a Plans card's spoken label.
  ///
  /// In en, this message translates to:
  /// **'{first}, {rest}'**
  String planListComma(String first, String rest);

  /// Plans: a stage's date in a Plan's stage list and review, as a short day and month (English: 12 Oct; ADR-025 §5). {date} is the date; the pattern is the placeholder's explicit format (d MMM), applied in the app's language, never the device's default style. No year, no weekday.
  ///
  /// In en, this message translates to:
  /// **'{date}'**
  String planShortDate(DateTime date);

  /// Plans: a stored stage date whose day does not exist in its month (an irregular or legacy record, e.g. day 0 or 45), still shown as stored: {day} is the stored day number as digits and {month} the month, shown by the placeholder's explicit format as its short name (MMM; English: Oct), in the same order as planShortDate.
  ///
  /// In en, this message translates to:
  /// **'{day} {month}'**
  String planShortDateIrregular(int day, DateTime month);

  /// Plans tab, Other Plans list: the line under another Plan's name: its need's display name ({need}: More Energy, Clearer Head or Gentler Pace) and its card line ({card}), separated by a middle dot.
  ///
  /// In en, this message translates to:
  /// **'{need} · {card}'**
  String plansOtherPlanLine(String need, String card);

  /// Plans tab: what a screen reader reads for a Plan's card: the Plan's name ({plan}), its need ({need}), its card line ({card}, which ends with its own full stop) and its five stage names ({stages}, already joined with planListComma). An accessibility label, never shown as text.
  ///
  /// In en, this message translates to:
  /// **'{plan}. {need}. {card} Stages: {stages}.'**
  String plansCatalogueCardSemanticsLabel(
    String plan,
    String need,
    String card,
    String stages,
  );

  /// A Plan's page: the start of what a screen reader reads for a stage in the stage list, before its status and line. {number} is the stage number (1–5) as digits; {stage} its name. Never "completed".
  ///
  /// In en, this message translates to:
  /// **'Stage {number}, {stage}'**
  String planStageRowSpokenTitle(int number, String stage);

  /// A Plan's page: the title in its top bar. A single word.
  ///
  /// In en, this message translates to:
  /// **'Plan'**
  String get planDetailAppBarTitle;

  /// A Plan's page, the stage list: a stage's title, its number ({number}, 1–5, as digits) and name ({stage}), separated by a middle dot.
  ///
  /// In en, this message translates to:
  /// **'{number} · {stage}'**
  String planDetailStageRowTitle(int number, String stage);

  /// Welcome (the one screen shown before the optional name question, on a first start only): the main heading, in the editorial serif under a round window onto THIRTY's landscape and announced as a heading. A calm, plain promise that the app is about one small thing each day, not a programme or a goal. Ends with a full stop.
  ///
  /// In en, this message translates to:
  /// **'One thing for today.'**
  String get welcomeHeading;

  /// Welcome: the short explanation under the heading. It says what the app does and what a Circle is: the one thing chosen for today, which takes at most 30 minutes and can be closed at any moment, however much of it was done. THIRTY is the product name (see brandName) and is never translated; Circle is the product's own name for that one thing (capitalised, as everywhere in the app). Makes no health or medical claim.
  ///
  /// In en, this message translates to:
  /// **'THIRTY helps you choose one small thing for today. That’s your Circle. It can take up to 30 minutes, and you can close it whenever you like.'**
  String get welcomeBody;

  /// Welcome: the one button, at the bottom of the screen. It moves on to the optional name question; nothing is chosen or saved by the user here. A short action label.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get welcomeContinueAction;

  /// You tab, About card: the title of the wellbeing disclaimer, below the product name and version, and announced as a heading. It introduces the two paragraphs that follow it (youAboutWellbeingBody, then youAboutWellbeingConsult). Founder-approved wording (P3-1, 2026-12-06), always shown in full.
  ///
  /// In en, this message translates to:
  /// **'About your wellbeing'**
  String get youAboutWellbeingTitle;

  /// You tab, About card: the first paragraph of the wellbeing disclaimer, under its title (youAboutWellbeingTitle). It says who the app is for (adults aged 18 and over) and that it is not a medical device and makes no medical claim. Founder-approved wording (P3-1, 2026-12-06), always shown in full: keep its meaning exactly, with nothing added, softened or left out. THIRTY is the product name (see brandName) and is never translated.
  ///
  /// In en, this message translates to:
  /// **'THIRTY is designed for everyday wellbeing for adults aged 18 and over. It is not a medical device and does not diagnose, treat, cure or prevent any medical condition.'**
  String get youAboutWellbeingBody;

  /// You tab, About card: the second and last paragraph of the wellbeing disclaimer, under youAboutWellbeingBody. It directs the person to a qualified healthcare professional for any medical question. Founder-approved wording (P3-1, 2026-12-06), always shown in full: keep its meaning exactly, with nothing added, softened or left out.
  ///
  /// In en, this message translates to:
  /// **'For medical advice, diagnosis or treatment, please consult a qualified healthcare professional.'**
  String get youAboutWellbeingConsult;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
