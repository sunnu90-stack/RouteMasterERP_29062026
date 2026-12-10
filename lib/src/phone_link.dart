// ============================================================
// phone_link.dart — part of liquid_logistics main library
// After "Sign in with Google", NavGati still needs the user's own mobile
// number (drivers, parties, KYC and support all use it). This screen sends
// an OTP to that number and adds it to the same account, so the account
// has both Google and a verified mobile number. Nobody gets past it
// without a verified number.
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

class PhoneLinkScreen extends StatefulWidget {
  /// Where to go once the number is verified.
  final Widget Function() next;
  const PhoneLinkScreen({super.key, required this.next});

  @override
  State<PhoneLinkScreen> createState() => _PhoneLinkScreenState();
}

class _PhoneLinkScreenState extends State<PhoneLinkScreen>
    with WidgetsBindingObserver, _OtpSmsMixin<PhoneLinkScreen> {
  static const _brand = Color(0xFF0EA5E9);
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  String? _verificationId;
  bool _busy = false;
  String? _error;
  DateTime? _lastSent;

  @override
  void initState() {
    super.initState();
    initOtpSms();
  }

  @override
  void dispose() {
    disposeOtpSms();
    _phone.dispose();
    _otp.dispose();
    super.dispose();
  }

  @override
  bool get otpStepActive => _verificationId != null && !_busy;

  @override
  void onOtpFound(String code) {
    _otp.text = code;
    _verify();
  }

  String get _ten => _phone.text.replaceAll(RegExp(r'\D'), '');

  Future<void> _send({bool resend = false}) async {
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(_ten)) {
      setState(() => _error = 'Enter your 10-digit mobile number.');
      return;
    }
    final last = _lastSent;
    if (resend && last != null) {
      final wait = 30 - DateTime.now().difference(last).inSeconds;
      if (wait > 0) {
        setState(() => _error = 'Please wait $wait seconds before resending.');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    unawaited(listenForOtpSms());
    await FirebaseService.sendOTP(
      phone: '+91$_ten',
      link: true,
      resend: resend,
      onCodeSent: (vid) {
        if (!mounted) return;
        if (vid == 'AUTO_VERIFIED') {
          _done();
          return;
        }
        startSmsWait();
        setState(() {
          _verificationId = vid;
          _busy = false;
          _lastSent = DateTime.now();
        });
      },
      onError: (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = e;
        });
      },
    );
  }

  Future<void> _verify() async {
    final vid = _verificationId;
    if (vid == null || _otp.text.trim().length < 6) {
      setState(() => _error = 'Enter the 6-digit OTP.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await FirebaseService.linkPhoneOTP(
        verificationId: vid, otp: _otp.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    _done();
  }

  Future<void> _done() async {
    stopOtpSms();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('rm_phone', _ten);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
        content: Text('Mobile number verified.')));
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => widget.next()));
  }

  Future<void> _useAnotherAccount() async {
    stopOtpSms();
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    await FirebaseService.auth.signOut();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('rm_session_active', false);
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(context,
        MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final email = FirebaseService.currentUser?.email ?? '';
    final sent = _verificationId != null;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFFF6FAFF),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.phone_android_rounded,
                        size: 52, color: _brand),
                    const SizedBox(height: 12),
                    const Text('Add your mobile number',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A))),
                    const SizedBox(height: 6),
                    Text(
                        '${email.isEmpty ? 'You signed in with Google.' : 'Signed in as $email.'} '
                        'NavGati needs your mobile number to finish setting up your account. '
                        'We\'ll send a one-time code to check it.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Color(0xFF475569), fontSize: 13)),
                    const SizedBox(height: 22),
                    TextField(
                      controller: _phone,
                      enabled: !sent && !_busy,
                      keyboardType: TextInputType.phone,
                      maxLength: 10,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                          labelText: 'Mobile number',
                          prefixText: '+91 ',
                          counterText: '',
                          border: OutlineInputBorder()),
                    ),
                    if (sent) ...[
                      const SizedBox(height: 16),
                      otpSmsStep(_brand),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _otp,
                        enabled: !_busy,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly
                        ],
                        decoration: const InputDecoration(
                            labelText: '6-digit OTP',
                            counterText: '',
                            border: OutlineInputBorder()),
                        onSubmitted: (_) => _verify(),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(_error!,
                          style: const TextStyle(
                              color: Color(0xFFB91C1C), fontSize: 13)),
                    ],
                    const SizedBox(height: 18),
                    FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: _brand,
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                      onPressed: _busy ? null : (sent ? _verify : _send),
                      child: _busy
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : Text(sent ? 'Verify number' : 'Send OTP'),
                    ),
                    if (sent)
                      Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton(
                                onPressed: _busy
                                    ? null
                                    : () {
                                        stopOtpSms();
                                        setState(() {
                                          _verificationId = null;
                                          _otp.clear();
                                          _error = null;
                                        });
                                      },
                                child: const Text('Change number')),
                            TextButton(
                                onPressed:
                                    _busy ? null : () => _send(resend: true),
                                child: const Text('Resend OTP')),
                          ]),
                    const SizedBox(height: 8),
                    TextButton(
                        onPressed: _busy ? null : _useAnotherAccount,
                        child: const Text('Sign in with a different account')),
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
