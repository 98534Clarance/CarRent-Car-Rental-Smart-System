import 'dart:async';

import 'package:carrent_smart_system/main.dart';
import 'package:carrent_smart_system/models/user_profile.dart';
import 'package:carrent_smart_system/repositories/auth_repository.dart';
import 'package:carrent_smart_system/repositories/session_repository.dart';
import 'package:carrent_smart_system/repositories/user_profile_repository.dart';
import 'package:carrent_smart_system/screens/booking_calendar_screen.dart';
import 'package:carrent_smart_system/screens/vehicle_list_detail_screen.dart';
import 'package:carrent_smart_system/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeAuthRepository implements AuthRepository {
  String? email;
  String? password;
  Object? signOutError;
  int signOutCalls = 0;
  Future<AuthResponse> Function()? signInResult;
  VoidCallback? onSignOutStart;
  VoidCallback? onSignOut;
  Completer<void>? signOutCompletion;

  @override
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    this.email = email;
    this.password = password;
    if (signInResult != null) return signInResult!();
    throw const AuthException('Invalid credentials');
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    onSignOutStart?.call();
    if (signOutError != null) {
      throw signOutError!;
    }
    if (signOutCompletion != null) {
      await signOutCompletion!.future;
    }
    onSignOut?.call();
  }
}

class _FakeUserProfileRepository implements UserProfileRepository {
  _FakeUserProfileRepository(this.profile, this.error);

  final UserProfile? profile;
  final Object? error;
  Future<UserProfile?> Function(String userId)? lookup;

  @override
  Future<UserProfile?> getById(String userId) async {
    if (lookup != null) return lookup!(userId);
    if (error != null) throw error!;
    return profile;
  }
}

class _FakeSessionRepository implements SessionRepository {
  _FakeSessionRepository(this.currentSession, this._changes);

  @override
  Session? currentSession;

  final Stream<Session?> _changes;
  bool followEvents = true;

  @override
  Stream<Session?> get sessionChanges => _changes.map((session) {
        if (followEvents) currentSession = session;
        return session;
      });
}

Widget _loginApp(
  _FakeAuthRepository authRepository, {
  Session? session,
  UserProfile? profile,
  Object? profileError,
  _FakeSessionRepository? sessionRepository,
  _FakeUserProfileRepository? profileRepository,
}) {
  final sessions = sessionRepository ??
      _FakeSessionRepository(session, const Stream<Session?>.empty());
  authRepository.onSignOutStart = () => sessions.currentSession = null;
  return MultiProvider(
    providers: [
      Provider<AuthRepository>.value(value: authRepository),
      Provider<UserProfileRepository>(
        create: (_) =>
            profileRepository ??
            _FakeUserProfileRepository(profile, profileError),
      ),
      Provider<SessionRepository>(
        create: (_) => sessions,
      ),
    ],
    child: const CarRentApp(),
  );
}

Session _session(String userId, String accessToken) => Session(
      accessToken: accessToken,
      tokenType: 'bearer',
      user: User(
        id: userId,
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-12-23T00:00:00Z',
      ),
    );

UserProfile _profile(String userId, String role, {bool active = true}) =>
    UserProfile(
      id: userId,
      fullName: 'Test User',
      email: 'user@example.com',
      role: role,
      isActive: active,
    );

Widget _navigationApp(
  UserRole role, {
  _FakeAuthRepository? authRepository,
}) {
  return Provider<AuthRepository>.value(
    value: authRepository ?? _FakeAuthRepository(),
    child: MaterialApp(
      home: MainNavigationShell(initialRole: role),
    ),
  );
}

void main() {
  group('Login screen', () {
    testWidgets('starts with empty credentials and no role selector',
        (WidgetTester tester) async {
      await tester.pumpWidget(_loginApp(_FakeAuthRepository()));

      expect(find.text('CarRent'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Owner'), findsNothing);
      expect(find.text('Runner'), findsNothing);

      final fields = tester.widgetList<TextField>(find.byType(TextField));
      expect(fields, hasLength(2));
      expect(fields.first.controller!.text, isEmpty);
      expect(fields.last.controller!.text, isEmpty);
    });

    testWidgets('submits entered credentials and displays auth errors',
        (WidgetTester tester) async {
      final authRepository = _FakeAuthRepository();
      await tester.pumpWidget(_loginApp(authRepository));

      await tester.enterText(
        find.byType(TextField).first,
        'user@example.com',
      );
      await tester.enterText(find.byType(TextField).last, 'password');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      expect(authRepository.email, 'user@example.com');
      expect(authRepository.password, 'password');
      expect(find.text('Invalid credentials'), findsOneWidget);
    });
  });

  group('Auth gate', () {
    testWidgets('logs only safe PostgREST error codes',
        (WidgetTester tester) async {
      final output = <String?>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => output.add(message);
      addTearDown(() => debugPrint = originalDebugPrint);

      final session = Session(
        accessToken: 'test-access-token',
        tokenType: 'bearer',
        user: const User(
          id: 'user-id',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-12-23T00:00:00Z',
        ),
      );
      for (final (code, expected) in [
        ('42P17', '42P17'),
        ('PGRST301', 'PGRST301'),
        (null, 'code unavailable'),
        ('private-token-or-identifier', 'code unavailable'),
      ]) {
        output.clear();
        await tester.pumpWidget(
          _loginApp(
            _FakeAuthRepository(),
            session: session,
            profileError: PostgrestException(
              message: 'private message',
              details: 'private details',
              hint: 'private hint',
              code: code,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(output, ['PROFILE VERIFICATION ERROR: $expected']);
        expect(find.text('Unable to verify your account.'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('logs only the profile error type and shows verification error',
        (WidgetTester tester) async {
      final output = <String?>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => output.add(message);
      addTearDown(() => debugPrint = originalDebugPrint);

      final session = Session(
        accessToken: 'test-access-token',
        tokenType: 'bearer',
        user: const User(
          id: 'user-id',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-12-23T00:00:00Z',
        ),
      );
      final authRepository = _FakeAuthRepository();

      await tester.pumpWidget(
        _loginApp(
          authRepository,
          session: session,
          profileError: StateError('sensitive error details'),
        ),
      );
      await tester.pumpAndSettle();

      expect(output, contains('PROFILE VERIFICATION ERROR: StateError'));
      expect(output.join(), isNot(contains('sensitive error details')));
      expect(find.text('Unable to verify your account.'), findsOneWidget);
      expect(authRepository.signOutCalls, 0);
    });

    testWidgets('restores an active owner session to the dashboard',
        (WidgetTester tester) async {
      final session = Session(
        accessToken: 'test-access-token',
        tokenType: 'bearer',
        user: const User(
          id: 'user-id',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-12-23T00:00:00Z',
        ),
      );
      const profile = UserProfile(
        id: 'user-id',
        fullName: 'Owner',
        email: 'owner@example.com',
        role: 'owner',
        isActive: true,
      );

      await tester.pumpWidget(
        _loginApp(
          _FakeAuthRepository(),
          session: session,
          profile: profile,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Monthly Revenue (Owner View)'), findsOneWidget);
    });

    testWidgets(
        'preserves dashboard data and selected tab during token refresh',
        (tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      final owner = _profile('owner-id', 'owner');
      final profiles = _FakeUserProfileRepository(owner, null);
      await tester.pumpWidget(
        _loginApp(
          _FakeAuthRepository(),
          sessionRepository: _FakeSessionRepository(
            _session('owner-id', 'initial-token'),
            sessionChanges.stream,
          ),
          profileRepository: profiles,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Fleet'));
      await tester.pumpAndSettle();
      tester
          .widget<VehicleListDetailScreen>(find.byType(VehicleListDetailScreen))
          .onDeleteVehicle('1');
      await tester.pump();

      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      tester
          .widget<BookingCalendarScreen>(find.byType(BookingCalendarScreen))
          .onAddBooking(
            BookingItem(
              id: 'new-booking',
              customerName: 'Test Customer',
              vehiclePlate: 'QAA 2222',
              vehicleName: 'Honda City',
              pickupDate: DateTime(2026, 12, 10),
              returnDate: DateTime(2026, 12, 11),
              totalPrice: 180,
              status: 'confirmed',
              assignedRunner: 'Runner',
            ),
          );
      await tester.pump();

      final refresh = Completer<UserProfile?>();
      profiles.lookup = (_) => refresh.future;
      sessionChanges.add(_session('owner-id', 'refreshed-token'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      refresh.complete(owner);
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          2);
      expect(
        tester
            .widget<BookingCalendarScreen>(find.byType(BookingCalendarScreen))
            .bookings
            .any((booking) => booking.id == 'new-booking'),
        isTrue,
      );
      await tester.tap(find.text('Fleet'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<VehicleListDetailScreen>(
                find.byType(VehicleListDetailScreen))
            .vehicles
            .any((vehicle) => vehicle.id == '1'),
        isFalse,
      );
    });

    testWidgets('preserves an open form on refresh but not on re-login',
        (tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      final owner = _profile('owner-id', 'owner');
      final profiles = _FakeUserProfileRepository(owner, null);
      await tester.pumpWidget(
        _loginApp(
          _FakeAuthRepository(),
          sessionRepository: _FakeSessionRepository(
            _session('owner-id', 'initial-token'),
            sessionChanges.stream,
          ),
          profileRepository: profiles,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Vehicle'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'DRAFT 123');

      final refresh = Completer<UserProfile?>();
      profiles.lookup = (_) => refresh.future;
      sessionChanges.add(_session('owner-id', 'refreshed-token'));
      await tester.pump();
      refresh.complete(owner);
      await tester.pumpAndSettle();
      expect(find.text('Add New Vehicle'), findsOneWidget);
      expect(find.text('DRAFT 123'), findsOneWidget);

      final reLogin = Completer<UserProfile?>();
      profiles.lookup = (_) => reLogin.future;
      sessionChanges.add(null);
      sessionChanges.add(_session('owner-id', 'new-login-token'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Add New Vehicle'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      reLogin.complete(owner);
      await tester.pumpAndSettle();
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('DRAFT 123'), findsNothing);
    });

    testWidgets('blocks a stalled profile refresh and fails closed on timeout',
        (tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      final owner = _profile('owner-id', 'owner');
      final profiles = _FakeUserProfileRepository(owner, null);
      await tester.pumpWidget(
        _loginApp(
          _FakeAuthRepository(),
          sessionRepository: _FakeSessionRepository(
            _session('owner-id', 'initial-token'),
            sessionChanges.stream,
          ),
          profileRepository: profiles,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Vehicle'));
      await tester.pumpAndSettle();

      final refresh = Completer<UserProfile?>();
      profiles.lookup = (_) => refresh.future;
      sessionChanges.add(_session('owner-id', 'refreshed-token'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Add New Vehicle'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(find.text('Unable to verify your account.'), findsOneWidget);
      expect(find.text('Add New Vehicle'), findsNothing);

      refresh.complete(owner);
      await tester.pumpAndSettle();
      expect(find.text('Unable to verify your account.'), findsOneWidget);
      expect(find.text('Add New Vehicle'), findsNothing);
    });

    testWidgets('blocks protected access while logout is pending',
        (tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      final signOut = Completer<void>();
      final auth = _FakeAuthRepository()
        ..signOutCompletion = signOut
        ..onSignOut = () => sessionChanges.add(null);
      await tester.pumpWidget(
        _loginApp(
          auth,
          sessionRepository: _FakeSessionRepository(
            _session('owner-id', 'initial-token'),
            sessionChanges.stream,
          ),
          profile: _profile('owner-id', 'owner'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pump();
      expect(auth.signOutCalls, 1);
      expect(find.byType(MainNavigationShell), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      signOut.complete();
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.byType(MainNavigationShell), findsNothing);
    });

    testWidgets('keeps access blocked and reports a sign-out failure',
        (tester) async {
      final auth = _FakeAuthRepository()
        ..signOutError = StateError('private failure details');
      await tester.pumpWidget(
        _loginApp(
          auth,
          session: _session('owner-id', 'initial-token'),
          profile: _profile('owner-id', 'owner'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();

      expect(find.byType(MainNavigationShell), findsNothing);
      expect(
        find.text('Unable to sign out. Please contact the administrator.'),
        findsOneWidget,
      );
      expect(find.text('private failure details'), findsNothing);
      await tester.tap(find.text('Return to login'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
    });

    testWidgets('dismisses protected dialogs on logout', (tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      await tester.pumpWidget(
        _loginApp(
          _FakeAuthRepository(),
          sessionRepository: _FakeSessionRepository(
            _session('owner-id', 'initial-token'),
            sessionChanges.stream,
          ),
          profile: _profile('owner-id', 'owner'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New booking'));
      await tester.pumpAndSettle();
      expect(find.text('New Booking (FR-03)'), findsOneWidget);

      sessionChanges.add(null);
      await tester.pumpAndSettle();
      expect(find.text('New Booking (FR-03)'), findsNothing);
      expect(find.text('Sign in'), findsOneWidget);
    });

    for (final (description, invalidProfile) in <(String, UserProfile?)>[
      ('inactive', _profile('owner-id', 'owner', active: false)),
      ('invalid', _profile('owner-id', 'unknown')),
      ('missing', null),
    ]) {
      testWidgets(
          'closes protected routes when a refreshed profile is $description',
          (tester) async {
        final sessionChanges = StreamController<Session?>.broadcast();
        addTearDown(sessionChanges.close);
        final owner = _profile('owner-id', 'owner');
        final profiles = _FakeUserProfileRepository(owner, null);
        final signOut = Completer<void>();
        final auth = _FakeAuthRepository()
          ..signOutCompletion = signOut
          ..onSignOut = () => sessionChanges.add(null);
        await tester.pumpWidget(
          _loginApp(
            auth,
            sessionRepository: _FakeSessionRepository(
              _session('owner-id', 'initial-token'),
              sessionChanges.stream,
            ),
            profileRepository: profiles,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Vehicle'));
        await tester.pumpAndSettle();
        expect(find.text('Add New Vehicle'), findsOneWidget);

        final refresh = Completer<UserProfile?>();
        profiles.lookup = (_) => refresh.future;
        sessionChanges.add(_session('owner-id', 'refreshed-token'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Add New Vehicle'), findsNothing);

        refresh.complete(invalidProfile);
        await tester.pump();
        await tester.pump();
        expect(auth.signOutCalls, 1);
        expect(find.text('Add New Vehicle'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        signOut.complete();
        await tester.pumpAndSettle();
        expect(find.text('Sign in'), findsOneWidget);
      });
    }

    testWidgets('closes protected routes when profile refresh fails',
        (tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      final profiles =
          _FakeUserProfileRepository(_profile('owner-id', 'owner'), null);
      await tester.pumpWidget(
        _loginApp(
          _FakeAuthRepository(),
          sessionRepository: _FakeSessionRepository(
            _session('owner-id', 'initial-token'),
            sessionChanges.stream,
          ),
          profileRepository: profiles,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Vehicle'));
      await tester.pumpAndSettle();

      final refresh = Completer<UserProfile?>();
      profiles.lookup = (_) => refresh.future;
      sessionChanges.add(_session('owner-id', 'refreshed-token'));
      await tester.pump();
      refresh.completeError(StateError('profile unavailable'));
      await tester.pumpAndSettle();

      expect(find.text('Add New Vehicle'), findsNothing);
      expect(find.text('Unable to verify your account.'), findsOneWidget);
    });

    testWidgets('switches accounts without retaining routes or stale sign-outs',
        (tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      final profiles =
          _FakeUserProfileRepository(_profile('owner-id', 'owner'), null);
      final auth = _FakeAuthRepository();
      await tester.pumpWidget(
        _loginApp(
          auth,
          sessionRepository: _FakeSessionRepository(
            _session('owner-id', 'initial-token'),
            sessionChanges.stream,
          ),
          profileRepository: profiles,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Vehicle'));
      await tester.pumpAndSettle();

      final oldRefresh = Completer<UserProfile?>();
      final newProfile = Completer<UserProfile?>();
      profiles.lookup = (userId) =>
          userId == 'owner-id' ? oldRefresh.future : newProfile.future;
      sessionChanges.add(_session('owner-id', 'refreshed-token'));
      await tester.pump();
      sessionChanges.add(_session('runner-id', 'runner-token'));
      await tester.pump();
      expect(find.text('Add New Vehicle'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      oldRefresh.complete(_profile('owner-id', 'owner', active: false));
      await tester.pump();
      expect(auth.signOutCalls, 0);

      newProfile.complete(_profile('runner-id', 'runner'));
      await tester.pumpAndSettle();
      expect(find.text('Runner Operations'), findsOneWidget);
      expect(find.text('Add Vehicle'), findsNothing);
    });

    for (final (userId, role, heading) in [
      ('runner-id', 'runner', 'Runner Operations'),
      ('owner-id', 'owner', 'Dashboard'),
    ]) {
      for (final fails in [false, true]) {
        testWidgets(
            'ignores stale sign-out ${fails ? 'errors' : 'notifications'} '
            'after a new $role session', (tester) async {
          final sessionChanges = StreamController<Session?>.broadcast();
          addTearDown(sessionChanges.close);
          final sessions = _FakeSessionRepository(
            _session('owner-id', 'initial-token'),
            sessionChanges.stream,
          )..followEvents = false;
          final profiles =
              _FakeUserProfileRepository(_profile('owner-id', 'owner'), null);
          final signOut = Completer<void>();
          final auth = _FakeAuthRepository()
            ..signOutCompletion = signOut
            ..onSignOut = () => sessionChanges.add(null);
          await tester.pumpWidget(
            _loginApp(auth,
                sessionRepository: sessions, profileRepository: profiles),
          );
          await tester.pumpAndSettle();

          final ownerRefresh = Completer<UserProfile?>();
          var switched = false;
          profiles.lookup = (id) => !switched
              ? ownerRefresh.future
              : Future.value(_profile(id, role));
          sessions.currentSession = _session('owner-id', 'refreshed-token');
          sessionChanges.add(sessions.currentSession);
          await tester.pump();
          ownerRefresh.complete(_profile('owner-id', 'owner', active: false));
          await tester.pump();
          await tester.pump();
          expect(auth.signOutCalls, 1);
          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          switched = true;
          sessions.currentSession = _session(userId, 'new-session-token');
          sessionChanges.add(sessions.currentSession);
          await tester.pumpAndSettle();
          expect(find.text(heading), findsOneWidget);

          if (fails) {
            signOut.completeError(StateError('stale sign-out failure'));
          } else {
            signOut.complete();
          }
          await tester.pumpAndSettle();
          expect(find.text(heading), findsOneWidget);
          expect(find.text('Sign in'), findsNothing);
        });
      }
    }

    testWidgets('a stale login profile cannot sign out a newer account',
        (tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      final sessions = _FakeSessionRepository(null, sessionChanges.stream);
      final oldProfile = Completer<UserProfile?>();
      final profiles = _FakeUserProfileRepository(null, null)
        ..lookup = (userId) => userId == 'owner-id'
            ? oldProfile.future
            : Future.value(_profile('runner-id', 'runner'));
      final oldSession = _session('owner-id', 'owner-token');
      final auth = _FakeAuthRepository()
        ..signInResult = () async {
          sessions.currentSession = oldSession;
          sessionChanges.add(oldSession);
          return AuthResponse(session: oldSession, user: oldSession.user);
        };
      await tester.pumpWidget(
        _loginApp(auth,
            sessionRepository: sessions, profileRepository: profiles),
      );
      await tester.enterText(find.byType(TextField).first, 'user@example.com');
      await tester.enterText(find.byType(TextField).last, 'password');
      await tester.tap(find.text('Sign in'));
      await tester.pump();
      await tester.pump();

      sessionChanges.add(_session('runner-id', 'runner-token'));
      await tester.pumpAndSettle();
      expect(find.text('Runner Operations'), findsOneWidget);

      oldProfile.complete(_profile('owner-id', 'owner', active: false));
      await tester.pumpAndSettle();
      expect(auth.signOutCalls, 0);
      expect(find.text('Runner Operations'), findsOneWidget);
    });

    testWidgets('closes owner routes when a refreshed role changes to runner',
        (tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      final profiles =
          _FakeUserProfileRepository(_profile('user-id', 'owner'), null);
      await tester.pumpWidget(
        _loginApp(
          _FakeAuthRepository(),
          sessionRepository: _FakeSessionRepository(
            _session('user-id', 'initial-token'),
            sessionChanges.stream,
          ),
          profileRepository: profiles,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Vehicle'));
      await tester.pumpAndSettle();

      profiles.lookup = (_) async => _profile('user-id', 'runner');
      sessionChanges.add(_session('user-id', 'refreshed-token'));
      await tester.pumpAndSettle();

      expect(find.text('Add New Vehicle'), findsNothing);
      expect(find.text('Runner Operations'), findsOneWidget);
      expect(find.text('Add Vehicle'), findsNothing);
    });

    testWidgets('signs out users with an invalid profile role',
        (WidgetTester tester) async {
      final authRepository = _FakeAuthRepository();
      final session = Session(
        accessToken: 'test-access-token',
        tokenType: 'bearer',
        user: const User(
          id: 'user-id',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-12-23T00:00:00Z',
        ),
      );
      const profile = UserProfile(
        id: 'user-id',
        fullName: 'User',
        email: 'user@example.com',
        role: 'unknown',
        isActive: true,
      );

      await tester.pumpWidget(
        _loginApp(
          authRepository,
          session: session,
          profile: profile,
        ),
      );
      await tester.pumpAndSettle();

      expect(authRepository.signOutCalls, 1);
      expect(find.text('Sign in'), findsOneWidget);
    });

    testWidgets('returns to login after the dashboard signs out',
        (WidgetTester tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      final session = Session(
        accessToken: 'test-access-token',
        tokenType: 'bearer',
        user: const User(
          id: 'user-id',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-12-23T00:00:00Z',
        ),
      );
      final authRepository = _FakeAuthRepository()
        ..onSignOut = () => sessionChanges.add(null);
      const profile = UserProfile(
        id: 'user-id',
        fullName: 'Owner',
        email: 'owner@example.com',
        role: 'owner',
        isActive: true,
      );

      await tester.pumpWidget(
        _loginApp(
          authRepository,
          session: session,
          profile: profile,
          sessionRepository: _FakeSessionRepository(
            session,
            sessionChanges.stream,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Monthly Revenue (Owner View)'), findsOneWidget);
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();

      expect(authRepository.signOutCalls, 1);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Monthly Revenue (Owner View)'), findsNothing);
    });
  });

  group('Main navigation shell', () {
    testWidgets('owner sees owner-only dashboard controls',
        (WidgetTester tester) async {
      await tester.pumpWidget(_navigationApp(UserRole.owner));

      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Monthly Revenue (Owner View)'), findsOneWidget);
      expect(find.text('Add Vehicle'), findsOneWidget);
      expect(find.byType(ActionChip), findsNothing);
      expect(find.byTooltip('Sign out'), findsOneWidget);
    });

    testWidgets('shows an error when sign out fails',
        (WidgetTester tester) async {
      final authRepository = _FakeAuthRepository()
        ..signOutError = Exception('private failure details');
      await tester.pumpWidget(
        _navigationApp(UserRole.owner, authRepository: authRepository),
      );

      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();

      expect(
        find.text('Unable to sign out. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('private failure details'), findsNothing);
    });

    testWidgets('runner does not see owner-only dashboard controls',
        (WidgetTester tester) async {
      await tester.pumpWidget(_navigationApp(UserRole.runner));

      expect(find.text('Runner Operations'), findsOneWidget);
      expect(find.text('Monthly Revenue (Owner View)'), findsNothing);
      expect(find.text('Add Vehicle'), findsNothing);
    });

    testWidgets('navigates between Home, Fleet, and Booking Calendar tabs',
        (WidgetTester tester) async {
      await tester.pumpWidget(_navigationApp(UserRole.owner));

      await tester.tap(find.text('Fleet'));
      await tester.pumpAndSettle();
      expect(find.text('QAA 1111'), findsOneWidget);

      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      expect(find.text('Bookings'), findsOneWidget);
      expect(find.text('New booking'), findsOneWidget);
    });
  });
}
