import 'dart:async';

import 'package:carrent_smart_system/repositories/create_runner_repository.dart';
import 'package:carrent_smart_system/models/user_profile.dart';
import 'package:carrent_smart_system/repositories/session_repository.dart';
import 'package:carrent_smart_system/repositories/user_profile_repository.dart';
import 'package:carrent_smart_system/screens/create_runner_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeSupabaseClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingFunctionsClient implements FunctionsClient {
  _FailingFunctionsClient(this.error);

  final FunctionException error;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #invoke) {
      return Future<FunctionResponse>.error(error);
    }
    return super.noSuchMethod(invocation);
  }
}

class _SupabaseWithFunctions extends _FakeSupabaseClient {
  _SupabaseWithFunctions(this._functions);

  final FunctionsClient _functions;
  @override
  FunctionsClient get functions => _functions;
}

class _FakeCreateRunnerRepository extends CreateRunnerRepository {
  _FakeCreateRunnerRepository(super.client);

  final completion = Completer<void>();
  int calls = 0;

  @override
  Future<void> createRunner({
    required String fullName,
    required String email,
    required String password,
    String? phone,
  }) {
    calls++;
    return completion.future;
  }
}

class _TestSessionRepository implements SessionRepository {
  _TestSessionRepository(this.currentSession);

  @override
  final Session? currentSession;

  @override
  Stream<Session?> get sessionChanges => const Stream<Session?>.empty();
}

class _TestUserProfileRepository implements UserProfileRepository {
  _TestUserProfileRepository(this.profile);

  final UserProfile? profile;
  int calls = 0;

  @override
  Future<UserProfile?> getById(String userId) async {
    calls++;
    return profile?.id == userId ? profile : null;
  }
}

Session _ownerSession() => Session(
      accessToken: 'test-token',
      tokenType: 'bearer',
      user: const User(
        id: 'owner-id',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-12-23T00:00:00Z',
      ),
    );

UserProfile _profile(String role, {bool active = true}) => UserProfile(
      id: 'owner-id',
      fullName: 'Test User',
      email: 'owner@example.com',
      role: role,
      isActive: active,
    );

Widget _runnerApp(
  CreateRunnerRepository repository, {
  Session? session,
  UserProfile? profile,
  bool sessionAvailable = true,
  bool profileAvailable = true,
}) {
  return MultiProvider(
    providers: [
      Provider<CreateRunnerRepository>.value(value: repository),
      Provider<SessionRepository>.value(
        value: _TestSessionRepository(
          sessionAvailable ? session ?? _ownerSession() : null,
        ),
      ),
      Provider<UserProfileRepository>.value(
        value: _TestUserProfileRepository(
          profileAvailable ? profile ?? _profile('owner') : null,
        ),
      ),
    ],
    child: const MaterialApp(home: CreateRunnerScreen()),
  );
}

Future<void> _submitRunnerForm(WidgetTester tester) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), 'Runner');
  await tester.enterText(fields.at(1), 'runner@example.com');
  await tester.enterText(fields.at(2), 'password123');
  await tester.enterText(fields.at(3), '0123456789');
  await tester.ensureVisible(find.text('Create Runner'));
  await tester.tap(find.text('Create Runner'));
  await tester.pump();
}

void main() {
  test('recognizes cleanup failure from a JSON function response', () async {
    final httpClient = MockClient(
      (_) async => http.Response(
        '{"code":"runner_cleanup_failed"}',
        500,
        headers: {'content-type': 'application/json'},
      ),
    );
    final functions = FunctionsClient(
      'http://localhost:54321/functions/v1',
      {},
      httpClient: httpClient,
    );
    addTearDown(() async {
      await functions.dispose();
      httpClient.close();
    });
    final repository =
        CreateRunnerRepository(_SupabaseWithFunctions(functions));

    await expectLater(
      repository.createRunner(
        fullName: 'Runner',
        email: 'runner@example.com',
        password: 'password123',
      ),
      throwsA(isA<RunnerCleanupFailure>()),
    );
  });

  test('preserves ordinary function errors', () async {
    const error = FunctionException(
      status: 500,
      details: {'code': 'other_failure'},
    );
    final repository = CreateRunnerRepository(
      _SupabaseWithFunctions(_FailingFunctionsClient(error)),
    );

    await expectLater(
      repository.createRunner(
        fullName: 'Runner',
        email: 'runner@example.com',
        password: 'password123',
      ),
      throwsA(same(error)),
    );
  });

  testWidgets('shows cleanup failure guidance without internal details',
      (tester) async {
    const error = FunctionException(
      status: 500,
      details: {
        'code': 'runner_cleanup_failed',
        'error': 'private internal details',
      },
    );
    final repository = CreateRunnerRepository(
      _SupabaseWithFunctions(_FailingFunctionsClient(error)),
    );
    await tester.pumpWidget(_runnerApp(repository));
    await tester.pumpAndSettle();

    await _submitRunnerForm(tester);
    await tester.pump();

    expect(
      find.text(
        'Runner creation failed. Account cleanup could not be confirmed. '
        'Please contact the administrator before retrying with this email.',
      ),
      findsOneWidget,
    );
    expect(find.text('private internal details'), findsNothing);
    expect(
      find.text('Unable to create Runner account. Please try again.'),
      findsNothing,
    );
  });

  testWidgets('blocks direct navigation for a Runner', (tester) async {
    final repository = _FakeCreateRunnerRepository(_FakeSupabaseClient());
    await tester.pumpWidget(
      _runnerApp(repository, profile: _profile('runner')),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Only an active Owner can create Runner accounts.'),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNothing);
    expect(repository.calls, 0);
  });

  testWidgets('blocks direct navigation for an inactive Owner', (tester) async {
    final repository = _FakeCreateRunnerRepository(_FakeSupabaseClient());
    await tester.pumpWidget(
      _runnerApp(repository, profile: _profile('owner', active: false)),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Only an active Owner can create Runner accounts.'),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('blocks direct navigation when the session is missing',
      (tester) async {
    final repository = _FakeCreateRunnerRepository(_FakeSupabaseClient());
    await tester.pumpWidget(
      _runnerApp(repository, sessionAvailable: false),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Only an active Owner can create Runner accounts.'),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('blocks direct navigation when the profile is missing',
      (tester) async {
    final repository = _FakeCreateRunnerRepository(_FakeSupabaseClient());
    await tester.pumpWidget(
      _runnerApp(repository, profileAvailable: false),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Only an active Owner can create Runner accounts.'),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNothing);
  });

  for (final fails in [false, true]) {
    testWidgets(
      'disables the form during submission and re-enables it after '
      '${fails ? 'failure' : 'success'}',
      (tester) async {
        final repository = _FakeCreateRunnerRepository(_FakeSupabaseClient());
        await tester.pumpWidget(_runnerApp(repository));
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);
        await _submitRunnerForm(tester);

        expect(repository.calls, 1);
        expect(
          tester
              .widgetList<TextFormField>(fields)
              .every((field) => !field.enabled),
          isTrue,
        );
        expect(
            tester
                .widget<ElevatedButton>(find.byType(ElevatedButton))
                .onPressed,
            isNull);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await tester.tap(find.byType(ElevatedButton));
        await tester.pump();
        expect(repository.calls, 1);

        if (fails) {
          repository.completion.completeError(Exception('creation failed'));
        } else {
          repository.completion.complete();
        }
        await tester.pump();
        await tester.pump();

        expect(
          tester
              .widgetList<TextFormField>(fields)
              .every((field) => field.enabled),
          isTrue,
        );
        expect(
            tester
                .widget<ElevatedButton>(find.byType(ElevatedButton))
                .onPressed,
            isNotNull);
        expect(
          find.text(fails
              ? 'Unable to create Runner account. Please try again.'
              : 'Runner account created successfully.'),
          findsOneWidget,
        );
        if (!fails) {
          expect(
            tester
                .widgetList<TextFormField>(fields)
                .every((field) => field.controller!.text.isEmpty),
            isTrue,
          );
        }
      },
    );
  }
}
