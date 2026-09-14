import 'package:flutter/material.dart';
import 'package:thesis_app_fish/app_theme.dart';
import 'package:thesis_app_fish/services/auth_service.dart';

/// Email/password login — modernized with AppTheme (Flutter-UI-Templates).
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _auth = AuthService();
  bool _isLogin = true;
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _busy = true; _error = null; });
    try {
      if (_isLogin) {
        await _auth.signIn(email: _email.text, password: _password.text);
      } else {
        await _auth.signUp(email: _email.text, password: _password.text);
      }
    } catch (e) {
      setState(() => _error = AuthService.messageFor(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _anonymous() async {
    setState(() { _busy = true; _error = null; });
    try {
      await _auth.signInAnonymously();
    } catch (e) {
      setState(() => _error = AuthService.messageFor(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  // Logo / brand — template style: icon in colored circle + title
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: AppTheme.cardShadow,
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: AppTheme.primary, borderRadius: BorderRadius.circular(16)),
                        child: const Icon(Icons.water_drop_rounded, size: 32, color: Colors.white),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(_isLogin ? 'Welcome back' : 'Create account', textAlign: TextAlign.center, style: AppTheme.display1.copyWith(fontSize: 26, letterSpacing: -0.6)),
                  const SizedBox(height: 6),
                  Text(_isLogin ? 'Sign in to AquaSmart' : 'Join AquaSmart in seconds', textAlign: TextAlign.center, style: AppTheme.subtitle),
                  const SizedBox(height: 4),
                  const Text('IoT fish feeding • temperature monitoring', textAlign: TextAlign.center, style: AppTheme.caption),
                  const SizedBox(height: 24),
                  AppCard(
                    padding: const EdgeInsets.all(22),
                    child: Form(
                      key: _formKey,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (_error != null) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(color: const Color(0xFFFDECEA), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFF5C6CB))),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Icon(Icons.error_outline_rounded, size: 18, color: Color(0xFFD93025)),
                              const SizedBox(width: 8),
                              Expanded(child: Text(_error!, style: AppTheme.body2.copyWith(color: const Color(0xFFD93025), fontSize: 13))),
                            ]),
                          ),
                          const SizedBox(height: 14),
                        ],
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          style: AppTheme.body1.copyWith(fontSize: 14),
                          decoration: const InputDecoration(labelText: 'Email', hintText: 'you@example.com', prefixIcon: Icon(Icons.mail_outline_rounded, size: 18)),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) return 'Enter email';
                            if (!v.contains('@')) return 'Enter valid email';
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _password,
                          obscureText: _obscure,
                          style: AppTheme.body1.copyWith(fontSize: 14),
                          decoration: InputDecoration(
                            labelText: 'Password',
                            hintText: '••••••••',
                            prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                            suffixIcon: IconButton(
                              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: AppTheme.grey),
                              onPressed: () => setState(() => _obscure = !_obscure),
                            ),
                          ),
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Enter password';
                            if (!_isLogin && v.length < 6) return 'Min 6 characters';
                            return null;
                          },
                        ),
                        const SizedBox(height: 20),
                        ElevatedButton(
                          onPressed: _busy ? null : _submit,
                          child: _busy
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : Text(_isLogin ? 'Sign In' : 'Create Account'),
                        ),
                        const SizedBox(height: 10),
                        Row(children: [
                          const Expanded(child: Divider()),
                          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('or', style: AppTheme.caption.copyWith(fontSize: 11))),
                          const Expanded(child: Divider()),
                        ]),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: _busy ? null : () => setState(() => _isLogin = !_isLogin),
                          child: Text(_isLogin ? 'No account? Create one' : 'Have an account? Sign in'),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _busy ? null : _anonymous,
                          style: TextButton.styleFrom(foregroundColor: AppTheme.lightText),
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            const Icon(Icons.person_outline_rounded, size: 16),
                            const SizedBox(width: 6),
                            Text('Continue without account', style: AppTheme.caption.copyWith(fontWeight: FontWeight.w600)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Center(child: Text('Secure • Firebase Auth • Asia-Southeast1', style: AppTheme.caption.copyWith(fontSize: 11))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
