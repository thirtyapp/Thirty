import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:thirty/core/analytics/usage_outbox.dart';
import 'package:thirty/core/analytics/usage_sharing.dart';
import 'package:thirty/core/analytics/usage_state.dart';
import 'package:thirty/core/analytics/usage_state_store.dart';
import 'package:thirty/core/analytics/usage_transport.dart';
import 'package:thirty/core/config/telemetry_config.dart';

/// A-52 — the debug device harness for the usage-state store (P1 Option A,
/// I-2). Not a test file (`flutter test` never runs it) and not part of the
/// app: it is built only on purpose, as its own debug target:
///
///     flutter run --debug -t test/device/usage_state_selftest_app.dart
///
/// on a disposable emulator. It prints `USAGE_A52 …` lines to the log:
/// 1. the native fault-injection self-test (`UsageStateSelfTest.kt`, debug
///    source set), in its own directory;
/// 2. the Dart validator on a payload with an unknown field;
/// 3. one synthetic round trip of the Dart core over the **real** native
///    store on this device, with a transport that sends nothing.
/// Synthetic values only; no network.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(usageStateChannelName);
  void out(String line) => debugPrint('USAGE_A52 $line');

  // 1. Native self-test.
  final report = await channel.invokeMethod<String>('selfTest');
  if (report == null) {
    out('selfTest unavailable');
  } else {
    final json = jsonDecode(report) as Map<String, Object?>;
    for (final c in json['cases']! as List) {
      out('case ${jsonEncode(c)}');
    }
    out('selfTest passed=${json['passed']} failed=${json['failed']}');
  }

  // 2. The Dart validator.
  const unknown =
      '{"format":1,"seq":1,"generation":0,"sharing":null,"erasures":[],'
      '"notice":null,"x":"unknown field"}';
  final verdict = decodeUsageState(unknown).status;
  out('dart unknown-field payload: ${verdict.name}');

  // 3. The core over the real native store.
  const endpoint =
      'https://aaaaaaaaaaaaaaaaaaaa.supabase.co/functions/v1/usage';
  final config = TelemetryConfig.parse(
    url: endpoint,
    channel: 'closed_test',
    privacyPolicyUrl: 'https://thirty-policy.test.invalid/privacy',
    privacyContact: 'privacy@thirty-contact.test',
    authorization: UsageEndpointAuthorization({endpoint}),
  );
  final backend = MethodChannelUsageStateBackend();
  final transport = _NoNetwork();
  Future<UsageSharing> boot() async {
    final core = UsageSharing(
      backend: backend,
      outbox: _MemoryOutbox(),
      transport: transport,
      config: config,
    );
    await core.start();
    return core;
  }

  final before = await backend.read();
  out('device state before: main=${before.main.name} tmp=${before.tmp.name}');
  var core = await boot();
  out(
    'start: load=${core.loadState.name} sharing=${core.committedState.sharing != null}',
  );
  final optIn = await core.optIn();
  out(
    'optIn: turnedOn=${optIn.turnedOn} block=${optIn.block?.name} commit=${optIn.commit?.name}',
  );
  final afterOn = await backend.read();
  final onState = decodeUsageState(afterOn.mainPayload ?? '').state;
  out(
    'after optIn: main=${afterOn.main.name} tmp=${afterOn.tmp.name} '
    'phase=${onState?.sharing?.phase.name}',
  );
  final off = await core.turnOff();
  out('turnOff: ${off.name}');
  core = await boot();
  final s = core.committedState;
  out(
    'restart: sharing=${s.sharing != null} erasures=${s.erasures.length} '
    'notice=${s.notice?.code.name}',
  );
  await core.runDue();
  out('requests attempted=${transport.attempts} sent=0 (no network)');

  // 4. I2-W1-B on the real store: an opt-in left ON_UNREGISTERED is never
  //    resumed by a new process; it becomes a pending erasure.
  final w1b = await core.optIn();
  final pending = core.committedState.sharing;
  out('W1-B optIn: turnedOn=${w1b.turnedOn} phase=${pending?.phase.name}');
  core = await boot();
  final after = core.committedState;
  final kept = after.erasures.where((e) => e.installId == pending?.installId);
  out(
    'W1-B restart: sharing=${after.sharing != null} '
    'erasureForIdentity=${kept.length} '
    'keyPreserved=${kept.isNotEmpty && kept.first.installSecret == pending?.installSecret} '
    'notice=${after.notice?.code.name} '
    'registerAuthorized=${core.collectionAuthorized(UsageRoute.register)}',
  );
  out('done');
  runApp(const SizedBox.shrink());
}

class _NoNetwork implements UsageTransport {
  int attempts = 0;

  @override
  Future<UsageHttpResult> post(
    UsageEndpoint endpoint,
    UsageRoute route,
    Map<String, Object?> body, {
    required bool Function() stillAuthorized,
  }) async {
    attempts++;
    return const UsageHttpResult(UsageHttpOutcome.networkError);
  }
}

class _MemoryOutbox implements UsageOutboxStore {
  UsageOutboxData _data = UsageOutboxData.empty;

  @override
  UsageOutboxData load() => _data;

  @override
  Future<bool> save(UsageOutboxData data) async {
    _data = data;
    return true;
  }
}
