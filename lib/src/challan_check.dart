// ============================================================
// challan_check.dart — part of liquid_logistics main library
// • DocExpiry: reads document expiry dates and gives days left + colours
//   (Fleet tab › Compliance Vault, "Documents expiring" card).
// • ChallanCheck: "Check challans" for a vehicle (Fleet tab, Fleet Market).
//   Uses the checkChallan Cloud Function (Surepass, when switched on in
//   RouteMaster Admin › Document checks). When it is off, the official
//   Parivahan e-challan site opens with the number copied.
// Reminders 30, 15, 7 and 1 day(s) before expiry are sent by the nightly
// backend job (functions/index.js › runDocExpiryReminders).
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

class DocExpiry {
  DocExpiry._();

  /// "31/03/2027", "31-03-2027" or "2027-03-31" → date; null if none.
  static DateTime? parse(String v) {
    final s = v.trim();
    var m = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$').firstMatch(s);
    if (m != null) {
      return DateTime(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
    }
    m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
    if (m != null) {
      return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
    }
    return null;
  }

  /// Whole days from today to [v] (negative = expired); null if no date.
  static int? daysLeft(String v) {
    final d = parse(v);
    if (d == null) return null;
    final now = DateTime.now();
    return d.difference(DateTime(now.year, now.month, now.day)).inDays;
  }

  static String text(int days) => days < 0
      ? 'Expired ${-days} day${days == -1 ? '' : 's'} ago'
      : days == 0
          ? 'Expires today'
          : '$days day${days == 1 ? '' : 's'} left';

  /// Background and text colour for a days-left chip.
  static (Color, Color) colors(int? days) {
    if (days == null) return (const Color(0xFFF1F5F9), const Color(0xFF475569));
    if (days < 0) return (const Color(0xFFFEE2E2), const Color(0xFFB91C1C));
    if (days <= 7) return (const Color(0xFFFFEDD5), const Color(0xFFC2410C));
    if (days <= 30) return (const Color(0xFFFEF3C7), const Color(0xFF92400E));
    return (const Color(0xFFDCFCE7), const Color(0xFF166534));
  }

  static Widget chip(int? days) {
    final (bg, fg) = colors(days);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(days == null ? 'No date' : text(days),
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: fg)),
    );
  }

  /// Uploaded documents of [fleet] that expire within [withinDays] (or have
  /// expired), soonest first.
  static List<(Asset, FleetDoc, int)> dueSoon(List<Asset> fleet, {int withinDays = 30}) {
    final out = <(Asset, FleetDoc, int)>[];
    for (final a in fleet) {
      for (final d in a.docs) {
        if (!d.isUploaded) continue;
        final left = daysLeft(d.expiryDate);
        if (left != null && left <= withinDays) out.add((a, d, left));
      }
    }
    out.sort((x, y) => x.$3.compareTo(y.$3));
    return out;
  }

  /// Soonest days-left among a vehicle's uploaded documents.
  static int? soonest(Asset a) {
    int? best;
    for (final d in a.docs) {
      if (!d.isUploaded) continue;
      final l = daysLeft(d.expiryDate);
      if (l != null && (best == null || l < best)) best = l;
    }
    return best;
  }
}

class ChallanCheck {
  ChallanCheck._();
  static const parivahanUrl = 'https://echallan.parivahan.gov.in/index/accused-challan';

  /// Check one of my vehicles ([vehicleId] = its fleet id) or the truck in a
  /// Fleet Market ad ([adId]; the seller's number is never shown).
  static Future<void> show(BuildContext context,
      {String vehicleNo = '', String vehicleId = '', String adId = ''}) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _ChallanSheet(vehicleNo: vehicleNo, vehicleId: vehicleId, adId: adId),
    );
  }

  static Future<void> openParivahan(BuildContext context, String number) async {
    if (number.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: number.replaceAll(' ', '').toUpperCase()));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('${number.toUpperCase()} copied. Paste it on the Parivahan page, fill the captcha and tap Get Detail.')));
      }
    }
    await launchUrl(Uri.parse(parivahanUrl), mode: LaunchMode.externalApplication);
  }
}

class _ChallanSheet extends StatefulWidget {
  final String vehicleNo, vehicleId, adId;
  const _ChallanSheet({required this.vehicleNo, required this.vehicleId, required this.adId});
  @override
  State<_ChallanSheet> createState() => _ChallanSheetState();
}

class _ChallanSheetState extends State<_ChallanSheet> {
  bool loading = true;
  String? error;
  Map<String, dynamic> r = {};

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final out = await VerifyService._call('checkChallan', {
        if (widget.vehicleId.isNotEmpty) 'vehicleId': widget.vehicleId,
        if (widget.adId.isNotEmpty) 'adId': widget.adId,
      });
      if (mounted) setState(() => r = out);
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  static String _when(DateTime t) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '${t.day} ${m[t.month - 1]}, $h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  String get number => (r['number'] ?? '').toString().isNotEmpty ? r['number'].toString() : widget.vehicleNo;
  bool get forAd => widget.adId.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const Icon(Icons.receipt_long_rounded, color: Color(0xFF0369A1)),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(forAd ? 'Challans on this truck' : 'Challans · ${widget.vehicleNo.toUpperCase()}',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
            ]),
            const SizedBox(height: 8),
            if (loading)
              const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()))
            else if (error != null)
              _msg(error!, bad: true, retry: true)
            else if (r['available'] != true)
              _fallback()
            else
              _result(),
          ]),
        ),
      ),
    );
  }

  Widget _msg(String text, {bool bad = false, bool retry = false}) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: bad ? const Color(0xFFFEE2E2) : const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
          child: Text(text, style: TextStyle(color: bad ? const Color(0xFFB91C1C) : const Color(0xFF334155), height: 1.4)),
        ),
        if (retry) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: _run, icon: const Icon(Icons.refresh_rounded), label: const Text('Try again')),
        ],
        if (!forAd && widget.vehicleNo.isNotEmpty) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: () => ChallanCheck.openParivahan(context, widget.vehicleNo),
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Check on Parivahan instead')),
        ],
      ]);

  Widget _fallback() {
    final reason = (r['reason'] ?? '').toString();
    if (forAd) {
      final why = reason == 'demo'
          ? 'This is a sample ad, so there is no real vehicle to check.'
          : reason == 'no_vehicle'
              ? 'The seller listed this truck without linking it to their NavGati fleet, so NavGati can\'t check it for you.'
              : 'Instant challan checks aren\'t switched on yet.';
      return _msg('$why Ask the seller to share the vehicle\'s challan status in chat, or book a NavGati Assured '
          'inspection, which includes a challan check before you pay.');
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFF0F9FF), borderRadius: BorderRadius.circular(12)),
        child: const Text(
            'Check pending challans on the official Parivahan e-challan site. We copy the vehicle number for you: '
            'paste it, fill the captcha and tap "Get Detail". You can pay there too.',
            style: TextStyle(height: 1.4, color: Color(0xFF0F172A))),
      ),
      const SizedBox(height: 12),
      SizedBox(
        height: 48,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0EA5E9), foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          onPressed: () => ChallanCheck.openParivahan(context, number),
          icon: const Icon(Icons.open_in_new_rounded),
          label: Text('Open Parivahan · ${number.toUpperCase()}', style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ),
    ]);
  }

  Widget _result() {
    final pending = (r['pendingCount'] as num?)?.toInt() ?? 0;
    final amount = (r['pendingAmount'] as num?) ?? 0;
    final items = (r['items'] is List ? r['items'] as List : const []).whereType<Map>().toList();
    final when = DateTime.tryParse((r['checkedAt'] ?? '').toString());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: pending > 0 ? const Color(0xFFFEE2E2) : const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(pending > 0 ? Icons.warning_amber_rounded : Icons.verified_rounded,
              color: pending > 0 ? const Color(0xFFB91C1C) : const Color(0xFF166534)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
                r['found'] != true
                    ? 'No challans found for this vehicle.'
                    : pending > 0
                        ? '$pending pending challan${pending == 1 ? '' : 's'} · ₹${NumberFormat('#,##,##0', 'en_IN').format(amount)}'
                        : 'No pending challans',
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: pending > 0 ? const Color(0xFFB91C1C) : const Color(0xFF166534))),
          ),
        ]),
      ),
      if (when != null)
        Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                'Checked ${_when(when.toLocal())}${r['fromCache'] == true ? ' (re-used for 1 day)' : ''}',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)))),
      for (final c in items)
        Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE2E8F0)), borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text((c['offence'] ?? '').toString().isEmpty ? 'Traffic challan' : c['offence'].toString(),
                      style: const TextStyle(fontWeight: FontWeight.w800))),
              Text('₹${NumberFormat('#,##,##0', 'en_IN').format((c['amount'] as num?) ?? 0)}',
                  style: const TextStyle(fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 3),
            Text(
                [c['date'], c['place'], c['no'], c['status']]
                    .map((e) => (e ?? '').toString())
                    .where((e) => e.isNotEmpty)
                    .join(' · '),
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          ]),
        ),
      const SizedBox(height: 12),
      if (!forAd)
        OutlinedButton.icon(
            onPressed: () => ChallanCheck.openParivahan(context, number),
            icon: const Icon(Icons.payments_outlined),
            label: const Text('Pay or see details on Parivahan')),
    ]);
  }
}
