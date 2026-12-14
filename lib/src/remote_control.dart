// ============================================================
// remote_control.dart  —  part of liquid_logistics main library
// Lets the RouteMaster Admin dashboard control the app live, without an
// app update (same idea as MITRA's dashboard → app control).
//
// The app only READS these Firestore documents (the dashboard writes them):
//   appConfig/features      { flags: { <feature>: true/false } }
//   appConfig/android       { minBuild, latestBuild, updateUrl, message,
//                             maintenance: bool, maintenanceMessage }
//   appConfig/announcement  { active, title, body, level: info|warning }
//   accountControl/{uid}    { status: active|suspended, reason,
//                             features: { <feature>: false } }  per company
// A feature is ON unless the dashboard switched it off. If the dashboard
// can't be reached (offline), everything stays as last known / ON.
// Feature keys: see RemoteControl.features below and the admin repo's
// docs/APP_CONTROL_CONTRACT.md. Keep the two lists in step.
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

class RemoteControl {
  RemoteControl._();

  /// Every feature the dashboard can switch off, with a plain name.
  static const Map<String, String> features = {
    'findLoad': 'Find Load',
    'postLoad': 'Dispatch / Post Load',
    'khata': 'Khata',
    'fleet': 'Fleet',
    'drivers': 'Drivers',
    'green': 'Green Impact',
    'aiAssistant': 'AI Control Tower',
    'subscriptions': 'Plans & Subscription',
    'tallyExport': 'Tally Export',
    'kredx': 'KredX Invoice Finance',
    'liveTracking': 'Live Tracking',
    'bankImport': 'Bank Statement Import',
    'notifications': 'Notifications Inbox',
    'driverMode': 'Driver Mode (driver login)',
    'gpsHub': 'GPS & Operations hub',
    'fleetMarket': 'Fleet Market (used trucks)',
    'dispatch': 'Trip stages (dispatch → delivered)',
    'routeCalc': 'Route Auto-Calculator',
  };

  static Map<String, bool> _global = {};
  static Map<String, bool> _account = {};
  static bool maintenance = false;
  static String maintenanceMessage = '';
  static bool suspended = false;
  static String suspendReason = '';
  static Map<String, dynamic>? announcement;
  static bool _isAdmin = false;
  static final List<StreamSubscription> _subs = [];
  static VoidCallback? _onChange;

  /// Start listening. [onChange] is called whenever the dashboard changes
  /// something, so the screen can rebuild.
  static Future<void> start({VoidCallback? onChange}) async {
    _onChange = onChange;
    if (!FirebaseService.isReady) return;
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    // In-app admin is retired: nobody bypasses maintenance/suspension.
    _isAdmin = false;
    final db = FirebaseFirestore.instance;
    _subs.add(db.collection('appConfig').doc('features').snapshots().listen(
        (d) {
      _global = _boolMap(d.data()?['flags']);
      _changed();
    }, onError: (_) {}));
    _subs.add(db.collection('appConfig').doc('android').snapshots().listen(
        (d) {
      final m = d.data() ?? const {};
      maintenance = m['maintenance'] == true;
      maintenanceMessage = (m['maintenanceMessage'] ?? '').toString();
      _changed();
    }, onError: (_) {}));
    _subs.add(db
        .collection('appConfig')
        .doc('announcement')
        .snapshots()
        .listen((d) {
      final m = d.data();
      announcement = (m != null && m['active'] == true) ? m : null;
      _changed();
    }, onError: (_) {}));
    final owner = FirebaseService.dataOwnerUid;
    if (owner.isNotEmpty) {
      _subs.add(db.collection('accountControl').doc(owner).snapshots().listen(
          (d) {
        final m = d.data() ?? const {};
        suspended = m['status'] == 'suspended';
        suspendReason = (m['reason'] ?? '').toString();
        _account = _boolMap(m['features']);
        _changed();
      }, onError: (_) {}));
    }
  }

  static Map<String, bool> _boolMap(Object? raw) {
    if (raw is! Map) return {};
    return {
      for (final e in raw.entries)
        if (e.value is bool) e.key.toString(): e.value as bool
    };
  }

  static void _changed() => _onChange?.call();

  /// True for a real Indian mobile number (starts with 6-9), or for a test
  /// number the team listed in RouteMaster Admin › App control › Test phone
  /// numbers (appConfig/testing). Those must also be added in Firebase ›
  /// Authentication › Phone › "Phone numbers for testing" (no SMS is sent).
  /// The list is read only when a number fails the normal check.
  static Future<bool> validPhone(String ten) async {
    if (RegExp(r'^[6-9]\d{9}$').hasMatch(ten)) return true;
    if (!RegExp(r'^\d{10}$').hasMatch(ten)) return false;
    try {
      final d = await FirebaseFirestore.instance.collection('appConfig').doc('testing').get();
      final list = d.data()?['phones'];
      return list is List && list.map((e) => e.toString()).contains(ten);
    } catch (_) {
      return false;
    }
  }

  /// True unless the dashboard switched [feature] off (for everyone or for
  /// this company).
  static bool on(String feature) =>
      (_account[feature] ?? true) && (_global[feature] ?? true);

  /// Maintenance or suspension blocks the app (NavGati admins still get in).
  static bool get blocked => !_isAdmin && (maintenance || suspended);

  /// Opens [build] only if [feature] is on; otherwise a "switched off" page.
  static Widget gate(String feature, Widget Function() build) {
    if (!on(feature)) return _FeatureOffScreen(feature: feature);
    NavGatiLink.count(feature); // usage counts for the console
    return build();
  }

  /// Full-screen message for maintenance or a suspended account.
  static Widget blockScreen() {
    final title = suspended ? 'Account on hold' : 'NavGati is being updated';
    final body = suspended
        ? (suspendReason.isNotEmpty
            ? suspendReason
            : 'Your account has been put on hold. Please contact NavGati support.')
        : (maintenanceMessage.isNotEmpty
            ? maintenanceMessage
            : 'We are making NavGati better. Please try again in a little while.');
    return Material(
      color: const Color(0xFF0B1220),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(suspended ? Icons.lock_clock_outlined : Icons.build_circle,
                  size: 64, color: const Color(0xFF38BDF8)),
              const SizedBox(height: 18),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Text(body,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Color(0xFFCBD5E1), fontSize: 14, height: 1.4)),
            ],
          ),
        ),
      ),
    );
  }

  /// Thin banner for a dashboard announcement ('' when there is none).
  static Widget? banner() {
    final a = announcement;
    if (a == null) return null;
    final warn = a['level'] == 'warning';
    final title = (a['title'] ?? '').toString();
    final body = (a['body'] ?? '').toString();
    if (title.isEmpty && body.isEmpty) return null;
    return Material(
      color: warn ? const Color(0xFFFFF7ED) : const Color(0xFFEFF6FF),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(children: [
          Icon(warn ? Icons.warning_amber_rounded : Icons.campaign_outlined,
              size: 18,
              color: warn ? const Color(0xFFC2410C) : const Color(0xFF1D4ED8)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title.isEmpty ? body : (body.isEmpty ? title : '$title — $body'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: warn
                      ? const Color(0xFF9A3412)
                      : const Color(0xFF1E3A8A)),
            ),
          ),
        ]),
      ),
    );
  }
}

class _FeatureOffScreen extends StatelessWidget {
  final String feature;
  const _FeatureOffScreen({required this.feature});

  @override
  Widget build(BuildContext context) {
    final name = RemoteControl.features[feature] ?? 'This feature';
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.toggle_off_outlined,
                size: 56, color: Color(0xFF94A3B8)),
            const SizedBox(height: 12),
            Text('$name is switched off right now.',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            const Text('Please try again later.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF64748B))),
          ]),
        ),
      ),
    );
  }
}
