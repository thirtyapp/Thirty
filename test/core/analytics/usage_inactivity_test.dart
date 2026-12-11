import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty/core/analytics/usage_outbox.dart';
import 'package:thirty/core/analytics/usage_state_store.dart';
import 'package:thirty/core/app/thirty_app.dart';
import 'package:thirty/core/premium/entitlement_gateway.dart';
import 'package:thirty/core/premium/entitlement_status.dart';
import 'package:thirty/core/providers/shared_preferences_provider.dart';
import 'package:thirty/core/qa/qa_entitlement_gateway.dart';
import 'package:thirty/core/routing/app_router.dart';
import 'package:thirty/core/storage/legacy_telemetry_retirement.dart';
import 'package:thirty/features/settings/application/first_name_provider.dart';

/// I-2 mandate §4 and §13 "Inactive-core integration tests": the new core is
/// unreachable in ordinary use. Nothing in the app imports it; normal Free
/// and Premium use, pause and resume create no identity, no state file, no
/// queued event and no telemetry request; an existing preference or retired
/// legacy key can't turn it on. (Other network behaviour — RevenueCat — is
/// unchanged and not claimed here.)

/// The core's files, and the one configuration file only it uses.
bool isCore(String path) =>
    path.startsWith('lib/core/analytics/') ||
    path == 'lib/core/config/telemetry_config.dart';

void main() {
  final lib = {
    for (final f in Directory('lib').listSync(recursive: true))
      if (f is File && f.path.endsWith('.dart'))
        f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
  };

  group('static: unreachable from the app', () {
    test('no file outside the core imports it or its configuration', () {
      final hits = <String>[];
      for (final MapEntry(key: path, value: text) in lib.entries) {
        if (isCore(path)) continue;
        for (final token in [
          'analytics/usage_',
          'telemetry_config.dart',
          'UsageSharing',
          'usage_state',
          'UsageTelemetry',
        ]) {
          if (text.contains(token)) hits.add('$path: $token');
        }
      }
      expect(hits, isEmpty, reason: hits.join('\n'));
    });

    test('the core starts nothing by itself: no timer, isolate, lifecycle '
        'observer, platform listener or Riverpod provider', () {
      for (final MapEntry(key: path, value: text) in lib.entries) {
        if (!isCore(path)) continue;
        for (final token in [
          'Timer(',
          'Timer.periodic',
          'Isolate.',
          'WidgetsBindingObserver',
          'AppLifecycleListener',
          'Provider(',
          'Provider<',
          'setMethodCallHandler',
          'print(',
          'debugPrint',
          'log(',
        ]) {
          expect(text.contains(token), isFalse, reason: '$path: $token');
        }
      }
    });

    test('the retired identifier is never read or reused', () {
      for (final MapEntry(key: path, value: text) in lib.entries) {
        if (!isCore(path)) continue;
        expect(text, isNot(contains('legacyTelemetry')), reason: path);
        expect(text, isNot(contains('legacy_telemetry')), reason: path);
      }
    });
  });

  group('native: registering the channel touches nothing (I-04, I-08)', () {
    final main = File(
      'android/app/src/main/kotlin/com/thirty/app/thirty/UsageStateStore.kt',
    ).readAsStringSync();
    final activity = File(
      'android/app/src/main/kotlin/com/thirty/app/thirty/MainActivity.kt',
    ).readAsStringSync();

    test('MainActivity only registers the channel', () {
      expect(
        RegExp(
          r'Usage[A-Za-z]+',
        ).allMatches(activity).map((m) => m.group(0)).toList(),
        ['UsageStateChannel'],
        reason: 'one line: UsageStateChannel.register(...)',
      );
      expect(activity, contains('UsageStateChannel.register('));
    });

    test('the store, its directory and its thread are created lazily, on '
        'the first call', () {
      expect(
        main,
        contains(
          'val store by lazy { UsageStateStore(appContext.noBackupFilesDir) }',
        ),
      );
      expect(main, contains('val executor: ExecutorService by lazy'));
      final register = main.substring(main.indexOf('fun register('));
      final beforeHandler = register.substring(
        0,
        register.indexOf('setMethodCallHandler'),
      );
      expect(beforeHandler, isNot(contains('.read(')));
      expect(beforeHandler, isNot(contains('.commit(')));
    });

    test('I-08: the state file lives under noBackupFilesDir, never in a '
        'backed-up location', () {
      expect(main, contains('noBackupFilesDir'));
      for (final f in ['filesDir', 'getExternal', 'cacheDir', 'dataDir']) {
        expect(
          main.replaceAll('noBackupFilesDir', ''),
          isNot(contains(f)),
          reason: f,
        );
      }
      expect(main, contains('const val STATE_FILE = "usage_state_v2"'));
    });

    test('I-04: the self-test and fault injection exist only in the debug '
        'source set; main has no fault, crash point or kill', () {
      final debug = Directory('android/app/src/debug/kotlin');
      final debugFiles = [
        for (final f in debug.listSync(recursive: true))
          if (f is File) f.path.replaceAll(r'\', '/'),
      ];
      expect(debugFiles, [
        'android/app/src/debug/kotlin/com/thirty/app/thirty/UsageStateSelfTest.kt',
      ]);
      expect(Directory('android/app/src/profile/kotlin').existsSync(), isFalse);
      expect(Directory('android/app/src/release').existsSync(), isFalse);
      for (final f in Directory(
        'android/app/src/main/kotlin',
      ).listSync(recursive: true)) {
        if (f is! File) continue;
        final src = f.readAsStringSync();
        for (final token in [
          'class Faults',
          'failAt',
          'killProcess',
          'Runtime.getRuntime().halt',
          'exitProcess(',
          'object UsageStateSelfTest',
        ]) {
          expect(src, isNot(contains(token)), reason: '${f.path}: $token');
        }
      }
      // The only main-side mention is the debuggable-only lookup by name.
      expect(main, contains('FLAG_DEBUGGABLE'));
      expect(RegExp('UsageStateSelfTest').allMatches(main).length, 1);
      // No Dart crash point either.
      for (final MapEntry(key: path, value: text) in lib.entries) {
        expect(
          text,
          isNot(contains('THIRTY_QA_USAGE_CRASHPOINT')),
          reason: path,
        );
      }
    });
  });

  group('runtime: ordinary use leaves the core untouched', () {
    Future<void> use(
      WidgetTester tester, {
      required EntitlementStatus entitlement,
      Map<String, Object> stored = const {},
    }) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel(usageStateChannelName),
        (call) async {
          calls.add(call.method);
          return null;
        },
      );
      final clients = _CountingHttpOverrides();
      HttpOverrides.global = clients;
      addTearDown(() => HttpOverrides.global = null);

      SharedPreferences.setMockInitialValues({
        firstNamePromptSeenKey: true,
        ...stored,
      });
      final prefs = await SharedPreferences.getInstance();
      final keysBefore = prefs.getKeys();
      final outboxBefore = prefs.get(usageOutboxKey);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            entitlementGatewayProvider.overrideWithValue(
              QaEntitlementGateway(entitlement),
            ),
          ],
          child: const ThirtyApp(),
        ),
      );
      await tester.pumpAndSettle();
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.paused,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
      }
      await tester.ensureVisible(find.text('Begin today’s Circle'));
      await tester.tap(find.text('Begin today’s Circle'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('More Energy'));
      await tester.tap(find.text('More Energy'));
      await tester.pumpAndSettle();
      for (final route in [
        '/plans',
        '/insights',
        '/settings',
        '/premium',
        '/',
      ]) {
        appRouter.go(route);
        await tester.pumpAndSettle();
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(calls, isEmpty, reason: 'no call on the usage_state channel');
      expect(clients.created, 0, reason: 'no HttpClient was created');
      expect(prefs.get(usageOutboxKey), outboxBefore);
      expect(
        prefs.getKeys().where((k) => k.startsWith('usage_')).toSet(),
        keysBefore.where((k) => k.startsWith('usage_')).toSet(),
      );
    }

    testWidgets('Free use, pause and resume', (tester) async {
      await use(tester, entitlement: EntitlementStatus.inactive);
    });

    testWidgets('Premium use, pause and resume', (tester) async {
      await use(tester, entitlement: EntitlementStatus.active);
    });

    testWidgets('a retired legacy consent key and a planted outbox can\'t '
        'activate anything', (tester) async {
      await use(
        tester,
        entitlement: EntitlementStatus.unavailable,
        stored: {
          legacyTelemetryConsentKey: true,
          legacyTelemetryIdentifierKey: 'synthetic-old-id',
          usageOutboxKey: '{"format":1,"events":[],"marks":{"generation":1}}',
        },
      );
    });

    test('the counting override does count', () {
      final o = _CountingHttpOverrides();
      HttpOverrides.runWithHttpOverrides(() => HttpClient().close(), o);
      expect(o.created, 1);
    });
  });
}

class _CountingHttpOverrides extends HttpOverrides {
  int created = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    created++;
    return super.createHttpClient(context);
  }
}
