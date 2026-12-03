import 'package:flutter/material.dart';
import '../services/user_session.dart';
import '../theme/app_theme.dart';
import 'auth_widgets.dart';
import 'login_screen.dart';
import 'dashboard.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _isLoading = false;
  bool _agreedToTerms = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _handleSignUp() async {
    if (!_formKey.currentState!.validate()) return;

    if (!_agreedToTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please agree to the Terms & Privacy Policy.'),
          backgroundColor: AppTheme.coastalNavyDark,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    // No auth backend — navigate directly to the app.
    await Future.delayed(const Duration(milliseconds: 900));

    await UserSession.saveName(_nameController.text);

    if (!mounted) return;
    setState(() => _isLoading = false);

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => DashboardScreen(userName: _nameController.text.trim()),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),

                  // ── Back ─────────────────────────────────────
                  const AuthBackArrow(),

                  const SizedBox(height: 20),

                  // ── Header ───────────────────────────────────
                  const AuthHeader(
                    icon: Icons.explore_rounded,
                    title: 'Create Account',
                    subtitle:
                        'Join thousands of travellers planning with AI',
                  ),

                  const SizedBox(height: 32),

                  // ── Name ─────────────────────────────────────
                  AuthField(
                    controller: _nameController,
                    label: 'Full Name',
                    hint: 'Alex Johnson',
                    icon: Icons.person_outline_rounded,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Please enter your name';
                      }
                      if (v.trim().length < 2) return 'Name is too short';
                      return null;
                    },
                  ),

                  const SizedBox(height: 14),

                  // ── Email ────────────────────────────────────
                  AuthField(
                    controller: _emailController,
                    label: 'Email Address',
                    hint: 'you@example.com',
                    icon: Icons.mail_outline_rounded,
                    keyboardType: TextInputType.emailAddress,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Please enter your email';
                      }
                      if (!v.contains('@') || !v.contains('.')) {
                        return 'Enter a valid email address';
                      }
                      return null;
                    },
                  ),

                  const SizedBox(height: 14),

                  // ── Password ─────────────────────────────────
                  AuthField(
                    controller: _passwordController,
                    label: 'Password',
                    hint: 'Min. 6 characters',
                    icon: Icons.lock_outline_rounded,
                    obscureText: _obscurePassword,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: AppTheme.textCoastalMuted,
                        size: 20,
                      ),
                      onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword),
                    ),
                    validator: (v) {
                      if (v == null || v.isEmpty) {
                        return 'Please create a password';
                      }
                      if (v.length < 6) {
                        return 'Password must be at least 6 characters';
                      }
                      return null;
                    },
                  ),

                  const SizedBox(height: 14),

                  // ── Confirm Password ─────────────────────────
                  AuthField(
                    controller: _confirmController,
                    label: 'Confirm Password',
                    hint: 'Repeat your password',
                    icon: Icons.lock_outline_rounded,
                    obscureText: _obscureConfirm,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureConfirm
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: AppTheme.textCoastalMuted,
                        size: 20,
                      ),
                      onPressed: () =>
                          setState(() => _obscureConfirm = !_obscureConfirm),
                    ),
                    validator: (v) {
                      if (v == null || v.isEmpty) {
                        return 'Please confirm your password';
                      }
                      if (v != _passwordController.text) {
                        return 'Passwords do not match';
                      }
                      return null;
                    },
                  ),

                  const SizedBox(height: 18),

                  // ── Password Strength ─────────────────────────
                  _PasswordStrength(password: _passwordController.text),

                  const SizedBox(height: 18),

                  // ── Terms Checkbox ───────────────────────────
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: Checkbox(
                          value: _agreedToTerms,
                          activeColor: AppTheme.coastalBlue,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(5),
                          ),
                          side: const BorderSide(
                              color: AppTheme.borderBlueGrey, width: 1.5),
                          onChanged: (v) =>
                              setState(() => _agreedToTerms = v ?? false),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(
                              () => _agreedToTerms = !_agreedToTerms),
                          child: const Text.rich(
                            TextSpan(
                              text: 'I agree to the ',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.textCoastalSecondary,
                              ),
                              children: [
                                TextSpan(
                                  text: 'Terms of Service',
                                  style: TextStyle(
                                    color: AppTheme.coastalBlue,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                TextSpan(text: ' and '),
                                TextSpan(
                                  text: 'Privacy Policy',
                                  style: TextStyle(
                                    color: AppTheme.coastalBlue,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 26),

                  // ── Sign Up Button ───────────────────────────
                  AuthPrimaryButton(
                    label: 'Create Account',
                    icon: Icons.travel_explore_rounded,
                    isLoading: _isLoading,
                    onPressed: _handleSignUp,
                  ),

                  const SizedBox(height: 28),

                  const AuthOrDivider(),

                  const SizedBox(height: 24),

                  // ── Log In Prompt ─────────────────────────────
                  Center(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'Already have an account? ',
                          style: TextStyle(
                            color: AppTheme.textCoastalSecondary,
                            fontSize: 14,
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            Navigator.pushReplacement(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const LoginScreen()),
                            );
                          },
                          child: const Text(
                            'Sign In',
                            style: TextStyle(
                              color: AppTheme.coastalBlue,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Password Strength Indicator ───────────────────────────────────────────────

class _PasswordStrength extends StatelessWidget {
  final String password;

  const _PasswordStrength({required this.password});

  ({int level, String label, Color color}) get _strength {
    if (password.isEmpty) {
      return (level: 0, label: '', color: AppTheme.borderBlueGrey);
    }
    int score = 0;
    if (password.length >= 6) score++;
    if (password.length >= 10) score++;
    if (password.contains(RegExp(r'[A-Z]'))) score++;
    if (password.contains(RegExp(r'[0-9]'))) score++;
    if (password.contains(RegExp(r'[!@#\$%^&*(),.?":{}|<>]'))) score++;

    if (score <= 1) {
      return (level: 1, label: 'Weak', color: const Color(0xFFEF4444));
    }
    if (score <= 3) {
      return (level: 2, label: 'Fair', color: const Color(0xFFF59E0B));
    }
    return (level: 3, label: 'Strong', color: const Color(0xFF16A34A));
  }

  @override
  Widget build(BuildContext context) {
    final s = _strength;
    if (s.level == 0) return const SizedBox.shrink();

    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: s.level / 3.0,
              backgroundColor: AppTheme.borderBlueGreyLight,
              valueColor: AlwaysStoppedAnimation<Color>(s.color),
              minHeight: 5,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          s.label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: s.color,
          ),
        ),
      ],
    );
  }
}
