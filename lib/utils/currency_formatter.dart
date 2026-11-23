import 'package:flutter/material.dart';

/// Centralized currency formatter for the Legal Services App.
///
/// Ensures amounts are consistently formatted in Egyptian Pounds (EGP):
/// - Arabic locale (`ar`): `450 ج.م`
/// - English locale (`en`): `450 EGP`
///
/// Handles string prices (e.g. "EGP 450", "450", "$450"), numeric amounts,
/// and ranges, preserving the underlying numeric value without hardcoding.
class CurrencyFormatter {
  const CurrencyFormatter._();

  /// Formats a numeric amount or string price into EGP for the given locale.
  static String format(dynamic amount, {required String language}) {
    if (amount == null) return '';
    final isArabic = language == 'ar';
    final egpSuffix = isArabic ? 'ج.م' : 'EGP';

    if (amount is num) {
      final formattedNum =
          amount % 1 == 0
              ? amount.toInt().toString()
              : amount.toStringAsFixed(2);
      return '$formattedNum $egpSuffix';
    }

    final raw = amount.toString().trim();
    if (raw.isEmpty) return '';

    // Non-numeric pricing status
    if (raw.contains('Contact') || raw.contains('تواصل')) {
      return isArabic ? 'التواصل لتحديد السعر' : 'Contact for pricing';
    }

    // Extract numbers from strings like "EGP 450", "$450", "450"
    final cleanNum =
        raw
            .replaceAll('EGP', '')
            .replaceAll('egp', '')
            .replaceAll('ج.م', '')
            .replaceAll('\$', '')
            .trim();

    final parsed = double.tryParse(cleanNum);
    if (parsed != null) {
      final formattedNum =
          parsed % 1 == 0
              ? parsed.toInt().toString()
              : parsed.toStringAsFixed(2);
      return '$formattedNum $egpSuffix';
    }

    return raw;
  }

  /// Convenience wrapper using [BuildContext].
  static String formatWithContext(dynamic amount, BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    return format(amount, language: language);
  }
}
