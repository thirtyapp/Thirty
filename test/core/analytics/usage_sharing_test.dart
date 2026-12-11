import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_access.dart';
import 'package:thirty/core/analytics/usage_erase_code.dart';
import 'package:thirty/core/analytics/usage_event.dart';
import 'package:thirty/core/analytics/usage_outbox.dart';
import 'package:thirty/core/analytics/usage_sharing.dart';
import 'package:thirty/core/analytics/usage_state.dart';
import 'package:thirty/core/analytics/usage_transport.dart';
import 'package:thirty/core/config/telemetry_config.dart';

import 'support/usage_fakes.dart';

/// P1 Option A, slice I-2: the consent and identity core, its outbox and its
/// erasure management — the client acceptance tests of `11_…` §2 that apply
/// to I-2, with the expectations revised by the mandate's H1-2…H1-4.
/// Recovery and crash points (A-31…A-39, H1-1) are in
/// `usage_recovery_test.dart`.
///
/// UI halves (the sheet, the switch, status-line copy, semantics) are I-5's
/// and are not claimed here.

UsageCriticalState committed(Device d) =>
    decodeUsageState(d.disk.mainPayload!).state!;

Future<void> turnOn(Device d) async {
  final r = await d.core.optIn();
  expect(r.turnedOn, isTrue);
  await d.core.flushOutboxWrites();
}

/// ON and registered.
Future<void> turnOnRegistered(Device d) async {
  d.serverUp();
  await turnOn(d);
  await d.core.runDue();
  await d.core.flushOutboxWrites();
  expect(d.core.committedState.sharing!.phase, UsageSharingPhase.on);
}

void main() {
  group('opt-in and the gate', () {
    test('A-01: a fresh install records nothing — 30 producer events, no '
        'outbox, no request, no state file', () async {
      final d = Device();
      await d.boot();
      for (var i = 0; i < 30; i++) {
        d.core.record(const AppOpened());
        d.core.record(const PlanStarted());
        d.core.recordCircle(
          '2027-01-10',
          UsageCircleStep.offered,
          const CircleOffered(UsageTimeWindow.about10, UsageCircleKind.free),
        );
      }
      await d.core.runDue();
      await d.core.flushOutboxWrites();
      expect(d.outbox.raw, isNull);
      expect(d.network.sent, isEmpty);
      expect(d.disk.main, isNull);
      expect(d.disk.tmp, isNull);
      expect(d.disk.commits, 0);
    });

    test('A-03 / A-28 (core half): no identity and no commit before the '
        'explicit opt-in', () async {
      final d = Device();
      await d.boot();
      await d.core.resume();
      expect(d.disk.commits, 0);
      expect(d.core.committedState.sharing, isNull);
      expect(d.core.status.optInBlock, isNull);
    });

    test('A-04: opt-in offline commits before the gate opens; register '
        '(with id_created_on) before any events; one batch with '
        'sharing_started and the 5 events', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      // Committed ON_UNREGISTERED before anything could be sent.
      expect(committed(d).sharing!.phase, UsageSharingPhase.onUnregistered);
      expect(d.network.sent, isEmpty);
      for (var i = 0; i < 5; i++) {
        d.core.record(const PlanStarted());
      }
      await d.core.flushOutboxWrites();
      await d.core.runDue(); // offline: the register attempt fails
      expect(d.network.of(UsageRoute.events), isEmpty);
      d.serverUp();
      d.clock.advance(const Duration(minutes: 2)); // past the back-off
      await d.core.runDue();
      final routes = [for (final s in d.network.sent) s.route];
      expect(
        routes.indexOf(UsageRoute.register),
        lessThan(routes.indexOf(UsageRoute.events)),
      );
      final register = d.network.of(UsageRoute.register).last;
      expect(register.body['id_created_on'], '2027-01-10');
      expect(register.body['consent_version'], 2);
      final events = d.network.of(UsageRoute.events).single.events;
      expect(events.first['event_name'], 'sharing_started');
      expect(
        events.where((e) => e['event_name'] == 'plan_started'),
        hasLength(5),
      );
      expect(events, hasLength(6));
    });

    test('A-05: events before opt-in are never queued or backfilled', () async {
      final d = Device();
      await d.boot();
      d.core.record(const PlanStarted());
      d.core.record(const InsightApplied());
      await turnOn(d);
      final names = [
        for (final e in d.outbox.data.events) e.body['event_name'],
      ];
      expect(names, ['sharing_started']);
    });

    test('A-16: an opt-in whose commit fails stays OFF; no ID kept; no '
        'request', () async {
      final d = Device();
      await d.boot();
      d.disk.faults.add(DiskFault.failCreate);
      final r = await d.core.optIn();
      expect(r.turnedOn, isFalse);
      expect(d.core.committedState.sharing, isNull);
      d.serverUp();
      await d.core.runDue();
      expect(d.network.sent, isEmpty);
      expect(d.outbox.raw, isNull);
    });

    test('A-27: at most one collection request in flight under rapid '
        'triggers', () async {
      final d = Device();
      await d.boot();
      d.serverUp();
      await turnOn(d);
      d.network.hold = true;
      final runs = [for (var i = 0; i < 5; i++) d.core.runDue()];
      await pump();
      expect(d.network.heldCount, 1);
      d.network.hold = false;
      await d.network.release();
      await Future.wait(runs);
      await pump();
      expect(d.network.heldCount, lessThanOrEqualTo(1));
    });

    test(
      'E-14 / A-21: an unconfigured build (no endpoint, no channel, or '
      'an endpoint that is not approved) can\'t opt in and opens no gate',
      () async {
        for (final config in [
          testConfig(url: ''),
          testConfig(channel: ''),
          testConfig(approved: const {}),
          testConfig(url: endpointC),
        ]) {
          final d = Device(config: config);
          await d.boot();
          expect(d.core.status.optInBlock, UsageOptInBlock.notConfigured);
          final r = await d.core.optIn();
          expect(r.turnedOn, isFalse);
          expect(d.disk.commits, 0);
        }
      },
    );
  });

  group('withdrawal (T13, T20)', () {
    test('A-06: the gate closes synchronously at the tap; "saving" until the '
        'commit is confirmed; OFF with an erasure entry; zero events after; '
        'erase sent when online', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      for (var i = 0; i < 3; i++) {
        d.core.record(const PlanStarted());
      }
      await d.core.flushOutboxWrites();
      final id = d.core.committedState.sharing!.installId;
      final done = d.core.turnOff();
      d.core.record(const PlanStarted()); // the 4th: dropped
      expect(d.core.status.withdrawal, UsageWithdrawalState.saving);
      expect(d.core.collectionAuthorized(UsageRoute.events), isFalse);
      expect(await done, UsageWithdrawalResult.saved);
      expect(d.core.status.withdrawal, UsageWithdrawalState.none);
      final s = committed(d);
      expect(s.sharing, isNull);
      expect(s.erasures.single.installId, id);
      expect(s.erasures.single.reason, UsageErasureReason.user);
      expect(s.notice!.code, UsageNoticeCode.erasurePending);
      await d.core.runDue(); // offline
      d.serverUp();
      await d.core.runDue();
      expect(d.network.of(UsageRoute.events), isEmpty);
      expect(d.network.of(UsageRoute.erase).last.installId, id);
    });

    test('A-07 / A-08: a batch in flight at withdrawal — its 200 or 503 '
        'changes nothing and is never retried', () async {
      for (final answer in [
        http(200, {
          'status': 'ok',
          'accepted': 1,
          'duplicates': 0,
          'rejected': 0,
        }),
        http(503, {'status': 'ingest_paused'}),
      ]) {
        final d = Device();
        await d.boot();
        await turnOnRegistered(d);
        d.core.record(const PlanStarted());
        await d.core.flushOutboxWrites();
        d.network.hold = true;
        final run = d.core.runDue();
        await pump();
        expect(d.network.heldCount, 1);
        await d.core.turnOff();
        await d.network.release(answer);
        await run;
        final eventsBefore = d.network.of(UsageRoute.events).length;
        d.network.hold = false;
        d.serverUp();
        await d.core.runDue();
        d.clock.advance(const Duration(days: 1));
        await d.core.runDue();
        expect(d.network.of(UsageRoute.events).length, eventsBefore);
        expect(d.core.committedState.sharing, isNull);
      }
    });

    test('A-09: OFF confirmed, process killed before erasure; restart: OFF, '
        'the entry survives, erase retried', () async {
      final d = Device();
      await d.boot();
      await turnOnRegistered(d);
      final id = d.core.committedState.sharing!.installId;
      expect(await d.core.turnOff(), UsageWithdrawalResult.saved);
      await d.boot();
      expect(d.core.committedState.sharing, isNull);
      expect(d.core.committedState.erasures.single.installId, id);
      await d.core.runDue();
      expect(d.network.of(UsageRoute.erase).last.installId, id);
    });

    test('A-10: erase 200 not_found removes the entry and sets the erased '
        'notice', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      await d.core.turnOff();
      d.serverUp(); // the ID was never registered: not_found
      await d.core.runDue();
      final s = committed(d);
      expect(s.erasures, isEmpty);
      expect(s.notice!.code, UsageNoticeCode.erased);
    });

    test('A-13: on again while an erasure is pending: a new ID, key and '
        'generation; the old entry is still erased with the old '
        'credentials', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      final old = d.core.committedState.sharing!;
      await d.core.turnOff();
      await turnOn(d);
      final now = d.core.committedState.sharing!;
      expect(now.installId, isNot(old.installId));
      expect(now.installSecret, isNot(old.installSecret));
      expect(now.generation, greaterThan(old.generation));
      d.serverUp();
      await d.core.runDue();
      final erase = d.network.of(UsageRoute.erase).single;
      expect(erase.installId, old.installId);
      expect(erase.secret, old.installSecret);
    });

    test('A-15 / A-43 (H1-2): total storage failure on withdrawal, online — '
        'gate closed for the process, never "saved", erase sent with the '
        'credentials in memory; restart with storage still failing sends '
        'nothing; once storage recovers, the stale ON is withdrawn by the '
        'server\'s 401', () async {
      final d = Device();
      await d.boot();
      await turnOnRegistered(d);
      final id = d.core.committedState.sharing!.installId;
      d.disk.defaultFault = DiskFault.failCreate;
      expect(await d.core.turnOff(), UsageWithdrawalResult.notSaved);
      expect(d.core.status.withdrawal, UsageWithdrawalState.notSaved);
      d.core.record(const PlanStarted());
      await d.core.runDue();
      expect(d.network.of(UsageRoute.erase).single.installId, id);
      expect(d.core.status.withdrawalServerConfirmed, isTrue);
      expect(d.core.status.withdrawal, UsageWithdrawalState.notSaved);
      final eventsAfterTap = d.network.of(UsageRoute.events).length;

      // Restart: the file still says ON, storage still fails.
      await d.boot();
      expect(d.core.committedState.sharing?.installId, id);
      expect(d.core.storageSafe, isFalse);
      d.core.record(const PlanStarted());
      await d.core.runDue();
      expect(d.network.of(UsageRoute.events).length, eventsAfterTap);
      expect(d.network.of(UsageRoute.register), hasLength(1));

      // Storage recovers: the stale ON resumes only after a confirmed
      // commit, and the server (which erased it) answers 401.
      d.disk.defaultFault = DiskFault.none;
      await d.boot();
      d.core.record(const PlanStarted());
      await d.core.flushOutboxWrites();
      await d.core.runDue();
      expect(d.core.committedState.sharing, isNull);
      expect(committed(d).notice!.code, UsageNoticeCode.systemOffUnrecognised);
      // Nothing was accepted under the erased ID after its erasure.
      for (final e in d.network.of(UsageRoute.events).skip(eventsAfterTap)) {
        expect(e.installId, id); // answered 401, stored nowhere
      }
    });

    test('T20: a withdrawal that isn\'t saved is retried every 60 s and on '
        'resume, and becomes saved once storage works', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      d.disk.defaultFault = DiskFault.failWrite;
      expect(await d.core.turnOff(), UsageWithdrawalResult.notSaved);
      final commits = d.disk.commits;
      await d.core.runDue();
      expect(d.disk.commits, commits); // not yet due
      d.clock.advance(const Duration(seconds: 61));
      await d.core.runDue();
      expect(d.disk.commits, commits + 1);
      d.disk.defaultFault = DiskFault.none;
      await d.core.resume();
      expect(d.core.status.withdrawal, UsageWithdrawalState.none);
      expect(committed(d).sharing, isNull);
    });
  });

  group('server answers (T5–T12, T24, T26)', () {
    test('A-17: 401 on flush is a system withdrawal: an erasure entry, '
        'OFF, the "no longer recognised" notice; no new ID; the old ID is '
        'never sent in events again', () async {
      final d = Device();
      await d.boot();
      await turnOnRegistered(d);
      final id = d.core.committedState.sharing!.installId;
      d.core.record(const PlanStarted());
      await d.core.flushOutboxWrites();
      d.network.responder = (r) =>
          r.route == UsageRoute.events ? http(401) : http(503);
      await d.core.runDue();
      final s = committed(d);
      expect(s.sharing, isNull);
      expect(s.erasures.single.installId, id);
      expect(s.erasures.single.reason, UsageErasureReason.system);
      expect(s.notice!.code, UsageNoticeCode.systemOffUnrecognised);
      final events = d.network.of(UsageRoute.events).length;
      d.core.record(const PlanStarted());
      await d.core.runDue();
      expect(d.network.of(UsageRoute.events).length, events);
      expect(
        d.network.of(UsageRoute.register).map((r) => r.installId).toSet(),
        {id},
      );
    });

    test('A-18 (REVISED, H1-3): 409 on register makes no new identity from '
        'a server answer — the identity is withdrawn and its erasure kept '
        '(a 409 doesn\'t prove nothing exists under it)', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      final id = d.core.committedState.sharing!.installId;
      d.network.responder = (r) =>
          r.route == UsageRoute.register ? http(409) : http(503);
      await d.core.runDue();
      final s = committed(d);
      expect(s.sharing, isNull);
      expect(s.erasures.single.installId, id);
      expect(s.notice!.code, UsageNoticeCode.systemOffIdUnavailable);
      expect(
        d.network.of(UsageRoute.register).map((r) => r.installId).toSet(),
        {id},
      );
    });

    test('H1-3: a lost 201, then a late ambiguous 409 — the retained '
        'erasure later deletes the row the server did create', () async {
      final d = Device();
      await d.boot();
      final installs = <String, String>{};
      d.serverUp(registered: installs);
      await turnOn(d);
      final s = d.core.committedState.sharing!;
      // The first register lands but its answer is lost.
      d.network.responder = (r) {
        installs[r.installId!] = r.secret!;
        return const UsageHttpResult(UsageHttpOutcome.networkError);
      };
      await d.core.runDue();
      expect(installs.containsKey(s.installId), isTrue);
      // Long offline: the retry is answered 409 (stale id_created_on).
      d.network.responder = (r) =>
          r.route == UsageRoute.register ? http(409) : http(503);
      d.clock.advance(const Duration(days: 9));
      await d.core.runDue();
      expect(committed(d).erasures.single.installId, s.installId);
      d.serverUp(registered: installs);
      await d.core.runDue();
      expect(installs.containsKey(s.installId), isFalse);
      expect(committed(d).erasures, isEmpty);
    });

    test(
      'A-40: a register 201 arriving after the tap OFF, before UserOff '
      'returns, is a no-op; OFF with an erasure entry; zero events',
      () async {
        final d = Device();
        await d.boot();
        d.serverUp();
        await turnOn(d);
        d.network.hold = true;
        final run = d.core.runDue();
        await pump();
        expect(d.network.heldCount, 1); // register in flight
        d.disk.commitGate = Completer<void>();
        final off = d.core.turnOff();
        await pump();
        await d.network.release(); // 201 while UserOff is still committing
        d.disk.commitGate!.complete();
        d.disk.commitGate = null;
        expect(await off, UsageWithdrawalResult.saved);
        await run;
        final s = committed(d);
        expect(s.sharing, isNull);
        expect(s.erasures, hasLength(1));
        d.network.hold = false;
        await d.core.runDue();
        expect(d.network.of(UsageRoute.erase), hasLength(1));
        expect(committed(d).sharing, isNull);
        expect(d.network.of(UsageRoute.events), isEmpty);
      },
    );

    test('A-41: a 409 arriving after the withdrawal creates nothing; OFF '
        'stays OFF', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      d.network.hold = true;
      final run = d.core.runDue();
      await pump();
      await d.core.turnOff();
      await d.network.release(http(409));
      await run;
      final s = committed(d);
      expect(s.sharing, isNull);
      expect(s.erasures, hasLength(1));
      expect(s.notice!.code, UsageNoticeCode.erasurePending);
    });

    test('H1-2: late ingest success and failure after withdrawal change '
        'nothing and send nothing more', () async {
      for (final late in [
        http(200, {
          'status': 'ok',
          'accepted': 2,
          'duplicates': 0,
          'rejected': 0,
        }),
        http(500),
        http(401),
        const UsageHttpResult(UsageHttpOutcome.networkError),
      ]) {
        final d = Device();
        await d.boot();
        await turnOnRegistered(d);
        d.core.record(const PlanStarted());
        await d.core.flushOutboxWrites();
        d.network.hold = true;
        final run = d.core.runDue();
        await pump();
        await d.core.turnOff();
        final notice = committed(d).notice!.code;
        await d.network.release(late);
        await run;
        expect(committed(d).notice!.code, notice);
        expect(committed(d).erasures.single.reason, UsageErasureReason.user);
        d.network.hold = false;
        await d.core.runDue();
        expect(d.network.of(UsageRoute.events), hasLength(2));
      }
    });

    test(
      'H1-2: request launch versus withdrawal — a withdrawal between the '
      'launch decision and the body cancels the request; nothing is sent',
      () async {
        final d = Device();
        await d.boot();
        await turnOnRegistered(d);
        d.core.record(const PlanStarted());
        await d.core.flushOutboxWrites();
        final sentBefore = d.network.of(UsageRoute.events).length;
        Future<UsageWithdrawalResult>? off;
        d.network.onLaunch = (route) {
          // The withdrawal lands between the launch decision and the body.
          if (route == UsageRoute.events) off ??= d.core.turnOff();
        };
        await d.core.runDue();
        expect(off, isNotNull);
        await off;
        expect(d.network.of(UsageRoute.events).length, sentBefore);
        expect(d.network.cancelled, greaterThanOrEqualTo(1));
      },
    );

    test(
      'A-26: 503 with Retry-After 21600 — no ingest request for 6 h',
      () async {
        final d = Device();
        await d.boot();
        await turnOnRegistered(d);
        d.core.record(const PlanStarted());
        await d.core.flushOutboxWrites();
        d.network.responder = (r) => http(503, {
          'status': 'ingest_paused',
        }, const Duration(seconds: 21600));
        await d.core.runDue();
        final n = d.network.of(UsageRoute.events).length;
        for (final step in [1, 2, 3, 5]) {
          d.clock.advance(const Duration(hours: 1));
          await d.core.runDue();
          expect(
            d.network.of(UsageRoute.events).length,
            n,
            reason: 'after ${step}h',
          );
        }
        d.clock.advance(const Duration(hours: 2, minutes: 1)); // 6 h 1 min
        d.serverUp();
        await d.core.runDue();
        expect(d.network.of(UsageRoute.events).length, n + 1);
      },
    );

    test('A-55: erasure isn\'t delayed by the ingest back-off (T24 pause '
        'while the user withdraws)', () async {
      final d = Device();
      await d.boot();
      await turnOnRegistered(d);
      d.core.record(const PlanStarted());
      await d.core.flushOutboxWrites();
      d.network.responder = (r) => r.route == UsageRoute.erase
          ? http(200, {'result': 'erased'})
          : http(503, {'status': 'ingest_paused'}, const Duration(hours: 6));
      await d.core.runDue();
      await d.core.turnOff();
      await d.core.runDue();
      expect(d.network.of(UsageRoute.erase), hasLength(1));
      expect(committed(d).erasures, isEmpty);
    });
  });

  group('outbox (§4.4)', () {
    test('A-19 / E-20: 250 events offline leave 200; the oldest non-anchor '
        'go first; sharing_started survives', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      for (var i = 0; i < 250; i++) {
        d.core.record(const PlanStarted());
      }
      await d.core.flushOutboxWrites();
      final events = d.outbox.data.events;
      expect(events, hasLength(usageOutboxCapacity));
      expect(events.first.body['event_name'], 'sharing_started');
      expect(events.where((e) => e.isAnchor), hasLength(1));
    });

    test('A-20: an event 8 days old at flush is dropped', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      d.core.record(const PlanStarted());
      await d.core.flushOutboxWrites();
      d.clock.advance(const Duration(days: 8));
      d.core.record(const InsightApplied());
      await d.core.flushOutboxWrites();
      d.serverUp();
      await d.core.runDue();
      final names = [
        for (final e in d.network.of(UsageRoute.events).single.events)
          e['event_name'],
      ];
      expect(names, ['insight_applied']);
    });

    test(
      'A-44 / H1-2 / I2-W1-B: a persisted outbox and a committed '
      'ON_UNREGISTERED identity, then total storage failure, across 3 '
      'restarts — zero register and zero events requests ever; once healthy '
      'the restored identity is withdrawn with its erasure, never resumed',
      () async {
        // REVISED by I2-W1-B: the original I-2 expectation ended with the
        // restored identity registering and flushing once storage was
        // healthy. A restored ON_UNREGISTERED record is now never resumed.
        final d = Device();
        await d.boot();
        await turnOn(d);
        final s0 = d.core.committedState.sharing!;
        d.core.record(const PlanStarted());
        await d.core.flushOutboxWrites();
        d.disk.defaultFault = DiskFault.failCreate;
        d.outbox.failSaves = true;
        d.serverUp();
        for (var i = 0; i < 3; i++) {
          await d.boot();
          d.core.record(const PlanStarted());
          await d.core.runDue();
          await d.core.resume();
        }
        expect(d.network.of(UsageRoute.register), isEmpty);
        expect(d.network.of(UsageRoute.events), isEmpty);
        d.disk.defaultFault = DiskFault.none;
        d.outbox.failSaves = false;
        await d.boot();
        await d.core.runDue();
        expect(d.network.of(UsageRoute.register), isEmpty);
        expect(d.network.of(UsageRoute.events), isEmpty);
        expect(committed(d).sharing, isNull);
        expect(d.network.of(UsageRoute.erase).map((r) => r.installId).toSet(), {
          s0.installId,
        });
      },
    );

    test(
      'A-44 / H1-2 (registered variant): a committed ON identity and a '
      'persisted outbox, then total storage failure across 3 restarts — zero '
      'events requests; events resume only once storage is healthy',
      () async {
        final d = Device();
        await d.boot();
        await turnOnRegistered(d);
        final sent = d.network.of(UsageRoute.events).length;
        d.core.record(const PlanStarted());
        await d.core.flushOutboxWrites();
        d.disk.defaultFault = DiskFault.failCreate;
        d.outbox.failSaves = true;
        for (var i = 0; i < 3; i++) {
          await d.boot();
          d.core.record(const PlanStarted());
          await d.core.runDue();
          await d.core.resume();
        }
        expect(d.network.of(UsageRoute.events), hasLength(sent));
        d.disk.defaultFault = DiskFault.none;
        d.outbox.failSaves = false;
        await d.boot();
        await d.core.runDue();
        expect(d.network.of(UsageRoute.events), hasLength(sent + 1));
      },
    );

    test(
      'A-54: the purge after withdrawal is lost; restart — the old '
      'generation stays on disk but no events request is ever made',
      () async {
        final d = Device();
        await d.boot();
        await turnOnRegistered(d);
        d.serverDown();
        for (var i = 0; i < 4; i++) {
          d.core.record(const PlanStarted());
        }
        await d.core.flushOutboxWrites();
        final sent = d.network.of(UsageRoute.events).length;
        d.outbox.loseSaves = true;
        await d.core.turnOff();
        await d.boot();
        expect(d.outbox.data.events, isNotEmpty);
        d.serverUp();
        await d.core.runDue();
        await d.core.resume();
        expect(d.network.of(UsageRoute.events).length, sent);
      },
    );

    test('an outbox write failure drops the event: only durably queued '
        'events are ever sent', () async {
      final d = Device();
      await d.boot();
      await turnOnRegistered(d);
      d.outbox.failSaves = true;
      d.core.record(const InsightApplied());
      await d.core.flushOutboxWrites();
      d.outbox.failSaves = false;
      d.core.record(const PlanStarted());
      await d.core.flushOutboxWrites();
      await d.core.runDue();
      final names = [
        for (final s in d.network.of(UsageRoute.events))
          ...s.events.map((e) => e['event_name']),
      ];
      expect(names, isNot(contains('insight_applied')));
      expect(names, contains('plan_started'));
    });

    test('marks: app_opened and insights_viewed at most once per day per '
        'generation; the opt-in day is pre-marked', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      for (var i = 0; i < 3; i++) {
        d.core.record(const AppOpened());
        d.core.record(const InsightsViewed());
      }
      d.clock.advance(const Duration(days: 1));
      d.core.record(const AppOpened());
      d.core.record(const AppOpened());
      await d.core.flushOutboxWrites();
      final names = [
        for (final e in d.outbox.data.events) e.body['event_name'],
      ];
      expect(names.where((n) => n == 'app_opened'), hasLength(1));
      expect(names.where((n) => n == 'insights_viewed'), hasLength(1));
    });

    test('marks: a Circle chain is emitted once, in order, only when '
        'observed — never for the opt-in day\'s Circle (R-3)', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      const today = '2027-01-10';
      const offered = CircleOffered(
        UsageTimeWindow.about20,
        UsageCircleKind.composed,
      );
      d.core.recordCircle(today, UsageCircleStep.offered, offered);
      d.core.recordCircle(
        today,
        UsageCircleStep.started,
        const CircleStarted(UsageCircleKind.composed),
      );
      d.clock.advance(const Duration(days: 1));
      const tomorrow = '2027-01-11';
      d.core.recordCircle(
        tomorrow,
        UsageCircleStep.closed,
        const CircleClosed(UsageCircleKind.free),
      );
      d.core.recordCircle(tomorrow, UsageCircleStep.offered, offered);
      d.core.recordCircle(
        tomorrow,
        UsageCircleStep.closed,
        const CircleClosed(UsageCircleKind.free),
      );
      d.core.recordCircle(
        tomorrow,
        UsageCircleStep.started,
        const CircleStarted(UsageCircleKind.free),
      );
      d.core.recordCircle(
        tomorrow,
        UsageCircleStep.started,
        const CircleStarted(UsageCircleKind.free),
      );
      d.core.recordCircle(
        tomorrow,
        UsageCircleStep.closed,
        const CircleClosed(UsageCircleKind.free),
      );
      d.core.recordCircle(
        tomorrow,
        UsageCircleStep.reflected,
        const ReflectionAnswered(),
      );
      d.core.recordCircle(
        tomorrow,
        UsageCircleStep.reflected,
        const ReflectionAnswered(),
      );
      await d.core.flushOutboxWrites();
      final names = [
        for (final e in d.outbox.data.events) e.body['event_name'],
      ];
      expect(names, [
        'sharing_started',
        'circle_offered', // the opt-in day's: offered, never observed
        'circle_offered',
        'circle_started',
        'circle_closed',
        'reflection_answered',
      ]);
    });

    test('the outbox never holds a key or a usage data ID (A-23)', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      d.core.record(const PlanStarted());
      await d.core.flushOutboxWrites();
      final s = d.core.committedState.sharing!;
      expect(d.outbox.raw, isNot(contains(s.installSecret)));
      expect(d.outbox.raw, isNot(contains(s.installId)));
      expect(s.toString(), isNot(contains(s.installSecret)));
      expect(
        s.toErasure(UsageErasureReason.user, '2027-01-10').toString(),
        isNot(contains(s.installSecret)),
      );
      expect(d.config.endpoint.toString(), isNot(contains('aaaa')));
    });
  });

  group('erasure (H1-3)', () {
    Future<Device> pendingErasure() async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      await d.core.turnOff();
      return d;
    }

    test('A-11 (REVISED): three 403 answers over 3+ days never remove the '
        'entry; it becomes unconfirmed, the fallback is offered, retries '
        'continue, and a later erased answer removes it', () async {
      final d = await pendingErasure();
      d.network.responder = (r) => http(403);
      for (var day = 0; day < 5; day++) {
        await d.core.runDue();
        d.clock.advance(const Duration(days: 1, minutes: 1));
      }
      final s = committed(d);
      expect(s.erasures, hasLength(1));
      expect(s.erasures.single.rejections, greaterThanOrEqualTo(3));
      expect(s.notice!.code, UsageNoticeCode.unconfirmed);
      expect(d.core.status.erasures.single.fallbackAvailable, isTrue);
      d.network.responder = (r) => http(200, {'result': 'erased'});
      d.clock.advance(const Duration(days: 1));
      await d.core.runDue();
      expect(committed(d).erasures, isEmpty);
    });

    test('A-12 (REVISED): more than 91 days of outage never discards the '
        'entry; bounded retries continue (no hot loop)', () async {
      final d = await pendingErasure();
      d.serverDown();
      for (var day = 0; day < 100; day++) {
        await d.core.runDue();
        await d.core.runDue();
        d.clock.advance(const Duration(days: 1));
      }
      final s = committed(d);
      expect(s.erasures, hasLength(1));
      // At most a handful per day once backed off to 24 h.
      expect(d.network.of(UsageRoute.erase).length, lessThan(110));
      d.serverUp();
      d.clock.advance(const Duration(days: 1));
      await d.core.runDue();
      expect(committed(d).erasures, isEmpty);
    });

    test('A-50 (core half): fallback on day 7, not day 6; the code is '
        'base64url(SHA-256("thirty-usage-erase-v1" ‖ secret)), never the '
        'secret; in-app retries continue', () async {
      final d = await pendingErasure();
      final entry = committed(d).erasures.single;
      d.serverDown();
      await d.core.runDue();
      d.clock.advance(const Duration(days: 6));
      await d.core.runDue();
      expect(d.core.fallbackFor(entry.installId), isNull);
      d.clock.advance(const Duration(days: 1));
      await d.core.runDue();
      final f = d.core.fallbackFor(entry.installId)!;
      expect(f.installId, entry.installId);
      expect(f.eraseCode, usageEraseCode(entry.installSecret));
      expect(f.eraseCode, isNot(entry.installSecret));
      expect(f.eraseCode, hasLength(43));
      final before = d.network.of(UsageRoute.erase).length;
      d.clock.advance(const Duration(days: 1, minutes: 1));
      await d.core.runDue();
      expect(d.network.of(UsageRoute.erase).length, greaterThan(before));
      expect(committed(d).erasures, hasLength(1));
    });

    test('H1-3: unrecognised or malformed answers are never deletion '
        'confirmation', () async {
      for (final bad in [
        http(200),
        http(200, {'result': 'deleted'}),
        http(200, {'result': 'erased', 'extra': 1}),
        http(204),
        http(400),
        http(404),
        http(401),
        const UsageHttpResult(UsageHttpOutcome.redirectRejected, status: 302),
        const UsageHttpResult(UsageHttpOutcome.responseTooLarge, status: 200),
      ]) {
        final d = await pendingErasure();
        d.network.responder = (r) => bad;
        await d.core.runDue();
        expect(committed(d).erasures, hasLength(1), reason: '$bad');
      }
    });

    test('A-48: capacity — 8 pending block opt-in (no identity created, '
        'nothing evicted); after one resolves opt-in works, and that '
        'identity\'s withdrawal finds a slot', () async {
      final d = Device();
      await d.boot();
      for (var i = 0; i < 8; i++) {
        await turnOn(d);
        await d.core.turnOff();
      }
      expect(committed(d).erasures, hasLength(8));
      expect(d.core.status.optInBlock, UsageOptInBlock.capacity);
      final r = await d.core.optIn();
      expect(r.block, UsageOptInBlock.capacity);
      expect(committed(d).sharing, isNull);
      var resolved = false;
      d.network.responder = (req) {
        if (!resolved) {
          resolved = true;
          return http(200, {'result': 'not_found'});
        }
        return const UsageHttpResult(UsageHttpOutcome.networkError);
      };
      await d.core.runDue();
      expect(committed(d).erasures, hasLength(7));
      await turnOn(d);
      expect(await d.core.turnOff(), UsageWithdrawalResult.saved);
      expect(committed(d).erasures, hasLength(8));
    });

    test('H1-4 / A-21 / A-46: each erasure goes only to its own stored '
        'endpoint, still sent by a build with no endpoint; an unapproved '
        'stored endpoint is never contacted and the entry is kept', () async {
      final d = Device(config: testConfig(url: endpointA));
      await d.boot();
      await turnOn(d);
      final a = d.core.committedState.sharing!;
      // Build B: the A record is withdrawn to A, never to B.
      await d.boot(config: testConfig(url: endpointB));
      expect(d.core.committedState.sharing, isNull);
      expect(committed(d).notice!.code, UsageNoticeCode.systemOffTermsChanged);
      // A build with no endpoint still sends it, to A.
      await d.boot(config: testConfig(url: ''));
      d.serverDown();
      await d.core.runDue();
      expect(d.network.of(UsageRoute.erase).map((r) => r.endpoint).toSet(), {
        endpointA,
      });
      // A build that no longer approves A keeps the entry and contacts no one.
      final before = d.network.sent.length;
      await d.boot(
        config: testConfig(url: endpointB, approved: const {endpointB}),
      );
      d.serverUp();
      await d.core.runDue();
      expect(d.network.sent.length, before);
      expect(committed(d).erasures.single.installId, a.installId);
      expect(d.core.status.erasures.single.endpointAuthorized, isFalse);
      expect(d.core.status.erasures.single.fallbackAvailable, isTrue);
    });

    test('A-22 / A-45: a committed record with another consent version is '
        'withdrawn at start (T25), credentials preserved; nothing is sent '
        'under it', () async {
      final d = Device();
      await d.boot();
      await turnOn(d);
      final s = committed(d);
      final v3 = UsageCriticalState(
        seq: s.seq + 1,
        generation: s.generation,
        sharing: UsageSharingRecord(
          phase: UsageSharingPhase.on,
          consentVersion: 3,
          consentedOn: s.sharing!.consentedOn,
          idCreatedOn: s.sharing!.idCreatedOn,
          endpoint: s.sharing!.endpoint,
          installId: s.sharing!.installId,
          installSecret: s.sharing!.installSecret,
          generation: s.generation,
        ),
        erasures: const [],
        notice: null,
      );
      d.disk.setMain(v3.encode());
      d.serverUp();
      await d.boot();
      final after = committed(d);
      expect(after.sharing, isNull);
      expect(after.erasures.single.installSecret, s.sharing!.installSecret);
      expect(after.notice!.code, UsageNoticeCode.systemOffTermsChanged);
      d.core.record(const PlanStarted());
      await d.core.runDue();
      expect(d.network.of(UsageRoute.events), isEmpty);
      expect(d.network.of(UsageRoute.register), isEmpty);
    });

    test('A-47: pending entries survive version and endpoint changes and 3 '
        'restarts byte for byte until resolved', () async {
      final d = Device();
      await d.boot();
      for (var i = 0; i < 3; i++) {
        await turnOn(d);
        await d.core.turnOff();
      }
      final entries = [for (final e in committed(d).erasures) e.toJson()];
      for (final config in [
        testConfig(url: endpointB),
        testConfig(url: ''),
        testConfig(),
      ]) {
        await d.boot(config: config);
        await d.core.runDue(); // offline
      }
      expect(
        [
          for (final e in committed(d).erasures)
            e.toJson()
              ..remove('attempts')
              ..remove('first_failure_on'),
        ],
        [
          for (final e in entries)
            {...e}
              ..remove('attempts')
              ..remove('first_failure_on'),
        ],
      );
    });

    test('H1-2: erasure stays possible while ingestion is paused and while '
        'storage is unsafe', () async {
      final d = Device();
      await d.boot();
      await turnOnRegistered(d);
      d.disk.defaultFault = DiskFault.failSync;
      d.network.responder = (r) => r.route == UsageRoute.erase
          ? http(200, {'result': 'erased'})
          : http(503, {'status': 'ingest_paused'});
      await d.core.turnOff();
      await d.core.runDue();
      expect(d.network.of(UsageRoute.erase), hasLength(1));
      expect(d.core.status.withdrawalServerConfirmed, isTrue);
    });
  });

  group('access (A-25, A-51)', () {
    Map<String, Object?> row(int i) => {
      'event': 'plan_started',
      'date': '2027-01-10',
      'received': '2027-01-10',
      'app_version': '1.7.0+14',
      'channel': 'closed_test',
      'premium': 'active',
    };

    test('A-25: unavailable while OFF or not yet registered', () async {
      final d = Device();
      await d.boot();
      expect((await d.core.access()).outcome, UsageAccessOutcome.unavailable);
      await turnOn(d);
      expect((await d.core.access()).outcome, UsageAccessOutcome.unavailable);
    });

    test('A-51: 2,500 rows in 3 pages, verified complete', () async {
      final d = Device();
      await d.boot();
      await turnOnRegistered(d);
      final pages = <Map<String, Object?>>[];
      d.network.responder = (r) {
        pages.add(r.body);
        final n = pages.length;
        final count = n < 3 ? 1000 : 500;
        return http(200, {
          'status': 'ok',
          'as_of': '2027-01-10T09:00:00Z',
          'total': n == 1 ? 2500 : null,
          'rows': [for (var i = 0; i < count; i++) row(i)],
          'next': n < 3
              ? {
                  'received': '2027-01-10T08:0$n:00Z',
                  'event_id': '00000000-0000-4000-8000-00000000000$n',
                }
              : null,
        });
      };
      final result = await d.core.access();
      expect(result.outcome, UsageAccessOutcome.complete);
      expect(result.rows, hasLength(2500));
      expect(result.total, 2500);
      expect(pages, hasLength(3));
      expect(pages[1]['as_of'], '2027-01-10T09:00:00Z');
      expect(pages[1]['after'], isNotNull);
      expect(pages.every((p) => p['install_secret'] != null), isTrue);
    });

    test(
      'A-51: a withdrawal during paging stops it and drops the results',
      () async {
        final d = Device();
        await d.boot();
        await turnOnRegistered(d);
        var calls = 0;
        d.network.responder = (r) {
          calls++;
          if (calls == 1) d.core.turnOff();
          return http(200, {
            'status': 'ok',
            'as_of': '2027-01-10T09:00:00Z',
            'total': 2500,
            'rows': [for (var i = 0; i < 1000; i++) row(i)],
            'next': {
              'received': '2027-01-10T08:00:00Z',
              'event_id': '00000000-0000-4000-8000-000000000001',
            },
          });
        };
        final result = await d.core.access();
        expect(result.outcome, UsageAccessOutcome.cancelled);
        expect(result.rows, isEmpty);
        expect(calls, 1);
      },
    );
  });

  test('the core never throws out of record(), whatever fails (R-9, E-22 '
      'core half)', () async {
    final d = Device();
    await d.boot();
    await turnOn(d);
    d.outbox.failSaves = true;
    d.disk.defaultFault = DiskFault.failCreate;
    d.disk.readIoError = true;
    for (final e in <UsageEvent>[
      const AppOpened(),
      const VoiceChanged(UsageVoice.milo, UsageVoice.milo),
      const VoicePreviewed(UsageVoice.locke),
    ]) {
      d.core.record(e);
      d.core.recordCircle('not-a-date', UsageCircleStep.started, e);
    }
    await d.core.flushOutboxWrites();
  });

  test('the fallback reveals the erase code only for unconfirmed entries, '
      'and never for the active identity', () async {
    final d = Device();
    await d.boot();
    await turnOn(d);
    final s = d.core.committedState.sharing!;
    expect(d.core.fallbackFor(s.installId), isNull);
    expect(TelemetryConfig.fromEnvironment().isConfigured, isFalse);
  });
}
