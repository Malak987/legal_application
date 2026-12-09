import 'package:flutter/material.dart';

import '../../config/app_brand_config.dart';
import '../../widgets/customapp_bar.dart';
import '../profile/delete_account_screen.dart';
import 'views/faqs.dart';
import 'views/notifications.dart';
import 'views/privacyandpolicy.dart';
import 'views/termsofservices.dart';

class Settings extends StatelessWidget {
  const Settings({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
              children: [
                const CustomAppBar(text: 'Settings', text1: ''),
                const SizedBox(height: 16),
                TabContainer(
                  text: 'Notifications',
                  icon: Icons.notifications_outlined,
                  onTap:
                      () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const GroceryNotifications(),
                        ),
                      ),
                ),
                TabContainer(
                  text: 'Privacy Policy',
                  icon: Icons.privacy_tip_outlined,
                  onTap:
                      () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const PrivacyandPolicy(),
                        ),
                      ),
                ),
                TabContainer(
                  text: 'Terms of Service',
                  icon: Icons.article_outlined,
                  onTap:
                      () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const TermsOfServices(),
                        ),
                      ),
                ),
                TabContainer(
                  text: 'FAQ',
                  icon: Icons.help_outline,
                  onTap:
                      () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const FaqsScreen(),
                        ),
                      ),
                ),
                TabContainer(
                  text: 'Email Support',
                  icon: Icons.mail_outline,
                  onTap: () => AppBrandConfig.emailSupport(context),
                ),
                TabContainer(
                  text: 'Call Samaha (${AppBrandConfig.supportPhoneDisplay})',
                  icon: Icons.phone_outlined,
                  onTap: () => AppBrandConfig.callSupport(context),
                ),
                const SizedBox(height: 8),
                TabContainer(
                  text: 'Delete Account',
                  icon: Icons.delete_forever_outlined,
                  destructive: true,
                  onTap:
                      () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const DeleteAccountScreen(),
                        ),
                      ),
                ),
                const SizedBox(height: 18),
                const Center(
                  child: Text(
                    '${AppBrandConfig.appNameEn} · ${AppBrandConfig.bundleId}',
                    style: TextStyle(fontSize: 12, color: Colors.black45),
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

class TabContainer extends StatelessWidget {
  final String text;
  final IconData icon;
  final VoidCallback onTap;
  final bool destructive;

  const TabContainer({
    super.key,
    required this.text,
    required this.icon,
    required this.onTap,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = destructive ? Colors.red.shade700 : AppBrandConfig.navy;
    return Card(
      color: Colors.white,
      elevation: 1,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        onTap: onTap,
        leading: Icon(icon, color: color),
        title: Text(
          text,
          style: TextStyle(
            color: color,
            fontWeight: destructive ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
        trailing: Icon(Icons.arrow_forward_ios, size: 16, color: color),
      ),
    );
  }
}
