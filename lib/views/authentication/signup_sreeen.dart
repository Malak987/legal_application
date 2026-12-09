import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_brand_config.dart';
import '../../config/supabase_config.dart';
import '../../constants/colors.dart';
import '../../state/session_scope.dart';
import '../../widgets/custombtn.dart';
import '../../widgets/customtextfield.dart';
import '../home/homescreen.dart';
import '../settings/views/privacyandpolicy.dart';
import '../settings/views/termsofservices.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  bool _acceptedTerms = false;
  bool _isLoading = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _handleSignup() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmController.text;

    if (name.length < 2 || email.isEmpty || password.isEmpty) {
      _showMessage(
        'Enter your full name (at least 2 characters), email and password.',
      );
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      _showMessage('Please enter a valid email address.');
      return;
    }
    if (password.length < 8) {
      _showMessage('Choose a password with at least 8 characters.');
      return;
    }
    if (password != confirm) {
      _showMessage('The passwords do not match.');
      return;
    }
    if (!_acceptedTerms) {
      _showMessage(
        'Please accept the Terms of Service and Privacy Policy to continue.',
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final session = SessionScope.read(context);
    final ok = await session.register(
      name: name,
      email: email,
      password: password,
    );
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (!ok) {
      if (session.lastErrorCode == 'email-confirmation-required') {
        TextInput.finishAutofillContext(shouldSave: true);
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Confirm your email'),
            content: Text(
              'Your account has been created. We sent a confirmation link to $email. '
              'Open the link from your email, then sign in.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Back to Login'),
              ),
            ],
          ),
        );
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final message = session.error ?? 'Registration failed. Please try again.';
      setState(() => _error = message);
      return;
    }

    TextInput.finishAutofillContext();
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute<void>(builder: (_) => HomePage()),
      (route) => false,
    );
  }

  void _showMessage(String message) {
    setState(() => _error = message);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _openLegal(Widget screen) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final signupEnabled = SupabaseConfig.enableClientSignup;
    final canSubmit = signupEnabled && _acceptedTerms && !_isLoading;

    return Scaffold(
      backgroundColor: AppBrandConfig.navy,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom + 24,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      children: [
                        const Text(
                          AppBrandConfig.appNameEn,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Create a client account',
                          style: TextStyle(
                            color: AppBrandConfig.gold,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: AutofillGroup(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  'Sign Up',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.buttonColor,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                if (!signupEnabled)
                                  const Padding(
                                    padding: EdgeInsets.only(bottom: 12),
                                    child: Text(
                                      'Client registration is temporarily unavailable. Please contact info@samaha-legal.com.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.deepOrange,
                                      ),
                                    ),
                                  ),
                                CustomTextField(
                                  controller: _nameController,
                                  label: 'Full name',
                                  icon: Icons.person_outline,
                                  autofillHints: const [AutofillHints.name],
                                  textInputAction: TextInputAction.next,
                                ),
                                CustomTextField(
                                  controller: _emailController,
                                  label: 'Email',
                                  icon: Icons.email_outlined,
                                  keyboardType: TextInputType.emailAddress,
                                  autofillHints: const [AutofillHints.email],
                                  textInputAction: TextInputAction.next,
                                ),
                                CustomTextField(
                                  controller: _passwordController,
                                  label: 'Password (min. 8 characters)',
                                  icon: Icons.lock_outline,
                                  obscureText: true,
                                  autofillHints: const [
                                    AutofillHints.newPassword,
                                  ],
                                  textInputAction: TextInputAction.next,
                                ),
                                CustomTextField(
                                  controller: _confirmController,
                                  label: 'Confirm Password',
                                  icon: Icons.lock_outline,
                                  obscureText: true,
                                  autofillHints: const [
                                    AutofillHints.newPassword,
                                  ],
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) {
                                    if (canSubmit) _handleSignup();
                                  },
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Checkbox(
                                      value: _acceptedTerms,
                                      onChanged: (value) => setState(
                                        () =>
                                            _acceptedTerms = value ?? false,
                                      ),
                                      activeColor: AppColors.buttonColor,
                                    ),
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Wrap(
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            const Text('I agree to the '),
                                            InkWell(
                                              onTap: () => _openLegal(
                                                const TermsOfServices(),
                                              ),
                                              child: const Text(
                                                'Terms of Service',
                                                style: TextStyle(
                                                  color:
                                                      AppColors.buttonColor,
                                                  fontWeight: FontWeight.w700,
                                                  decoration:
                                                      TextDecoration.underline,
                                                ),
                                              ),
                                            ),
                                            const Text(' and '),
                                            InkWell(
                                              onTap: () => _openLegal(
                                                const PrivacyandPolicy(),
                                              ),
                                              child: const Text(
                                                'Privacy Policy',
                                                style: TextStyle(
                                                  color:
                                                      AppColors.buttonColor,
                                                  fontWeight: FontWeight.w700,
                                                  decoration:
                                                      TextDecoration.underline,
                                                ),
                                              ),
                                            ),
                                            const Text('.'),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_error != null) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.redAccent,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                CustomButton(
                                  text: _isLoading
                                      ? 'Creating account...'
                                      : 'Create Account',
                                  onTap: canSubmit ? _handleSignup : null,
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment:
                                      WrapCrossAlignment.center,
                                  children: [
                                    const Text('Already have an account?'),
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.of(context).pop(),
                                      child: const Text(
                                        'Login',
                                        style: TextStyle(
                                          color: Color(0xFF1A73E8),
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
