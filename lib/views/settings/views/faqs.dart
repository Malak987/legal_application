import 'package:flutter/material.dart';

import '../../../config/app_brand_config.dart';
import '../../../constants/colors.dart';
import '../../../widgets/customapp_bar.dart';

class _FaqItem {
  const _FaqItem(this.qEn, this.aEn, this.qAr, this.aAr);
  final String qEn;
  final String aEn;
  final String qAr;
  final String aAr;
}

class FaqsScreen extends StatefulWidget {
  const FaqsScreen({super.key});

  @override
  State<FaqsScreen> createState() => _FaqsScreenState();
}

class _FaqsScreenState extends State<FaqsScreen> {
  bool? _arabicOverride;

  static const List<_FaqItem> _faqs = <_FaqItem>[
    _FaqItem(
      'What legal services does Samaha offer?',
      'Samaha Lawyers & Legal Consultants provides legal consultations and support across commercial and corporate law, civil and criminal matters, Sharia / personal status, arbitration, real estate, labor, and debt collection through Samaha Group divisions.',
      'ما الخدمات القانونية التي تقدمها سماحة؟',
      'تقدم سماحة للمحاماة والاستشارات القانونية استشارات ودعمًا في القانون التجاري والشركات والمسائل المدنية والجنائية والأحوال الشخصية والتحكيم والعقارات وقانون العمل وتحصيل الديون عبر أقسام سماحة جروب.',
    ),
    _FaqItem(
      'Does using the app create a lawyer-client relationship?',
      'No. Browsing the directory or requesting a booking does not create a formal retainer. An engagement begins only after Samaha confirms it under a separate engagement agreement.',
      'هل استخدام التطبيق ينشئ علاقة توكيل؟',
      'لا. تصفح الدليل أو طلب الحجز لا ينشئ علاقة توكيل رسمية؛ تبدأ العلاقة فقط بعد تأكيد سماحة لها بموجب اتفاقية مستقلة.',
    ),
    _FaqItem(
      'How do I book a consultation?',
      'Sign in, open Booking or choose a registered platform lawyer, select an available slot, and submit your request. Your appointment appears under My Bookings once recorded and is confirmed by our office.',
      'كيف أحجز استشارة؟',
      'سجّل الدخول، وافتح «حجز موعد» أو اختر محاميًا مسجلاً بالمنصة، وحدد موعدًا متاحًا ثم أرسل الطلب. يظهر حجزك ضمن «حجوزاتي» ويؤكده مكتبنا.',
    ),
    _FaqItem(
      'How do I reset my password?',
      'On the Login screen tap "Forgot password?", enter your account email, and open the reset link sent to your inbox. On iPhone and Android, the link opens Samaha Legal directly so you can choose a new password.',
      'كيف أستعيد كلمة المرور؟',
      'من شاشة الدخول اضغط «نسيت كلمة المرور؟»، وأدخل بريدك الإلكتروني، ثم افتح رابط الاستعادة المرسل إلى بريدك. على iPhone وAndroid يفتح الرابط تطبيق سماحة مباشرةً لتعيين كلمة مرور جديدة.',
    ),
    _FaqItem(
      'How does the Wallet work?',
      'The Wallet shows confirmed credits, debits, and refunds recorded by Samaha for legal services. Direct wallet credits are verified and recorded by our office; contact our office to settle an invoice or retainer.',
      'كيف تعمل المحفظة؟',
      'تعرض المحفظة الإضافات والخصومات والمبالغ المستردة المؤكدة والمسجلة لدى سماحة مقابل الخدمات القانونية. تُسجَّل الإضافات المباشرة للمحفظة بعد تحقق مكتبنا؛ تواصل مع المكتب لسداد فاتورة أو دفعة مقدمة.',
    ),
    _FaqItem(
      'Is my information secure?',
      'Yes. Data is transmitted over TLS and private records are protected by row-level access rules in Supabase, and your session token is kept in platform secure storage.',
      'هل بياناتي آمنة؟',
      'نعم. تُنقل البيانات عبر تشفير TLS وتُحمى السجلات الخاصة بقواعد وصول صارمة في Supabase، ويُحفظ رمز جلستك في التخزين الآمن للمنصة.',
    ),
    _FaqItem(
      'How do I update or delete my account?',
      'Open Profile → User Information to update your name, phone, or address. To permanently delete your account, sign-in access, and associated app records, open Profile → Delete Account and confirm with your current password. This cannot be undone.',
      'كيف أحدّث بياناتي أو أحذف حسابي؟',
      'افتح الملف الشخصي ← بيانات المستخدم لتحديث الاسم أو الهاتف أو العنوان. ولحذف حسابك وإمكانية الدخول والسجلات المرتبطة به في التطبيق نهائيًا، افتح الملف الشخصي ← حذف الحساب وأكّد بكلمة المرور الحالية. ولا يمكن التراجع عن ذلك.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isArabic = _arabicOverride ??
        Localizations.localeOf(context).languageCode == 'ar';

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppColors.bgColor,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 12,
                ),
                child: Column(
                  children: [
                    CustomAppBar(
                      text: isArabic ? 'الأسئلة الشائعة' : 'FAQs',
                      text1: AppBrandConfig.appNameEn,
                      trailing: IconButton(
                        tooltip: isArabic ? 'English' : 'العربية',
                        onPressed: () =>
                            setState(() => _arabicOverride = !isArabic),
                        icon: const Icon(Icons.language, color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.separated(
                        itemCount: _faqs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final item = _faqs[index];
                          return Card(
                            color: Colors.white,
                            elevation: 1,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: ExpansionTile(
                              tilePadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 4,
                              ),
                              title: Text(
                                isArabic ? item.qAr : item.qEn,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                  color: AppColors.text1Color,
                                ),
                              ),
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    0,
                                    14,
                                    14,
                                  ),
                                  child: Align(
                                    alignment: isArabic
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    child: Text(
                                      isArabic ? item.aAr : item.aEn,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        height: 1.6,
                                        color: AppColors.text2Color,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.buttonColor,
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: () => AppBrandConfig.emailSupport(
                          context,
                          subject: 'Samaha Legal App Question',
                        ),
                        icon: const Icon(Icons.mail_outline),
                        label: Text(
                          isArabic ? 'أرسل سؤالك للدعم' : 'Submit your Question',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
