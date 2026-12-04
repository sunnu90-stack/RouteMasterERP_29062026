// ============================================================
// otp_sms.dart  —  part of liquid_logistics main library
// Reads the login OTP from the SMS (same solution as MITRA v1.0.6+7).
//
// 1. Listening starts at "Send OTP", BEFORE the SMS is sent: Android only
//    offers SMS that arrive after listening starts. When the SMS lands
//    (Inbox or Spam), Android asks "Allow NavGati to read this message?"
//    (SMS User Consent API: no SMS permission). Tapping Allow fills the code.
// 2. If NavGati is in the background when the SMS lands, the plugin copy in
//    packages/smart_auth holds the pop-up and posts "NavGati: your OTP has
//    arrived". Opening NavGati shows the pop-up.
// 3. The big circle opens the SMS app so the user can copy the OTP (also
//    from Spam). Coming back pastes it in. For the first 30 s after the OTP
//    is sent the circle is locked, so the user waits for the pop-up instead.
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

mixin _OtpSmsMixin<T extends StatefulWidget>
    on State<T>, WidgetsBindingObserver {
  static const _noticeChannel = MethodChannel('routemaster/otp_notice');

  bool otpListening = false;
  bool _openedSmsApp = false;
  // Seconds left before the circle unlocks (0 = unlocked).
  int smsWait = 0;
  Timer? _smsWaitTimer;
  // One-line help under the circle ('' = show the default help).
  String otpHint = '';

  /// A 6-digit code was found in the SMS or the clipboard.
  void onOtpFound(String code);

  /// True while the OTP step is on screen and nothing is verifying.
  bool get otpStepActive;

  void initOtpSms() => WidgetsBinding.instance.addObserver(this);

  void disposeOtpSms() {
    _smsWaitTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (otpListening) SmartAuth.instance.removeUserConsentApiListener();
  }

  /// Call when the OTP has been sent: locks the circle for 30 seconds.
  void startSmsWait() {
    _smsWaitTimer?.cancel();
    if (!mounted) return;
    setState(() => smsWait = 30);
    _smsWaitTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || smsWait <= 1) {
        t.cancel();
        if (mounted) setState(() => smsWait = 0);
        return;
      }
      setState(() => smsWait--);
    });
  }

  /// Unlocks the circle early (pop-up denied, or listening ended).
  void unlockSmsCircle() {
    _smsWaitTimer?.cancel();
    if (mounted && smsWait != 0) setState(() => smsWait = 0);
  }

  /// "Change number" / leaving the OTP step: stop listening, reset.
  void stopOtpSms() {
    if (otpListening) SmartAuth.instance.removeUserConsentApiListener();
    unlockSmsCircle();
    otpHint = '';
  }

  /// Start at "Send OTP", before the SMS is sent. Listens up to 5 minutes;
  /// a resend reuses the same listening.
  Future<void> listenForOtpSms() async {
    if (otpListening) return;
    setState(() {
      otpListening = true;
      otpHint = '';
    });
    try {
      await _noticeChannel.invokeMethod('setTexts', {
        'title': 'NavGati: your OTP has arrived',
        'body': 'Tap to open NavGati and fill in the code.',
      });
    } catch (_) {/* notice keeps its default text */}
    try {
      final res =
          await SmartAuth.instance.getSmsWithUserConsentApi(matcher: r'\d{6}');
      if (!mounted) return;
      String? code;
      if (res.hasData) {
        code = res.requireData.code ??
            RegExp(r'(?<!\d)\d{6}(?!\d)')
                .firstMatch(res.requireData.sms)
                ?.group(0);
      }
      if (code != null) {
        setState(() => otpHint = '');
        onOtpFound(code);
      } else if (otpStepActive) {
        // No code (pop-up denied, expired or failed): unlock the circle.
        unlockSmsCircle();
        setState(() => otpHint =
            'Tap the circle, open the OTP message (in Google Messages: profile photo → Spam), copy the code and come back.');
      }
    } catch (_) {
      // The circle still works: open the SMS app and copy the code.
      unlockSmsCircle();
    } finally {
      if (mounted) setState(() => otpListening = false);
    }
  }

  /// The circle: opens the phone's SMS app so the user can find the OTP
  /// (Inbox or Spam) and copy it. Coming back pastes it in.
  Future<void> openSmsApp() async {
    const intent = AndroidIntent(
      action: 'android.intent.action.MAIN',
      category: 'android.intent.category.APP_MESSAGING',
    );
    try {
      if (await intent.canResolveActivity() ?? false) {
        _openedSmsApp = true;
        await intent.launch();
        return;
      }
    } catch (_) {
      _openedSmsApp = false;
    }
    if (!mounted) return;
    setState(() => otpHint =
        'Open your SMS app, find the OTP (in Google Messages: profile photo → Spam), copy it and come back.');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _openedSmsApp) {
      // Android lets an app read the clipboard only once its window has focus.
      Future.delayed(
          const Duration(milliseconds: 600), _pasteOtpFromClipboard);
    }
  }

  /// Back from the SMS app: if a 6-digit code was copied, fill it in.
  Future<void> _pasteOtpFromClipboard() async {
    if (!mounted || !_openedSmsApp) return;
    _openedSmsApp = false;
    if (!otpStepActive) return;
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (text == null || text.length > 300) return;
      final code = RegExp(r'(?<!\d)\d{6}(?!\d)').firstMatch(text)?.group(0);
      if (code != null && mounted) onOtpFound(code);
    } catch (_) {/* clipboard not readable: the user types the code */}
  }

  /// The circle, its help line, and the default help text.
  Widget otpSmsStep(Color color) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Get your OTP',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A))),
          const SizedBox(height: 4),
          _SmsReadRing(
            color: color,
            busy: smsWait > 0,
            enabled: otpStepActive,
            onTap: openSmsApp,
            label: 'Open SMS\n& copy OTP',
            busyLabel: 'Watch for\nthe pop-up\n${smsWait}s',
          ),
          Text(
              otpHint.isNotEmpty
                  ? otpHint
                  : 'When Android asks, tap "Allow" and the code fills in by itself.\nNo pop-up? Tap the circle. In Google Messages, tap your profile photo (top right) → Spam. Open the OTP message, copy the code and come back.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 12)),
        ],
      );
}

// ── Big round "Read OTP from SMS" step: ripples + slow dashed ring ──
class _SmsReadRing extends StatefulWidget {
  final Color color;
  final bool busy;
  final bool enabled;
  final VoidCallback onTap;
  final String label;
  final String busyLabel;

  const _SmsReadRing({
    required this.color,
    required this.busy,
    required this.enabled,
    required this.onTap,
    required this.label,
    required this.busyLabel,
  });

  @override
  State<_SmsReadRing> createState() => _SmsReadRingState();
}

class _SmsReadRingState extends State<_SmsReadRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 2));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _SmsReadRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  // Animate only while the step is waiting for a tap.
  void _sync() {
    final animate = widget.enabled && !widget.busy;
    if (animate && !_c.isAnimating) _c.repeat();
    if (!animate && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _ripple(double phase) {
    final t = (_c.value + phase) % 1.0;
    return Transform.scale(
      scale: 1 + 0.45 * t,
      child: Container(
        width: 130,
        height: 130,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.color.withValues(alpha: 0.35 * (1 - t)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canTap = widget.enabled && !widget.busy;
    return SizedBox(
      width: 210,
      height: 210,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) => Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (_c.isAnimating) ...[_ripple(0), _ripple(0.5)],
            // 12 dashes = 30° apart, so the 60° turn per loop is seamless.
            Transform.rotate(
              angle: _c.value * math.pi / 3,
              child: CustomPaint(
                size: const Size(155, 155),
                painter: _DashedRingPainter(widget.color),
              ),
            ),
            child!,
          ],
        ),
        child: Semantics(
          button: true,
          label: widget.busy ? widget.busyLabel : widget.label,
          excludeSemantics: true,
          child: Material(
            color: canTap ? widget.color : widget.color.withValues(alpha: 0.6),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            elevation: 6,
            child: InkWell(
              onTap: canTap ? widget.onTap : null,
              child: SizedBox(
                width: 130,
                height: 130,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    widget.busy
                        ? const SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(
                                color: Colors.white, strokeWidth: 3))
                        : const Icon(Icons.sms_outlined,
                            size: 34, color: Colors.white),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        widget.busy ? widget.busyLabel : widget.label,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            height: 1.15,
                            color: Colors.white),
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

class _DashedRingPainter extends CustomPainter {
  final Color color;
  const _DashedRingPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final rect = (Offset.zero & size).deflate(2);
    const dashes = 12;
    const step = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect, i * step, step * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRingPainter oldDelegate) =>
      oldDelegate.color != color;
}
