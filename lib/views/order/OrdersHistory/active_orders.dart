import 'package:flutter/material.dart';

import '../../../constants/colors.dart';
import '../../../services/api_client.dart';
import '../../../state/session_scope.dart';
import '../../../utils/app_localizations.dart';
import '../../../utils/currency_formatter.dart';
import '../../../utils/date_time_formatter.dart';
import '../../../widgets/customapp_bar.dart';

/// Current bookings loaded from the caller-scoped bookings API.
class ActiveOrders extends StatefulWidget {
  const ActiveOrders({super.key});

  @override
  State<ActiveOrders> createState() => _ActiveOrdersState();
}

class _ActiveOrdersState extends State<ActiveOrders> {
  late Future<List<Map<String, dynamic>>> _bookings;
  bool _loaded = false;
  final Set<String> _cancelling = <String>{};

  @override
  void initState() {
    super.initState();
    _bookings = Future.value(const <Map<String, dynamic>>[]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _reload();
  }

  Future<void> _reload() {
    final future = SessionScope.read(context).repository.fetchBookings().then(
      (rows) => rows.where(_isCurrent).toList(growable: false),
    );
    setState(() {
      _bookings = future;
    });
    return future.then<void>((_) {}, onError: (_) {});
  }

  static bool _isCurrent(Map<String, dynamic> booking) {
    final status = _text(booking['status']).toLowerCase();
    return status != 'completed' && status != 'cancelled';
  }

  Future<void> _cancel(Map<String, dynamic> booking) async {
    final id = _text(booking['id']);
    if (id.isEmpty) {
      _showMessage('This booking has no usable ID and cannot be cancelled.');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Cancel booking?'),
            content: const Text('This will cancel the selected appointment.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Keep booking'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Cancel booking'),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _cancelling.add(id));
    try {
      await SessionScope.read(
        context,
      ).repository.updateBookingStatus(id, 'Cancelled');
      if (!mounted) return;
      _showMessage('Booking cancelled.');
      await _reload();
    } catch (error) {
      if (!mounted) return;
      final message =
          error is ApiException ? error.message : 'Please try again.';
      _showMessage('Could not cancel booking: $message');
    } finally {
      if (mounted) setState(() => _cancelling.remove(id));
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CustomAppBar(text: loc.activeBookings, text1: ''),
              const SizedBox(height: 16),
              Expanded(
                child: FutureBuilder<List<Map<String, dynamic>>>(
                  future: _bookings,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      final error = snapshot.error;
                      final detail =
                          error is ApiException
                              ? error.message
                              : loc.t(
                                'Please try again.',
                                'يُرجى المحاولة مرة أخرى.',
                              );
                      return _BookingMessage(
                        icon: Icons.error_outline,
                        title: loc.t(
                          'Could not load bookings',
                          'تعذّر تحميل الحجوزات',
                        ),
                        detail: detail,
                        onRetry: _reload,
                      );
                    }

                    final bookings =
                        snapshot.data ?? const <Map<String, dynamic>>[];
                    if (bookings.isEmpty) {
                      return _BookingMessage(
                        icon: Icons.event_available_outlined,
                        title: loc.noActiveBookings,
                        detail: loc.t(
                          'New and upcoming appointments will appear here.',
                          'ستظهر المواعيد الجديدة والقادمة هنا.',
                        ),
                      );
                    }

                    return RefreshIndicator(
                      onRefresh: _reload,
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: bookings.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final booking = bookings[index];
                          final id = _text(booking['id']);
                          final rawStatus = _text(booking['status']);
                          final status = loc.localizeStatus(rawStatus);
                          final isCancelling = _cancelling.contains(id);
                          return Card(
                            color: Colors.white,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                children: [
                                  _BookingSummary(booking: booking),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Chip(
                                        label: Text(
                                          status.isEmpty
                                              ? loc.t(
                                                'Status unknown',
                                                'الحالة غير معروفة',
                                              )
                                              : status,
                                        ),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      const Spacer(),
                                      TextButton.icon(
                                        onPressed:
                                            isCancelling
                                                ? null
                                                : () => _cancel(booking),
                                        icon:
                                            isCancelling
                                                ? const SizedBox(
                                                  height: 16,
                                                  width: 16,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                )
                                                : const Icon(
                                                  Icons.event_busy_outlined,
                                                ),
                                        label: Text(loc.cancel),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookingSummary extends StatelessWidget {
  const _BookingSummary({required this.booking});

  final Map<String, dynamic> booking;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final language = loc.language;
    final lawyerName = _text(booking['lawyerName']);
    final date = _text(booking['date']);
    final time = _text(booking['time']);
    final dateTime = AppTimeFormatter.formatDateAndTime(
      date,
      time,
      language: language,
    );
    final hoursRaw = (booking['hours'] as num?)?.toInt() ?? 1;
    final hoursStr = loc.hoursCount(hoursRaw);
    final price = _text(booking['totalPrice']);
    final formattedPrice =
        price.isEmpty
            ? ''
            : CurrencyFormatter.format(price, language: language);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const CircleAvatar(
          backgroundColor: AppColors.bgColor,
          child: Icon(Icons.person_outline, color: AppColors.buttonColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                lawyerName.isEmpty ? loc.t('Lawyer', 'المحامي') : lawyerName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (dateTime.isNotEmpty) Text(dateTime),
              if (hoursStr.isNotEmpty || formattedPrice.isNotEmpty)
                Text(
                  [
                    if (hoursStr.isNotEmpty) hoursStr,
                    if (formattedPrice.isNotEmpty) formattedPrice,
                  ].join(' • '),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BookingMessage extends StatelessWidget {
  const _BookingMessage({
    required this.icon,
    required this.title,
    required this.detail,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: AppColors.text3Color),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(detail, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _text(dynamic value) => value?.toString().trim() ?? '';
