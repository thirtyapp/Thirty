import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The platform store is the test's disk; it ships with shared_preferences.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:thirty/core/app/thirty_app.dart';
import 'package:thirty/core/premium/entitlement_gateway.dart';
import 'package:thirty/core/premium/entitlement_status.dart';
import 'package:thirty/core/premium/premium_access.dart';
import 'package:thirty/core/providers/clock_provider.dart';
import 'package:thirty/core/providers/shared_preferences_provider.dart';
import 'package:thirty/core/reminder/reminder_gateway.dart';
import 'package:thirty/core/routing/app_router.dart';
import 'package:thirty/features/onboarding/application/onboarding_provider.dart';
import 'package:thirty/features/reminder/application/reminder_provider.dart';
import 'package:thirty/main.dart' as app;

import '../../../support/r8_fault_disk.dart';

/// G-01 test harness: a cold start of the real app over a SharedPreferences
/// store, run as `main()` runs it — the real bootstrap
/// ([app.bootstrapLocalStore]), its Welcome decision fed to
/// [welcomeNeededAtStartupProvider], then the entitlement and reminder
/// initializations — on a fresh router. A "kill" is the next [launch] over
/// [snapshot] of the store as it was left: only what reached the store
/// survives.

class FakeReminderGateway implements ReminderGateway {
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

class FakeEntitlementGateway implements EntitlementGateway {
  @override
  Stream<EntitlementStatus> get statusUpdates => const Stream.empty();
  @override
  Future<EntitlementStatus> initialize() async => EntitlementStatus.inactive;
  @override
  Future<MonthlyOffer?> monthlyOffer() async => null;
  @override
  Future<PurchaseOutcome> purchaseMonthly() async => PurchaseOutcome.error;
  @override
  Future<RestoreOutcome> restore() async => RestoreOutcome.notFound;
  @override
  Future<String?> managementUrl() async => null;
}

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    loader.addFont(
      Future.value(ByteData.sublistView(File(file).readAsBytesSync())),
    );
  }
  await loader.load();
}

Future<void> loadRealFonts() async {
  await loadFont('Inter', [
    'assets/fonts/Inter-Regular.ttf',
    'assets/fonts/Inter-Medium.ttf',
    'assets/fonts/Inter-SemiBold.ttf',
  ]);
  await loadFont('Newsreader', ['assets/fonts/Newsreader[opsz,wght].ttf']);
}

/// What reached [disk]: every key (without the platform prefix) and value,
/// as the next start reads them.
Future<Map<String, Object>> persisted(FaultDisk disk) async => {
  for (final MapEntry(:key, :value) in (await disk.getAll()).entries)
    key.substring('flutter.'.length): value is List
        ? List<String>.from(value.cast<String>())
        : value,
};

/// The writes [disk] was asked for (`set <key>` / `remove <key>`), in order.
List<String> writesTo(FaultDisk disk) => List.of(disk.attempts);

/// A launch: its container, store, router and what `main()` decided.
typedef Launch = ({
  ProviderContainer container,
  SharedPreferences prefs,
  FaultDisk disk,
  GoRouter router,
  bool welcomeNeeded,
});

/// A cold start over [values] — or over [disk], to inject its faults —
/// settled wherever the startup gate leads.
Future<Launch> launch(
  WidgetTester tester, {
  Map<String, Object> values = const {},
  FaultDisk? disk,
  Size size = const Size(412, 915),
  double textScale = 1,
  bool disableAnimations = false,
  DateTime? now,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: disableAnimations);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final store = disk ?? FaultDisk(values);
  final before = SharedPreferencesStorePlatform.instance;
  SharedPreferencesStorePlatform.instance = store;
  SharedPreferences.resetStatic();
  addTearDown(() {
    SharedPreferencesStorePlatform.instance = before;
    SharedPreferences.resetStatic();
  });
  final prefs = await SharedPreferences.getInstance();
  final welcome = await app.bootstrapLocalStore(prefs);
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      entitlementGatewayProvider.overrideWithValue(FakeEntitlementGateway()),
      reminderGatewayProvider.overrideWithValue(FakeReminderGateway()),
      welcomeNeededAtStartupProvider.overrideWithValue(welcome),
      if (now != null) ...[
        nowProvider.overrideWithValue(now),
        eventClockProvider.overrideWithValue(() => now),
      ],
    ],
  );
  addTearDown(container.dispose);
  await container.read(entitlementStatusProvider.notifier).initialize();
  await container.read(reminderProvider.notifier).initialize();
  final router = createAppRouter();
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: ThirtyApp(router: router),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return (
    container: container,
    prefs: prefs,
    disk: store,
    router: router,
    welcomeNeeded: welcome,
  );
}
