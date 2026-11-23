import 'package:flutter/material.dart';
import 'package:legalserviceapp/constants/colors.dart';
import 'package:legalserviceapp/views/aicasepredictiontool/aicaseprditionaitool.dart';
import 'package:legalserviceapp/views/aidocumentsreview/aireview.dart';
import 'package:legalserviceapp/views/cases/cases.dart';
import 'package:legalserviceapp/views/popularlawyers/popularlawyers.dart';
import 'package:legalserviceapp/views/tasks/tasks.dart';

import '../views/authentication/login_screen.dart';
import '../views/availablitycalendar/avaialblity_calendar.dart';
import '../views/home/homescreen.dart';
import '../views/order/OrdersHistory/order_history_screen.dart';
import '../views/profile/profile_screen.dart';
import '../views/reviews/reviews.dart';
import '../views/search/search_screen.dart';
import '../views/settings/settings.dart';
import '../views/booking/booking.dart';
import '../views/chatbot/chatbot.dart';
import '../views/earnings/earnings.dart';
import '../views/favorites/favorite_screen.dart';
import '../views/messages/chat_screen.dart';
import '../views/subscription/subscription.dart';
import '../views/wallet/wallet_screen.dart';
import '../state/session_scope.dart';
import '../utils/app_localizations.dart';

class DrawerWidget extends StatefulWidget {
  const DrawerWidget({super.key});

  @override
  State<DrawerWidget> createState() => _DrawerWidgetState();
}

class _DrawerWidgetState extends State<DrawerWidget> {
  String selectedMenuItem = 'Homepage';

  Future<void> _confirmSignOut() async {
    final session = SessionScope.read(context);
    final navigator = Navigator.of(context);
    final loc = AppLocalizations.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: Text(loc.confirmSignOutTitle),
            content: Text(loc.confirmSignOutMessage),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(loc.cancel),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(loc.signOut),
              ),
            ],
          ),
    );
    if (confirmed != true) return;

    await session.signOut();
    if (!mounted) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = SessionScope.of(context).profile;
    final loc = AppLocalizations.of(context);
    final displayName =
        (profile?.displayName ?? '').trim().isEmpty
            ? loc.guest
            : profile!.displayName;
    final email = profile?.email ?? '';

    return Container(
      margin: const EdgeInsets.only(right: 60),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.only(
          bottomRight: Radius.circular(30),
          topRight: Radius.circular(30),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withAlpha((0.2 * 255).toInt()),
            spreadRadius: 2,
            blurRadius: 5,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      padding: const EdgeInsets.only(left: 15, right: 5, top: 20),
      child: Material(
        type: MaterialType.transparency,
        child: ListView(
          padding: EdgeInsets.zero,
          physics: const BouncingScrollPhysics(),
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 5.0, bottom: 10.0),
              child: ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(40),
                  child: Image.asset(
                    'images/c3.png',
                    width: 50,
                    height: 50,
                    fit: BoxFit.cover,
                  ),
                ),
                title: Text(
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
                subtitle: Text(
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            buildMenuItem(
              title: loc.homepage,
              icon: Icons.home_outlined,
              onTap: () => navigateTo(const HomePage()),
            ),
            buildMenuItem(
              title: loc.myCases,
              icon: Icons.folder_copy_outlined,
              onTap: () => navigateTo(const MyCasesScreen()),
            ),
            buildMenuItem(
              title: loc.popularLawyers,
              icon: Icons.star_border,
              onTap: () => navigateTo(const PopularLawyersScreen()),
            ),
            buildMenuItem(
              title: loc.topLawyers,
              icon: Icons.workspace_premium_outlined,
              onTap:
                  () => navigateTo(
                    PopularLawyersScreen(onlyTop: true, title: loc.topLawyers),
                  ),
            ),
            buildMenuItem(
              title: loc.search,
              icon: Icons.search,
              onTap: () => navigateTo(const SearchScreen()),
            ),
            buildMenuItem(
              title: loc.booking,
              icon: Icons.edit_calendar_outlined,
              onTap: () => navigateTo(const BookingScreen()),
            ),
            buildMenuItem(
              title: loc.myBookings,
              icon: Icons.receipt_long_outlined,
              onTap: () => navigateTo(const OrdersHistory()),
            ),
            buildMenuItem(
              title: loc.availability,
              icon: Icons.event_available_outlined,
              onTap:
                  () => navigateTo(const AvailabilityCalendarScheduleScreen()),
            ),
            buildMenuItem(
              title: loc.tasks,
              icon: Icons.task_alt_outlined,
              onTap: () => navigateTo(const TasksScreen()),
            ),
            buildMenuItem(
              title: loc.messages,
              icon: Icons.message_outlined,
              onTap: () => navigateTo(const ChatScreen()),
            ),
            buildMenuItem(
              title: loc.legalAiChatbot,
              icon: Icons.smart_toy_outlined,
              onTap: () => navigateTo(const LegalChatScreen()),
            ),
            buildMenuItem(
              title: loc.casePredictionTool,
              icon: Icons.online_prediction_outlined,
              onTap: () => navigateTo(const CasePredictionTool()),
            ),
            buildMenuItem(
              title: loc.documentReviewAi,
              icon: Icons.find_in_page_outlined,
              onTap: () => navigateTo(const DocumentReviewAI()),
            ),
            buildMenuItem(
              title: loc.favoriteLawyers,
              icon: Icons.favorite_border,
              onTap: () => navigateTo(const FavoriteScreen()),
            ),
            buildMenuItem(
              title: loc.bookmarks,
              icon: Icons.bookmark_border,
              onTap: () => navigateTo(const FavoriteScreen()),
            ),
            buildMenuItem(
              title: loc.earnings,
              icon: Icons.account_balance_outlined,
              onTap: () => navigateTo(const EarningsScreen()),
            ),
            buildMenuItem(
              title: loc.wallet,
              icon: Icons.account_balance_wallet_outlined,
              onTap: () => navigateTo(const WalletScreen()),
            ),
            buildMenuItem(
              title: loc.subscriptions,
              icon: Icons.subscriptions_outlined,
              onTap: () => navigateTo(const SubscriptionScreen()),
            ),
            buildMenuItem(
              title: loc.reviews,
              icon: Icons.rate_review_outlined,
              onTap: () => navigateTo(const Reviews()),
            ),
            const Divider(
              thickness: 0.8,
              indent: 10,
              endIndent: 10,
              height: 30,
            ),
            buildMenuItem(
              title: loc.profile,
              icon: Icons.person_outline,
              onTap: () => navigateTo(const ProfileScreen()),
            ),
            buildMenuItem(
              title: loc.settings,
              icon: Icons.settings_outlined,
              onTap: () => navigateTo(const Settings()),
            ),
            ListTile(
              onTap: _confirmSignOut,
              leading: const Icon(
                Icons.logout,
                color: Colors.redAccent,
                size: 22,
              ),
              title: Text(
                loc.logout,
                style: const TextStyle(
                  fontSize: 16,
                  color: Colors.redAccent,
                  fontWeight: FontWeight.w500,
                ),
              ),
              contentPadding: const EdgeInsets.only(left: 12.0),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget buildMenuItem({
    required String title,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    bool isSelected = title == selectedMenuItem;
    Color contentColor = isSelected ? Colors.white : Colors.black87;
    Color? tileColor = isSelected ? AppColors.buttonColor : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5.0, vertical: 1.0),
      child: Material(
        color: tileColor ?? Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: () {
            setState(() {
              selectedMenuItem = title;
            });
            Navigator.pop(context);
            onTap();
          },
          borderRadius: BorderRadius.circular(8),
          splashColor: Colors.teal.withAlpha((0.2 * 255).toInt()),
          highlightColor: Colors.teal.withAlpha((0.1 * 255).toInt()),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(icon, size: 22, color: contentColor),
                const SizedBox(width: 15),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      color: contentColor,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w400,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void navigateTo(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (context) => page));
  }
}
