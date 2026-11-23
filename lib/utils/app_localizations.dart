import 'package:flutter/material.dart';

/// Centralized bilingual UI string definitions for the Legal Services App.
class AppLocalizations {
  const AppLocalizations(this.language);

  final String language;
  bool get isArabic => language == 'ar';

  String t(String en, String ar) => isArabic ? ar : en;

  static AppLocalizations of(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    return AppLocalizations(language);
  }

  // ---- Navigation & Drawer ----
  String get appTitle => t('Legal Services App', 'تطبيق الخدمات القانونية');
  String get homepage => t('Homepage', 'الرئيسية');
  String get myCases => t('My Cases', 'قضاياي');
  String get popularLawyers => t('Popular Lawyers', 'أبرز المحامين');
  String get topLawyers => t('Top Lawyers', 'أعلى المحامين تقييمًا');
  String get search => t('Search', 'البحث');
  String get booking => t('Booking', 'الحجز');
  String get myBookings => t('My Bookings', 'حجوزاتي');
  String get availability => t('Availability', 'المواعيد المتاحة');
  String get tasks => t('Tasks', 'المهام');
  String get messages => t('Messages', 'الرسائل');
  String get legalAiChatbot => t('Legal AI Chatbot', 'المستشار الذكي');
  String get casePredictionTool =>
      t('Case Prediction Tool', 'أداة توقع القضية');
  String get documentReviewAi =>
      t('Document Review AI', 'مراجعة المستندات بالذكاء الاصطناعي');
  String get favoriteLawyers => t('Favorite Lawyers', 'المحامون المفضلون');
  String get bookmarks => t('Bookmarks', 'المحفوظات');
  String get earnings => t('Earnings', 'الأرباح');
  String get wallet => t('Wallet', 'المحفظة');
  String get subscriptions => t('Subscriptions', 'الاشتراكات');
  String get reviews => t('Reviews', 'التقييمات');
  String get profile => t('Profile', 'الملف الشخصي');
  String get settings => t('Settings', 'الإعدادات');
  String get logout => t('Logout', 'تسجيل الخروج');
  String get signOut => t('Sign Out', 'تسجيل الخروج');
  String get guest => t('Guest', 'زائر');
  String get confirmSignOutTitle => t('Sign out', 'تسجيل الخروج');
  String get confirmSignOutMessage => t(
    'Do you want to sign out of this account?',
    'هل تريد تسجيل الخروج من هذا الحساب؟',
  );
  String get cancel => t('Cancel', 'إلغاء');

  // ---- Home & Catalogue ----
  String get findLawyerHint =>
      t('Search lawyers, specialties...', 'ابحث عن المحامين والتخصصات...');
  String get seeAll => t('See all', 'عرض الكل');
  String get categories => t('Categories', 'الأقسام');
  String get allCategories => t('All categories', 'كل الأقسام');

  // ---- Lawyer Details ----
  String get aboutLawyer => t('About Lawyer', 'عن المحامي');
  String get detailsAndAvailability =>
      t('Details & Availability', 'التفاصيل والمواعيد');
  String get aboutYourAppointment =>
      t('About your appointment', 'تفاصيل الموعد');
  String get bookAppointment => t('Book Appointment', 'حجز موعد');
  String get contactForPricing =>
      t('Contact for pricing', 'التواصل لتحديد السعر');
  String get experience => t('Experience', 'الخبرة');
  String get specialty => t('Specialty', 'التخصص');
  String get newLawyer => t('New', 'جديد');
  String reviewCount(int count) => t(
    '$count ${count == 1 ? "review" : "reviews"}',
    '$count ${count == 1 ? "تقييم" : "تقييمات"}',
  );

  // ---- Booking & Availability ----
  String get confirmBooking => t('Confirm Booking', 'تأكيد الحجز');
  String get bookingInProgress => t('Booking…', 'جارٍ الحجز…');
  String availableSlotsFor(String date) =>
      t('Available slots for $date', 'المواعيد المتاحة لـ $date');
  String get duration => t('Duration', 'المدة');
  String totalFor(String amount, String hoursStr) =>
      t('Total: $amount for $hoursStr', 'الإجمالي: $amount لـ $hoursStr');
  String hoursCount(int hours) => t(
    '$hours ${hours == 1 ? "hour" : "hours"}',
    '$hours ${hours == 1 ? "ساعة" : "ساعات"}',
  );
  String get pickDate => t('Pick a date', 'اختر تاريخًا');
  String get pickDateDetail => t(
    'Days with a dot have published availability.',
    'الأيام المميزة بنقطة بها مواعيد متاحة للنشر.',
  );
  String get noSlotsDate =>
      t('No slots on this date', 'لا تتوفر مواعيد في هذا اليوم');
  String get chooseAnotherDay =>
      t('Choose another day from the calendar.', 'اختر يومًا آخر من التقويم.');
  String get chooseLawyer => t('Choose a lawyer', 'اختر محاميًا');
  String get booked => t('(booked)', '(محجوز)');

  // ---- Bookings History ----
  String get activeBookings => t('Active Bookings', 'الحجوزات النشطة');
  String get completedBookings => t('Completed Bookings', 'الحجوزات المكتملة');
  String get cancelledBookings => t('Cancelled Bookings', 'الحجوزات الملغاة');
  String get statusPending => t('Pending', 'قيد الانتظار');
  String get statusConfirmed => t('Confirmed', 'مؤكد');
  String get statusCompleted => t('Completed', 'مكتمل');
  String get statusCancelled => t('Cancelled', 'ملغى');
  String get rate => t('Rate', 'تقييم');
  String get reBook => t('Re-Book', 'إعادة الحجز');
  String get keepBooking => t('Keep booking', 'الإبقاء على الحجز');
  String get cancelBookingQuestion => t('Cancel booking?', 'إلغاء الحجز؟');
  String get cancelBookingConfirmMessage => t(
    'This will cancel the selected appointment.',
    'سيتم إلغاء الموعد المحدد.',
  );
  String get bookingCancelledSuccess =>
      t('Booking cancelled.', 'تم إلغاء الحجز.');
  String get noActiveBookings =>
      t('No active bookings', 'لا تتوفر حجوزات نشطة');
  String get noCompletedBookings =>
      t('No completed bookings yet', 'لا تتوفر حجوزات مكتملة بعد');
  String get noCancelledBookings =>
      t('No cancelled bookings', 'لا تتوفر حجوزات ملغاة');

  // ---- Messages & Chat ----
  String get searchMessages => t('Search messages', 'البحث في الرسائل');
  String get newMessage => t('New message', 'رسالة جديدة');
  String get noMessagesYet => t('No messages yet', 'لا تتوفر رسائل بعد');
  String get typeMessage => t('Type a message...', 'اكتب رسالة...');

  // ---- Profile & Settings ----
  String get userInfo => t('User Information', 'بيانات المستخدم');
  String get addressBook => t('Address Book', 'دفتر العناوين');
  String get changePassword => t('Change Password', 'تغيير كلمة المرور');
  String get deleteAccount => t('Delete Account', 'حذف الحساب');
  String get notifications => t('Notifications', 'الإشعارات');
  String get privacyPolicy => t('Privacy Policy', 'سياسة الخصوصية');
  String get termsOfService => t('Terms Of Service', 'شروط الخدمة');
  String get faq => t('FAQ', 'الأسئلة الشائعة');

  // ---- Wallet & Earnings ----
  String get currentBalance => t('Current Balance', 'الرصيد الحالي');
  String get totalPaidEarnings =>
      t('Total Paid Earnings', 'إجمالي الأرباح المدفوعة');
  String get pendingPayout => t('Pending Payout', 'المستحقات المعلقة');
  String get topUp => t('Top Up', 'شحن الرصيد');
  String get recentTransactions =>
      t('Recent Transactions', 'المعاملات الأخيرة');

  // ---- Errors & Statuses ----
  String get retry => t('Retry', 'إعادة المحاولة');
  String get loading => t('Loading…', 'جارٍ التحميل…');
  String get errorOccurred => t(
    'An error occurred. Please try again.',
    'حدث خطأ. يُرجى المحاولة مرة أخرى.',
  );

  String localizeStatus(String rawStatus) {
    final lower = rawStatus.toLowerCase().trim();
    switch (lower) {
      case 'pending':
        return statusPending;
      case 'confirmed':
        return statusConfirmed;
      case 'completed':
        return statusCompleted;
      case 'cancelled':
        return statusCancelled;
      default:
        return rawStatus;
    }
  }
}
