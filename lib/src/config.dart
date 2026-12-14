// ============================================================
// config.dart  —  part of liquid_logistics main library
// Auto-extracted from main_v23_8.dart (original lines 76-262)
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

// ================================================================
// CONFIG
// ================================================================
class AppConfig {
  // Developer master PIN — change before going live.
  static const String _adminPin =
      String.fromEnvironment('ADMIN_PIN', defaultValue: '');
  // Two ways to set this (either works):
  //   1. Build with:  flutter run --dart-define=MAPS_KEY=YOUR_KEY
  //   2. OR paste your key between the quotes on the line below.
  static const String _mapsKeyHardcoded =
      ''; // <-- paste Google Maps key here as a fallback (optional)
  static const String _mapsKeyFromBuild =
      String.fromEnvironment('MAPS_KEY', defaultValue: '');
  static String get googleMapsApiKey =>
      _mapsKeyFromBuild.isNotEmpty ? _mapsKeyFromBuild : _mapsKeyHardcoded;
  // ── Gemini AI key (FREE — get from aistudio.google.com, no card needed) ──
  // ══════════════════════════════════════════════════════════
  // AI API KEYS
  // ══════════════════════════════════════════════════════════
  static const String geminiApiKey =
      String.fromEnvironment('GEMINI_API_KEY', defaultValue: '');
  static const String groqApiKey =
      String.fromEnvironment('GROQ_API_KEY', defaultValue: '');
  static const String sarvamApiKey =
      String.fromEnvironment('SARVAM_API_KEY', defaultValue: '');
  // Google sign-in: the "Web client" ID from Google Cloud → Credentials
  // (created when Google is enabled in Firebase Authentication). Put it in
  // keys.json as GOOGLE_WEB_CLIENT_ID. Not a secret.
  static const String googleWebClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID', defaultValue: '');
  static const String openRouterApiKey =
      String.fromEnvironment('OPENROUTER_API_KEY', defaultValue: '');
  // NavGati AI server (Cloud Function "aiProxy"). When set, AI provider keys
  // live only on the server and can be removed from keys.json.
  static const String aiProxyUrl =
      String.fromEnvironment('AI_PROXY_URL', defaultValue: '');
  // NavGati operations server (Cloud Function "fleetApi"): trackers,
  // trip history, reports and staff logins.
  static const String fleetApiUrl =
      String.fromEnvironment('FLEET_API_URL', defaultValue: '');
  // ══════════════════════════════════════════════════════════
  // ── LOCAL on-device AI (no internet needed) ──────────────────
  // Download the Gemma 2B GGUF model (~1.5 GB) from:
  // https://huggingface.co/google/gemma-2-2b-it-GGUF/resolve/main/gemma-2-2b-it-Q4_K_M.gguf
  // Put it at /data/user/0/<packageName>/files/gemma.gguf on the device
  // Then set useLocalModel = true. Requires flutter_llm_inference package (add to pubspec).
  // For now this flag is false — the app uses configured remote providers, then local analysis.
  static const bool useLocalModel = false;
  // ── MSG91 WhatsApp OTP ─────────────────────────────────────────────────
  // Step 1: Sign up free at msg91.com
  // Step 2: Dashboard → API → copy Auth Key
  // Step 3: WhatsApp → Templates → create OTP template → get Template ID
  // Step 4: WhatsApp → Sender → register your WhatsApp Business number
  // Cost: Rs.0.30 per OTP. Recharge Rs.100 to start (~333 OTPs).
  static const String msg91AuthKey = ''; // paste your MSG91 auth key here
  static const String msg91TemplateId = ''; // paste OTP template ID here
  static const String msg91SenderId =
      ''; // your WhatsApp Business number e.g. 919876543210
  // Set true once MSG91 is configured — makes WhatsApp the default OTP method
  static const bool whatsAppOtpEnabled =
      false; // flip to true after MSG91 setup
  static const String appVersion = "5.0.5";
  // Must equal the number after "+" in pubspec.yaml (5.0.1+6 → 6).
  static const int buildNumber = 10;
  // ── OWNER PHONES — demo data shows for these numbers, others start clean ──
  // Set in keys.json: "OWNER_PHONES": "9xxxxxxxxx,7xxxxxxxxx" (never on GitHub).
  static const String _ownerPhonesRaw =
      String.fromEnvironment('OWNER_PHONES', defaultValue: '');
  static List<String> get ownerPhones => _ownerPhonesRaw
      .split(',')
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  static bool get isOwnerDevice {
    final user = FirebaseService.currentUser;
    if (user == null) return false;
    final phone = user.phoneNumber ?? '';
    return ownerPhones.any((p) => phone.endsWith(p));
  }

  static const int adminTapCount = 1;
  static const int adminTapWindowMs = 3000;
  static const double defaultDieselPrice = 93.0;
  static const int paymentAlertDays = 5;
  static const Map<String, String> supportedLanguages = {
    'en': 'English',
    'hi': 'हिंदी (Hindi)',
    'gu': 'ગુજરાતી (Gujarati)',
    'mr': 'मराठी (Marathi)',
    'pa': 'ਪੰਜਾਬੀ (Punjabi)',
    'ta': 'தமிழ் (Tamil)',
    'te': 'తెలుగు (Telugu)',
    'kn': 'ಕನ್ನಡ (Kannada)',
    'bn': 'বাংলা (Bengali)',
  };
  static bool validatePin(String p) => p == _adminPin;
  static bool get hasGoogleMaps =>
      googleMapsApiKey.isNotEmpty && googleMapsApiKey.length > 20;
  static bool get hasMsg91 =>
      msg91AuthKey.isNotEmpty &&
      msg91TemplateId.isNotEmpty &&
      whatsAppOtpEnabled;
}

// ══════════════════════════════════════════════════════════════════
// AI USAGE LIMITS — caps AI provider spend per subscription plan.
// ══════════════════════════════════════════════════════════════════
// Every AI call (Copilot chat, executive-summary report, LR photo read)
// costs real money against Gemini/Groq/Sarvam/OpenRouter. This caps how
// many "tokens" each plan can spend per calendar month so AI cost can
// never exceed what that plan is paying for.
//
// The per-call numbers below are deliberately generous over-estimates
// (not the exact number a provider bills) because providers don't all
// report usage the same way — over-counting is the safe direction,
// since it means real spend stays UNDER the cap, never over it.
//
// Tune monthlyTokenCap once you have real per-plan pricing decided —
// these are placeholder starting points sized so:
//   Free:  ~15 copilot questions/month, no photo reads
//   Pro:   ~120 copilot questions/month, or a mix incl. some photos
//   Business / Enterprise: scaled up for higher usage
// ══════════════════════════════════════════════════════════════════
// ══════════════════════════════════════════════════════════════════
// LEGAL — single source of truth for policy texts & grievance contact.
// Placeholders until the documents are drafted and legally vetted.
// ══════════════════════════════════════════════════════════════════
class LegalConfig {
  // TODO(launch): Update the page text once the lawyer has vetted it.
  static const String privacyPolicyUrl =
      'https://liquid-logistics.web.app/privacy';
  // TODO(launch): Update the page text once the lawyer has vetted it.
  static const String termsUrl = 'https://liquid-logistics.web.app/terms';

  // TODO(launch): Replace with the appointed Grievance Officer's name, email and address.
  static const String grievanceName = 'Grievance Officer (to be appointed)';
  static const String grievanceEmail = 'sunnu90@gmail.com';
  static const String grievanceAddress = 'Ahmedabad, Gujarat, India';
  static const String grievanceResponse =
      'We acknowledge complaints within 24 hours and aim to resolve them within 15 days.';

  // TODO(launch): Replace this DRAFT Privacy Policy with the legally vetted text.
  static const String privacyPolicyText = '''
NavGati — Privacy Policy (DRAFT — under legal review)

1. Who we are
NavGati (operated by the RouteMaster ERP team) helps transport businesses manage trips, ledgers, fleet and drivers. For the Digital Personal Data Protection Act, 2023 (DPDP Act) we are the Data Fiduciary for the data described here.

2. What we collect
- Identity: name, phone number, email (login and contact).
- Driver KYC: driving licence, the last 4 digits of Aadhaar, photos (driver verification).
- Business: company name, GSTIN, trips, invoices, payments.
- Location: phone location when a driver turns on trip sharing, and GPS tracker location of vehicles the fleet owner has fitted with trackers.
- Staff: name, phone and role of staff the fleet owner invites.
- Technical: device information and app logs (security and fixing errors).
- Document checks: results of checking vehicle RC, driving licence (needs date of birth), GSTIN, PAN or bank account against official records; Aadhaar OTP check result (name, year of birth, last 4 digits only).
We never store full Aadhaar numbers and we do not sell your data.

3. Why we use it
To run your account, record trips and payments, verify drivers, provide tracking and meet legal and tax duties. We will ask again before using your data for anything new.

4. Consent
You choose what you agree to when you first open the app and can withdraw consent at any time from Settings → Privacy & Your Data.

5. Sharing
Only with service providers that run the app: Google Firebase (database in India), Google Maps, Surepass Technologies (document checks, India) and, if you use them, finance partners (KredX). The optional AI assistant and document reading use AI providers (Google Gemini, Groq, OpenRouter, Sarvam AI); except Sarvam AI, these process data outside India (USA and other countries). Never sold. Disclosed to authorities only when the law requires it.

6. Storage and security
Our database is in India. Data is sent over encrypted connections, each account can only see its own data, and staff see only what their role allows.

7. How long we keep it
Financial and tax records: 8 years (Indian tax law). Live location points: 90 days. Notifications and vehicle alerts: 180 days. Security logs: 3 years. Driver details: until the fleet owner removes the driver. Document check results: while the record exists (a copy used to avoid repeat checks is deleted after 180 days). Account data: deleted when you delete your account, except records the law requires us to keep. Old data is deleted automatically.

8. Your rights
Access a copy of your data, correct it, delete your account, withdraw consent, nominate someone, and raise a grievance. Use Settings → Privacy & Your Data, or contact the Grievance Officer.

9. Grievance Officer
See Settings → Privacy & Your Data → Grievance Officer. You may also escalate to the Data Protection Board of India.

10. Changes
We will show changes in the app and update the date of this policy.
''';

  // TODO(launch): Replace these DRAFT Terms of Service with the legally vetted text.
  static const String termsText = '''
NavGati — Terms of Service (DRAFT — under legal review)

1. Using NavGati
NavGati is a business tool for transport operators, their drivers and consignors. You must give correct information and keep your login (phone number and OTP) to yourself.

2. Your data and records
You own the business records you enter. You are responsible for their accuracy, including freight, payments and GST details.

3. Acceptable use
Do not misuse the app, try to access other users' data, post false loads, or upload unlawful content. Complaints and ratings about drivers or parties must be honest.

4. Subscriptions and payments
Paid plans, prices and limits are shown in the app. Fees already paid are not refundable unless the law requires it.

5. Availability
We work to keep NavGati available but cannot promise it will always be error-free. Keep your own copies of important records using the export options.

6. Liability
To the extent the law allows, we are not liable for indirect losses arising from use of the app.

7. Ending your account
You can delete your account at any time from Settings. We may suspend accounts that break these terms.

8. Law
These terms are governed by the laws of India.
''';
}

class AiUsageLimits {
  // Tier name -> monthly token budget. Keys are lowercase; lookups are
  // case-insensitive (see capFor). Add/rename tiers here to match
  // whatever your subscription plans file actually calls them.
  static const Map<String, int> monthlyTokenCap = {
    'free': 20000,
    'pro': 150000,
    'business': 500000,
    'enterprise': 2000000,
  };

  // Estimated token cost charged per AI call type.
  static const int copilotChatCostTokens = 1200; // one Copilot question
  static const int copilotReportCostTokens = 1500; // PDF executive summary
  static const int photoExtractCostTokens = 2500; // LR/photo vision read

  /// Looks up the monthly cap for [tier], case-insensitively.
  /// Unknown/blank tiers fall back to the Free cap (fail-safe, not
  /// fail-open on cost) so a missing tier field never grants unlimited AI.
  static int capFor(String tier) =>
      monthlyTokenCap[tier.toLowerCase().trim()] ?? monthlyTokenCap['free']!;
}

// ================================================================
// FIREBASE SERVICE wraps all Firebase calls
// ================================================================

// ══════════════════════════════════════════════════════════════════
// TRANSLATION SYSTEM
// Covers all visible UI strings. Add more keys to extend.
// ══════════════════════════════════════════════════════════════════
// TODO(launch): Have native speakers review the Hindi, Gujarati, Marathi, Punjabi, Tamil and Telugu texts below.
const Map<String, Map<String, String>> _translations = {
  'en': {
    'home': 'Home',
    'find_load': 'Find Load',
    'post_load': 'Post Load',
    'ledger': 'Ledger',
    'fleet': 'Fleet',
    'drivers': 'Drivers',
    'new_trip': 'New Trip',
    'track': 'Track',
    'export': 'Export',
    'quick_actions': 'Quick Actions',
    'in_transit': 'In Transit',
    'pending': 'Pending',
    'overdue': 'Overdue',
    'settled': 'Settled',
    'due_soon': 'Due Soon',
    'all': 'All',
    'party': 'Party',
    'vehicle': 'Vehicle',
    'good_morning': 'Good Morning',
    'good_afternoon': 'Good Afternoon',
    'good_evening': 'Good Evening',
    'total_revenue': 'Total Revenue',
    'profit': 'Profit',
    'expenses': 'Expenses',
    'collect_now': 'Collect now',
    'all_clear': 'All clear ✓',
    'add_vehicle': 'Add vehicle',
    'none_active': 'None active',
    'view': 'View →',
    'see_all': 'See All →',
    'new_entry': 'New Trip',
    'save': 'Save',
    'cancel': 'Cancel',
    'freight': 'Freight',
    'amount_due': 'Amount Due',
    'balance_due': 'Balance Due',
    'dispatch': 'Mark as Dispatched',
    'booked': 'Booked',
    'load_board': 'Load Board',
    'post_a_load': 'Post a Load',
    'maintenance': 'Maintenance',
    'ai_copilot': 'AI Copilot',
    'finance': 'Finance',
    'reconcile': 'Reconcile',
    'routes': 'Routes',
    'tap_collect': 'Tap to collect now',
    'days_due': 'Due in {n} days',
    // ── Consent screen ──
    'c_title': 'Your Privacy',
    'c_intro':
        'NavGati processes your data to run your transport business. Please review and choose what you agree to. You can change these later in Settings.',
    'c_core_t': 'Account & business data (required)',
    'c_core_s':
        'Your profile, ledgers, drivers and fleet records, stored securely to operate the app.',
    'c_loc_t': 'Location & routing (optional)',
    'c_loc_s':
        'Live tracking and automatic route calculation. If enabled, you will be asked once to confirm your current location during setup. Turn off to skip GPS.',
    'c_kyc_t': 'KYC documents (optional)',
    'c_kyc_s':
        'Store driver ID documents (Aadhaar, licence). These are encrypted before upload.',
    'c_read_pp': 'Read Privacy Policy',
    'c_read_tos': 'Read Terms of Service',
    'c_rights':
        'You have the right to access or delete your data at any time from Settings. Required data is the minimum needed to provide the service.',
    'c_agree': 'Agree & Continue',
    'c_required': 'Account & business data consent is required to continue.',
  },
  'hi': {
    'home': 'होम',
    'find_load': 'लोड खोजें',
    'post_load': 'लोड पोस्ट',
    'ledger': 'खाता',
    'fleet': 'वाहन बेड़ा',
    'drivers': 'चालक',
    'new_trip': 'नई यात्रा',
    'track': 'ट्रैक करें',
    'export': 'निर्यात',
    'quick_actions': 'त्वरित कार्य',
    'in_transit': 'रास्ते में',
    'pending': 'बकाया',
    'overdue': 'अतिदेय',
    'settled': 'चुकाया',
    'due_soon': 'जल्द देय',
    'all': 'सभी',
    'party': 'पार्टी',
    'vehicle': 'वाहन',
    'good_morning': 'सुप्रभात',
    'good_afternoon': 'नमस्ते',
    'good_evening': 'शुभ संध्या',
    'total_revenue': 'कुल आमदनी',
    'profit': 'मुनाफा',
    'expenses': 'खर्च',
    'collect_now': 'अभी लो',
    'all_clear': 'सब साफ ✓',
    'add_vehicle': 'वाहन जोड़ें',
    'none_active': 'कोई नहीं',
    'view': 'देखें →',
    'see_all': 'सभी देखें →',
    'new_entry': 'नई यात्रा',
    'save': 'सेव करें',
    'cancel': 'रद्द करें',
    'freight': 'भाड़ा',
    'amount_due': 'बकाया रकम',
    'balance_due': 'शेष राशि',
    'dispatch': 'रवाना करें',
    'booked': 'बुक हुआ',
    'load_board': 'लोड बोर्ड',
    'post_a_load': 'लोड डालें',
    'maintenance': 'रखरखाव',
    'ai_copilot': 'AI सहायक',
    'finance': 'वित्त',
    'reconcile': 'मिलान',
    'routes': 'रूट',
    'tap_collect': 'अभी कलेक्ट करें',
    'days_due': '{n} दिन में देय',
    // ── Consent screen ──
    'c_title': 'आपकी गोपनीयता',
    'c_intro':
        'NavGati आपका डेटा आपके ट्रांसपोर्ट व्यवसाय को चलाने के लिए उपयोग करता है। कृपया पढ़ें और चुनें कि आप किस बात पर सहमत हैं। आप इसे बाद में सेटिंग्स में बदल सकते हैं।',
    'c_core_t': 'खाता और व्यवसाय डेटा (ज़रूरी)',
    'c_core_s':
        'आपकी प्रोफ़ाइल, खाते, ड्राइवर और वाहन रिकॉर्ड — ऐप चलाने के लिए सुरक्षित रूप से रखे जाते हैं।',
    'c_loc_t': 'लोकेशन और रूट (वैकल्पिक)',
    'c_loc_s':
        'लाइव ट्रैकिंग और अपने-आप रूट की गणना। चालू करने पर सेटअप के दौरान एक बार आपकी मौजूदा लोकेशन पूछी जाएगी। GPS न चाहें तो बंद रखें।',
    'c_kyc_t': 'KYC दस्तावेज़ (वैकल्पिक)',
    'c_kyc_s':
        'ड्राइवर के पहचान दस्तावेज़ (आधार, लाइसेंस) रखें। अपलोड से पहले इन्हें एन्क्रिप्ट किया जाता है।',
    'c_read_pp': 'गोपनीयता नीति पढ़ें',
    'c_read_tos': 'सेवा की शर्तें पढ़ें',
    'c_rights':
        'आप कभी भी सेटिंग्स से अपना डेटा देख या हटा सकते हैं। ज़रूरी डेटा केवल उतना ही है जितना सेवा देने के लिए आवश्यक है।',
    'c_agree': 'सहमत हूँ और आगे बढ़ें',
    'c_required': 'आगे बढ़ने के लिए खाता और व्यवसाय डेटा की सहमति ज़रूरी है।',
  },
  'gu': {
    'home': 'હોમ',
    'find_load': 'ભાર શોધો',
    'post_load': 'ભાર પોસ્ટ',
    'ledger': 'ખાતું',
    'fleet': 'વાહન કાફલો',
    'drivers': 'ડ્રાઇવર',
    'new_trip': 'નવી મુસાફરી',
    'track': 'ટ્રેક',
    'export': 'નિકાસ',
    'quick_actions': 'ઝડપી કામ',
    'in_transit': 'રસ્તામાં',
    'pending': 'બાકી',
    'overdue': 'મોડું',
    'settled': 'ચૂકવ્યું',
    'due_soon': 'જલ્દી બાકી',
    'all': 'બધા',
    'party': 'પક્ષ',
    'vehicle': 'વાહન',
    'good_morning': 'શુભ સવાર',
    'good_afternoon': 'શુભ બપોર',
    'good_evening': 'શુભ સાંજ',
    'total_revenue': 'કુલ આવક',
    'profit': 'નફો',
    'expenses': 'ખર્ચ',
    'collect_now': 'અત્યારે લો',
    'all_clear': 'બધું ઠીક ✓',
    'add_vehicle': 'વાહન ઉમેરો',
    'none_active': 'કોઈ નહીં',
    'view': 'જુઓ →',
    'see_all': 'બધા જુઓ →',
    'new_entry': 'નવી મુસાફરી',
    'save': 'સેવ',
    'cancel': 'રદ',
    'freight': 'ભાડું',
    'amount_due': 'બાકી રકમ',
    'balance_due': 'બાકી',
    'dispatch': 'રવાના કરો',
    'booked': 'બુક',
    'load_board': 'ભાર બોર્ડ',
    'post_a_load': 'ભાર નાખો',
    'maintenance': 'જાળવણી',
    'ai_copilot': 'AI સહાયક',
    'finance': 'નાણા',
    'reconcile': 'મેળ',
    'routes': 'રૂટ',
    'tap_collect': 'અત્યારે કલેક્ટ કરો',
    'days_due': '{n} દિવસમાં',
    // ── Consent screen ──
    'c_title': 'તમારી ગોપનીયતા',
    'c_intro':
        'NavGati તમારો ડેટા તમારો ટ્રાન્સપોર્ટ વ્યવસાય ચલાવવા માટે વાપરે છે. કૃપા કરીને વાંચો અને તમે શેના માટે સંમત છો તે પસંદ કરો. તમે પછીથી સેટિંગ્સમાં આ બદલી શકો છો.',
    'c_core_t': 'ખાતું અને વ્યવસાય ડેટા (જરૂરી)',
    'c_core_s':
        'તમારી પ્રોફાઇલ, હિસાબ, ડ્રાઇવર અને વાહન રેકોર્ડ — એપ ચલાવવા માટે સુરક્ષિત રીતે રાખવામાં આવે છે.',
    'c_loc_t': 'લોકેશન અને રૂટ (વૈકલ્પિક)',
    'c_loc_s':
        'લાઇવ ટ્રેકિંગ અને આપોઆપ રૂટની ગણતરી. ચાલુ કરશો તો સેટઅપ દરમિયાન એક વાર તમારું હાલનું લોકેશન પૂછવામાં આવશે. GPS ન જોઈએ તો બંધ રાખો.',
    'c_kyc_t': 'KYC દસ્તાવેજો (વૈકલ્પિક)',
    'c_kyc_s':
        'ડ્રાઇવરના ઓળખ દસ્તાવેજો (આધાર, લાઇસન્સ) રાખો. અપલોડ પહેલાં તેને એન્ક્રિપ્ટ કરવામાં આવે છે.',
    'c_read_pp': 'ગોપનીયતા નીતિ વાંચો',
    'c_read_tos': 'સેવાની શરતો વાંચો',
    'c_rights':
        'તમે ગમે ત્યારે સેટિંગ્સમાંથી તમારો ડેટા જોઈ કે કાઢી શકો છો. જરૂરી ડેટા ફક્ત સેવા આપવા માટે જેટલો જોઈએ તેટલો જ છે.',
    'c_agree': 'સંમત છું અને આગળ વધો',
    'c_required': 'આગળ વધવા માટે ખાતું અને વ્યવસાય ડેટાની સંમતિ જરૂરી છે.',
  },
  'pa': {
    'home': 'ਹੋਮ',
    'find_load': 'ਲੋਡ ਲੱਭੋ',
    'post_load': 'ਲੋਡ ਪੋਸਟ',
    'ledger': 'ਖਾਤਾ',
    'fleet': 'ਵਾਹਨ ਬੇੜਾ',
    'drivers': 'ਡਰਾਈਵਰ',
    'new_trip': 'ਨਵੀਂ ਯਾਤਰਾ',
    'track': 'ਟ੍ਰੈਕ',
    'export': 'ਨਿਰਯਾਤ',
    'quick_actions': 'ਤੇਜ਼ ਕੰਮ',
    'in_transit': 'ਰਾਹ ਵਿੱਚ',
    'pending': 'ਬਕਾਇਆ',
    'overdue': 'ਦੇਰੀ',
    'settled': 'ਅਦਾ',
    'due_soon': 'ਜਲਦ ਦੇਣਾ',
    'all': 'ਸਭ',
    'party': 'ਧਿਰ',
    'vehicle': 'ਵਾਹਨ',
    'good_morning': 'ਸਤ ਸ੍ਰੀ ਅਕਾਲ',
    'good_afternoon': 'ਸਤ ਸ੍ਰੀ ਅਕਾਲ',
    'good_evening': 'ਸਤ ਸ੍ਰੀ ਅਕਾਲ',
    'total_revenue': 'ਕੁੱਲ ਆਮਦਨ',
    'profit': 'ਮੁਨਾਫ਼ਾ',
    'expenses': 'ਖਰਚ',
    'collect_now': 'ਹੁਣੇ ਲਓ',
    'all_clear': 'ਸਭ ਠੀਕ ✓',
    'add_vehicle': 'ਵਾਹਨ ਜੋੜੋ',
    'none_active': 'ਕੋਈ ਨਹੀਂ',
    'view': 'ਵੇਖੋ →',
    'see_all': 'ਸਭ ਵੇਖੋ →',
    'new_entry': 'ਨਵੀਂ ਯਾਤਰਾ',
    'save': 'ਸੇਵ',
    'cancel': 'ਰੱਦ',
    'freight': 'ਭਾੜਾ',
    'amount_due': 'ਬਕਾਇਆ',
    'balance_due': 'ਬਕਾਇਆ',
    'dispatch': 'ਰਵਾਨਾ ਕਰੋ',
    'booked': 'ਬੁੱਕ',
    'load_board': 'ਲੋਡ ਬੋਰਡ',
    'post_a_load': 'ਲੋਡ ਪਾਓ',
    'maintenance': 'ਰੱਖ-ਰਖਾਅ',
    'ai_copilot': 'AI ਸਹਾਇਕ',
    'finance': 'ਵਿੱਤ',
    'reconcile': 'ਮਿਲਾਨ',
    'routes': 'ਰੂਟ',
    'tap_collect': 'ਹੁਣੇ ਕਲੈਕਟ ਕਰੋ',
    'days_due': '{n} ਦਿਨਾਂ ਵਿੱਚ',
    // ── Consent screen ──
    'c_title': 'ਤੁਹਾਡੀ ਨਿੱਜਤਾ',
    'c_intro':
        'NavGati ਤੁਹਾਡਾ ਡਾਟਾ ਤੁਹਾਡਾ ਟਰਾਂਸਪੋਰਟ ਕਾਰੋਬਾਰ ਚਲਾਉਣ ਲਈ ਵਰਤਦਾ ਹੈ। ਕਿਰਪਾ ਕਰਕੇ ਪੜ੍ਹੋ ਅਤੇ ਚੁਣੋ ਕਿ ਤੁਸੀਂ ਕਿਸ ਗੱਲ ਨਾਲ ਸਹਿਮਤ ਹੋ। ਤੁਸੀਂ ਇਸਨੂੰ ਬਾਅਦ ਵਿੱਚ ਸੈਟਿੰਗਾਂ ਵਿੱਚ ਬਦਲ ਸਕਦੇ ਹੋ।',
    'c_core_t': 'ਖਾਤਾ ਅਤੇ ਕਾਰੋਬਾਰੀ ਡਾਟਾ (ਲਾਜ਼ਮੀ)',
    'c_core_s':
        'ਤੁਹਾਡੀ ਪ੍ਰੋਫਾਈਲ, ਖਾਤੇ, ਡਰਾਈਵਰ ਅਤੇ ਵਾਹਨ ਰਿਕਾਰਡ — ਐਪ ਚਲਾਉਣ ਲਈ ਸੁਰੱਖਿਅਤ ਰੱਖੇ ਜਾਂਦੇ ਹਨ।',
    'c_loc_t': 'ਲੋਕੇਸ਼ਨ ਅਤੇ ਰੂਟ (ਵਿਕਲਪਿਕ)',
    'c_loc_s':
        'ਲਾਈਵ ਟਰੈਕਿੰਗ ਅਤੇ ਆਪਣੇ-ਆਪ ਰੂਟ ਦੀ ਗਣਨਾ। ਚਾਲੂ ਕਰਨ ਤੇ ਸੈੱਟਅੱਪ ਦੌਰਾਨ ਇੱਕ ਵਾਰ ਤੁਹਾਡੀ ਮੌਜੂਦਾ ਲੋਕੇਸ਼ਨ ਪੁੱਛੀ ਜਾਵੇਗੀ। GPS ਨਾ ਚਾਹੋ ਤਾਂ ਬੰਦ ਰੱਖੋ।',
    'c_kyc_t': 'KYC ਦਸਤਾਵੇਜ਼ (ਵਿਕਲਪਿਕ)',
    'c_kyc_s':
        'ਡਰਾਈਵਰ ਦੇ ਪਛਾਣ ਦਸਤਾਵੇਜ਼ (ਆਧਾਰ, ਲਾਇਸੈਂਸ) ਰੱਖੋ। ਅੱਪਲੋਡ ਤੋਂ ਪਹਿਲਾਂ ਇਹਨਾਂ ਨੂੰ ਐਨਕ੍ਰਿਪਟ ਕੀਤਾ ਜਾਂਦਾ ਹੈ।',
    'c_read_pp': 'ਨਿੱਜਤਾ ਨੀਤੀ ਪੜ੍ਹੋ',
    'c_read_tos': 'ਸੇਵਾ ਦੀਆਂ ਸ਼ਰਤਾਂ ਪੜ੍ਹੋ',
    'c_rights':
        'ਤੁਸੀਂ ਕਦੇ ਵੀ ਸੈਟਿੰਗਾਂ ਤੋਂ ਆਪਣਾ ਡਾਟਾ ਦੇਖ ਜਾਂ ਮਿਟਾ ਸਕਦੇ ਹੋ। ਲਾਜ਼ਮੀ ਡਾਟਾ ਸਿਰਫ਼ ਓਨਾ ਹੀ ਹੈ ਜਿੰਨਾ ਸੇਵਾ ਦੇਣ ਲਈ ਲੋੜੀਂਦਾ ਹੈ।',
    'c_agree': 'ਸਹਿਮਤ ਹਾਂ ਅਤੇ ਅੱਗੇ ਵਧੋ',
    'c_required': 'ਅੱਗੇ ਵਧਣ ਲਈ ਖਾਤਾ ਅਤੇ ਕਾਰੋਬਾਰੀ ਡਾਟਾ ਦੀ ਸਹਿਮਤੀ ਲਾਜ਼ਮੀ ਹੈ।',
  },
  'mr': {
    'home': 'होम',
    'find_load': 'भार शोधा',
    'post_load': 'भार टाका',
    'ledger': 'खाते',
    'fleet': 'वाहन ताफा',
    'drivers': 'चालक',
    'new_trip': 'नवी सफर',
    'track': 'ट्रॅक',
    'export': 'निर्यात',
    'quick_actions': 'जलद कामे',
    'in_transit': 'प्रवासात',
    'pending': 'बाकी',
    'overdue': 'थकीत',
    'settled': 'भरले',
    'due_soon': 'लवकरच देणे',
    'all': 'सर्व',
    'party': 'पक्ष',
    'vehicle': 'वाहन',
    'good_morning': 'शुभ प्रभात',
    'good_afternoon': 'शुभ दुपार',
    'good_evening': 'शुभ संध्याकाळ',
    'total_revenue': 'एकूण उत्पन्न',
    'profit': 'नफा',
    'expenses': 'खर्च',
    'collect_now': 'आत्ता घ्या',
    'all_clear': 'सर्व ठीक ✓',
    'add_vehicle': 'वाहन जोडा',
    'none_active': 'कोणी नाही',
    'view': 'पहा →',
    'see_all': 'सर्व पहा →',
    'new_entry': 'नवी सफर',
    'save': 'सेव्ह',
    'cancel': 'रद्द',
    'freight': 'भाडे',
    'amount_due': 'बाकी रक्कम',
    'balance_due': 'शिल्लक',
    'dispatch': 'रवाना करा',
    'booked': 'बुक',
    'load_board': 'भार बोर्ड',
    'post_a_load': 'भार टाका',
    'maintenance': 'देखभाल',
    'ai_copilot': 'AI सहाय्यक',
    'finance': 'वित्त',
    'reconcile': 'जुळवणी',
    'routes': 'मार्ग',
    'tap_collect': 'आत्ता कलेक्ट करा',
    'days_due': '{n} दिवसांत',
    // ── Consent screen ──
    'c_title': 'तुमची गोपनीयता',
    'c_intro':
        'NavGati तुमचा डेटा तुमचा वाहतूक व्यवसाय चालवण्यासाठी वापरते. कृपया वाचा आणि तुम्ही कशाला संमती देता ते निवडा. तुम्ही हे नंतर सेटिंग्जमध्ये बदलू शकता.',
    'c_core_t': 'खाते आणि व्यवसाय डेटा (आवश्यक)',
    'c_core_s':
        'तुमची प्रोफाइल, हिशोब, चालक आणि वाहन नोंदी — ॲप चालवण्यासाठी सुरक्षितपणे ठेवल्या जातात.',
    'c_loc_t': 'लोकेशन आणि मार्ग (ऐच्छिक)',
    'c_loc_s':
        'थेट ट्रॅकिंग आणि आपोआप मार्गाची गणना. सुरू केल्यास सेटअपदरम्यान एकदा तुमचे सध्याचे लोकेशन विचारले जाईल. GPS नको असल्यास बंद ठेवा.',
    'c_kyc_t': 'KYC कागदपत्रे (ऐच्छिक)',
    'c_kyc_s':
        'चालकाची ओळखपत्रे (आधार, परवाना) ठेवा. अपलोडपूर्वी ती एन्क्रिप्ट केली जातात.',
    'c_read_pp': 'गोपनीयता धोरण वाचा',
    'c_read_tos': 'सेवा अटी वाचा',
    'c_rights':
        'तुम्ही कधीही सेटिंग्जमधून तुमचा डेटा पाहू किंवा हटवू शकता. आवश्यक डेटा फक्त सेवा देण्यासाठी लागेल तेवढाच आहे.',
    'c_agree': 'सहमत आहे, पुढे चला',
    'c_required': 'पुढे जाण्यासाठी खाते आणि व्यवसाय डेटाची संमती आवश्यक आहे.',
  },
  'ta': {
    'home': 'முகப்பு',
    'find_load': 'லோடு தேடு',
    'post_load': 'லோடு பதிவு',
    'ledger': 'கணக்கு',
    'fleet': 'வாகனங்கள்',
    'drivers': 'ஓட்டுநர்கள்',
    'new_trip': 'புதிய பயணம்',
    'track': 'கண்காணி',
    'export': 'ஏற்றுமதி',
    'quick_actions': 'விரைவு செயல்கள்',
    'in_transit': 'பயணத்தில்',
    'pending': 'நிலுவை',
    'overdue': 'தாமதம்',
    'settled': 'செலுத்தப்பட்டது',
    'due_soon': 'விரைவில் செலுத்த வேண்டும்',
    'all': 'அனைத்தும்',
    'party': 'தரப்பு',
    'vehicle': 'வாகனம்',
    'good_morning': 'காலை வணக்கம்',
    'good_afternoon': 'மதிய வணக்கம்',
    'good_evening': 'மாலை வணக்கம்',
    'total_revenue': 'மொத்த வருவாய்',
    'profit': 'லாபம்',
    'expenses': 'செலவுகள்',
    'collect_now': 'இப்போது வசூலி',
    'all_clear': 'அனைத்தும் சரி ✓',
    'add_vehicle': 'வாகனம் சேர்',
    'none_active': 'எதுவும் இல்லை',
    'view': 'பார் →',
    'see_all': 'அனைத்தையும் பார் →',
    'new_entry': 'புதிய பயணம்',
    'save': 'சேமி',
    'cancel': 'ரத்து',
    'freight': 'சரக்கு கட்டணம்',
    'amount_due': 'செலுத்த வேண்டிய தொகை',
    'balance_due': 'மீதி தொகை',
    'dispatch': 'அனுப்பப்பட்டதாக குறி',
    'booked': 'பதிவு செய்யப்பட்டது',
    'load_board': 'லோடு பலகை',
    'post_a_load': 'லோடு பதிவு செய்',
    'maintenance': 'பராமரிப்பு',
    'ai_copilot': 'AI உதவியாளர்',
    'finance': 'நிதி',
    'reconcile': 'சரிபார்ப்பு',
    'routes': 'வழிகள்',
    'tap_collect': 'இப்போது வசூலிக்க தட்டவும்',
    'days_due': '{n} நாட்களில் செலுத்த வேண்டும்',
    // ── Consent screen ──
    'c_title': 'உங்கள் தனியுரிமை',
    'c_intro':
        'உங்கள் போக்குவரத்து வணிகத்தை நடத்த NavGati உங்கள் தரவைப் பயன்படுத்துகிறது. படித்து, நீங்கள் எதற்கு ஒப்புக்கொள்கிறீர்கள் என்பதைத் தேர்ந்தெடுக்கவும். பின்னர் அமைப்புகளில் இதை மாற்றலாம்.',
    'c_core_t': 'கணக்கு மற்றும் வணிகத் தரவு (அவசியம்)',
    'c_core_s':
        'உங்கள் சுயவிவரம், கணக்குகள், ஓட்டுநர் மற்றும் வாகனப் பதிவுகள் — செயலியை இயக்க பாதுகாப்பாக சேமிக்கப்படுகின்றன.',
    'c_loc_t': 'இருப்பிடம் மற்றும் வழி (விருப்பம்)',
    'c_loc_s':
        'நேரடி கண்காணிப்பு மற்றும் தானியங்கி வழிக் கணக்கீடு. இயக்கினால், அமைப்பின்போது ஒருமுறை உங்கள் தற்போதைய இருப்பிடம் கேட்கப்படும். GPS வேண்டாமெனில் அணைத்து வைக்கவும்.',
    'c_kyc_t': 'KYC ஆவணங்கள் (விருப்பம்)',
    'c_kyc_s':
        'ஓட்டுநர் அடையாள ஆவணங்களை (ஆதார், உரிமம்) சேமிக்கவும். பதிவேற்றும் முன் அவை குறியாக்கம் செய்யப்படும்.',
    'c_read_pp': 'தனியுரிமைக் கொள்கையைப் படிக்கவும்',
    'c_read_tos': 'சேவை விதிமுறைகளைப் படிக்கவும்',
    'c_rights':
        'அமைப்புகளில் இருந்து எப்போது வேண்டுமானாலும் உங்கள் தரவைப் பார்க்கலாம் அல்லது நீக்கலாம். சேவைக்குத் தேவையான குறைந்தபட்ச தரவு மட்டுமே அவசியம்.',
    'c_agree': 'ஒப்புக்கொண்டு தொடரவும்',
    'c_required': 'தொடர, கணக்கு மற்றும் வணிகத் தரவுக்கான ஒப்புதல் அவசியம்.',
  },
  'te': {
    'home': 'హోమ్',
    'find_load': 'లోడ్ వెతకండి',
    'post_load': 'లోడ్ పోస్ట్',
    'ledger': 'ఖాతా',
    'fleet': 'వాహనాలు',
    'drivers': 'డ్రైవర్లు',
    'new_trip': 'కొత్త ప్రయాణం',
    'track': 'ట్రాక్',
    'export': 'ఎగుమతి',
    'quick_actions': 'త్వరిత చర్యలు',
    'in_transit': 'ప్రయాణంలో',
    'pending': 'బాకీ',
    'overdue': 'గడువు మీరింది',
    'settled': 'చెల్లించబడింది',
    'due_soon': 'త్వరలో చెల్లించాలి',
    'all': 'అన్నీ',
    'party': 'పార్టీ',
    'vehicle': 'వాహనం',
    'good_morning': 'శుభోదయం',
    'good_afternoon': 'శుభ మధ్యాహ్నం',
    'good_evening': 'శుభ సాయంత్రం',
    'total_revenue': 'మొత్తం ఆదాయం',
    'profit': 'లాభం',
    'expenses': 'ఖర్చులు',
    'collect_now': 'ఇప్పుడే వసూలు చేయండి',
    'all_clear': 'అంతా సరే ✓',
    'add_vehicle': 'వాహనం జోడించండి',
    'none_active': 'ఏదీ లేదు',
    'view': 'చూడండి →',
    'see_all': 'అన్నీ చూడండి →',
    'new_entry': 'కొత్త ప్రయాణం',
    'save': 'సేవ్',
    'cancel': 'రద్దు',
    'freight': 'సరుకు కిరాయి',
    'amount_due': 'చెల్లించాల్సిన మొత్తం',
    'balance_due': 'మిగిలిన బాకీ',
    'dispatch': 'పంపినట్లు గుర్తించండి',
    'booked': 'బుక్ అయింది',
    'load_board': 'లోడ్ బోర్డు',
    'post_a_load': 'లోడ్ పోస్ట్ చేయండి',
    'maintenance': 'నిర్వహణ',
    'ai_copilot': 'AI సహాయకుడు',
    'finance': 'ఆర్థికం',
    'reconcile': 'సరిపోల్చు',
    'routes': 'మార్గాలు',
    'tap_collect': 'ఇప్పుడే వసూలు చేయడానికి తట్టండి',
    'days_due': '{n} రోజుల్లో చెల్లించాలి',
    // ── Consent screen ──
    'c_title': 'మీ గోప్యత',
    'c_intro':
        'మీ రవాణా వ్యాపారాన్ని నడపడానికి NavGati మీ డేటాను ఉపయోగిస్తుంది. దయచేసి చదివి, మీరు దేనికి అంగీకరిస్తున్నారో ఎంచుకోండి. తర్వాత సెట్టింగ్స్‌లో దీన్ని మార్చవచ్చు.',
    'c_core_t': 'ఖాతా మరియు వ్యాపార డేటా (తప్పనిసరి)',
    'c_core_s':
        'మీ ప్రొఫైల్, ఖాతాలు, డ్రైవర్లు మరియు వాహన రికార్డులు — యాప్ నడపడానికి సురక్షితంగా భద్రపరచబడతాయి.',
    'c_loc_t': 'లొకేషన్ మరియు మార్గం (ఐచ్ఛికం)',
    'c_loc_s':
        'లైవ్ ట్రాకింగ్ మరియు ఆటోమేటిక్ మార్గం లెక్కింపు. ఆన్ చేస్తే, సెటప్ సమయంలో ఒకసారి మీ ప్రస్తుత లొకేషన్ అడుగుతారు. GPS వద్దనుకుంటే ఆఫ్‌లో ఉంచండి.',
    'c_kyc_t': 'KYC పత్రాలు (ఐచ్ఛికం)',
    'c_kyc_s':
        'డ్రైవర్ గుర్తింపు పత్రాలు (ఆధార్, లైసెన్స్) భద్రపరచండి. అప్‌లోడ్‌కు ముందు వాటిని ఎన్‌క్రిప్ట్ చేస్తారు.',
    'c_read_pp': 'గోప్యతా విధానం చదవండి',
    'c_read_tos': 'సేవా నిబంధనలు చదవండి',
    'c_rights':
        'సెట్టింగ్స్ నుండి ఎప్పుడైనా మీ డేటాను చూడవచ్చు లేదా తొలగించవచ్చు. సేవ అందించడానికి అవసరమైనంత డేటా మాత్రమే తప్పనిసరి.',
    'c_agree': 'అంగీకరించి కొనసాగండి',
    'c_required': 'కొనసాగడానికి ఖాతా మరియు వ్యాపార డేటా అంగీకారం తప్పనిసరి.',
  },
};

/// Returns the translated string for [key] based on the current app locale.
/// Falls back to English if the language or key is not found.
String t(String key, {String n = ''}) {
  final lang = appLocale.value.languageCode;
  final map = _translations[lang] ?? _translations['en']!;
  String result = map[key] ?? _translations['en']![key] ?? key;
  if (n.isNotEmpty) result = result.replaceAll('{n}', n);
  return result;
}
