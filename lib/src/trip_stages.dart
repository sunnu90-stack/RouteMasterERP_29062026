// ============================================================
// trip_stages.dart — part of liquid_logistics main library
// Trip stages: Created → Dispatched → Loaded → En route → Unloaded →
// Delivered. The owner moves a trip on from the trip screen; the driver
// can mark Loaded / En route / Unloaded from the driver home screen
// (through the driverTripStage backend function). Every stage is time-
// stamped (TripLedger.phaseTimes) for the console's "Loaded / In transit"
// view and trip timing report. Switched on/off from the console with the
// 'dispatch' feature key.
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

class TripStage {
  final String key, label, action;
  final IconData icon;
  final bool photo; // a photo is asked for at this stage
  const TripStage(this.key, this.label, this.action, this.icon,
      {this.photo = false});
}

class TripStages {
  TripStages._();

  // Keys match the console (lib/catalog.js TRIP_PHASES).
  static const List<TripStage> all = [
    TripStage('', 'Created', '', Icons.edit_note_rounded),
    TripStage('dispatched', 'Dispatched', 'Mark Dispatched',
        Icons.local_shipping_rounded),
    TripStage('loading_docs_uploaded', 'Loaded', 'Mark Loaded',
        Icons.inventory_2_rounded,
        photo: true),
    TripStage('en_route', 'En route', 'Mark En route', Icons.route_rounded),
    TripStage('unloading_docs_uploaded', 'Unloaded', 'Mark Unloaded',
        Icons.move_down_rounded,
        photo: true),
    TripStage('completed', 'Delivered', 'Mark Delivered',
        Icons.verified_rounded),
  ];

  // Stages a driver may set from the driver app.
  static const Set<String> driverStages = {
    'loading_docs_uploaded',
    'en_route',
    'unloading_docs_uploaded'
  };

  static int indexOf(String key) {
    final i = all.indexWhere((s) => s.key == key);
    return i < 0 ? 0 : i;
  }

  static TripStage of(String key) => all[indexOf(key)];
  static TripStage? next(String key) {
    final i = indexOf(key);
    return i + 1 < all.length ? all[i + 1] : null;
  }

  static bool isActive(String key) =>
      key.isNotEmpty && key != 'completed'; // vehicle is loaded / on the road

  static String _two(int v) => v.toString().padLeft(2, '0');
  static String shortTime(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    return '${d.day}/${d.month} ${_two(d.hour)}:${_two(d.minute)}';
  }

  /// Moves [l] to stage [key] (forward or one step back) and time-stamps it.
  static void apply(TripLedger l, String key) {
    final now = DateTime.now().toIso8601String();
    final target = indexOf(key);
    // Going back: forget the times of the stages being undone.
    for (final s in all) {
      if (indexOf(s.key) > target) l.phaseTimes.remove(s.key);
    }
    if (key.isNotEmpty) l.phaseTimes[key] = now;
    l.tripPhase = key;
    l.isInTransit = isActive(key);
    if (key == 'dispatched' && l.dispatchedAt.isEmpty) {
      l.dispatchedAt = now;
      if (l.estimatedArrival.isEmpty) {
        final hrs = (l.distanceKm > 0 ? l.distanceKm : 600) / 52.0;
        l.estimatedArrival =
            DateTime.now().add(Duration(hours: hrs.ceil())).toIso8601String();
      }
    }
    if (key.isEmpty) {
      l.dispatchedAt = '';
      l.estimatedArrival = '';
    }
  }

  /// Takes a compressed photo; returns its base64 text (or null if cancelled).
  static Future<String?> takePhoto(BuildContext context) async {
    try {
      final x = await ImagePicker().pickImage(
          source: ImageSource.camera,
          imageQuality: SlimUpload.proofQuality,
          maxWidth: SlimUpload.proofMaxSide,
          maxHeight: SlimUpload.proofMaxSide);
      if (x == null) return null;
      final bytes = await x.readAsBytes();
      if (bytes.length > 650000) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Photo is too large. Please try again.')));
        }
        return null;
      }
      return base64Encode(bytes);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Camera not available. Check camera permission.')));
      }
      return null;
    }
  }

  static DocumentReference<Map<String, dynamic>> _photoRef(
          String ownerUid, String tripId, String stage) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(ownerUid)
          .collection('tripPhotos')
          .doc('${tripId}_$stage');

  static Future<void> savePhoto(
      String tripId, String stage, String b64) async {
    if (!FirebaseService.isReady) return;
    await _photoRef(FirebaseService.dataOwnerUid, tripId, stage).set({
      'tripId': tripId,
      'stage': stage,
      'b64': b64,
      'by': 'owner',
      'at': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> showPhoto(
      BuildContext context, String tripId, String stage) async {
    try {
      final s = await _photoRef(FirebaseService.dataOwnerUid, tripId, stage)
          .get();
      final b64 = s.data()?['b64'] as String?;
      if (!context.mounted) return;
      if (b64 == null || b64.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No photo for this stage.')));
        return;
      }
      await showDialog(
          context: context,
          builder: (c) => Dialog(
              child: InteractiveViewer(
                  child: Image.memory(base64Decode(b64), fit: BoxFit.contain))));
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not load the photo.')));
      }
    }
  }
}

/// Owner view on the trip screen: stage list with times + next-step button.
class TripStageCard extends StatefulWidget {
  final TripLedger ledger;
  final void Function(TripLedger) onChanged;
  const TripStageCard(
      {super.key, required this.ledger, required this.onChanged});
  @override
  State<TripStageCard> createState() => _TripStageCardState();
}

class _TripStageCardState extends State<TripStageCard> {
  bool _busy = false;

  Future<void> _moveTo(TripStage s) async {
    final l = widget.ledger;
    String? photo;
    if (s.photo) {
      final take = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                title: Text(s.action),
                content: Text(s.key == 'loading_docs_uploaded'
                    ? 'Add a photo of the loaded vehicle or the loading documents?'
                    : 'Add a photo of the stamped LR / unloading documents?'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Skip photo')),
                  ElevatedButton.icon(
                      onPressed: () => Navigator.pop(c, true),
                      icon: const Icon(Icons.photo_camera, size: 16),
                      label: const Text('Take photo')),
                ],
              ));
      if (take == null) return;
      if (take == true) {
        if (!mounted) return;
        photo = await TripStages.takePhoto(context);
        if (photo == null) return;
      }
    }
    setState(() => _busy = true);
    TripStages.apply(l, s.key);
    if (photo != null) {
      try {
        await TripStages.savePhoto(l.id, s.key, photo);
        if (s.key == 'loading_docs_uploaded') {
          l.loadingDocPath = 'cloud:tripPhotos/${l.id}_${s.key}';
        } else {
          l.unloadingLrPath = 'cloud:tripPhotos/${l.id}_${s.key}';
        }
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Stage saved, but the photo could not be uploaded.')));
        }
      }
    }
    widget.onChanged(l);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _undo() async {
    final l = widget.ledger;
    final i = TripStages.indexOf(l.tripPhase);
    if (i == 0) return;
    final prev = TripStages.all[i - 1];
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('Undo last step?'),
              content: Text(
                  'The trip goes back to "${prev.label}". Use this only if a step was marked by mistake.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Cancel')),
                ElevatedButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Undo')),
              ],
            ));
    if (ok != true) return;
    TripStages.apply(l, prev.key);
    widget.onChanged(l);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.ledger;
    final cur = TripStages.indexOf(l.tripPhase);
    final nxt = TripStages.next(l.tripPhase);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('TRIP STATUS',
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: Colors.grey,
                letterSpacing: 1.2)),
        if (cur > 0)
          TextButton(
              onPressed: _busy ? null : _undo,
              child: const Text('Undo last step',
                  style: TextStyle(fontSize: 12))),
      ]),
      const SizedBox(height: 6),
      ...List.generate(TripStages.all.length, (i) {
        final s = TripStages.all[i];
        final done = i <= cur;
        final at = s.key.isEmpty ? '' : (l.phaseTimes[s.key] ?? '');
        final hasPhoto = s.photo &&
            done &&
            (s.key == 'loading_docs_uploaded'
                ? l.loadingDocPath.startsWith('cloud:')
                : l.unloadingLrPath.startsWith('cloud:'));
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Icon(done ? Icons.check_circle_rounded : s.icon,
                size: 18,
                color: done ? const Color(0xFF10B981) : Colors.grey.shade400),
            const SizedBox(width: 8),
            Expanded(
                child: Text(s.label,
                    style: TextStyle(
                        fontWeight: i == cur ? FontWeight.w900 : FontWeight.w600,
                        color: done ? const Color(0xFF0F172A) : Colors.grey))),
            if (hasPhoto)
              IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'View photo',
                  icon: const Icon(Icons.photo_rounded, size: 18),
                  onPressed: () =>
                      TripStages.showPhoto(context, l.id, s.key)),
            if (at.isNotEmpty)
              Text(TripStages.shortTime(at),
                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ]),
        );
      }),
      if (nxt != null) ...[
        const SizedBox(height: 8),
        SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10))),
                onPressed: _busy ? null : () => _moveTo(nxt),
                icon: Icon(nxt.icon, size: 16),
                label: Text(_busy ? 'Saving…' : nxt.action,
                    style: const TextStyle(fontWeight: FontWeight.bold)))),
      ],
    ]);
  }
}

/// Driver home screen: the owner's active trips assigned to this driver,
/// with Loaded / En route / Unloaded buttons (photo for Loaded & Unloaded).
class DriverActiveTrips extends StatefulWidget {
  const DriverActiveTrips({super.key});
  @override
  State<DriverActiveTrips> createState() => _DriverActiveTripsState();
}

class _DriverActiveTripsState extends State<DriverActiveTrips> {
  List<Map<String, dynamic>> _trips = [];
  bool _loading = true;
  String? _error;
  String _ownerUid = '';
  String _busyId = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final p = await SharedPreferences.getInstance();
      _ownerUid = p.getString('rm_fleet_owner_uid') ?? '';
      final r = await VerifyService._call('driverTrips', {'ownerUid': _ownerUid});
      final list = (r['trips'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (mounted) setState(() => _trips = list);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _mark(Map<String, dynamic> t, TripStage s) async {
    String? photo;
    if (s.photo) {
      photo = await TripStages.takePhoto(context);
      if (photo == null) return; // a photo is required from the driver
    }
    setState(() => _busyId = t['id'] as String);
    try {
      await VerifyService._call('driverTripStage', {
        'ownerUid': t['ownerUid'],
        'tripId': t['id'],
        'stage': s.key,
        if (photo != null) 'photoB64': photo,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            backgroundColor: Colors.green,
            content: Text('${s.label} — your owner has been informed.')));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    }
    if (mounted) setState(() => _busyId = '');
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: const Color(0xFF0EA5E9).withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: const Color(0xFF0EA5E9).withValues(alpha: 0.25))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
              child: Text('My active trips',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
          IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded)),
        ]),
        if (_loading)
          const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()))
        else if (_error != null)
          Text(_error!, style: const TextStyle(color: Colors.red))
        else if (_trips.isEmpty)
          const Text('No active trips assigned to you right now.',
              style: TextStyle(color: Colors.grey))
        else
          ..._trips.map((t) {
            final phase = (t['phase'] ?? '') as String;
            final cur = TripStages.of(phase);
            final nxt = TripStages.next(phase);
            final canDo =
                nxt != null && TripStages.driverStages.contains(nxt.key);
            return Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade200)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${t['route'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text('${t['vehicleNo'] ?? ''} · ${t['company'] ?? ''}',
                        style:
                            const TextStyle(color: Colors.grey, fontSize: 12)),
                    const SizedBox(height: 6),
                    Text('Status: ${cur.label}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0EA5E9))),
                    if (canDo) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                              onPressed: _busyId.isNotEmpty
                                  ? null
                                  : () => _mark(t, nxt),
                              icon: Icon(nxt.photo
                                  ? Icons.photo_camera_rounded
                                  : nxt.icon),
                              label: Text(_busyId == t['id']
                                  ? 'Saving…'
                                  : nxt.photo
                                      ? '${nxt.action} (photo)'
                                      : nxt.action))),
                    ] else if (phase.isEmpty)
                      const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                              'Waiting for the owner to mark this trip Dispatched.',
                              style:
                                  TextStyle(fontSize: 12, color: Colors.grey))),
                  ]),
            );
          }),
      ]),
    );
  }
}
