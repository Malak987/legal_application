import 'package:flutter/material.dart';

import '../../config/app_brand_config.dart';
import '../../state/session_scope.dart';
import '../../widgets/customapp_bar.dart';
import '../../widgets/user_initials_avatar.dart';
import '../authentication/login_screen.dart';
import '../settings/views/privacyandpolicy.dart';
import '../settings/views/termsofservices.dart';
import 'ManageAddress/address_book_screeen.dart';
import 'change_password.dart';
import 'delete_account_screen.dart';
import 'past_orders.dart';
import 'user_infromation.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
              children: [
                const CustomAppBar(text: 'Profile', text1: ''),
                const SizedBox(height: 16),
                const _AccountHeader(),
                const SizedBox(height: 10),
                ProfileRow(
                  leadingIcon: Icons.person_outline,
                  title: 'User Information',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const UserInformation(),
                    ),
                  ),
                ),
                ProfileRow(
                  leadingIcon: Icons.location_on_outlined,
                  title: 'Address Book',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AddressBookScreen(),
                    ),
                  ),
                ),
                ProfileRow(
                  leadingIcon: Icons.lock_outline,
                  title: 'Change Password',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ChangePassword(),
                    ),
                  ),
                ),
                ProfileRow(
                  leadingIcon: Icons.event_note_outlined,
                  title: 'My Bookings',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const PastOrders()),
                  ),
                ),
                ProfileRow(
                  leadingIcon: Icons.privacy_tip_outlined,
                  title: 'Privacy Policy',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const PrivacyandPolicy(),
                    ),
                  ),
                ),
                ProfileRow(
                  leadingIcon: Icons.description_outlined,
                  title: 'Terms of Service',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const TermsOfServices(),
                    ),
                  ),
                ),
                const Divider(height: 24),
                ProfileRow(
                  leadingIcon: Icons.logout,
                  title: 'Sign Out',
                  iconColor: AppBrandConfig.navy,
                  onTap: () => _signOut(context),
                ),
                ProfileRow(
                  leadingIcon: Icons.delete_forever_outlined,
                  title: 'Delete Account',
                  iconColor: Colors.red.shade700,
                  textColor: Colors.red.shade700,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DeleteAccountScreen(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ProfileRow extends StatelessWidget {
  final IconData leadingIcon;
  final String title;
  final VoidCallback onTap;
  final Color? iconColor;
  final Color? textColor;

  const ProfileRow({
    required this.leadingIcon,
    required this.title,
    required this.onTap,
    this.iconColor,
    this.textColor,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final color = iconColor ?? AppBrandConfig.navy;
    return Card(
      color: Colors.white,
      elevation: 1,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        onTap: onTap,
        leading: Icon(leadingIcon, color: color),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 16,
            color: textColor ?? Colors.black87,
            fontWeight: textColor != null ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        trailing: Icon(Icons.arrow_forward_ios, size: 16, color: color),
      ),
    );
  }
}

Future<void> _signOut(BuildContext context) async {
  final session = SessionScope.read(context);
  final navigator = Navigator.of(context);
  await session.signOut();
  navigator.pushAndRemoveUntil(
    MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
    (route) => false,
  );
}

class _AccountHeader extends StatelessWidget {
  const _AccountHeader();

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final profile = session.profile;

    if (profile == null) {
      return Card(
        color: Colors.white,
        elevation: 1,
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            children: [
              const SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  session.error ?? 'Loading your profile…',
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      color: Colors.white,
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Row(
          children: [
            UserInitialsAvatar(
              name: profile.displayName,
              imageUrl: profile.avatar,
              radius: 26,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.displayName,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    profile.email,
                    style: const TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppBrandConfig.navy.withAlpha(18),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                profile.role,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppBrandConfig.navy,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
