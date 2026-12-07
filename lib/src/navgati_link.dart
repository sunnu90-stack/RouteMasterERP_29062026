// ============================================================
// navgati_link.dart — part of liquid_logistics main library
// Links the app to the RouteMaster Admin console (v4):
//   • plan upgrade requests (pay by UPI; NavGati activates after payment)
//   • promo / free-trial / referral codes
//   • grievances and data requests into the console registers
//   • push token + app version (once a day) for the console
//   • feature usage counts and app error reports (console "App insights")
// All server work happens in Cloud Functions (functions/index.js).
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

class NavGatiLink {
  NavGatiLink._();

  static String _two(int v) => v.toString().padLeft(2, '0');
  static String _day() {
    final n = DateTime.now();
    return '${n.year}-${_two(n.month)}-${_two(n.day)}';
  }

  static String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';
  static bool get _ready => FirebaseService.isReady && _uid.isNotEmpty;
  static String _clean(Object e) => e.toString().replaceFirst('Exception: ', '');

  // ── Start (call once after sign-in) ─────────────────────────────
  static bool _started = false;
  static Future<void> start() async {
    if (!_ready || _started) return;
    _started = true;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _saveToken(token);
      FirebaseMessaging.instance.onTokenRefresh.listen(_saveToken);
    } catch (_) {}
    await _saveAppInfo();
    Timer.periodic(const Duration(minutes: 3), (_) => flushUsage());
  }

  static Future<void> _saveToken(String token) async {
    if (!_ready) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(_uid).set({
        'fcmTokens': FieldValue.arrayUnion([token]),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  // App version for the console's "App version per company" (once a day).
  static Future<void> _saveAppInfo() async {
    try {
      final p = await SharedPreferences.getInstance();
      final today = _day();
      if (p.getString('ng_appinfo_day') == today) return;
      final os = Platform.operatingSystemVersion;
      await FirebaseFirestore.instance.collection('users').doc(_uid).set({
        'appInfo': {
          'version': AppConfig.appVersion,
          'platform': Platform.operatingSystem,
          'os': os.length > 60 ? os.substring(0, 60) : os,
          'lastSeenDay': today,
        },
      }, SetOptions(merge: true));
      await p.setString('ng_appinfo_day', today);
    } catch (_) {}
  }

  // ── Feature usage counts ────────────────────────────────────────
  // Counted at most once per feature every 10 minutes (screens rebuild a
  // lot), written to usageDaily/{day}_{uid} every few minutes.
  static final Map<String, int> _pending = {};
  static final Map<String, DateTime> _lastCount = {};
  static void count(String feature) {
    final now = DateTime.now();
    final last = _lastCount[feature];
    if (last != null && now.difference(last).inMinutes < 10) return;
    _lastCount[feature] = now;
    _pending[feature] = (_pending[feature] ?? 0) + 1;
  }

  static Future<void> flushUsage() async {
    if (!_ready || _pending.isEmpty) return;
    final counts = Map<String, int>.from(_pending);
    _pending.clear();
    final day = _day();
    try {
      await FirebaseFirestore.instance
          .collection('usageDaily')
          .doc('${day}_$_uid')
          .set({
        'uid': _uid,
        'day': day,
        'counts': {
          for (final e in counts.entries) e.key: FieldValue.increment(e.value)
        },
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  // ── App error reports ───────────────────────────────────────────
  static int _errorsSent = 0;
  static final Set<String> _errorKeys = {};
  static Future<void> reportError(Object error, StackTrace? stack,
      String where) async {
    if (!_ready || _errorsSent >= 5) return;
    try {
      var msg = error.toString();
      if (msg.length > 500) msg = msg.substring(0, 500);
      var st = (stack ?? StackTrace.empty).toString();
      if (st.length > 2000) st = st.substring(0, 2000);
      final firstLine = st.split('\n').first;
      final key = crypto.sha1
          .convert(utf8.encode('$msg|$firstLine'))
          .toString()
          .substring(0, 16);
      if (!_errorKeys.add(key)) return;
      _errorsSent++;
      await FirebaseFirestore.instance
          .collection('appErrors')
          .doc('${_day()}_$key')
          .set({
        'day': _day(),
        'message': msg,
        'where': where,
        'stack': st,
        'count': FieldValue.increment(1),
        'version': AppConfig.appVersion,
        'platform': Platform.operatingSystem,
        'lastAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  // ── Plan upgrade request ────────────────────────────────────────
  static const _tierNames = ['Free', 'Pro', 'Business', 'Enterprise'];

  static Future<void> requestPlan(BuildContext context,
      {required int tier,
      required Set<String> addOns,
      required int extraUsers,
      required int extraVehicleBlocks}) async {
    if (tier == 0 && addOns.isEmpty && extraUsers == 0 && extraVehicleBlocks == 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Your plan moves to Free automatically when the current plan ends.')));
      return;
    }
    int months = 1;
    final promoCtrl = TextEditingController();
    bool busy = false;
    String? error;
    Map<String, dynamic>? result;
    Map<String, dynamic> pay = {};
    try {
      final s = await FirebaseFirestore.instance
          .collection('appConfig')
          .doc('payments')
          .get();
      pay = s.data() ?? {};
    } catch (_) {}
    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Future<void> send() async {
          setD(() {
            busy = true;
            error = null;
          });
          try {
            result = await VerifyService._call('requestUpgrade', {
              'tier': tier,
              'addOns': addOns.toList(),
              'extraUsers': extraUsers,
              'extraVehicleBlocks': extraVehicleBlocks,
              'months': months,
              if (promoCtrl.text.trim().isNotEmpty)
                'promoCode': promoCtrl.text.trim(),
            });
          } catch (e) {
            error = _clean(e);
          }
          if (ctx.mounted) setD(() => busy = false);
        }

        final r = result;
        final upiId = (pay['upiId'] ?? '').toString();
        final payee = (pay['payeeName'] ?? 'NavGati').toString();
        final steps = (pay['instructions'] ?? '').toString();
        final rz = pay['razorpay'] is Map ? pay['razorpay'] as Map : const {};
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(r == null
              ? 'Request ${_tierNames[tier]} plan'
              : 'Pay ₹${r['amount']} to activate'),
          content: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: r == null
                    ? [
                        const Text('How many months?'),
                        DropdownButton<int>(
                          value: months,
                          items: const [1, 3, 6, 12]
                              .map((m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(m == 1 ? '1 month' : '$m months')))
                              .toList(),
                          onChanged: busy ? null : (v) => setD(() => months = v ?? 1),
                        ),
                        TextField(
                          controller: promoCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                              labelText: 'Discount code (optional)'),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                            'NavGati will show the amount next. Your plan is switched on '
                            'by our team after your payment is received.',
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        if (error != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(error!,
                                  style: const TextStyle(color: Colors.red))),
                      ]
                    : [
                        if (((r['discount'] ?? 0) as num) > 0)
                          Text('List price ₹${r['listPrice']}, discount ₹${r['discount']}'),
                        const SizedBox(height: 8),
                        if (upiId.isNotEmpty) ...[
                          const Text('Pay by UPI to:'),
                          SelectableText(upiId,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 16)),
                          Text(payee),
                          const SizedBox(height: 8),
                          Row(children: [
                            TextButton.icon(
                                icon: const Icon(Icons.copy, size: 16),
                                label: const Text('Copy UPI ID'),
                                onPressed: () => Clipboard.setData(
                                    ClipboardData(text: upiId))),
                            TextButton.icon(
                                icon: const Icon(Icons.payment, size: 16),
                                label: const Text('Open UPI app'),
                                onPressed: () => launchUrl(
                                    Uri.parse('upi://pay?pa=${Uri.encodeComponent(upiId)}'
                                        '&pn=${Uri.encodeComponent(payee)}'
                                        '&am=${r['amount']}&cu=INR'
                                        '&tn=${Uri.encodeComponent('NavGati plan')}'),
                                    mode: LaunchMode.externalApplication)),
                          ]),
                        ] else
                          const Text(
                              'Our team will contact you with payment details.'),
                        if (steps.isNotEmpty)
                          Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(steps,
                                  style: const TextStyle(fontSize: 12))),
                        // Razorpay: placeholder until NavGati switches it on.
                        if (rz['enabled'] == true)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: OutlinedButton(
                                onPressed: null,
                                child: Text('Pay online (coming soon)')),
                          ),
                        const SizedBox(height: 10),
                        const Text(
                            'Your request has been sent. The plan switches on once '
                            'NavGati confirms your payment, and you will get a notification.',
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                      ]),
          ),
          actions: r == null
              ? [
                  TextButton(
                      onPressed: busy ? null : () => Navigator.pop(ctx),
                      child: const Text('Cancel')),
                  ElevatedButton(
                      onPressed: busy ? null : send,
                      child: Text(busy ? 'Sending…' : 'Send request')),
                ]
              : [
                  ElevatedButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Done')),
                ],
        );
      }),
    );
  }

  // ── Codes & referral ────────────────────────────────────────────
  static Future<void> codesDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    bool busy = false;
    String? msg;
    bool ok = false;
    Map<String, dynamic>? referral;
    try {
      referral = await VerifyService._call('myReferralCode', {});
    } catch (_) {}
    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Future<void> apply() async {
          setD(() {
            busy = true;
            msg = null;
          });
          try {
            final r = await VerifyService._call(
                'redeemCode', {'code': ctrl.text.trim()});
            ok = true;
            msg = (r['message'] ?? 'Code applied.').toString();
          } catch (e) {
            ok = false;
            msg = _clean(e);
          }
          if (ctx.mounted) setD(() => busy = false);
        }

        final ref = referral;
        final refOn = ref != null && ref['enabled'] == true;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Codes & referral'),
          content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: ctrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                      labelText: 'Free-trial or referral code'),
                ),
                if (msg != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(msg!,
                          style: TextStyle(
                              color: ok ? Colors.green : Colors.red))),
                if (refOn) ...[
                  const Divider(height: 28),
                  const Text('Your referral code'),
                  SelectableText('${ref['code']}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 18)),
                  Text(
                      'When a new company joins with it, you get ${ref['rewardDays']} days of ${ref['rewardTier']}.',
                      style: const TextStyle(fontSize: 12)),
                  TextButton.icon(
                      icon: const Icon(Icons.share, size: 16),
                      label: const Text('Share'),
                      onPressed: () => SharePlus.instance.share(ShareParams(
                          text: 'Join me on NavGati. Use my code ${ref['code']} when you sign up.'))),
                ],
              ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ElevatedButton(
                onPressed: busy ? null : apply,
                child: Text(busy ? 'Checking…' : 'Apply code')),
          ],
        );
      }),
    );
  }

  // ── Grievance (goes to the console's grievance register) ────────
  static Future<void> grievanceDialog(BuildContext context) async {
    final subject = TextEditingController();
    final details = TextEditingController();
    bool busy = false;
    String? error;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Future<void> send() async {
          setD(() {
            busy = true;
            error = null;
          });
          try {
            await VerifyService._call('submitGrievance',
                {'subject': subject.text.trim(), 'details': details.text.trim()});
            if (ctx.mounted) Navigator.pop(ctx);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text(
                      'Complaint received. We acknowledge within 24 hours and resolve within 15 days.')));
            }
            return;
          } catch (e) {
            error = _clean(e);
          }
          if (ctx.mounted) setD(() => busy = false);
        }

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Raise a complaint'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: subject,
                  decoration: const InputDecoration(labelText: 'Subject')),
              TextField(
                  controller: details,
                  maxLines: 5,
                  decoration:
                      const InputDecoration(labelText: 'What happened?')),
              if (error != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(error!,
                        style: const TextStyle(color: Colors.red))),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: busy ? null : send,
                child: Text(busy ? 'Sending…' : 'Send')),
          ],
        );
      }),
    );
  }

  // Data-rights request log (e.g. "access" when the user views their data).
  static Future<void> logDataRequest(String type, {String notes = ''}) async {
    if (!_ready) return;
    try {
      await VerifyService._call('logDataRequest', {'type': type, 'notes': notes});
    } catch (_) {}
  }
}
