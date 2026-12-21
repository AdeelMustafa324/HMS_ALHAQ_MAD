import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_result.dart';
import 'core/auth/input_rules.dart';
import 'core/auth/auth_repository.dart';
import 'core/auth/staff_profile.dart';
import 'core/supabase_config.dart';
import 'core/theme/hms_theme.dart';
import 'workspace/workspace_shell.dart';
import 'login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!SupabaseConfig.isConfigured) {
    runApp(const SupabaseConfigurationRequiredApp());
    return;
  }
  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.key,
  );
  runApp(const HospitalManagementApp());
}

class SupabaseConfigurationRequiredApp extends StatelessWidget {
  const SupabaseConfigurationRequiredApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Al-Haq HMS',
    theme: buildHmsTheme(),
    home: const _ConnectionHome(),
  );
}

class _ConnectionHome extends StatelessWidget {
  const _ConnectionHome();
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.local_hospital,
                    size: 48,
                    color: Color(0xFF2563EB),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Welcome to AL-HAQ HMS',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Your workspaces are ready to preview. Connect the new database when you are ready to begin recording hospital activity.',
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) => WorkspaceShell(
                          preview: true,
                          profile: const StaffProfile(
                            id: 'preview',
                            username: 'preview',
                            fullName: 'Workspace preview',
                            roles: UserRole.values,
                            mustChangePassword: false,
                          ),
                          onLogout: () => Navigator.pop(context),
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.dashboard_outlined),
                    label: const Text('Preview workspaces'),
                  ),
                  const SizedBox(height: 24),
                  const ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text('Connection instructions'),
                    children: [
                      SelectableText(
                        'Use the NEW project only. Set HMS_SCHEMA_VERSION=staff_v2, SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY with --dart-define-from-file. Never use a secret/service-role key in the app. Review docs/IMPLEMENTATION_PLAN.md before connecting.',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class HospitalManagementApp extends StatefulWidget {
  const HospitalManagementApp({super.key, this.authGateway});

  final AuthGateway? authGateway;

  @override
  State<HospitalManagementApp> createState() => _HospitalManagementAppState();
}

class _HospitalManagementAppState extends State<HospitalManagementApp> {
  late final AuthGateway _authGateway =
      widget.authGateway ?? const AuthRepository();
  StaffProfile? _profile;
  final _navigator = GlobalKey<NavigatorState>();
  StreamSubscription<AuthState>? _authEvents;
  Timer? _verifyTimer;
  bool _checking = false;

  void _lock(String message) {
    if (!mounted || _signingOut || _profile == null) return;
    _navigator.currentState?.popUntil((route) => route.isFirst);
    setState(() {
      _profile = null;
      _authError = message;
    });
  }

  Future<void> _verifyAccess() async {
    final profile = _profile;
    if (_checking ||
        _signingOut ||
        profile == null ||
        profile.mustChangePassword) {
      return;
    }
    _checking = true;
    try {
      final db = Supabase.instance.client;
      final row = await db
          .schema('security')
          .from('profiles')
          .select('id,roles,status,username,department_id')
          .eq('id', profile.id)
          .maybeSingle();
      if (!mounted || _profile != profile || _signingOut) return;
      final roles = (row?['roles'] as List?)?.toSet() ?? {};
      if (row == null ||
          row['status'] != 'active' ||
          row['username'] != profile.username ||
          row['department_id'] != profile.departmentId ||
          roles.length != profile.roles.length ||
          !roles.containsAll(profile.roles.map((role) => role.value))) {
        _lock('Your session or staff access changed. Sign in again.');
        await _authGateway.signOut();
      }
    } on PostgrestException catch (e) {
      if ((e.code == '42501' || e.code == 'PGRST301' || e.code == 'PGRST303') &&
          _profile == profile) {
        _lock('Your session has expired. Sign in again.');
      }
    } on Exception {
      // Temporary connectivity problems must not discard an unsaved form.
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _verifyTimer?.cancel();
    _authEvents?.cancel();
    super.dispose();
  }

  bool _isRestoringSession = true;
  String? _authError;

  @override
  void initState() {
    super.initState();
    if (widget.authGateway == null && SupabaseConfig.isConfigured) {
      _authEvents = Supabase.instance.client.auth.onAuthStateChange.listen((
        event,
      ) {
        if (event.event == AuthChangeEvent.signedOut ||
            (_profile != null &&
                event.session != null &&
                event.session!.user.id != _profile!.id)) {
          _lock('Your session ended. Sign in again.');
        }
      }, onError: (Object _) {});
      _verifyTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _verifyAccess(),
      );
    }
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    final result = await _authGateway.restoreSession();
    if (!mounted) return;
    switch (result) {
      case AppSuccess<StaffProfile?>(:final data):
        _profile = data;
      case AppFailure<StaffProfile?>(:final message):
        _authError = message;
    }
    setState(() => _isRestoringSession = false);
  }

  bool _signingOut = false;
  Future<void> _logout() => _endSession();
  Future<void> _accountReady() => _endSession(setupComplete: true);

  Future<void> _endSession({bool setupComplete = false}) async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    final result = await _authGateway.signOut();
    if (!mounted) return;
    setState(() {
      _signingOut = false;
      _profile = null;
      _authError = switch (result) {
        AppSuccess<void>() =>
          setupComplete
              ? 'Account ready. Sign in with your new username and password.'
              : null,
        AppFailure<void>(:final message) =>
          setupComplete ? 'Credentials changed. $message' : message,
      };
    });
  }

  Widget _workspace() {
    if (_isRestoringSession || _signingOut) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final profile = _profile;
    if (profile == null) {
      return LoginScreen(
        authGateway: _authGateway,
        initialError: _authError,
        onAuthenticated: (value) => setState(() {
          _profile = value;
          _authError = null;
        }),
      );
    }
    if (profile.mustChangePassword) {
      return _PasswordChangeRequiredScreen(
        currentUsername: profile.username,
        onChangePassword: _authGateway.completeFirstLogin,
        onPasswordChanged: _accountReady,
        onLogout: _logout,
      );
    }

    return WorkspaceShell(
      profile: profile,
      onLogout: _logout,
      onChangePassword: _authGateway.changeOwnPassword,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigator,
      debugShowCheckedModeBanner: false,
      title: 'Al-Haq HMS',
      theme: buildHmsTheme(),
      home: _workspace(),
    );
  }
}

class _PasswordChangeRequiredScreen extends StatefulWidget {
  const _PasswordChangeRequiredScreen({
    required this.currentUsername,
    required this.onChangePassword,
    required this.onPasswordChanged,
    required this.onLogout,
  });

  final String currentUsername;
  final Future<AppResult<void>> Function(String, String) onChangePassword;
  final Future<void> Function() onPasswordChanged;
  final VoidCallback onLogout;

  @override
  State<_PasswordChangeRequiredScreen> createState() =>
      _PasswordChangeRequiredScreenState();
}

class _PasswordChangeRequiredScreenState
    extends State<_PasswordChangeRequiredScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_reset, size: 48),
                const SizedBox(height: 16),
                const Text(
                  'Choose a different username. Use 3 to 30 letters, digits, dots, underscores or hyphens. Reserved names include admin, root, system and support. Choose a password of 8 to 128 characters. Avoid your username, your one-time password and your username followed by 123.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  enabled: !_isSaving,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'New username'),
                  validator: (v) {
                    final n = (v ?? '').trim().toLowerCase();
                    return !validUsername(n) ||
                            n == widget.currentUsername.toLowerCase()
                        ? 'Choose a different valid username'
                        : null;
                  },
                ),
                TextFormField(
                  enabled: !_isSaving,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'New password'),
                  validator: (v) {
                    final n = _name.text.trim().toLowerCase();
                    return newPasswordError(v ?? '', [
                      n,
                      widget.currentUsername,
                    ]);
                  },
                ),
                TextFormField(
                  enabled: !_isSaving,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  controller: _confirmation,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm new password',
                  ),
                  validator: (value) =>
                      value != _password.text ? 'Passwords do not match' : null,
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _errorMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _isSaving ? null : _submit,
                  child: _isSaving
                      ? const CircularProgressIndicator()
                      : const Text('Complete setup'),
                ),
                TextButton(
                  onPressed: widget.onLogout,
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    final result = await widget.onChangePassword(
      _name.text.trim().toLowerCase(),
      _password.text,
    );
    if (!mounted) return;
    switch (result) {
      case AppSuccess<void>():
        await widget.onPasswordChanged();
      case AppFailure<void>(:final message):
        setState(() {
          _isSaving = false;
          _errorMessage = message;
        });
    }
  }
}
