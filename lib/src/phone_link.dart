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
  // The number already belongs to an older NavGati account (with data).
  bool _numberTaken = false;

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
        _numberTaken = const {
          'credential-already-in-use',
          'account-exists-with-different-credential'
        }.contains(FirebaseService.lastLinkErrorCode);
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

  /// The number already has an account with data: remove the empty
  /// Google-only account just created, then sign in with the number. After
  /// that, Profile → "Connect Google account" adds Google to the old account.
  Future<void> _useExistingAccount() async {
    setState(() => _busy = true);
    stopOtpSms();
    final u = FirebaseService.currentUser;
    if (u != null && (u.phoneNumber ?? '').isEmpty) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(u.uid)
            .get();
        final hasData =
            ((doc.data() ?? const {})['companyName'] as String? ?? '')
                .trim()
                .isNotEmpty;
        if (!hasData) await u.delete();
      } catch (_) {/* keep going: signing out is enough */}
    }
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    try {
      await FirebaseService.auth.signOut();
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('rm_session_active', false);
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(context,
        MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        duration: Duration(seconds: 10),
        behavior: SnackBarBehavior.floating,
        content: Text(
            'Sign in with Phone OTP using your number. Then open Profile → '
            '"Connect Google account" to use Google sign-in with all your data.')));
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
                    if (_numberTaken) ...[
                      const SizedBox(height: 8),
                      OutlinedButton(
                          onPressed: _busy ? null : _useExistingAccount,
                          child: const Text('Use my existing account')),
                    ],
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

// ── Google sign-in shared by the login screen and Profile ─────────
class GoogleAuthHelper {
  GoogleAuthHelper._();
  static bool _ready = false;

  /// GoogleSignIn, set up once (with the Web client ID from keys.json).
  static Future<GoogleSignIn> ready() async {
    final g = GoogleSignIn.instance;
    if (!_ready) {
      await g.initialize(
          serverClientId: AppConfig.googleWebClientId.isEmpty
              ? null
              : AppConfig.googleWebClientId);
      _ready = true;
    }
    return g;
  }
}

/// Profile: add Google sign-in to the account the user is signed in to, so
/// "Sign in with Google" later opens this same account and all its data.
class ConnectGoogleTile extends StatefulWidget {
  const ConnectGoogleTile({super.key});
  @override
  State<ConnectGoogleTile> createState() => _ConnectGoogleTileState();
}

class _ConnectGoogleTileState extends State<ConnectGoogleTile> {
  bool _busy = false;

  String get _googleEmail {
    final u = FirebaseService.currentUser;
    if (u == null) return '';
    for (final p in u.providerData) {
      if (p.providerId == 'google.com') return p.email ?? u.email ?? 'Google';
    }
    return '';
  }

  Future<void> _connect() async {
    final u = FirebaseService.currentUser;
    if (u == null) return;
    setState(() => _busy = true);
    String msg;
    var ok = false;
    try {
      final g = await GoogleAuthHelper.ready();
      final account = await g.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) throw StateError('no id token');
      await u.linkWithCredential(GoogleAuthProvider.credential(idToken: idToken));
      await u.reload();
      ok = true;
      msg = 'Google account connected. You can now sign in with Google or Phone OTP; both open this account.';
    } on GoogleSignInException catch (e) {
      msg = e.code == GoogleSignInExceptionCode.canceled
          ? ''
          : 'Google sign-in isn\'t available right now. Please try later.';
    } on FirebaseAuthException catch (e) {
      debugPrint('Connect Google failed [${e.code}]: ${e.message}');
      msg = switch (e.code) {
        'provider-already-linked' => 'A Google account is already connected.',
        'credential-already-in-use' || 'email-already-in-use' =>
          'This Google account is already used by a separate NavGati login. '
              'Sign out, choose "Sign in with Google", enter your mobile number and tap '
              '"Use my existing account" — then come back here and connect again.',
        'requires-recent-login' =>
          'For safety, please sign out and sign in again, then connect Google.',
        _ => 'Could not connect Google. Please try again.',
      };
    } catch (_) {
      msg = 'Google sign-in isn\'t available right now. Please try later.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (msg.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(seconds: 8),
          backgroundColor: ok ? Colors.green : null,
          behavior: SnackBarBehavior.floating,
          content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = _googleEmail;
    return Card(
      child: ListTile(
        leading: Icon(
            email.isEmpty ? Icons.account_circle_outlined : Icons.verified_user,
            color: email.isEmpty ? const Color(0xFF0EA5E9) : Colors.green),
        title: Text(email.isEmpty
            ? 'Connect Google account'
            : 'Google sign-in connected'),
        subtitle: Text(email.isEmpty
            ? 'Then "Sign in with Google" opens this account with all your data.'
            : email),
        trailing: email.isNotEmpty
            ? null
            : (_busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.chevron_right)),
        onTap: email.isEmpty && !_busy ? _connect : null,
      ),
    );
  }
}
