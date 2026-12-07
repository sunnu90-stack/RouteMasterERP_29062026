// ============================================================
// verify_service.dart — part of liquid_logistics main library
// Surepass document checks through NavGati's own backend.
// The Surepass key never sits in the app: these calls go to Cloud
// Functions (verifyAadhaarStart / verifyAadhaarSubmit / verifyLookup),
// which hold the key, enforce the monthly limit and keep only minimal
// results (Aadhaar: name, birth year, last 4 digits).
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

class VerifyService {
  static const String _base =
      'https://asia-south1-liquid-logistics.cloudfunctions.net';

  // Calls a Firebase "callable" function over plain HTTPS.
  static Future<Map<String, dynamic>> _call(
      String name, Map<String, dynamic> data) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Please sign in again.');
    final token = await user.getIdToken();
    final res = await http
        .post(Uri.parse('$_base/$name'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'data': data}))
        .timeout(const Duration(seconds: 45));
    Map<String, dynamic> body = {};
    try {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {}
    if (res.statusCode == 200 && body['result'] is Map) {
      return Map<String, dynamic>.from(body['result'] as Map);
    }
    final err = body['error'];
    final msg = err is Map && err['message'] is String
        ? err['message'] as String
        : 'Verification failed. Please try again.';
    debugPrint('VerifyService $name failed: ${res.statusCode} $msg');
    throw Exception(msg);
  }

  static String _clean(Object e) =>
      e.toString().replaceFirst('Exception: ', '');

  // In-app admin "Verify docs" tab (NavGati admins only).
  static Future<Map<String, dynamic>> adminLookup(String type, String number,
          {String dob = '', String ifsc = ''}) =>
      _call('verifyLookup',
          {'type': type, 'number': number, 'dob': dob, 'ifsc': ifsc});

  // Two-step Aadhaar OTP check for a driver. The full number is sent once
  // to the backend and is never saved anywhere.
  static Future<void> showAadhaarDialog(
      BuildContext context, Driver driver) async {
    final numCtrl = TextEditingController();
    final otpCtrl = TextEditingController();
    bool consent = false;
    bool busy = false;
    String? sessionId;
    String? error;
    String? doneText;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Future<void> run(Future<void> Function() f) async {
          setD(() {
            busy = true;
            error = null;
          });
          try {
            await f();
          } catch (e) {
            error = _clean(e);
          }
          if (ctx.mounted) setD(() => busy = false);
        }

        return AlertDialog(
          title: Text('Verify Aadhaar — ${driver.name}'),
          content: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (doneText != null)
                    Text(doneText!,
                        style: const TextStyle(fontWeight: FontWeight.w700))
                  else if (sessionId == null) ...[
                    const Text(
                        'An OTP goes to the phone number linked to the driver\'s Aadhaar. '
                        'NavGati keeps only the name, birth year and last 4 digits.',
                        style: TextStyle(fontSize: 12)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: numCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 14,
                      decoration: const InputDecoration(
                          labelText: '12-digit Aadhaar number'),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: consent,
                      onChanged: (v) => setD(() => consent = v == true),
                      title: const Text(
                          'The driver agrees to this Aadhaar check',
                          style: TextStyle(fontSize: 13)),
                    ),
                  ] else ...[
                    const Text('Enter the 6-digit OTP the driver received.',
                        style: TextStyle(fontSize: 12)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: otpCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: const InputDecoration(labelText: 'OTP'),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!,
                        style: const TextStyle(
                            color: Color(0xFFEF4444), fontSize: 12)),
                  ],
                ]),
          ),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: Text(doneText != null ? 'Close' : 'Cancel')),
            if (doneText == null)
              ElevatedButton(
                onPressed: busy
                    ? null
                    : () {
                        if (sessionId == null) {
                          if (!consent) {
                            setD(() =>
                                error = 'Please confirm the driver agrees.');
                            return;
                          }
                          run(() async {
                            final r = await _call('verifyAadhaarStart', {
                              'subjectId': 'driver_${driver.id}',
                              'number': numCtrl.text
                                  .replaceAll(RegExp(r'\D'), ''),
                              'consent': true,
                            });
                            numCtrl.clear();
                            sessionId = r['sessionId'] as String?;
                          });
                        } else {
                          run(() async {
                            final r = await _call('verifyAadhaarSubmit', {
                              'sessionId': sessionId,
                              'otp': otpCtrl.text.trim(),
                            });
                            final ok = r['status'] == 'verified';
                            doneText = ok
                                ? '✅ Aadhaar verified: ${r['name'] ?? ''} (••••${r['last4'] ?? ''})'
                                : '⚠️ Aadhaar checked, but the name (${r['name'] ?? ''}) '
                                    'doesn\'t match "${driver.name}". NavGati will review it.';
                          });
                        }
                      },
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(sessionId == null ? 'Send OTP' : 'Verify'),
              ),
          ],
        );
      }),
    );
  }
}
