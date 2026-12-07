import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:thirty/core/analytics/analytics_consent.dart';
import 'package:thirty/core/config/release_info.dart';
import 'package:thirty/core/l10n/thirty_locales.dart';
import 'package:thirty/core/premium/entitlement_gateway.dart';
import 'package:thirty/core/premium/entitlement_status.dart';
import 'package:thirty/core/premium/premium_access.dart';
import 'package:thirty/core/providers/clock_provider.dart';
import 'package:thirty/core/providers/shared_preferences_provider.dart';
import 'package:thirty/core/reminder/reminder_gateway.dart';
import 'package:thirty/core/theme/design_tokens.dart';
import 'package:thirty/features/premium/presentation/widgets/premium_restore_footer.dart';
import 'package:thirty/features/settings/presentation/settings_page.dart';
import 'package:thirty/features/settings/presentation/widgets/you_about_card.dart';
import 'package:thirty/features/settings/presentation/widgets/you_group_card.dart';

import '../../../l10n/support/p3_1_disclaimer_keys.dart';

/// P3-1 (founder decision, 2026-12-06): the approved English wellbeing
/// disclaimer in You → About — title, body and consultation statement —
/// under the unchanged THIRTY / version row.
///
/// Checked here, in widget tests (not on a device):
/// - the brand and version row is unchanged, and the three strings are
///   shown verbatim, whole and always — with or without Premium, with
///   analytics consent on or off, in light and dark;
/// - a screen reader meets them in order (title, body, consultation),
///   the title as a heading, none of them actionable;
/// - at 200 % text on the Galaxy S25's logical viewport and on a small
///   360 × 640 Android viewport, every line wraps, nothing overflows or is
///   clipped, and the page scrolls to each paragraph.
///
/// Semantics evidence: run with
/// `--dart-define=P31_SEMANTICS_OUT=<directory>` to also write each
/// scenario's semantics (traversal order) there. The physical S25 TalkBack
/// and 200 % walk is a separate, manual gate; these tests do not close it.
const _semanticsOut = String.fromEnvironment('P31_SEMANTICS_OUT');

final _title = p31DisclaimerEnglish['youAboutWellbeingTitle']!;
final _body = p31DisclaimerEnglish['youAboutWellbeingBody']!;
final _consult = p31DisclaimerEnglish['youAboutWellbeingConsult']!;
final _version = 'Version ${ReleaseInfo.appVersion}';

/// The Galaxy S25 at its default display size: 1080 × 2340 px at 2.625,
/// about 411 × 891 logical pixels.
const _s25 = (Size(1080, 2340), 2.625);

/// A small Android phone: 360 × 640 logical pixels.
const _small = (Size(720, 1280), 2.0);

/// The S25's width on a view tall enough to build the whole of You at once
/// (as `you_about_en_golden_test.dart` does), so the order of every node
/// can be read in one traversal, even at 200 % text.
const _s25Tall = (Size(1080, 2340 * 24), 2.625);

class _FakeReminderGateway implements ReminderGateway {
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<bool> hasExactAlarmAccess() async => true;
  @override
  Future<void> requestExactAlarmAccess() async {}
  @override
  Future<ScheduleOutcome> scheduleDaily({
    required DateTime firstOccurrenceLocal,
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async => ScheduleOutcome.scheduled;
  @override
  Future<void> cancel() async {}
}

class _FakeEntitlementGateway implements EntitlementGateway {
  _FakeEntitlementGateway(this.status);

  final EntitlementStatus status;

  @override
  Stream<EntitlementStatus> get statusUpdates => const Stream.empty();
  @override
  Future<EntitlementStatus> initialize() async => status;
  @override
  Future<MonthlyOffer?> monthlyOffer() async => null;
  @override
  Future<PurchaseOutcome> purchaseMonthly() async => PurchaseOutcome.error;
  @override
  Future<RestoreOutcome> restore() async => RestoreOutcome.notFound;
  @override
  Future<String?> managementUrl() async => null;
}

/// You, as the app hosts it, on a phone-sized view.
Future<void> _pumpYou(
  WidgetTester tester, {
  ThemeData? theme,
  double textScale = 1.0,
  (Size, double) view = _s25,
  EntitlementStatus entitlement = EntitlementStatus.inactive,
  bool? analyticsConsent,
}) async {
  tester.view.physicalSize = view.$1;
  tester.view.devicePixelRatio = view.$2;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({
    analyticsConsentKey: ?analyticsConsent,
  });
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      entitlementGatewayProvider.overrideWithValue(
        _FakeEntitlementGateway(entitlement),
      ),
      sharedPreferencesProvider.overrideWithValue(prefs),
      reminderGatewayProvider.overrideWithValue(_FakeReminderGateway()),
      nowProvider.overrideWithValue(DateTime(2026, 12, 6, 14)),
    ],
  );
  addTearDown(container.dispose);
  await container.read(entitlementStatusProvider.notifier).initialize();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: theme ?? AppTheme.light,
        localizationsDelegates: thirtyLocalizationsDelegates,
        supportedLocales: thirtyReleaseLocales,
        localeListResolutionCallback: thirtyLocaleListResolution,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: const SettingsPage(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(container.read(entitlementStatusProvider), entitlement);
  if (analyticsConsent != null) {
    expect(container.read(analyticsConsentProvider), analyticsConsent);
  }
}

final _page = find.byType(Scrollable).first;

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 120, scrollable: _page);
  await tester.pumpAndSettle();
}

/// Every non-empty semantics label in [root]'s tree, in traversal order.
List<SemanticsNode> _traversal(SemanticsNode root) {
  final out = <SemanticsNode>[];
  void visit(SemanticsNode node) {
    if (node.label.isNotEmpty) out.add(node);
    for (final child in node.debugListChildrenInOrder(
      DebugSemanticsDumpOrder.traversalOrder,
    )) {
      visit(child);
    }
  }

  visit(root);
  return out;
}

SemanticsNode _root(WidgetTester tester) => tester
    .renderObject(find.byType(MaterialApp))
    .owner!
    .semanticsOwner!
    .rootSemanticsNode!;

/// The About card's labels, in traversal order: the merged brand/version
/// node, then the disclaimer.
List<String> _aboutLabels(WidgetTester tester) {
  final labels = [for (final n in _traversal(_root(tester))) n.label];
  final start = labels.indexOf('THIRTY\n$_version');
  expect(start, isNonNegative, reason: 'the brand/version node is built');
  return labels.sublist(start, math.min(start + 4, labels.length));
}

void _writeSemantics(WidgetTester tester, String name) {
  if (_semanticsOut.isEmpty) return;
  final root = _root(tester);
  final dir = Directory(_semanticsOut)..createSync(recursive: true);
  final file = File('${dir.path}/$name.txt');
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert([for (final n in _traversal(root)) n.label])}\n\n'
    '${root.toStringDeep(childOrder: DebugSemanticsDumpOrder.traversalOrder)}',
  );
}

/// WCAG relative-luminance contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final (hi, lo) = (math.max(lum(a), lum(b)), math.min(lum(a), lum(b)));
  return (hi + 0.05) / (lo + 0.05);
}

/// The disclaimer's three paragraphs, as drawn.
List<RenderParagraph> _disclaimerParagraphs(WidgetTester tester) => [
  for (final text in [_title, _body, _consult])
    tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(text), matching: find.byType(RichText)),
    ),
];

void main() {
  group('the card', () {
    testWidgets('reads every word from the catalogue: the brand and version '
        'row unchanged, then the three approved strings verbatim', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: thirtyLocalizationsDelegates,
          supportedLocales: thirtyReleaseLocales,
          localeListResolutionCallback: thirtyLocaleListResolution,
          home: const Scaffold(
            body: SingleChildScrollView(child: YouAboutCard()),
          ),
        ),
      );
      final l10n = tester.element(find.byType(YouAboutCard)).l10n;
      expect(l10n.youAboutWellbeingTitle, _title);
      expect(l10n.youAboutWellbeingBody, _body);
      expect(l10n.youAboutWellbeingConsult, _consult);
      for (final text in ['THIRTY', _version, _title, _body, _consult]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      // Drawn in order, top to bottom, the brand row first.
      final tops = [
        for (final text in ['THIRTY', _version, _title, _body, _consult])
          tester.getTopLeft(find.text(text)).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
      // Exactly two rows: brand/version, then the disclaimer, with the
      // group's hairline divider between them.
      expect(
        find.descendant(
          of: find.byType(YouAboutCard),
          matching: find.byType(YouRow),
        ),
        findsNWidgets(2),
      );
      expect(
        find.descendant(
          of: find.byType(YouAboutCard),
          matching: find.byType(Divider),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('you.about.wellbeing')),
          matching: find.byType(YouRowTitle),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('you.about.wellbeing')),
          matching: find.byType(YouRowDetail),
        ),
        findsNWidgets(2),
      );
    });

    testWidgets('is always whole: no line limit, no ellipsis, no fade, '
        'nothing to tap, open or expand', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: thirtyLocalizationsDelegates,
          supportedLocales: thirtyReleaseLocales,
          localeListResolutionCallback: thirtyLocaleListResolution,
          home: const Scaffold(
            body: SingleChildScrollView(child: YouAboutCard()),
          ),
        ),
      );
      for (final text in [_title, _body, _consult]) {
        final rich = tester.widget<RichText>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        );
        expect(rich.maxLines, isNull, reason: text);
        expect(rich.softWrap, isTrue, reason: text);
        expect(rich.overflow, isNot(TextOverflow.ellipsis), reason: text);
        expect(rich.overflow, isNot(TextOverflow.fade), reason: text);
      }
      for (final p in _disclaimerParagraphs(tester)) {
        expect(p.didExceedMaxLines, isFalse);
      }
      final row = find.byKey(const ValueKey('you.about.wellbeing'));
      for (final type in [
        InkWell,
        GestureDetector,
        Tooltip,
        ExpansionTile,
        ButtonStyleButton,
      ]) {
        expect(
          find.descendant(of: row, matching: find.byType(type)),
          findsNothing,
          reason: '$type',
        );
      }
    });

    test('depends on no provider, entitlement or consent: a plain '
        'StatelessWidget', () {
      expect(const YouAboutCard(), isA<StatelessWidget>());
      expect(const YouAboutCard(), isNot(isA<ConsumerWidget>()));
    });
  });

  group('screen reader', () {
    testWidgets('meets the card in order — THIRTY and the version as one '
        'node, then the title as a heading, the body, the consultation '
        'statement — none of them actionable', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpYou(tester);
      await _scrollTo(tester, find.text(_consult));
      expect(_aboutLabels(tester), [
        'THIRTY\n$_version',
        _title,
        _body,
        _consult,
      ]);
      final title = tester.getSemantics(find.text(_title));
      expect(title.label, _title);
      expect(title.getSemanticsData().flagsCollection.isHeader, isTrue);
      for (final text in [_title, _body, _consult]) {
        final node = tester.getSemantics(find.text(text));
        expect(node.label, text, reason: 'the whole text, as one label');
        expect(node.getSemanticsData().actions, 0, reason: text);
        expect(node.value, isEmpty, reason: text);
        expect(node.hint, isEmpty, reason: text);
      }
      for (final text in [_body, _consult]) {
        expect(
          tester
              .getSemantics(find.text(text))
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isFalse,
          reason: text,
        );
      }
      // The brand/version node is still one merged node with no action.
      final brand = tester.getSemantics(find.text(_version));
      expect(brand.label, 'THIRTY\n$_version');
      expect(brand.getSemanticsData().actions, 0);
      // The About heading still comes first, and Restore still after.
      final labels = [for (final n in _traversal(_root(tester))) n.label];
      expect(
        labels.indexOf('About'),
        lessThan(labels.indexOf('THIRTY\n$_version')),
      );
      expect(
        labels.indexOf(_consult),
        lessThan(labels.indexOf('Restore purchases')),
      );
      // Each part is its own node: no other node carries any of its words
      // (You's list folds loose text into one node; the disclaimer must
      // never be read as part of it).
      for (final text in [_title, _body, _consult]) {
        expect(labels.where((l) => l == text), hasLength(1), reason: text);
        expect(
          labels.where((l) => l != text && l.contains(text)),
          isEmpty,
          reason: text,
        );
      }
      _writeSemantics(tester, 's25_light_1.0x');
      semantics.dispose();
    });
  });

  group('screen reader, every text size', () {
    for (final (themeName, theme) in [
      ('light', AppTheme.light),
      ('dark', AppTheme.dark),
    ]) {
      for (final textScale in [1.0, 2.0]) {
        testWidgets('S25 width, $themeName, ${textScale}x, the whole page '
            'built: About, THIRTY and the version, the title, the body, the '
            'consultation statement, then Restore — each once', (tester) async {
          final semantics = tester.ensureSemantics();
          await _pumpYou(
            tester,
            theme: theme,
            textScale: textScale,
            view: _s25Tall,
          );
          final labels = [for (final n in _traversal(_root(tester))) n.label];
          final about = labels.indexOf('About');
          expect(about, isNonNegative);
          expect(labels.skip(about).take(6).toList(), [
            'About',
            'THIRTY\n$_version',
            _title,
            _body,
            _consult,
            'Restore purchases',
          ]);
          for (final text in [_title, _body, _consult]) {
            expect(labels.where((l) => l.contains(text)), [text]);
          }
          expect(
            tester
                .getSemantics(find.text(_title))
                .getSemanticsData()
                .flagsCollection
                .isHeader,
            isTrue,
          );
          _writeSemantics(tester, 'tall_s25_width_${themeName}_${textScale}x');
          semantics.dispose();
        });
      }
    }
  });

  group('always shown', () {
    for (final entitlement in [
      EntitlementStatus.inactive,
      EntitlementStatus.active,
    ]) {
      for (final consent in [null, false, true]) {
        testWidgets('Premium ${entitlement.name}, analytics consent '
            '${consent ?? 'never asked'}: the same disclaimer, in full', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          await _pumpYou(
            tester,
            entitlement: entitlement,
            analyticsConsent: consent,
          );
          await _scrollTo(tester, find.text(_consult));
          for (final text in ['THIRTY', _version, _title, _body, _consult]) {
            expect(find.text(text), findsOneWidget, reason: text);
          }
          expect(_aboutLabels(tester), [
            'THIRTY\n$_version',
            _title,
            _body,
            _consult,
          ]);
          _writeSemantics(
            tester,
            'premium_${entitlement.name}_consent_${consent ?? 'unset'}',
          );
          semantics.dispose();
        });
      }
    }
  });

  group('200 % text, no overflow or clipping', () {
    for (final (viewName, view) in [
      ('Galaxy S25', _s25),
      ('360×640', _small),
    ]) {
      for (final (themeName, theme) in [
        ('light', AppTheme.light),
        ('dark', AppTheme.dark),
      ]) {
        for (final textScale in [1.0, 2.0]) {
          testWidgets('$viewName, $themeName, ${textScale}x: each paragraph '
              'wraps whole, fits the screen and is reached by scrolling', (
            tester,
          ) async {
            final semantics = tester.ensureSemantics();
            await _pumpYou(
              tester,
              theme: theme,
              textScale: textScale,
              view: view,
            );
            final screen =
                Offset.zero &
                tester.view.physicalSize / tester.view.devicePixelRatio;
            // Each paragraph is reached by scrolling: its first line, and its
            // last line, can each be brought onto the screen. One taller than
            // the screen (the body at 200 % on 360 × 640, with the test
            // font's wide glyphs) is read by scrolling through it, never cut.
            for (final text in ['THIRTY', _version, _title, _body, _consult]) {
              await _scrollTo(tester, find.text(text));
              var rect = tester.getRect(find.text(text));
              expect(rect.left, greaterThanOrEqualTo(screen.left));
              expect(rect.right, lessThanOrEqualTo(screen.right));
              expect(
                screen.contains(rect.topLeft),
                isTrue,
                reason: 'the top of "$text" is on screen: $rect in $screen',
              );
              if (rect.bottom > screen.bottom) {
                await tester.drag(
                  _page,
                  Offset(0, screen.bottom - rect.bottom),
                );
                await tester.pumpAndSettle();
                rect = tester.getRect(find.text(text));
              }
              expect(
                rect.bottom,
                lessThanOrEqualTo(screen.bottom),
                reason: 'the end of "$text" is on screen: $rect in $screen',
              );
              expect(rect.bottom, greaterThan(screen.top), reason: text);
            }
            final card = tester.getRect(find.byType(YouAboutCard));
            expect(card.left, greaterThanOrEqualTo(0));
            expect(card.right, lessThanOrEqualTo(screen.right));
            for (final p in _disclaimerParagraphs(tester)) {
              final text = p.text.toPlainText();
              expect(p.didExceedMaxLines, isFalse, reason: text);
              expect(
                p.textScaler,
                TextScaler.linear(textScale),
                reason: '$text follows the text size',
              );
              // Laid out whole: its height holds every line it needs at
              // its width, and it never runs past the card.
              expect(
                p.size.height,
                greaterThanOrEqualTo(
                  p.getMinIntrinsicHeight(p.size.width) - 0.01,
                ),
                reason: text,
              );
              final box = p.localToGlobal(Offset.zero) & p.size;
              expect(box.left, greaterThanOrEqualTo(card.left), reason: text);
              expect(box.right, lessThanOrEqualTo(card.right), reason: text);
            }
            // The body wraps rather than being cut, at either size.
            final body = _disclaimerParagraphs(tester)[1];
            final oneLine = body.getMinIntrinsicHeight(double.infinity);
            expect(
              (body.size.height / oneLine).round(),
              greaterThan(textScale == 2.0 ? 5 : 1),
              reason: 'lines of the body',
            );
            // Restore stays below About, as before.
            expect(
              tester.getTopLeft(find.byType(PremiumRestoreFooter)).dy,
              greaterThan(card.bottom - 1),
            );
            expect(tester.takeException(), isNull);
            // Whatever is on screen now, no node folds in the disclaimer's
            // words (its order is read whole in the next group).
            final labels = [for (final n in _traversal(_root(tester))) n.label];
            for (final text in [_title, _body, _consult]) {
              expect(
                labels.where((l) => l != text && l.contains(text)),
                isEmpty,
                reason: text,
              );
            }
            _writeSemantics(
              tester,
              '${viewName == 'Galaxy S25' ? 's25' : 'small_360x640'}_'
              '${themeName}_${textScale}x',
            );
            semantics.dispose();
          });
        }
      }
    }
  });

  group('light and dark', () {
    for (final (themeName, theme) in [
      ('light', AppTheme.light),
      ('dark', AppTheme.dark),
    ]) {
      testWidgets('$themeName: the title in the row-title style, both '
          'paragraphs in the row-detail style, each AA-legible on the card', (
        tester,
      ) async {
        await _pumpYou(tester, theme: theme);
        await _scrollTo(tester, find.text(_consult));
        final colors = theme.extension<AppColors>()!;
        final title = tester.widget<Text>(find.text(_title));
        expect(title.style?.color, colors.textPrimary);
        expect(title.style?.fontSize, theme.textTheme.bodyLarge?.fontSize);
        for (final text in [_body, _consult]) {
          final detail = tester.widget<Text>(find.text(text));
          expect(detail.style?.color, colors.textSecondary, reason: text);
          expect(
            detail.style?.fontSize,
            theme.textTheme.bodySmall?.fontSize,
            reason: text,
          );
        }
        expect(
          _contrast(colors.textPrimary, colors.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrast(colors.textSecondary, colors.surface),
          greaterThanOrEqualTo(4.5),
        );
      });
    }
  });
}
