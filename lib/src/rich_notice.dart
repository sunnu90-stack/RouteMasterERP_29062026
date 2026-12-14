// ============================================================
// rich_notice.dart — part of liquid_logistics main library
// Broadcasts designed in the RouteMaster Admin console (NavGati team only):
//   • Notice / NoticeDesign: colours, icon, bold / italic / underline,
//     promo picture, and where a tap opens
//   • NoticeRow (collapsed: banner / inbox row) and showNotice (expanded
//     card / launch pop-up)
//   • NavGatiRoutes: opens the right screen for a tapped push, banner,
//     inbox card or pop-up; web links ask for confirmation first
//   • PromoPopups: promo pop-ups at app launch, N times a day per user
// The phone's own notification tray shows plain title, text and picture.
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

class NoticeIcons {
  NoticeIcons._();
  static const Map<String, IconData> _map = {
    'notifications_active': Icons.notifications_active_rounded,
    'campaign': Icons.campaign_rounded,
    'local_offer': Icons.local_offer_rounded,
    'celebration': Icons.celebration_rounded,
    'card_giftcard': Icons.card_giftcard_rounded,
    'star': Icons.star_rounded,
    'bolt': Icons.bolt_rounded,
    'info': Icons.info_rounded,
    'warning': Icons.warning_amber_rounded,
    'verified': Icons.verified_rounded,
    'local_shipping': Icons.local_shipping_rounded,
    'inventory_2': Icons.inventory_2_rounded,
    'route': Icons.route_rounded,
    'payments': Icons.payments_rounded,
    'schedule': Icons.schedule_rounded,
    'support_agent': Icons.support_agent_rounded,
    'system_update': Icons.system_update_rounded,
    'handshake': Icons.handshake_rounded,
  };
  static IconData of(String name) =>
      _map[name] ?? Icons.notifications_active_rounded;
}

class NoticeDesign {
  final Color bg, fg, accent;
  final String icon;
  final bool tb, ti, tu, bb, bi, bu;
  const NoticeDesign(this.bg, this.fg, this.accent, this.icon,
      {this.tb = true,
      this.ti = false,
      this.tu = false,
      this.bb = false,
      this.bi = false,
      this.bu = false});

  static const Map<String, List<String>> _looks = {
    'info': ['#FFFFFF', '#0F172A', '#16A34A', 'notifications_active'],
    'promo': ['#FFF7ED', '#7C2D12', '#F59E0B', 'local_offer'],
    'warning': ['#FEF2F2', '#7F1D1D', '#EF4444', 'warning'],
    'update': ['#EFF6FF', '#0C4A6E', '#0EA5E9', 'system_update'],
  };

  static Color _hex(dynamic v, String fallback) {
    final s = (v is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v))
        ? v
        : fallback;
    return Color(int.parse('FF${s.substring(1)}', radix: 16));
  }

  factory NoticeDesign.from(dynamic raw, String type) {
    final look = _looks[type] ?? _looks['info']!;
    final d = raw is Map ? raw : const {};
    bool f(String k, [bool def = false]) => d[k] is bool ? d[k] as bool : def;
    return NoticeDesign(_hex(d['bg'], look[0]), _hex(d['fg'], look[1]),
        _hex(d['accent'], look[2]), (d['icon'] as String?) ?? look[3],
        tb: f('tb', true),
        ti: f('ti'),
        tu: f('tu'),
        bb: f('bb'),
        bi: f('bi'),
        bu: f('bu'));
  }

  TextStyle title(double size) => TextStyle(
      color: fg,
      fontSize: size,
      fontWeight: tb ? FontWeight.w800 : FontWeight.w500,
      fontStyle: ti ? FontStyle.italic : FontStyle.normal,
      decoration: tu ? TextDecoration.underline : TextDecoration.none,
      decorationColor: fg);
  TextStyle body(double size) => TextStyle(
      color: fg.withValues(alpha: 0.92),
      fontSize: size,
      fontWeight: bb ? FontWeight.w700 : FontWeight.w400,
      fontStyle: bi ? FontStyle.italic : FontStyle.normal,
      decoration: bu ? TextDecoration.underline : TextDecoration.none,
      decorationColor: fg);
}

class Notice {
  final String title, body, type;
  final NoticeDesign design;
  final String mediaUrl;
  final Map<String, String> action; // kind, loadId, url, label
  const Notice(
      this.title, this.body, this.type, this.design, this.mediaUrl, this.action);

  bool get hasAction => (action['kind'] ?? '').isNotEmpty;

  /// From a broadcasts doc, a users/{uid}/notifications doc or appPopups doc.
  factory Notice.fromMap(Map<String, dynamic> d) {
    var type = (d['type'] as String?) ??
        ((d['data'] is Map) ? (d['data']['type'] as String?) : null) ??
        'info';
    if (type.startsWith('admin_')) type = type.substring(6);
    final a = d['action'] is Map ? d['action'] as Map : const {};
    final action = <String, String>{
      for (final k in ['kind', 'loadId', 'url', 'label'])
        if (a[k] != null) k: a[k].toString(),
    };
    if ((action['kind'] ?? '').isEmpty) {
      final k = NavGatiRoutes.actionForType(type);
      if (k.isNotEmpty) action['kind'] = k;
    }
    final m = d['media'] is Map ? d['media'] as Map : const {};
    final url = (m['url'] as String?) ?? '';
    return Notice(
        (d['title'] as String?) ?? 'NavGati',
        (d['body'] as String?) ?? (d['message'] as String?) ?? '',
        type,
        NoticeDesign.from(d['design'], type),
        url.startsWith('https://') ? url : '',
        action);
  }
}

/// Collapsed look: in-app banner and inbox row.
class NoticeRow extends StatelessWidget {
  final Notice n;
  final bool unread;
  final String when;
  final VoidCallback? onTap;
  const NoticeRow(
      {super.key,
      required this.n,
      this.unread = false,
      this.when = '',
      this.onTap});
  @override
  Widget build(BuildContext context) {
    final d = n.design;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: d.bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: unread ? d.accent : d.fg.withValues(alpha: 0.12),
                width: unread ? 1.5 : 1)),
        child: Row(children: [
          CircleAvatar(
              radius: 17,
              backgroundColor: d.accent,
              child: Icon(NoticeIcons.of(d.icon), color: Colors.white, size: 18)),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(n.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: d.title(13.5)),
                if (n.body.isNotEmpty)
                  Text(n.body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: d.body(12)),
                if (when.isNotEmpty)
                  Text(when,
                      style: TextStyle(
                          fontSize: 10, color: d.fg.withValues(alpha: 0.6))),
              ])),
          if (n.mediaUrl.isNotEmpty) ...[
            const SizedBox(width: 8),
            ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(n.mediaUrl,
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink())),
          ],
        ]),
      ),
    );
  }
}

/// Expanded look: the opened card, also used for launch pop-ups.
Future<void> showNotice(BuildContext context, Notice n,
    {bool popup = false}) {
  final d = n.design;
  return showDialog(
      context: context,
      barrierDismissible: !popup,
      builder: (c) => Dialog(
            backgroundColor: d.bg,
            insetPadding: const EdgeInsets.all(20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (n.mediaUrl.isNotEmpty) ...[
                        // The whole picture, never cropped (GIFs play too).
                        ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxHeight:
                                      MediaQuery.of(c).size.height * 0.45),
                              child: Image.network(n.mediaUrl,
                                width: double.infinity,
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.high,
                                loadingBuilder: (_, child, p) => p == null
                                    ? child
                                    : const SizedBox(
                                        height: 160,
                                        child: Center(
                                            child: CircularProgressIndicator())),
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink()))),
                        const SizedBox(height: 12),
                      ],
                      Row(children: [
                        CircleAvatar(
                            radius: 18,
                            backgroundColor: d.accent,
                            child: Icon(NoticeIcons.of(d.icon),
                                color: Colors.white, size: 20)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(n.title, style: d.title(17))),
                      ]),
                      if (n.body.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(n.body, style: d.body(14)),
                      ],
                      const SizedBox(height: 14),
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        TextButton(
                            onPressed: () => Navigator.pop(c),
                            style: TextButton.styleFrom(foregroundColor: d.fg),
                            child: const Text('Close')),
                        if (n.hasAction) ...[
                          const SizedBox(width: 8),
                          ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: d.accent,
                                  foregroundColor: Colors.white),
                              onPressed: () {
                                Navigator.pop(c);
                                NavGatiRoutes.open(context, n.action);
                              },
                              child: Text((n.action['label'] ?? '').isNotEmpty
                                  ? n.action['label']!
                                  : 'Open')),
                        ],
                      ]),
                    ]),
              ),
            ),
          ));
}

/// Where a tapped notification goes. MainShell attaches the handler that
/// switches tabs / opens screens; a tap that arrives before that waits.
class NavGatiRoutes {
  NavGatiRoutes._();
  static void Function(Map<String, String>)? _handler;
  static Map<String, String>? _pending;

  static void attach(void Function(Map<String, String>) h) {
    _handler = h;
    final p = _pending;
    _pending = null;
    if (p != null) Future.delayed(const Duration(milliseconds: 600), () => h(p));
  }

  static void detach() => _handler = null;

  /// Notifications sent by NavGati itself (not designed in the console).
  static String actionForType(String type) {
    if (type.startsWith('upgrade_') ||
        type.startsWith('plan_') ||
        type == 'referral_reward') {
      return 'plans';
    }
    if (type == 'trip_stage') return 'khata';
    if (type == 'load_rejected') return 'postLoad';
    if (type == 'daily_report') return 'gpsHub';
    if (type.startsWith('market_')) return 'market';
    if (type == 'doc_expiry') return 'documents';
    return '';
  }

  /// A push the user tapped in the phone's tray (data payload).
  static void fromPush(Map<String, dynamic> data) {
    final m = <String, String>{
      'kind': (data['action'] ?? '').toString(),
      'loadId': (data['loadId'] ?? '').toString(),
      'url': (data['url'] ?? '').toString(),
    };
    if (m['kind']!.isEmpty) {
      var t = (data['type'] ?? '').toString();
      if (t.startsWith('admin_')) t = t.substring(6);
      m['kind'] = actionForType(t);
    }
    // GPS alerts and the daily GPS report (sent by tracking.js) open the
    // GPS & Operations hub.
    final from = (data['kind'] ?? '').toString();
    if (m['kind']!.isEmpty &&
        (from == 'navgati_alert' || from == 'navgati_report')) {
      m['kind'] = 'gpsHub';
    }
    if (m['kind']!.isEmpty) return;
    if (_handler == null) {
      _pending = m;
    } else {
      _handler!(m);
    }
  }

  /// A tap inside the app (banner, inbox card, pop-up button).
  static Future<void> open(BuildContext context, Map<String, String> a) async {
    final kind = a['kind'] ?? '';
    if (kind.isEmpty) return;
    if (kind == 'url') {
      await openExternal(context, a['url'] ?? '');
      return;
    }
    Navigator.of(context).popUntil((r) => r.isFirst);
    _handler?.call(a);
  }

  /// Web links leave the app only after the user confirms.
  static Future<void> openExternal(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return;
    final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              shape:
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: const Text('You are leaving NavGati'),
              content: SingleChildScrollView(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                          'This link opens a website that is operated by a third party, not by NavGati.',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10)),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(uri.host,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800)),
                              Text(url,
                                  style: const TextStyle(
                                      fontSize: 11, color: Color(0xFF64748B))),
                            ]),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                          'NavGati does not control, endorse or verify the content, '
                          'products, services, pricing or security of external '
                          'websites, and is not responsible or liable for them or '
                          'for any transaction, communication or loss arising from '
                          'your use of them. Any information you share there is '
                          'governed by that website\'s own terms and privacy policy, '
                          'not by NavGati\'s.',
                          style: TextStyle(fontSize: 12.5, height: 1.35)),
                      const SizedBox(height: 8),
                      const Text('Continue only if you trust this website.',
                          style: TextStyle(fontSize: 12.5)),
                    ]),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Stay in NavGati')),
                ElevatedButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Continue')),
              ],
            ));
    if (go == true) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}

/// Promo pop-ups at app launch (set up in the console). Each pop-up shows
/// at most "perDay" times a day per phone, between its start and last day.
class PromoPopups {
  PromoPopups._();
  static bool _ran = false;

  static Future<void> showDue(BuildContext context, {required bool isPaid}) async {
    if (_ran) return; // once per app launch
    _ran = true;
    if (!FirebaseService.isReady) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      final db = FirebaseFirestore.instance;
      final results = await Future.wait([
        db.collection('appPopups').where('active', isEqualTo: true).limit(20).get(),
        db.collection('users').doc(uid).collection('popups').limit(50).get(),
      ]);
      final mine = results[1].docs.map((d) => d.id).toSet();
      final now = DateTime.now().millisecondsSinceEpoch;
      final due = results[0].docs.where((d) {
        final x = d.data();
        final aud = x['audience'] as String? ?? 'all';
        final forMe = aud == 'all' ||
            (aud == 'paid' && isPaid) ||
            (aud == 'uids' && mine.contains(d.id));
        final start = (x['startAtMs'] as num?)?.toInt() ?? 0;
        final end = (x['endAtMs'] as num?)?.toInt();
        return forMe && start <= now && (end == null || end > now);
      }).toList()
        ..sort((a, b) => ((b.data()['startAtMs'] as num?) ?? 0)
            .compareTo((a.data()['startAtMs'] as num?) ?? 0));
      if (due.isEmpty) return;
      final p = await SharedPreferences.getInstance();
      final t = DateTime.now();
      final day =
          '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}';
      for (final d in due) {
        final perDay = (d.data()['perDay'] as num?)?.toInt() ?? 1;
        final key = 'pp_${d.id}_$day';
        final seen = p.getInt(key) ?? 0;
        if (seen >= perDay) continue;
        await p.setInt(key, seen + 1);
        if (!context.mounted) return;
        await showNotice(context, Notice.fromMap(d.data()), popup: true);
        return; // one pop-up per launch
      }
    } catch (_) {}
  }
}
