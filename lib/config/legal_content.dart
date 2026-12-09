import 'brand_identity.dart';

class LegalSection {
  const LegalSection({
    required this.titleEn,
    required this.titleAr,
    required this.bodyEn,
    required this.bodyAr,
  });

  final String titleEn;
  final String titleAr;
  final String bodyEn;
  final String bodyAr;
}

/// Reviewed Samaha Legal policy text shared by the in-app legal reader.
/// The matching public web copies live in `legal_pages/privacy.html` and
/// `legal_pages/terms.html` (also copied into `admin_panel/web/` for Hosting).
class LegalContent {
  const LegalContent._();

  static const String privacyIntroEn =
      'This Privacy Policy explains how ${BrandIdentity.legalEntityEn} ("Samaha", "we", "us") collects, uses, protects, and deletes personal data when you use the Samaha Legal mobile application (the "App"). Our handling of personal data is subject to the applicable laws of the United Arab Emirates.';
  static const String privacyIntroAr =
      'توضح سياسة الخصوصية هذه كيف تقوم ${BrandIdentity.legalEntityAr} («سماحة» أو «نحن») بجمع البيانات الشخصية واستخدامها وحمايتها وحذفها عند استخدامك لتطبيق سماحة القانوني («التطبيق»). وتخضع معالجتنا للبيانات الشخصية للقوانين المعمول بها في دولة الإمارات العربية المتحدة.';

  static const List<LegalSection> privacySections = <LegalSection>[
    LegalSection(
      titleEn: '1. Information We Collect',
      titleAr: '١. البيانات التي نجمعها',
      bodyEn:
          '• Account and contact details: full name, email address, optional phone number and address.\n'
          '• Service records: consultation bookings, case details you or your assigned lawyer record, notifications, reviews, wallet and subscription records confirmed by our office.\n'
          '• Communications: messages exchanged with your lawyer inside the App.\n'
          '• Technical session data: authentication tokens required to keep your account signed in securely.\n\n'
          'We do not collect advertising identifiers, contact lists, precise background location, or payment card numbers inside the App.',
      bodyAr:
          '• بيانات الحساب والتواصل: الاسم الكامل، البريد الإلكتروني، ورقم الهاتف والعنوان الاختياريان.\n'
          '• سجلات الخدمة: حجوزات الاستشارات، وبيانات القضايا التي تسجلها أنت أو المحامي المكلّف، والإشعارات، والتقييمات، وسجلات المحفظة والباقات المؤكدة من مكتبنا.\n'
          '• المراسلات: الرسائل المتبادلة مع محاميك داخل التطبيق.\n'
          '• بيانات الجلسة التقنية: رموز المصادقة اللازمة لإبقاء حسابك مسجلاً بأمان.\n\n'
          'لا نجمع معرّفات إعلانية أو جهات اتصالك أو موقعك الجغرافي الدقيق في الخلفية أو أرقام بطاقات الدفع داخل التطبيق.',
    ),
    LegalSection(
      titleEn: '2. How We Use Your Information',
      titleAr: '٢. كيف نستخدم بياناتك',
      bodyEn:
          'We use personal data only to:\n'
          '• Create and secure your account and verify your identity.\n'
          '• Arrange consultations, manage assigned cases, deliver in-app messages and notifications, and maintain accurate accounting/retainer records.\n'
          '• Respond to support requests, prevent unauthorized access, and meet applicable legal and professional obligations.',
      bodyAr:
          'نستخدم البيانات الشخصية فقط من أجل:\n'
          '• إنشاء حسابك وتأمينه والتحقق من هويتك.\n'
          '• ترتيب الاستشارات وإدارة القضايا المسندة وتسليم الرسائل والإشعارات داخل التطبيق والاحتفاظ بسجلات مالية وأتعاب دقيقة.\n'
          '• الرد على طلبات الدعم ومنع الوصول غير المصرح به والوفاء بالالتزامات القانونية والمهنية المعمول بها.',
    ),
    LegalSection(
      titleEn: '3. Storage, Security, and Sharing',
      titleAr: '٣. التخزين والأمان والمشاركة',
      bodyEn:
          'Application data is hosted on Supabase (PostgreSQL, Auth, and Realtime) in the EU (eu-west-1) using TLS encryption in transit and row-level security rules that restrict private records to authorized participants. Your session refresh token is stored in platform secure storage (iOS Keychain or Android Keystore-backed encrypted storage).\n\n'
          'We do not sell or rent personal data. Data is shared only with: (a) Samaha staff and the lawyer assigned to your matter on a need-to-know basis; (b) our hosting infrastructure provider (Supabase) acting to provide the App; and (c) courts, regulators, or authorities where disclosure is required by applicable law.',
      bodyAr:
          'تُستضاف بيانات التطبيق لدى Supabase في الاتحاد الأوروبي (eu-west-1) باستخدام تشفير TLS أثناء النقل وقواعد أمان على مستوى الصفوف تقصر السجلات الخاصة على الأطراف المخوّلة. ويُحفظ رمز تحديث الجلسة في التخزين الآمن للمنصة (iOS Keychain أو التخزين المشفّر المدعوم بـ Android Keystore).\n\n'
          'لا نبيع البيانات الشخصية ولا نؤجرها. لا تُشارك البيانات إلا مع: (أ) فريق سماحة والمحامي المكلّف بقضيتك بقدر الحاجة؛ (ب) مزوّد استضافة البنية التحتية (Supabase) لتشغيل التطبيق؛ و(ج) المحاكم أو الجهات التنظيمية عندما يوجب القانون المعمول به ذلك.',
    ),
    LegalSection(
      titleEn: '4. Account Deletion',
      titleAr: '٤. حذف الحساب',
      bodyEn:
          'You can delete your account directly inside the App via Profile → Delete Account (or Settings → Delete Account) after confirming your current password. Deleting your account permanently revokes your sign-in credentials and active sessions and permanently deletes your profile, favorite lawyers, consultation bookings, case records, in-app conversations, and wallet/transaction records under our current database deletion policy. This action cannot be undone.\n\n'
          'Accounts linked to a public lawyer profile or pending lawyer onboarding must have those records reassigned or resolved by our office before deletion; the App will inform you if office action is required, and you can contact ${BrandIdentity.supportEmail}.',
      bodyAr:
          'يمكنك حذف حسابك مباشرةً من داخل التطبيق عبر الملف الشخصي ← حذف الحساب (أو الإعدادات ← حذف الحساب) بعد تأكيد كلمة المرور الحالية. يؤدي حذف الحساب إلى إلغاء بيانات الدخول والجلسات النشطة نهائيًا، وحذف ملفك الشخصي والمحامين المفضلين وحجوزات الاستشارات وسجلات القضايا والمحادثات داخل التطبيق وسجلات المحفظة والمعاملات نهائيًا وفق سياسة الحذف الحالية لقاعدة البيانات. ولا يمكن التراجع عن هذا الإجراء.\n\n'
          'أما الحسابات المرتبطة بملف محامٍ عام أو بدعوة انضمام محامٍ قيد الانتظار فيجب أن يعيد المكتب إسناد تلك السجلات أو يعالج حالتها قبل الحذف؛ وسيخطرك التطبيق إذا لزم تدخل المكتب، ويمكنك التواصل عبر ${BrandIdentity.supportEmail}.',
    ),
    LegalSection(
      titleEn: '5. Your Rights and Inquiries',
      titleAr: '٥. حقوقك والاستفسارات',
      bodyEn:
          'Subject to applicable law, you may contact us to inquire about access to your personal data, correction of inaccurate data (also available in Profile → User Information), or deletion of your account. To submit an inquiry, contact ${BrandIdentity.supportEmail}.',
      bodyAr:
          'مع مراعاة القانون المعمول به، يمكنك التواصل معنا للاستفسار عن الوصول إلى بياناتك الشخصية أو تصحيح البيانات غير الدقيقة (متاح أيضًا من الملف الشخصي ← بيانات المستخدم) أو حذف حسابك. لتقديم أي استفسار، تواصل معنا على ${BrandIdentity.supportEmail}.',
    ),
    LegalSection(
      titleEn: '6. Age Requirement and Policy Updates',
      titleAr: '٦. السن المسموح به وتحديثات السياسة',
      bodyEn:
          'The App is intended for users aged 18 and older and is not directed to children. We do not knowingly collect personal data from children. If we make material changes to this Policy, we will update the effective date and notify users through the App or our website.',
      bodyAr:
          'التطبيق مخصص للمستخدمين البالغين ١٨ عامًا فأكثر وغير موجّه للأطفال، ولا نجمع بيانات الأطفال عن علم. وعند إجراء تغييرات جوهرية على هذه السياسة، سنحدّث تاريخ السريان ونُخطر المستخدمين عبر التطبيق أو موقعنا الإلكتروني.',
    ),
    LegalSection(
      titleEn: '7. Contact Us',
      titleAr: '٧. تواصل معنا',
      bodyEn:
          'Privacy Inquiries\n'
          '${BrandIdentity.legalEntityEn}\n'
          'Email: ${BrandIdentity.supportEmail}\n'
          'Phone: ${BrandIdentity.supportPhoneDisplay}\n'
          'WhatsApp: ${BrandIdentity.mobileWhatsAppDisplay}\n'
          'Website: ${BrandIdentity.websiteUrl}\n'
          'Dubai, United Arab Emirates',
      bodyAr:
          'استفسارات الخصوصية\n'
          '${BrandIdentity.legalEntityAr}\n'
          'البريد الإلكتروني: ${BrandIdentity.supportEmail}\n'
          'الهاتف: ${BrandIdentity.supportPhoneDisplay}\n'
          'واتساب: ${BrandIdentity.mobileWhatsAppDisplay}\n'
          'الموقع الإلكتروني: ${BrandIdentity.websiteUrl}\n'
          'دبي، الإمارات العربية المتحدة',
    ),
  ];

  static const String termsIntroEn =
      'These Terms of Service ("Terms") govern your access to and use of the Samaha Legal mobile application (the "App") operated by ${BrandIdentity.legalEntityEn} ("Samaha", "we", "us"). By creating an account or using the App, you agree to these Terms and our Privacy Policy.';
  static const String termsIntroAr =
      'تحكم شروط الخدمة هذه («الشروط») وصولك إلى تطبيق سماحة القانوني («التطبيق») واستخدامك له، والذي تديره ${BrandIdentity.legalEntityAr} («سماحة» أو «نحن»). بإنشائك حسابًا أو استخدامك للتطبيق، فإنك توافق على هذه الشروط وعلى سياسة الخصوصية الخاصة بنا.';

  static const List<LegalSection> termsSections = <LegalSection>[
    LegalSection(
      titleEn: '1. Eligibility and Your Account',
      titleAr: '١. الأهلية وحسابك',
      bodyEn:
          'You must be at least 18 years old and legally capable of entering into these Terms. You agree to provide accurate registration information, keep your password confidential, and notify us promptly at ${BrandIdentity.supportEmail} if you suspect unauthorized access. You are responsible for activity performed through your account.',
      bodyAr:
          'يجب ألا يقل عمرك عن ١٨ عامًا وأن تكون أهلاً قانونيًا للالتزام بهذه الشروط. وتوافق على تقديم بيانات تسجيل صحيحة، والحفاظ على سرية كلمة المرور، وإخطارنا فورًا على ${BrandIdentity.supportEmail} عند الاشتباه في أي وصول غير مصرح به. وتتحمل مسؤولية الأنشطة التي تتم عبر حسابك.',
    ),
    LegalSection(
      titleEn: '2. Scope of Services and No Automatic Retainer',
      titleAr: '٢. نطاق الخدمات وعدم انعقاد التوكيل تلقائيًا',
      bodyEn:
          'The App provides a published directory of Samaha Group divisions, access to registered platform lawyers, consultation booking requests, case-status tracking, and messaging with assigned lawyers. Browsing the directory or submitting a booking request does not by itself create a lawyer-client retainer. A formal engagement arises only when accepted and confirmed by Samaha under a separate engagement agreement.',
      bodyAr:
          'يوفر التطبيق دليلاً منشورًا لأقسام سماحة جروب، والوصول إلى المحامين المسجلين بالمنصة، وطلبات حجز الاستشارات، ومتابعة حالة القضايا، والمراسلة مع المحامين المكلّفين. إن تصفح الدليل أو إرسال طلب حجز لا ينشئ بمفرده علاقة توكيل بين المحامي والعميل؛ ولا تنشأ علاقة التعاقد الرسمية إلا بقبولها وتأكيدها من سماحة بموجب اتفاقية خدمات مستقلة.',
    ),
    LegalSection(
      titleEn: '3. Consultations, Fees, and Wallet',
      titleAr: '٣. الاستشارات والأتعاب والمحفظة',
      bodyEn:
          'Consultation times remain requests until confirmed. Legal fees, retainers, and service packages relate to real-world professional legal services arranged with our office. The in-app wallet displays confirmed credits, debits, and refunds recorded by Samaha; the App does not sell digital coins or content and does not collect card details. Cancellation and refund eligibility for confirmed legal appointments is communicated by our office at booking confirmation.',
      bodyAr:
          'تظل مواعيد الاستشارة طلبات حتى يتم تأكيدها. تتعلق الأتعاب والمبالغ المقدمة وباقات الخدمات بخدمات قانونية مهنية واقعية تُرتب مع مكتبنا. تعرض المحفظة داخل التطبيق الإضافات والخصومات والمبالغ المستردة المؤكدة والمسجلة لدى سماحة؛ ولا يبيع التطبيق عملات أو محتوى رقميًا ولا يجمع بيانات البطاقات البنكية. وتوضح إدارة المكتب شروط الإلغاء والاسترداد عند تأكيد الحجز.',
    ),
    LegalSection(
      titleEn: '4. Acceptable Use and Submitted Content',
      titleAr: '٤. الاستخدام المقبول والمحتوى المُرسل',
      bodyEn:
          'You agree not to misuse the App, attempt unauthorized access, interfere with security or availability, impersonate another person, submit malware, or use the App for unlawful purposes. You represent that you are legally authorized to share any content or personal data of third parties that you submit through the App.',
      bodyAr:
          'توافق على عدم إساءة استخدام التطبيق، أو محاولة الوصول غير المصرح به، أو تعطيل الأمان أو التوافر، أو انتحال شخصية الغير، أو إرسال برمجيات ضارة، أو استخدام التطبيق لأغراض غير قانونية. وتقر بأنك مخوّل قانونًا بمشاركة أي محتوى أو بيانات شخصية لأطراف ثالثة ترسلها عبر التطبيق.',
    ),
    LegalSection(
      titleEn: '5. Intellectual Property and Third-Party Links',
      titleAr: '٥. الملكية الفكرية وروابط الأطراف الثالثة',
      bodyEn:
          'The App, Samaha trademarks, design, and original content are owned by Samaha Group or its licensors and protected by intellectual-property laws. You receive a personal, non-exclusive, non-transferable, revocable license to use the App on devices you own or control in accordance with these Terms and the applicable app-store usage rules. External websites opened from the App (including maps and published websites) are governed by their own terms and privacy policies.',
      bodyAr:
          'التطبيق وعلامات سماحة التجارية وتصميمه ومحتواه الأصلي مملوكة لسماحة جروب أو مانحي تراخيصها ومحمية بقوانين الملكية الفكرية. ونمنحك ترخيصًا شخصيًا غير حصري وغير قابل للنقل وقابلاً للإلغاء لاستخدام التطبيق على الأجهزة التي تملكها أو تتحكم بها وفقًا لهذه الشروط وقواعد استخدام متجر التطبيقات المعني. وتخضع المواقع الخارجية التي تُفتح من التطبيق لشروطها وسياسات خصوصيتها الخاصة.',
    ),
    LegalSection(
      titleEn: '6. Disclaimers and Limitation of Liability',
      titleAr: '٦. إخلاء المسؤولية وحدودها',
      bodyEn:
          'To the maximum extent permitted by applicable law, the App and its published directory content are provided on an "as is" and "as available" basis without warranties of uninterrupted or error-free operation. Nothing in these Terms limits liability that cannot be excluded under UAE law or affects the professional duties owed under a signed legal engagement with Samaha.',
      bodyAr:
          'إلى أقصى حد يسمح به القانون المعمول به، يُقدَّم التطبيق ومحتوى الدليل المنشور فيه «كما هما» و«حسب التوافر» دون ضمانات بعمل متواصل أو خالٍ من الأخطاء. ولا يحد أي بند في هذه الشروط من المسؤولية التي لا يجوز استثناؤها بموجب القانون الإماراتي، ولا يمس الواجبات المهنية الناشئة عن اتفاقية خدمات قانونية موقعة مع سماحة.',
    ),
    LegalSection(
      titleEn: '7. Termination and Account Deletion',
      titleAr: '٧. الإنهاء وحذف الحساب',
      bodyEn:
          'You may stop using the App and delete your account at any time from Profile → Delete Account. We may suspend access where necessary to protect security, comply with law, or prevent abuse. Account deletion permanently revokes sign-in access and deletes your app records as described in our Privacy Policy.',
      bodyAr:
          'يمكنك التوقف عن استخدام التطبيق وحذف حسابك في أي وقت من الملف الشخصي ← حذف الحساب. ويجوز لنا تعليق الوصول عند الضرورة لحماية الأمان أو الامتثال للقانون أو منع إساءة الاستخدام. ويؤدي حذف الحساب إلى إلغاء الوصول نهائيًا وحذف سجلاتك في التطبيق على النحو الموضح في سياسة الخصوصية.',
    ),
    LegalSection(
      titleEn: '8. Governing Law and Changes',
      titleAr: '٨. القانون الحاكم والتعديلات',
      bodyEn:
          'These Terms are governed by ${BrandIdentity.governingLawEn}, without regard to conflict-of-law rules. If we make material changes, we will provide notice in the App or on our website and update the effective date. Continued use after the effective date constitutes acceptance of the updated Terms.',
      bodyAr:
          'تخضع هذه الشروط لأحكام ${BrandIdentity.governingLawAr} دون اعتداد بقواعد تنازع القوانين. وعند إجراء تعديلات جوهرية، سنقدم إخطارًا عبر التطبيق أو موقعنا الإلكتروني مع تحديث تاريخ السريان، ويُعد استمرارك في الاستخدام بعد تاريخ السريان قبولاً للشروط المعدّلة.',
    ),
    LegalSection(
      titleEn: '9. Apple App Store Terms',
      titleAr: '٩. شروط متجر Apple App Store',
      bodyEn:
          'Where you downloaded the App from the Apple App Store: (a) these Terms are between you and Samaha only, not Apple, and Samaha is solely responsible for the App and its content; (b) Apple has no obligation to furnish maintenance or support for the App; (c) in the event of any failure of the App to conform to an applicable warranty, you may notify Apple and Apple may refund the purchase price (if any), and to the maximum extent permitted by law Apple has no other warranty obligation; (d) Samaha, not Apple, is responsible for addressing claims relating to the App, including product liability, legal/regulatory non-conformity, consumer-protection claims, and third-party intellectual-property claims; (e) you represent that you are not located in a country subject to a U.S. Government embargo or designated as "terrorist supporting" and are not on a U.S. Government restricted-party list; and (f) Apple and its subsidiaries are third-party beneficiaries of these Terms and may enforce them against you.',
      bodyAr:
          'إذا حمّلت التطبيق من Apple App Store: (أ) تُبرم هذه الشروط بينك وبين سماحة فقط وليس مع Apple، وتتحمل سماحة وحدها المسؤولية عن التطبيق ومحتواه؛ (ب) لا تلتزم Apple بتقديم صيانة أو دعم للتطبيق؛ (ج) عند إخفاق التطبيق في الالتزام بضمان سارٍ، يمكنك إخطار Apple لرد سعر الشراء (إن وجد)، ولا تتحمل Apple أي التزام ضمان آخر في الحدود التي يسمح بها القانون؛ (د) تتحمل سماحة — لا Apple — مسؤولية معالجة المطالبات المتعلقة بالتطبيق بما فيها مسؤولية المنتج وعدم المطابقة القانونية وحماية المستهلك ومطالبات الملكية الفكرية؛ (هـ) تقر بأنك لا تقيم في دولة خاضعة لحظر حكومي أمريكي ولا مدرج في قوائم الأطراف المقيدة أمريكيًا؛ و(و) تُعد Apple والشركات التابعة لها مستفيدين خارجيين من هذه الشروط ويحق لهم إنفاذها.',
    ),
    LegalSection(
      titleEn: '10. Contact Us',
      titleAr: '١٠. تواصل معنا',
      bodyEn:
          '${BrandIdentity.legalEntityEn}\n'
          'Email: ${BrandIdentity.supportEmail}\n'
          'Phone: ${BrandIdentity.supportPhoneDisplay}\n'
          'Website: ${BrandIdentity.websiteUrl}\n'
          'Dubai, United Arab Emirates',
      bodyAr:
          '${BrandIdentity.legalEntityAr}\n'
          'البريد الإلكتروني: ${BrandIdentity.supportEmail}\n'
          'الهاتف: ${BrandIdentity.supportPhoneDisplay}\n'
          'الموقع الإلكتروني: ${BrandIdentity.websiteUrl}\n'
          'دبي، الإمارات العربية المتحدة',
    ),
  ];
}
