import 'package:flutter/material.dart';

import 'core/app_result.dart';
import 'core/supabase_config.dart';
import 'core/auth/input_rules.dart';
import 'core/auth/auth_repository.dart';
import 'core/auth/staff_profile.dart';

class LoginScreen extends StatefulWidget {
  final AuthGateway authGateway;
  final ValueChanged<StaffProfile> onAuthenticated;
  final String? initialError;

  const LoginScreen({
    super.key,
    required this.authGateway,
    required this.onAuthenticated,
    this.initialError,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _isSigningIn = false;
  bool _hidePassword = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _errorMessage = widget.initialError;
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn([String? practiceRole]) async {
    if (_isSigningIn) return;
    final practice = SupabaseConfig.practice && practiceRole != null;
    if (!practice && !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isSigningIn = true;
      _errorMessage = null;
    });

    final result = await widget.authGateway.signIn(
      practice ? practiceRole : _username.text,
      practice ? 'local-practice' : _password.text,
    );
    if (!mounted) return;

    switch (result) {
      case AppSuccess<StaffProfile>(:final data):
        widget.onAuthenticated(data);
      case AppFailure<StaffProfile>(:final message):
        setState(() => _errorMessage = message);
    }
    setState(() => _isSigningIn = false);
  }

  Widget _roleButton(String role, String title) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: OutlinedButton(
      onPressed: _isSigningIn ? null : () => _signIn(role),
      child: Row(
        children: [
          Expanded(child: Text(title)),
          const Icon(Icons.arrow_forward, size: 18),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 480;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(compact ? 12 : 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 450),
            child: Card(
              elevation: 0,
              child: Padding(
                padding: EdgeInsets.all(compact ? 20 : 32),
                child: AutofillGroup(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.local_hospital,
                          size: 64,
                          color: Color(0xFF006D69),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'AL-HAQ HMS',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0E2D40),
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (SupabaseConfig.practice) ...[
                          const Text(
                            'Local practice · Fictional records only',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          for (final role in UserRole.values)
                            _roleButton(role.value, role.label),
                          const Divider(),
                          _roleButton('verifier', 'Laboratory verifier'),
                          _roleButton('hamza.rauf', 'Second billing staff'),
                          _roleButton('relief', 'Relief nurse'),
                        ] else ...[
                          const Text(
                            'Sign in to your hospital workspace',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 28),
                          TextFormField(
                            controller: _username,
                            enabled: !_isSigningIn,
                            autocorrect: false,
                            enableSuggestions: false,
                            autofillHints: const [AutofillHints.username],
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Username',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                ? 'Enter your username'
                                : validUsername(value, existingAccount: true)
                                ? null
                                : 'Enter a valid username',
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _password,
                            enabled: !_isSigningIn,
                            autofillHints: const [AutofillHints.password],
                            autocorrect: false,
                            enableSuggestions: false,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _signIn(),
                            obscureText: _hidePassword,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              border: const OutlineInputBorder(),
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                tooltip: _hidePassword
                                    ? 'Show password'
                                    : 'Hide password',
                                onPressed: () => setState(
                                  () => _hidePassword = !_hidePassword,
                                ),
                                icon: Icon(
                                  _hidePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                ? 'Enter your password'
                                : value.length > 128
                                ? 'Use at most 128 characters'
                                : null,
                          ),
                          const SizedBox(height: 24),
                          FilledButton(
                            onPressed: _isSigningIn ? null : _signIn,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                            ),
                            child: _isSigningIn
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('Sign in'),
                          ),
                        ],
                        if (_errorMessage != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xFFDC2626)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
