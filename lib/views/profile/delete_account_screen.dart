import 'package:flutter/material.dart';

import '../../config/app_brand_config.dart';
import '../../services/api_client.dart';
import '../../state/session_scope.dart';
import '../../widgets/customapp_bar.dart';
import '../authentication/login_screen.dart';

/// App Store Guideline 5.1.1(v) self-service account deletion.
///
/// Re-authenticates with the current password, calls the authenticated
/// `delete-my-account` Edge Function, wipes local state, and returns to Login.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final TextEditingController _passwordController = TextEditingController();
  bool _acknowledged = false;
  bool _obscure = true;
  bool _busy = false;
  String? _error;
  bool _offerSupport = false;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _confirmAndDelete() async {
    final password = _passwordController.text;
    if (password.isEmpty) {
      setState(() => _error = 'Enter your current password to confirm.');
      return;
    }
    if (!_acknowledged) return;

    final session = SessionScope.read(context);
    final accountEmail =
        (session.profile?.email ?? session.currentAuthUser?.email ?? '')
            .trim();
    final navigator = Navigator.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Permanently delete account?'),
            content: const Text(
              'Your sign-in access, personal profile, favorite lawyers, '
              'bookings, case records, conversations, and wallet records will '
              'be permanently deleted. This cannot be undone.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                ),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Delete permanently'),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _offerSupport = false;
    });

    try {
      await session.deleteAccount(password: password);
      if (!mounted) return;
      navigator.pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
        (_) => false,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = navigator.context;
        if (ctx.mounted) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            const SnackBar(
              content: Text(
                'Your account and associated app records have been permanently deleted.',
              ),
            ),
          );
        }
      });
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.authRevoked == true) {
        // Sign-in access is already irrevocably gone on the server and
        // SessionController has wiped local credentials/profile. Never leave
        // the password/deletion form up (which would imply the account is
        // still usable) and never show the full-deletion success snackbar.
        _passwordController.clear();
        final ref = error.code ?? 'PROFILE_PURGE_UNVERIFIED';
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder:
              (dialogContext) => AlertDialog(
                scrollable: true,
                title: const Text('Sign-in access revoked'),
                content: Text(
                  'Your sign-in access has been permanently revoked and you '
                  'have been signed out on this device. This account can no '
                  'longer be used to sign in.\n\n'
                  'However, complete removal of your profile data could not '
                  'be confirmed. Please contact ${AppBrandConfig.supportEmail}'
                  '${accountEmail.isEmpty ? '' : ' from $accountEmail'} so '
                  'our team can verify and finish removing your data.\n\n'
                  'Reference: $ref',
                ),
                actions: [
                  TextButton.icon(
                    onPressed:
                        () => AppBrandConfig.emailSupport(
                          dialogContext,
                          subject: 'Account deletion follow-up ($ref)',
                        ),
                    icon: const Icon(Icons.mail_outline, size: 18),
                    label: const Text('Contact Samaha Support'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Return to sign-in'),
                  ),
                ],
              ),
        );
        if (!mounted) return;
        navigator.pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
          (_) => false,
        );
        return;
      }
      final status = error is ApiException ? error.statusCode : null;
      final message =
          error is ApiException
              ? error.message
              : error.toString().replaceFirst('Exception: ', '');
      setState(() {
        _offerSupport =
            status == 404 || status == 409 || status == 403 || status == 502;
        _error =
            status == 404
                ? 'Account deletion is temporarily unavailable online. '
                    'Please try again shortly or contact ${AppBrandConfig.supportEmail} '
                    'so we can complete your deletion request.'
                : message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final email = session.profile?.email ?? session.currentAuthUser?.email ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
              child: ListView(
                children: [
                  const CustomAppBar(text: 'Delete Account', text1: ''),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.red.shade100),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                color: Colors.red.shade700,
                                size: 28,
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'Before you delete your account',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Account: $email',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'What will be permanently deleted:\n'
                            '• Your sign-in credentials and all active sessions.\n'
                            '• Your personal profile details (name, email, phone, address, photo) and saved favorite lawyers.\n'
                            '• Your consultation bookings, case records, in-app conversations, and wallet/transaction records.\n\n'
                            'This action cannot be undone. If your account is linked to a public '
                            'lawyer profile or a pending lawyer invitation, our office must '
                            'reassign or resolve those records first; we will let you know if '
                            'that applies.',
                            style: TextStyle(fontSize: 14, height: 1.6),
                          ),
                          const SizedBox(height: 18),
                          TextField(
                            controller: _passwordController,
                            obscureText: _obscure,
                            autofillHints: const [AutofillHints.password],
                            decoration: InputDecoration(
                              labelText: 'Current password',
                              border: const OutlineInputBorder(),
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed:
                                    () => setState(() => _obscure = !_obscure),
                                icon: Icon(
                                  _obscure
                                      ? Icons.visibility_off
                                      : Icons.visibility,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: _acknowledged,
                            onChanged:
                                _busy
                                    ? null
                                    : (value) => setState(
                                      () => _acknowledged = value ?? false,
                                    ),
                            title: const Text(
                              'I understand that deleting my account is permanent and cannot be undone.',
                              style: TextStyle(fontSize: 14),
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _error!,
                              style: TextStyle(
                                color: Colors.red.shade700,
                                fontSize: 13,
                                height: 1.45,
                              ),
                            ),
                            if (_offerSupport)
                              TextButton.icon(
                                onPressed:
                                    () => AppBrandConfig.emailSupport(
                                      context,
                                      subject: 'Account deletion assistance',
                                    ),
                                icon: const Icon(Icons.mail_outline, size: 18),
                                label: const Text('Contact Samaha Support'),
                              ),
                          ],
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.red.shade700,
                                minimumSize: const Size.fromHeight(48),
                              ),
                              onPressed:
                                  _busy || !_acknowledged
                                      ? null
                                      : _confirmAndDelete,
                              icon:
                                  _busy
                                      ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                      : const Icon(
                                        Icons.delete_forever_outlined,
                                      ),
                              label: Text(
                                _busy
                                    ? 'Deleting account…'
                                    : 'Delete My Account',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
