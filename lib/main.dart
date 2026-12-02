import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_result.dart';
import 'core/auth/auth_repository.dart';
import 'core/auth/staff_profile.dart';
import 'core/supabase_config.dart';
import 'core/clinical_staff_workspace.dart';
import 'admin/admin_module.dart';
import 'consultant/consultant_module.dart';
import 'laboratory/app_shell.dart';
import 'laboratory/theme.dart';
import 'login_screen.dart';
import 'receptionist/receptionist_hub.dart';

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
    title: 'Al-Haq HMS setup',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)),
      useMaterial3: true,
    ),
    home: Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Supabase setup required',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'The app needs the public Supabase project URL and '
                    'publishable/anon key at build time. Configure '
                    'SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY with '
                    '--dart-define, then restart the app. Do not use a '
                    'secret/service-role key.',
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
  bool _isRestoringSession = true;
  String? _authError;

  @override
  void initState() {
    super.initState();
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

  Future<void> _logout() async {
    final result = await _authGateway.signOut();
    if (!mounted) return;
    setState(() {
      _profile = null;
      _authError = switch (result) {
        AppSuccess<void>() => null,
        AppFailure<void>(:final message) => message,
      };
    });
  }

  Future<void> _refreshProfile() async {
    final result = await _authGateway.restoreSession();
    if (!mounted) return;
    switch (result) {
      case AppSuccess<StaffProfile?>(:final data):
        setState(() {
          _profile = data;
          _authError = null;
        });
      case AppFailure<StaffProfile?>(:final message):
        setState(() => _authError = message);
    }
  }

  Widget _workspace() {
    if (_isRestoringSession) {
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
        onChangePassword: _authGateway.changeOwnPassword,
        onPasswordChanged: _refreshProfile,
        onLogout: _logout,
      );
    }

    switch (profile.role) {
      case UserRole.administrator:
        return AdminModuleShowcase(
          adminName: profile.fullName,
          onLogout: _logout,
        );
      case UserRole.consultant:
        return ConsultantHmsApp(onLogout: _logout);
      case UserRole.laboratory:
        return Theme(
          data: buildTheme(),
          child: AppShell(onLogout: _logout),
        );
      case UserRole.receptionist:
        return ReceptionistHub(onLogout: _logout);
      case UserRole.nurse:
        return ClinicalStaffWorkspace(
          profile: profile,
          onLogout: _logout,
          workspaceRole: UserRole.nurse,
        );
      case UserRole.headNurse:
        return ClinicalStaffWorkspace(
          profile: profile,
          onLogout: _logout,
          workspaceRole: UserRole.headNurse,
        );
      case UserRole.medicalOfficer:
        return ClinicalStaffWorkspace(
          profile: profile,
          onLogout: _logout,
          workspaceRole: UserRole.medicalOfficer,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Al-Haq HMS',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)),
        useMaterial3: true,
      ),
      home: _workspace(),
    );
  }
}

class _PasswordChangeRequiredScreen extends StatefulWidget {
  const _PasswordChangeRequiredScreen({
    required this.onChangePassword,
    required this.onPasswordChanged,
    required this.onLogout,
  });

  final Future<AppResult<void>> Function(String) onChangePassword;
  final Future<void> Function() onPasswordChanged;
  final VoidCallback onLogout;

  @override
  State<_PasswordChangeRequiredScreen> createState() =>
      _PasswordChangeRequiredScreenState();
}

class _PasswordChangeRequiredScreenState
    extends State<_PasswordChangeRequiredScreen> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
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
                  'A password change is required before accessing the HMS.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'New password'),
                  validator: (value) => value == null || value.length < 8
                      ? 'Use at least 8 characters'
                      : null,
                ),
                TextFormField(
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
                      : const Text('Change password'),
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
    final result = await widget.onChangePassword(_password.text);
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
