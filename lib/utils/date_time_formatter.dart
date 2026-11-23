import 'package:intl/intl.dart';

/// Centralized Date and Time formatter for the Legal Services App.
///
/// Ensures 12-hour clock times, date keys, and relative dates are formatted
/// correctly and legibly in both Arabic (RTL) and English (LTR).
class AppTimeFormatter {
  const AppTimeFormatter._();

  /// Formats minutes since midnight into a localized 12-hour time string.
  ///
  /// Examples:
  /// - `540` in `ar` -> `9:00 ص`
  /// - `810` in `ar` -> `1:30 م`
  /// - `540` in `en` -> `9:00 AM`
  /// - `810` in `en` -> `1:30 PM`
  static String formatMinutes(int minutes, {required String language}) {
    final hour24 = minutes ~/ 60;
    final rest = (minutes % 60).toString().padLeft(2, '0');
    var hour12 = hour24 % 12;
    if (hour12 == 0) hour12 = 12;

    if (language == 'ar') {
      final suffix = hour24 < 12 ? 'ص' : 'م';
      // \u200E forces LTR ordering for the numeric part so 9:00 precedes ص
      return '\u200E$hour12:$rest $suffix';
    } else {
      final suffix = hour24 < 12 ? 'AM' : 'PM';
      return '$hour12:$rest $suffix';
    }
  }

  /// Formats a clock string like `"09:00"`, `"14:30"`, `"9:00 AM"` for display.
  static String formatTimeString(String raw, {required String language}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    // Match 24h or 12h formats
    final match = RegExp(
      r'^(\d{1,2}):(\d{2})(?:\s*([ap])\.?m\.?)?$',
      caseSensitive: false,
    ).firstMatch(trimmed.toLowerCase());
    if (match != null) {
      var hours = int.parse(match.group(1)!);
      final minutes = int.parse(match.group(2)!);
      final meridiem = match.group(3);
      if (meridiem != null) {
        if (meridiem == 'p' && hours != 12) hours += 12;
        if (meridiem == 'a' && hours == 12) hours = 0;
      }
      return formatMinutes(hours * 60 + minutes, language: language);
    }

    return trimmed;
  }

  /// Formats a `YYYY-MM-DD` date string or [DateTime] into a localized date label.
  ///
  /// Examples:
  /// - `DateTime(2026, 11, 25)` in `ar` -> `25 نوفمبر 2026`
  /// - `DateTime(2026, 11, 25)` in `en` -> `Nov 25, 2026`
  static String formatDate(DateTime date, {required String language}) {
    if (language == 'ar') {
      return DateFormat('d MMMM yyyy', 'ar').format(date);
    }
    return DateFormat('MMM d, yyyy', 'en').format(date);
  }

  /// Formats date and time combined.
  static String formatDateAndTime(
    String dateStr,
    String timeStr, {
    required String language,
  }) {
    final parsedDate = DateTime.tryParse(dateStr);
    final formattedDate =
        parsedDate != null
            ? formatDate(parsedDate, language: language)
            : dateStr;
    final formattedTime = formatTimeString(timeStr, language: language);

    if (formattedDate.isEmpty) return formattedTime;
    if (formattedTime.isEmpty) return formattedDate;

    return '$formattedDate • $formattedTime';
  }
}
