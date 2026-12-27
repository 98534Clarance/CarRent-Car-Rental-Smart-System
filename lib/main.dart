import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'models/user_profile.dart';
import 'repositories/session_repository.dart';
import 'services/app_startup.dart';
import 'services/safe_error_diagnostic.dart';
import 'theme/app_theme.dart';
import 'screens/login_screen.dart';
import 'screens/home_dashboard_screen.dart';
import 'screens/vehicle_list_detail_screen.dart';
import 'screens/add_edit_vehicle_screen.dart';
import 'screens/create_runner_screen.dart';
import 'screens/booking_calendar_screen.dart';
import 'screens/scan_customer_screen.dart';
import 'screens/handover_log_screen.dart';
import 'repositories/auth_repository.dart';
import 'repositories/create_runner_repository.dart';
import 'repositories/user_profile_repository.dart';
import 'repositories/vehicle_repository.dart';
import 'repositories/booking_repository.dart';
import 'repositories/customer_repository.dart';
import 'repositories/handover_repository.dart';
import 'services/gemini_ocr_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ChangeNotifierProvider(
      create: (_) => AppStartup()..start(),
      child: const AppStartupGate(),
    ),
  );
}

class AppStartupGate extends StatelessWidget {
  const AppStartupGate({super.key});

  @override
  Widget build(BuildContext context) {
    final startup = context.watch<AppStartup>();
    final client = startup.client;
    if (client != null) {
      return MultiProvider(
        providers: [
          Provider<SupabaseClient>.value(value: client),
          Provider<SessionRepository>(
            create: (context) =>
                SupabaseSessionRepository(context.read<SupabaseClient>().auth),
          ),
          Provider<AuthRepository>(
            create: (context) =>
                SupabaseAuthRepository(context.read<SupabaseClient>().auth),
          ),
          Provider<UserProfileRepository>(
            create: (context) =>
                SupabaseUserProfileRepository(context.read<SupabaseClient>()),
          ),
          Provider<CreateRunnerRepository>(
            create: (context) =>
                CreateRunnerRepository(context.read<SupabaseClient>()),
          ),
          Provider<VehicleRepository>(
            create: (context) =>
                SupabaseVehicleRepository(context.read<SupabaseClient>()),
          ),
          Provider<BookingRepository>(
            create: (context) =>
                SupabaseBookingRepository(context.read<SupabaseClient>()),
          ),
          Provider<HandoverRepository>(
            create: (context) =>
                SupabaseHandoverRepository(context.read<SupabaseClient>()),
          ),
          Provider<CustomerRepository>(
            create: (context) =>
                SupabaseCustomerRepository(context.read<SupabaseClient>()),
          ),
          Provider<CustomerDocumentScanService>(
            create: (context) =>
                GeminiOcrService(context.read<SupabaseClient>()),
          ),
        ],
        child: const CarRentApp(),
      );
    }

    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: startup.errorMessage == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child:
                      Text(startup.errorMessage!, textAlign: TextAlign.center),
                ),
        ),
      ),
    );
  }
}

class CarRentApp extends StatelessWidget {
  const CarRentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const AuthGate();
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  static const _profileTimeout = Duration(seconds: 20);

  StreamSubscription<Session?>? _subscription;

  Session? _session;
  Future<UserProfile?>? _profileFuture;
  bool _initialized = false;
  bool _profileInvalid = false;
  bool _signingOut = false;
  bool _signOutFailed = false;
  String? _loginMessage;
  int _sessionGeneration = 0;
  int _profileRequest = 0;
  int _signOutRequest = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (_initialized) return;
    _initialized = true;

    final sessionRepository = context.read<SessionRepository>();

    _updateSession(sessionRepository.currentSession);

    _subscription = sessionRepository.sessionChanges.listen(
      (session) {
        final current = sessionRepository.currentSession;
        if (session?.accessToken != current?.accessToken) return;
        _updateSession(current);
      },
    );
  }

  void _updateSession(Session? session) {
    if (!mounted && _initialized) return;

    final userChanged = _session?.user.id != session?.user.id;
    final replacesInvalidSession = session != null &&
        _profileInvalid &&
        _session?.accessToken != session.accessToken;
    if (!userChanged &&
        session != null &&
        _profileInvalid &&
        !replacesInvalidSession) {
      return;
    }

    setState(() {
      if (userChanged || replacesInvalidSession) {
        _sessionGeneration++;
        _profileInvalid = false;
        if (session != null) {
          _loginMessage = null;
          _signOutRequest++;
          _signingOut = false;
          _signOutFailed = false;
        }
      }
      final request = ++_profileRequest;
      _session = session;
      _profileFuture =
          session == null ? null : _loadProfile(session.user.id, request);
      // FutureBuilder displays errors, but it may subscribe after the next frame.
      _profileFuture?.ignore();
    });
  }

  Future<UserProfile?> _loadProfile(String userId, int request) async {
    final userProfileRepository = context.read<UserProfileRepository>();
    final authRepository = context.read<AuthRepository>();
    final UserProfile? profile;
    try {
      profile =
          await userProfileRepository.getById(userId).timeout(_profileTimeout);
    } catch (error) {
      // Temporary diagnostic; exception messages may contain sensitive data.
      if (kDebugMode) debugPrint(safeProfileVerificationDiagnostic(error));
      rethrow;
    }

    if (!mounted ||
        request != _profileRequest ||
        _session?.accessToken !=
            context.read<SessionRepository>().currentSession?.accessToken) {
      return null;
    }

    final validRole = profile?.role == 'owner' || profile?.role == 'runner';

    if (profile == null || !profile.isActive || !validRole) {
      setState(() {
        _profileInvalid = true;
        _loginMessage =
            'Account profile is missing, inactive, or invalid. Contact the owner.';
      });
      await _signOut(authRepository);
      return null;
    }

    return profile;
  }

  Future<void> _signOut(AuthRepository authRepository) async {
    final current = context.read<SessionRepository>().currentSession;
    if (current?.accessToken != _session?.accessToken) {
      _updateSession(current);
      return;
    }

    final request = ++_signOutRequest;
    setState(() {
      _signingOut = true;
      _signOutFailed = false;
      _profileInvalid = true;
      _profileRequest++;
    });

    try {
      await authRepository.signOut();
      if (!mounted || request != _signOutRequest) return;
      final latest = context.read<SessionRepository>().currentSession;
      if (latest != null) {
        _updateSession(latest);
        if (request != _signOutRequest) return;
        throw StateError('Sign-out did not clear the session.');
      }
      if (_session != null) _updateSession(null);
      setState(() => _signingOut = false);
    } catch (error) {
      if (!mounted || request != _signOutRequest) return;
      if (kDebugMode) {
        debugPrint('SIGN-OUT ERROR: ${error.runtimeType}');
      }
      final latest = context.read<SessionRepository>().currentSession;
      if (latest != null && latest.accessToken != current?.accessToken) {
        _updateSession(latest);
        return;
      }
      if (latest == null && _session != null) _updateSession(null);
      setState(() {
        _signingOut = false;
        _signOutFailed = true;
      });
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Widget _buildApp(Widget home, String accessState, {bool verifying = false}) {
    return MaterialApp(
      // Discard protected routes when the identity or verified role changes.
      key: ValueKey((_sessionGeneration, accessState)),
      title: 'CarRent — Black Mamba Enterprise',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: AppColors.bgSurface,
        primaryColor: AppColors.primary,
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary),
        useMaterial3: true,
      ),
      builder: (context, child) => Stack(
        children: [
          Offstage(
            offstage: verifying,
            child: ExcludeFocus(excluding: verifying, child: child!),
          ),
          if (verifying)
            const ColoredBox(
              color: AppColors.bgSurface,
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
      home: home,
    );
  }

  Widget _loginScreen() {
    return Provider<AuthRepository>(
      create: (_) => _LoginAuthRepository(
        context.read<AuthRepository>(),
        context.read<SessionRepository>(),
      ),
      child: LoginScreen(initialMessage: _loginMessage),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_signingOut) {
      return _buildApp(
        const Scaffold(body: Center(child: CircularProgressIndicator())),
        'signing-out',
      );
    }
    if (_signOutFailed) {
      return _buildApp(
        Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                    'Unable to sign out. Please contact the administrator.'),
                ElevatedButton(
                  onPressed: _session == null
                      ? () => setState(() => _signOutFailed = false)
                      : () => _signOut(context.read<AuthRepository>()),
                  child: Text(_session == null ? 'Return to login' : 'Retry'),
                ),
              ],
            ),
          ),
        ),
        'sign-out-error',
      );
    }
    if (_session == null) {
      return _buildApp(_loginScreen(), 'login');
    }

    return FutureBuilder<UserProfile?>(
      key: ValueKey(_sessionGeneration),
      future: _profileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done &&
            (snapshot.data == null || _profileInvalid)) {
          return _buildApp(
            const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            ),
            'loading',
          );
        }

        if (snapshot.hasError) {
          return _buildApp(
            Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Unable to verify your account.'),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: () async {
                        await _signOut(context.read<AuthRepository>());
                      },
                      child: const Text('Return to login'),
                    ),
                  ],
                ),
              ),
            ),
            'error',
          );
        }

        final profile = snapshot.data;

        if (profile == null) {
          return _buildApp(_loginScreen(), 'login');
        }

        final role = profile.role == 'owner' ? UserRole.owner : UserRole.runner;

        return _buildApp(
          MainNavigationShell(
            initialRole: role,
            onLogout: () => _signOut(context.read<AuthRepository>()),
          ),
          profile.role,
          verifying: snapshot.connectionState != ConnectionState.done,
        );
      },
    );
  }
}

class _LoginAuthRepository implements AuthRepository {
  _LoginAuthRepository(this._delegate, this._sessions);

  final AuthRepository _delegate;
  final SessionRepository _sessions;
  Session? _loginSession;

  @override
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    final response = await _delegate.signIn(email: email, password: password);
    _loginSession = response.session;
    return response;
  }

  @override
  Future<void> signOut() {
    if (_loginSession == null ||
        _loginSession!.accessToken != _sessions.currentSession?.accessToken) {
      throw StateError('The login session has changed.');
    }
    return _delegate.signOut();
  }
}

class MainNavigationShell extends StatefulWidget {
  final UserRole initialRole;
  final Future<void> Function()? onLogout;
  const MainNavigationShell(
      {super.key, required this.initialRole, this.onLogout});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  int _tabIndex = 0;
  late final UserRole _role;

  List<Vehicle> _vehicles = const [];
  bool _vehiclesLoading = true;
  String? _vehiclesError;
  List<BookingItem> _bookings = const [];
  List<BookingCustomer> _customers = const [];
  List<BookingRunner> _runners = const [];
  bool _bookingsLoading = true;
  String? _bookingsError;

  @override
  void initState() {
    super.initState();
    _role = widget.initialRole;
    _loadVehicles();
    _loadBookings();
  }

  Future<void> _loadBookings() async {
    final repository = context.read<BookingRepository>();
    try {
      final bookings = await repository.listForRole(_role);
      final customers = _role == UserRole.owner
          ? await repository.listCustomers()
          : const <BookingCustomer>[];
      final runners = _role == UserRole.owner
          ? await repository.listActiveRunners()
          : const <BookingRunner>[];
      if (!mounted) return;
      setState(() {
        _bookings = bookings;
        _customers = customers;
        _runners = runners;
        _bookingsLoading = false;
        _bookingsError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _bookingsLoading = false;
        _bookingsError = error is BookingRepositoryException
            ? error.message
            : 'Could not load the booking schedule. Try again.';
      });
    }
  }

  Future<BookingItem> _saveBooking(
    BookingDraft draft, {
    String? bookingId,
  }) async {
    final saved = await context
        .read<BookingRepository>()
        .saveOwnerBooking(draft, bookingId: bookingId);
    if (mounted) {
      setState(() {
        final index = _bookings.indexWhere((booking) => booking.id == saved.id);
        if (index < 0) {
          _bookings.insert(0, saved);
        } else {
          _bookings[index] = saved;
        }
      });
    }
    return saved;
  }

  Future<void> _cancelBooking(String bookingId) async {
    await context.read<BookingRepository>().cancelOwnerBooking(bookingId);
    if (!mounted) return;
    setState(() => _bookings.removeWhere((booking) => booking.id == bookingId));
  }

  Future<void> _loadVehicles() async {
    try {
      final vehicles =
          await context.read<VehicleRepository>().listForRole(_role);
      if (!mounted) return;
      setState(() {
        _vehicles = vehicles;
        _vehiclesLoading = false;
        _vehiclesError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _vehiclesLoading = false;
        _vehiclesError = error is VehicleRepositoryException
            ? error.message
            : 'Could not load vehicles. Try again.';
      });
    }
  }

  Future<void> _logout() async {
    final authRepository = context.read<AuthRepository>();

    try {
      await (widget.onLogout?.call() ?? authRepository.signOut());
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to sign out. Please try again.'),
        ),
      );
    }
  }

  Future<void> _openAddOrEditVehicle([Vehicle? existing]) async {
    final vehicleRepository = context.read<VehicleRepository>();
    final result = await Navigator.push<Vehicle>(
      context,
      MaterialPageRoute(
        builder: (_) => AddEditVehicleScreen(existingVehicle: existing),
      ),
    );
    if (result == null) return;
    try {
      final saved = await vehicleRepository.saveOwnerVehicle(result);
      if (!mounted) return;
      setState(() {
        final idx = _vehicles.indexWhere((vehicle) => vehicle.id == saved.id);
        if (idx >= 0) {
          _vehicles[idx] = saved;
        } else {
          _vehicles.insert(0, saved);
        }
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error is VehicleRepositoryException
              ? error.message
              : 'Could not save this vehicle. Try again.'),
        ),
      );
    }
  }

  Future<void> _retireVehicle(String id) async {
    try {
      await context.read<VehicleRepository>().retireOwnerVehicle(id);
      if (!mounted) return;
      await _loadVehicles();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error is VehicleRepositoryException
              ? error.message
              : 'Could not retire this vehicle. Try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeDashboardScreen(
        role: _role,
        vehicles: _vehicles,
        bookings: _bookings,
        onLogout: _logout,
        onNavigateTab: (idx) => setState(() => _tabIndex = idx),
        onOpenAddVehicle: () => _openAddOrEditVehicle(),
        onOpenCreateRunner: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const CreateRunnerScreen()),
        ),
      ),
      VehicleListDetailScreen(
        role: _role,
        vehicles: _vehicles,
        onAddVehicle: () => _openAddOrEditVehicle(),
        onEditVehicle: (v) => _openAddOrEditVehicle(v),
        onDeleteVehicle: _retireVehicle,
      ),
      _role == UserRole.owner
          ? _bookingsLoading || _vehiclesLoading
              ? const Center(child: CircularProgressIndicator())
              : _bookingsError != null || _vehiclesError != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _bookingsError ?? _vehiclesError!,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: () {
                              setState(() {
                                _bookingsLoading = true;
                                _vehiclesLoading = true;
                              });
                              _loadBookings();
                              _loadVehicles();
                            },
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    )
                  : _vehicles.isEmpty
                      ? const Center(
                          child:
                              Text('Add a vehicle before creating bookings.'),
                        )
                      : BookingCalendarScreen(
                          role: _role,
                          bookings: _bookings,
                          vehicles: _vehicles,
                          customers: _customers,
                          runners: _runners,
                          onSaveBooking: _saveBooking,
                          onCancelBooking: _cancelBooking,
                        )
          : _bookingsLoading
              ? const Center(child: CircularProgressIndicator())
              : _bookingsError != null
                  ? Center(
                      child: Text(_bookingsError!, textAlign: TextAlign.center),
                    )
                  : BookingCalendarScreen(
                      role: _role,
                      bookings: _bookings,
                      vehicles: _vehicles,
                      customers: const [],
                      runners: const [],
                      onSaveBooking: _saveBooking,
                      onCancelBooking: _cancelBooking,
                    ),
      if (_role == UserRole.owner)
        ScanCustomerScreen(onCustomerSaved: _loadBookings),
      const HandoverLogScreen(),
    ];

    return Scaffold(
      body: SafeArea(
        child: _tabIndex == 1 && _vehiclesLoading
            ? const Center(child: CircularProgressIndicator())
            : _tabIndex == 1 && _vehiclesError != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_vehiclesError!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () {
                            setState(() => _vehiclesLoading = true);
                            _loadVehicles();
                          },
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  )
                : pages[_tabIndex],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: Colors.white,
        indicatorColor: AppColors.navPill,
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Home',
          ),
          const NavigationDestination(
            icon: Icon(Icons.directions_car_outlined),
            selectedIcon: Icon(Icons.directions_car),
            label: 'Fleet',
          ),
          const NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Calendar',
          ),
          if (_role == UserRole.owner)
            const NavigationDestination(
              icon: Icon(Icons.document_scanner_outlined),
              selectedIcon: Icon(Icons.document_scanner),
              label: 'Scan',
            ),
          const NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check),
            label: 'Handover',
          ),
        ],
      ),
    );
  }
}
