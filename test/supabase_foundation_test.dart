import 'dart:async';
import 'dart:convert';

import 'package:carrent_smart_system/config/supabase_config.dart';
import 'package:carrent_smart_system/main.dart';
import 'package:carrent_smart_system/repositories/handover_repository.dart';
import 'package:carrent_smart_system/repositories/session_repository.dart';
import 'package:carrent_smart_system/services/app_startup.dart';
// The app currently uses Flutter's Material widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String legacyKey(String role) {
  final payload = base64Url.encode(utf8.encode(jsonEncode({'role': role})));
  return 'header.${payload.replaceAll('=', '')}.signature';
}

class FakeSupabaseClient implements SupabaseClient {
  @override
  GoTrueClient get auth => FakeAuthClient(const Stream<AuthState>.empty());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAuthClient implements GoTrueClient {
  FakeAuthClient(this.events);

  final Stream<AuthState> events;

  @override
  Session? get currentSession => null;

  @override
  Stream<AuthState> get onAuthStateChange => events;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SupabaseConfig validConfig() => SupabaseConfig(
      url: 'https://example.test',
      clientKey: 'sb_publishable_test',
    );

void main() {
  group('Supabase configuration', () {
    test('accepts publishable and legacy anonymous keys', () {
      expect(validConfig().url, 'https://example.test');
      expect(
        SupabaseConfig(
          url: 'http://localhost:54321',
          clientKey: legacyKey('anon'),
        ).clientKey,
        legacyKey('anon'),
      );
    });

    test('rejects missing and malformed configuration and privileged keys', () {
      for (final (url, key) in [
        ('', 'sb_publishable_test'),
        ('not a url', 'sb_publishable_test'),
        ('http://example.test', 'sb_publishable_test'),
        ('https://user:password@example.test', 'sb_publishable_test'),
        ('https://example.test?unexpected=true', 'sb_publishable_test'),
        ('https://example.test', ''),
        ('https://example.test', 'sb_publishable_'),
        ('https://example.test', 'sb_secret_test'),
        ('https://example.test', legacyKey('service_role')),
        ('https://example.test', 'header.invalid.signature'),
        ('https://example.test', 'not-a-key'),
      ]) {
        expect(
          () => SupabaseConfig(url: url, clientKey: key),
          throwsA(isA<SupabaseConfigurationException>()),
        );
      }
    });
  });

  group('App startup', () {
    test('initializes once and exposes the client', () async {
      final client = FakeSupabaseClient();
      var calls = 0;
      final startup = AppStartup(
        loadConfig: validConfig,
        initialize: (config) async {
          calls++;
          expect(config.url, 'https://example.test');
          return client;
        },
      );
      addTearDown(startup.dispose);

      await startup.start();
      await startup.start();
      expect(calls, 1);
      expect(startup.client, same(client));
      expect(startup.errorMessage, isNull);
    });

    test('concurrent callers wait for the same initialization', () async {
      final completer = Completer<SupabaseClient>();
      var calls = 0;
      final startup = AppStartup(
        loadConfig: validConfig,
        initialize: (_) {
          calls++;
          return completer.future;
        },
      );
      addTearDown(startup.dispose);

      final first = startup.start();
      final second = startup.start();
      expect(second, same(first));
      completer.complete(FakeSupabaseClient());
      await Future.wait([first, second]);
      expect(calls, 1);
      expect(startup.client, isNotNull);
    });

    test('configuration failure does not initialize the client', () async {
      var calls = 0;
      final startup = AppStartup(
        loadConfig: () => SupabaseConfig(url: '', clientKey: ''),
        initialize: (_) async {
          calls++;
          return FakeSupabaseClient();
        },
      );
      addTearDown(startup.dispose);

      await startup.start();
      expect(calls, 0);
      expect(startup.client, isNull);
      expect(startup.errorMessage, contains('SUPABASE_URL'));
    });

    test('initialization errors are surfaced without exception contents',
        () async {
      final startup = AppStartup(
        loadConfig: validConfig,
        initialize: (_) async => throw Exception('private details'),
      );
      addTearDown(startup.dispose);

      await startup.start();
      expect(startup.client, isNull);
      expect(startup.errorMessage, contains('Unable to initialize'));
      expect(startup.errorMessage, isNot(contains('private details')));
    });

    test('does not notify after being disposed during initialization',
        () async {
      final completer = Completer<SupabaseClient>();
      final startup = AppStartup(
        loadConfig: validConfig,
        initialize: (_) => completer.future,
      );
      final future = startup.start();
      startup.dispose();
      completer.complete(FakeSupabaseClient());
      await future;
    });

    testWidgets('shows a configuration error instead of the prototype',
        (tester) async {
      final startup = AppStartup(
        loadConfig: () => SupabaseConfig(url: '', clientKey: ''),
      );
      addTearDown(startup.dispose);
      await startup.start();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: startup,
          child: const AppStartupGate(),
        ),
      );
      expect(find.textContaining('SUPABASE_URL'), findsOneWidget);
      expect(find.text('Sign in'), findsNothing);
    });

    testWidgets('shows loading then retains the prototype after initialization',
        (tester) async {
      final completer = Completer<SupabaseClient>();
      final startup = AppStartup(
        loadConfig: validConfig,
        initialize: (_) => completer.future,
      );
      addTearDown(startup.dispose);
      final initialization = startup.start();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: startup,
          child: const AppStartupGate(),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      completer.complete(FakeSupabaseClient());
      await initialization;
      await tester.pump();
      expect(find.text('Sign in'), findsOneWidget);
      final context = tester.element(find.text('Sign in'));
      expect(context.read<SessionRepository>().currentSession, isNull);
      expect(context.read<HandoverRepository>(),
          isA<SupabaseHandoverRepository>());
    });
  });

  group('Session repository', () {
    test('exposes session updates and propagates stream errors', () async {
      final events = StreamController<AuthState>();
      addTearDown(events.close);
      final repository =
          SupabaseSessionRepository(FakeAuthClient(events.stream));
      expect(repository.currentSession, isNull);

      final expectation = expectLater(
        repository.sessionChanges,
        emitsInOrder([isNull, emitsError(isA<StateError>()), emitsDone]),
      );
      events.add(const AuthState(AuthChangeEvent.signedOut, null));
      events.addError(StateError('session stream failed'));
      await events.close();
      await expectation;
    });
  });
}
