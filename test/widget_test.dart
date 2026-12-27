import 'dart:async';
import 'dart:typed_data';

import 'package:carrent_smart_system/main.dart';
import 'package:carrent_smart_system/models/user_profile.dart';
import 'package:carrent_smart_system/repositories/auth_repository.dart';
import 'package:carrent_smart_system/repositories/booking_repository.dart';
import 'package:carrent_smart_system/repositories/customer_repository.dart';
import 'package:carrent_smart_system/repositories/session_repository.dart';
import 'package:carrent_smart_system/repositories/user_profile_repository.dart';
import 'package:carrent_smart_system/repositories/vehicle_repository.dart';
import 'package:carrent_smart_system/services/gemini_ocr_service.dart';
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
  int calls = 0;

  @override
  Future<UserProfile?> getById(String userId) async {
    calls++;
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

class _FakeVehicleRepository implements VehicleRepository {
  _FakeVehicleRepository()
      : vehicles = [
          Vehicle(
            id: '1',
            plateNumber: 'QAA 1111',
            brand: 'Perodua',
            model: 'Myvi 1.5 AV',
            year: 2023,
            color: 'Granite Grey',
            dailyRate: 120,
            currentMileage: 31420,
            status: 'available',
          ),
          Vehicle(
            id: '2',
            plateNumber: 'QAA 2222',
            brand: 'Honda',
            model: 'City RS',
            year: 2022,
            color: 'Platinum White',
            dailyRate: 180,
            currentMileage: 48905,
            status: 'rented',
          ),
        ];

  final List<Vehicle> vehicles;
  UserRole? requestedRole;
  Object? loadError;

  @override
  Future<List<Vehicle>> listForRole(UserRole role) async {
    requestedRole = role;
    if (loadError != null) throw loadError!;
    if (role == UserRole.runner) {
      return vehicles
          .map((vehicle) => Vehicle(
                id: vehicle.id,
                plateNumber: vehicle.plateNumber,
                brand: vehicle.brand,
                model: vehicle.model,
                year: vehicle.year,
                color: vehicle.color,
                currentMileage: vehicle.currentMileage,
                status: vehicle.status,
              ))
          .toList();
    }
    return List.of(vehicles);
  }

  @override
  Future<Vehicle> saveOwnerVehicle(Vehicle vehicle) async {
    final saved = Vehicle(
      id: vehicle.id ?? 'created-${vehicles.length}',
      plateNumber: vehicle.plateNumber,
      brand: vehicle.brand,
      model: vehicle.model,
      year: vehicle.year,
      color: vehicle.color,
      dailyRate: vehicle.dailyRate,
      currentMileage: vehicle.currentMileage,
      status: vehicle.status,
    );
    final index = vehicles.indexWhere((item) => item.id == saved.id);
    if (index < 0) {
      vehicles.insert(0, saved);
    } else {
      vehicles[index] = saved;
    }
    return saved;
  }

  @override
  Future<void> retireOwnerVehicle(String id) async {
    final index = vehicles.indexWhere((item) => item.id == id);
    if (index >= 0) {
      final vehicle = vehicles[index];
      vehicles[index] = Vehicle(
        id: vehicle.id,
        plateNumber: vehicle.plateNumber,
        brand: vehicle.brand,
        model: vehicle.model,
        year: vehicle.year,
        color: vehicle.color,
        dailyRate: vehicle.dailyRate,
        currentMileage: vehicle.currentMileage,
        status: 'retired',
      );
    }
  }
}

class _FakeBookingRepository implements BookingRepository {
  final List<BookingItem> bookings = [];
  final List<BookingCustomer> customers = const [
    BookingCustomer(id: 'customer-1', fullName: 'Test Customer'),
  ];
  final List<BookingRunner> runners = const [
    BookingRunner(id: 'runner-1', fullName: 'Test Runner'),
  ];

  @override
  Future<List<BookingItem>> listForRole(UserRole role) async =>
      role == UserRole.runner
          ? bookings
              .map((booking) => BookingItem(
                    id: booking.id,
                    vehicleId: booking.vehicleId,
                    customerName: booking.customerName,
                    vehiclePlate: booking.vehiclePlate,
                    vehicleName: booking.vehicleName,
                    pickupDate: booking.pickupDate,
                    returnDate: booking.returnDate,
                    totalPrice: null,
                    depositAmount: null,
                    status: booking.status,
                    assignedRunner: '',
                  ))
              .toList()
          : List.of(bookings);

  @override
  Future<List<BookingCustomer>> listCustomers() async => customers;

  @override
  Future<List<BookingRunner>> listActiveRunners() async => runners;

  @override
  Future<BookingItem> saveOwnerBooking(
    BookingDraft draft, {
    String? bookingId,
  }) async {
    final booking = BookingItem(
      id: bookingId ?? 'new-booking',
      customerId: draft.customerId,
      vehicleId: draft.vehicleId,
      assignedRunnerId: draft.runnerId,
      customerName: 'Test Customer',
      vehiclePlate: 'QAA 2222',
      vehicleName: 'Honda City',
      pickupDate: draft.pickupDate,
      returnDate: draft.returnDate,
      totalPrice: 180,
      depositAmount: draft.depositAmount,
      status: 'confirmed',
      assignedRunner: 'Test Runner',
    );
    final index = bookings.indexWhere((item) => item.id == booking.id);
    if (index < 0) {
      bookings.insert(0, booking);
    } else {
      bookings[index] = booking;
    }
    return booking;
  }

  @override
  Future<void> cancelOwnerBooking(String bookingId) async {
    bookings.removeWhere((booking) => booking.id == bookingId);
  }
}

class _FakeCustomerRepository implements CustomerRepository {
  final List<CustomerDraft> saved = [];

  @override
  Future<BookingCustomer> saveConfirmed(CustomerDraft draft) async {
    saved.add(draft);
    return BookingCustomer(
        id: 'customer-${saved.length}', fullName: draft.fullName);
  }
}

class _FakeDocumentScanService implements CustomerDocumentScanService {
  @override
  Future<OcrScanResult> scanCustomerId({
    required Uint8List imageBytes,
    required bool pdpaConsentConfirmed,
  }) async =>
      const OcrScanResult(
        success: false,
        fallbackToManual: true,
        entryMethod: 'manual_fallback',
        message: 'Enter details manually.',
        durationMs: 1,
      );
}

Widget _loginApp(
  _FakeAuthRepository authRepository, {
  Session? session,
  UserProfile? profile,
  Object? profileError,
  _FakeSessionRepository? sessionRepository,
  _FakeUserProfileRepository? profileRepository,
  _FakeBookingRepository? bookingRepository,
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
      Provider<VehicleRepository>(create: (_) => _FakeVehicleRepository()),
      Provider<BookingRepository>(
        create: (_) => bookingRepository ?? _FakeBookingRepository(),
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
  _FakeVehicleRepository? vehicleRepository,
  _FakeBookingRepository? bookingRepository,
  _FakeCustomerRepository? customerRepository,
}) {
  return Provider<AuthRepository>.value(
    value: authRepository ?? _FakeAuthRepository(),
    child: Provider<VehicleRepository>(
      create: (_) => vehicleRepository ?? _FakeVehicleRepository(),
      child: Provider<BookingRepository>(
        create: (_) => bookingRepository ?? _FakeBookingRepository(),
        child: Provider<CustomerRepository>(
          create: (_) => customerRepository ?? _FakeCustomerRepository(),
          child: Provider<CustomerDocumentScanService>(
            create: (_) => _FakeDocumentScanService(),
            child: MaterialApp(
              home: MainNavigationShell(initialRole: role),
            ),
          ),
        ),
      ),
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

    testWidgets('shows inactive account feedback after one profile check',
        (tester) async {
      final sessionChanges = StreamController<Session?>.broadcast();
      addTearDown(sessionChanges.close);
      final sessions = _FakeSessionRepository(null, sessionChanges.stream);
      final profiles = _FakeUserProfileRepository(
        _profile('owner-id', 'owner', active: false),
        null,
      );
      final auth = _FakeAuthRepository()
        ..signInResult = () async {
          final session = _session('owner-id', 'inactive-token');
          sessions.currentSession = session;
          sessionChanges.add(session);
          return AuthResponse(session: session, user: session.user);
        };

      await tester.pumpWidget(
        _loginApp(
          auth,
          sessionRepository: sessions,
          profileRepository: profiles,
        ),
      );
      await tester.enterText(find.byType(TextField).first, 'user@example.com');
      await tester.enterText(find.byType(TextField).last, 'password');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      expect(profiles.calls, 1);
      expect(auth.signOutCalls, 1);
      expect(
        find.text(
          'Account profile is missing, inactive, or invalid. Contact the owner.',
        ),
        findsOneWidget,
      );
    });
  });

  group('Auth gate', () {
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
      final bookings = _FakeBookingRepository();
      await tester.pumpWidget(
        _loginApp(
          _FakeAuthRepository(),
          sessionRepository: _FakeSessionRepository(
            _session('owner-id', 'initial-token'),
            sessionChanges.stream,
          ),
          profileRepository: profiles,
          bookingRepository: bookings,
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
      final saveBooking = tester
          .widget<BookingCalendarScreen>(find.byType(BookingCalendarScreen))
          .onSaveBooking;
      await saveBooking(
        BookingDraft(
          customerId: 'customer-1',
          vehicleId: '2',
          pickupDate: DateTime(2026, 12, 10),
          returnDate: DateTime(2026, 12, 11),
          depositAmount: 200,
          runnerId: 'runner-1',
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
        bookings.bookings.any((booking) => booking.id == 'new-booking'),
        isTrue,
      );
      await tester.tap(find.text('Fleet'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<VehicleListDetailScreen>(
                find.byType(VehicleListDetailScreen))
            .vehicles
            .any((vehicle) => vehicle.id == '1' && vehicle.status == 'retired'),
        isTrue,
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
      expect(find.text('New booking'), findsNWidgets(2));

      sessionChanges.add(null);
      await tester.pumpAndSettle();
      expect(find.text('New booking'), findsNothing);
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
      await tester.pumpAndSettle();

      expect(find.text('Runner Operations'), findsOneWidget);
      expect(find.text('Monthly Revenue (Owner View)'), findsNothing);
      expect(find.text('Add Vehicle'), findsNothing);

      await tester.tap(find.text('Fleet'));
      await tester.pumpAndSettle();
      expect(find.text('QAA 1111'), findsOneWidget);
      expect(find.textContaining('RM 120'), findsNothing);
      expect(find.text('Retire'), findsNothing);
      expect(find.text('Add car'), findsNothing);
    });

    testWidgets('fleet load failures show a safe message and allow retry',
        (WidgetTester tester) async {
      final vehicles = _FakeVehicleRepository()
        ..loadError =
            const VehicleRepositoryException('Temporary fleet failure');
      await tester.pumpWidget(
        _navigationApp(UserRole.owner, vehicleRepository: vehicles),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fleet'));
      await tester.pumpAndSettle();

      expect(find.text('Temporary fleet failure'), findsOneWidget);
      vehicles.loadError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('QAA 1111'), findsOneWidget);
    });

    testWidgets('navigates between Home, Fleet, and Booking Calendar tabs',
        (WidgetTester tester) async {
      await tester.pumpWidget(_navigationApp(UserRole.owner));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Fleet'));
      await tester.pumpAndSettle();
      expect(find.text('QAA 1111'), findsOneWidget);

      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      expect(find.text('Bookings'), findsOneWidget);
      expect(find.text('New booking'), findsOneWidget);
    });

    testWidgets('Owner booking form saves a booking through its repository',
        (WidgetTester tester) async {
      final bookings = _FakeBookingRepository();
      await tester.pumpWidget(
        _navigationApp(UserRole.owner, bookingRepository: bookings),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New booking'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Rental days: 3'), findsOneWidget);
      expect(find.textContaining('Rental total: RM 360.00'), findsOneWidget);
      await tester.tap(find.text('Save booking'));
      await tester.pumpAndSettle();

      expect(bookings.bookings, hasLength(1));
      expect(bookings.bookings.single.depositAmount, 0);
    });

    testWidgets('Runner schedule hides Owner prices and write controls',
        (WidgetTester tester) async {
      final bookings = _FakeBookingRepository()
        ..bookings.add(
          BookingItem(
            id: 'assigned-booking',
            vehicleId: '1',
            customerName: 'Schedule Customer',
            vehiclePlate: 'QAA 1111',
            vehicleName: 'Perodua Myvi',
            pickupDate: DateTime(2020),
            returnDate: DateTime(2090),
            totalPrice: 500,
            depositAmount: 200,
            status: 'confirmed',
            assignedRunner: 'Test Runner',
          ),
        );
      await tester.pumpWidget(
        _navigationApp(UserRole.runner, bookingRepository: bookings),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();

      expect(find.text('Assigned Schedule'), findsOneWidget);
      final runnerBookings = tester
          .widget<BookingCalendarScreen>(find.byType(BookingCalendarScreen))
          .bookings;
      expect(runnerBookings, hasLength(1));
      expect(runnerBookings.single.totalPrice, isNull);
      expect(runnerBookings.single.depositAmount, isNull);
      expect(find.textContaining('RM 500'), findsNothing);
      expect(find.text('New booking'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Cancel'), findsNothing);
    });

    testWidgets('Owner can open customer documents; Runner cannot',
        (WidgetTester tester) async {
      await tester.pumpWidget(_navigationApp(UserRole.owner));
      await tester.pumpAndSettle();
      expect(find.text('Scan'), findsOneWidget);
      await tester.tap(find.text('Scan'));
      await tester.pumpAndSettle();
      expect(find.text('Customer documents'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(_navigationApp(UserRole.runner));
      await tester.pumpAndSettle();
      expect(find.text('Scan'), findsNothing);
      expect(find.text('Handover'), findsOneWidget);
    });

    testWidgets('Owner must confirm consent and reviewed data to save customer',
        (WidgetTester tester) async {
      final customers = _FakeCustomerRepository();
      await tester.pumpWidget(
        _navigationApp(UserRole.owner, customerRepository: customers),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan'));
      await tester.pumpAndSettle();

      final saveButton = find.text('Review and save customer');
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(customers.saved, isEmpty);
      expect(
        find.text('Confirm customer consent before saving their details.'),
        findsOneWidget,
      );

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Test Customer');
      await tester.enterText(fields.at(1), '900101-13-1234');
      await tester.enterText(fields.at(2), '900101-13-1234');
      await tester.enterText(fields.at(3), '2030-01-01');
      await tester.enterText(fields.at(4), '+60123450000');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      final consent = find.byType(Checkbox).at(0);
      await tester.ensureVisible(consent);
      await tester.tap(consent);
      final reviewed = find.byType(Checkbox).at(1);
      await tester.ensureVisible(reviewed);
      await tester.tap(reviewed);
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(customers.saved, hasLength(1));
      expect(customers.saved.single.fullName, 'Test Customer');
      expect(customers.saved.single.entryMethod, 'manual_fallback');
      expect(customers.saved.single.ocrVerified, isFalse);
    });
  });
}
