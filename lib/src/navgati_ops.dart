part of '../main.dart';

// ══════════════════════════════════════════════════════════════════
// NavGati Operations (Control Room)
//   Live fleet map · alerts · mine/siding geofences · approved routes ·
//   coal trip weights & shortage · fuel · driver scores · maintenance &
//   tyres · trackers · staff logins · alert settings · daily reports.
// Server side: functions/tracking.js (fleetApi, traccarIngest, …).
// Data lives under users/{ownerUid}/… so staff see the owner's data.
// ══════════════════════════════════════════════════════════════════

const Color _opsDark = Color(0xFF0F172A);
const Color _opsTeal = Color(0xFF0F766E);
const Color _opsRed = Color(0xFFDC2626);
const Color _opsAmber = Color(0xFFD97706);
const Color _opsGreen = Color(0xFF16A34A);

CollectionReference<Map<String, dynamic>> _opsCol(String name) =>
    FirebaseFirestore.instance
        .collection('users/${FirebaseService.dataOwnerUid}/$name');

DocumentReference<Map<String, dynamic>> _opsDoc(String path) =>
    FirebaseFirestore.instance
        .doc('users/${FirebaseService.dataOwnerUid}/$path');

double _opsNum(dynamic v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  return double.tryParse('${v ?? ''}') ?? fallback;
}

DateTime? _opsTime(dynamic v) {
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is String) return DateTime.tryParse(v);
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  return null;
}

String _opsTwo(int n) => n.toString().padLeft(2, '0');

String _opsWhen(DateTime? t) {
  if (t == null) return '—';
  final l = t.toLocal();
  return '${_opsTwo(l.day)}/${_opsTwo(l.month)} '
      '${_opsTwo(l.hour)}:${_opsTwo(l.minute)}';
}

String _opsAgo(DateTime? t) {
  if (t == null) return 'never';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

String _opsMoney(double v) => '₹${v.toStringAsFixed(0)}';

void _opsSnack(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(msg),
    backgroundColor: error ? _opsRed : _opsTeal,
    behavior: SnackBarBehavior.floating,
  ));
}

String _opsError(Object e) =>
    e.toString().replaceFirst('Exception: ', '').trim();

Widget _opsEmpty(String text) => Center(
    child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54, fontSize: 14))));

// ── Server calls ────────────────────────────────────────────────
class OpsApi {
  static String get _url => AppConfig.fleetApiUrl.trim();
  static bool get configured => _url.isNotEmpty;

  static Future<Map<String, dynamic>> call(String action,
      [Map<String, dynamic> data = const {}]) async {
    if (!configured) {
      throw Exception(
          'Tracking server not set up yet (FLEET_API_URL missing in keys.json).');
    }
    final token = await FirebaseService.currentUser?.getIdToken() ?? '';
    final res = await http
        .post(Uri.parse(_url),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'action': action, ...data}))
        .timeout(const Duration(seconds: 45));
    Map<String, dynamic> body = {};
    try {
      final d = jsonDecode(res.body);
      if (d is Map<String, dynamic>) body = d;
    } catch (_) {}
    if (res.statusCode != 200) {
      throw Exception(body['error']?.toString() ??
          'Server error (${res.statusCode}). Please try again.');
    }
    return body;
  }

  static Map<String, dynamic> range(DateTime from, DateTime to) => {
        'from': from.toUtc().toIso8601String(),
        'to': to.toUtc().toIso8601String(),
      };
}

// ── Who is signed in: owner or staff ────────────────────────────
class OpsSession {
  static String role = 'owner';
  static String _topic = '';
  static bool get isStaff => role != 'owner';
  static bool get canManage => role == 'owner' || role == 'manager';
  static bool get canWrite => role != 'viewer';

  /// Call once after login, before data sync starts. Staff logins switch
  /// to their owner's data; everyone gets the company's alert pushes.
  static Future<void> init() async {
    final user = FirebaseService.currentUser;
    if (user == null || !FirebaseService.isReady) return;
    if (OpsApi.configured) {
      try {
        final r = await OpsApi.call('myMembership')
            .timeout(const Duration(seconds: 10));
        role = (r['role'] ?? 'owner').toString();
        final ownerUid = (r['ownerUid'] ?? '').toString();
        if (r['refresh'] == true) await user.getIdToken(true);
        FirebaseService.setDataOwnerUid(
            ownerUid.isNotEmpty && ownerUid != user.uid ? ownerUid : null);
      } catch (e) {
        debugPrint('OpsSession.init: $e');
      }
    }
    try {
      final topic = 'navgati_${FirebaseService.dataOwnerUid}';
      if (role != 'accounts' && role != 'viewer' && topic != _topic) {
        await FirebaseMessaging.instance.subscribeToTopic(topic);
        _topic = topic;
      }
    } catch (_) {}
  }
}

// ══════════════════════════════════════════════════════════════════
// HOME
// ══════════════════════════════════════════════════════════════════
class OpsHomeScreen extends StatelessWidget {
  final List<Asset> fleet;
  final List<Driver> drivers;
  final List<TripLedger> ledgers;
  final VoidCallback onLedgersChanged;

  const OpsHomeScreen({
    super.key,
    required this.fleet,
    required this.drivers,
    required this.ledgers,
    required this.onLedgersChanged,
  });

  void _open(BuildContext context, Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final tiles = <_OpsTileData>[
      _OpsTileData(Icons.map_rounded, 'Live fleet map', 'Where every truck is',
          const Color(0xFF0EA5E9), () => const OpsFleetMapScreen()),
      _OpsTileData(Icons.notifications_active_rounded, 'Alerts',
          'Control room inbox', _opsRed, () => const OpsAlertsScreen()),
      _OpsTileData(Icons.place_rounded, 'Mines & sites',
          'Geofences for mines, sidings, plants', _opsAmber,
          () => const OpsGeofencesScreen()),
      _OpsTileData(Icons.alt_route_rounded, 'Approved routes',
          'Route-deviation corridors', const Color(0xFF6366F1),
          () => OpsCorridorsScreen(fleet: fleet)),
      _OpsTileData(
          Icons.scale_rounded,
          'Coal trips',
          'Weights & shortage',
          const Color(0xFF475569),
          () => OpsCoalTripsScreen(
              ledgers: ledgers, onLedgersChanged: onLedgersChanged)),
      _OpsTileData(Icons.local_gas_station_rounded, 'Fuel',
          'Refuels, theft, km/l', _opsGreen, () => OpsFuelScreen(fleet: fleet)),
      _OpsTileData(
          Icons.emoji_events_rounded,
          'Driver scores',
          'Harsh driving, speeding, night',
          const Color(0xFFDB2777),
          () => OpsDriverScoresScreen(ledgers: ledgers)),
      _OpsTileData(Icons.build_circle_rounded, 'Maintenance & tyres',
          'Service schedule by km/days', const Color(0xFF7C3AED),
          () => OpsMaintenanceScreen(fleet: fleet)),
      _OpsTileData(Icons.sensors_rounded, 'Trackers',
          'Link IMEI, on/off, interval', _opsTeal,
          () => OpsTrackersScreen(fleet: fleet)),
      _OpsTileData(Icons.groups_rounded, 'Staff logins',
          'Managers, dispatch, accounts', const Color(0xFF2563EB),
          () => const OpsStaffScreen()),
      _OpsTileData(Icons.summarize_rounded, 'Daily reports',
          '07:00 exception summary', const Color(0xFF0891B2),
          () => const OpsDailyReportsScreen()),
      _OpsTileData(Icons.tune_rounded, 'Alert settings',
          'Limits for stops, speed, fuel', Colors.blueGrey,
          () => const OpsSettingsScreen()),
    ];

    return Scaffold(
      appBar: AppBar(
          title: const Text('NavGati Control Room'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        if (!OpsApi.configured)
          _opsBanner(
              Icons.info_outline_rounded,
              'Tracking server not connected yet. Mines, routes, coal trips, '
              'maintenance and settings work now; live tracking starts once '
              'FLEET_API_URL is added to keys.json.',
              const Color(0xFFFEF3C7),
              const Color(0xFF92400E)),
        if (OpsSession.isStaff)
          _opsBanner(
              Icons.badge_rounded,
              'Signed in as staff (${OpsSession.role}).',
              const Color(0xFFE0F2FE),
              const Color(0xFF075985)),
        const _OpsOpenAlertsCard(),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.35,
          children: [
            for (final t in tiles)
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _open(context, t.builder()),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0))),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(t.icon, color: t.color, size: 28),
                        const Spacer(),
                        Text(t.title,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 14)),
                        const SizedBox(height: 2),
                        Text(t.subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.black54)),
                      ]),
                ),
              ),
          ],
        ),
      ]),
    );
  }
}

Widget _opsBanner(IconData icon, String text, Color bg, Color fg) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: fg, size: 20),
        const SizedBox(width: 10),
        Expanded(
            child: Text(text, style: TextStyle(color: fg, fontSize: 13))),
      ]),
    );

class _OpsTileData {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final Widget Function() builder;
  _OpsTileData(this.icon, this.title, this.subtitle, this.color, this.builder);
}

class _OpsOpenAlertsCard extends StatelessWidget {
  const _OpsOpenAlertsCard();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _opsCol('alerts')
          .where('acknowledged', isEqualTo: false)
          .limit(300)
          .snapshots(),
      builder: (context, snap) {
        final docs = snap.data?.docs ?? [];
        final high = docs.where((d) => d.data()['severity'] == 'high').length;
        final medium =
            docs.where((d) => d.data()['severity'] == 'medium').length;
        return InkWell(
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const OpsAlertsScreen())),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: _opsDark, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    const Text('Open alerts',
                        style: TextStyle(color: Colors.white70, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(
                        high == 0 && medium == 0
                            ? 'All clear'
                            : '$high serious · $medium warnings',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w900)),
                  ])),
              Icon(
                  high > 0
                      ? Icons.warning_amber_rounded
                      : Icons.verified_rounded,
                  color: high > 0 ? const Color(0xFFFCA5A5) : Colors.white70,
                  size: 34),
            ]),
          ),
        );
      },
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// LIVE FLEET MAP
// ══════════════════════════════════════════════════════════════════
class OpsFleetMapScreen extends StatefulWidget {
  const OpsFleetMapScreen({super.key});
  @override
  State<OpsFleetMapScreen> createState() => _OpsFleetMapScreenState();
}

class _OpsFleetMapScreenState extends State<OpsFleetMapScreen> {
  GoogleMapController? _map;
  bool _fitted = false;
  String _filter = 'all'; // all | moving | stopped | offline

  static String _status(Map<String, dynamic> v) {
    final t = _opsTime(v['fixTime']);
    if (t == null || DateTime.now().difference(t).inMinutes > 30) {
      return 'offline';
    }
    return _opsNum(v['speedKmh']) >= 5 ? 'moving' : 'stopped';
  }

  static Color _color(String s) => s == 'moving'
      ? _opsGreen
      : s == 'stopped'
          ? _opsAmber
          : _opsRed;

  void _fit(List<LatLng> pts) {
    if (_map == null || pts.isEmpty) return;
    if (pts.length == 1) {
      _map!.animateCamera(CameraUpdate.newLatLngZoom(pts.first, 12));
      return;
    }
    double minLat = pts.first.latitude, maxLat = pts.first.latitude;
    double minLng = pts.first.longitude, maxLng = pts.first.longitude;
    for (final p in pts) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude);
      maxLng = math.max(maxLng, p.longitude);
    }
    if (maxLat - minLat < 0.01) maxLat += 0.01;
    if (maxLng - minLng < 0.01) maxLng += 0.01;
    _map!.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(
            southwest: LatLng(minLat, minLng),
            northeast: LatLng(maxLat, maxLng)),
        60));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('Live fleet map'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _opsCol('vehicleLive').snapshots(),
        builder: (context, snap) {
          if (snap.hasError) return _opsEmpty('Could not load: ${snap.error}');
          final all = (snap.data?.docs ?? []).map((d) => d.data()).toList()
            ..sort((a, b) => '${a['vehicleNo']}'.compareTo('${b['vehicleNo']}'));
          final counts = <String, int>{'moving': 0, 'stopped': 0, 'offline': 0};
          for (final v in all) {
            final s = _status(v);
            counts[s] = (counts[s] ?? 0) + 1;
          }
          final shown = all
              .where((v) => _filter == 'all' || _status(v) == _filter)
              .toList();
          final points = shown
              .map((v) => LatLng(_opsNum(v['lat']), _opsNum(v['lng'])))
              .toList();
          if (!_fitted && points.isNotEmpty && _map != null) {
            _fitted = true;
            WidgetsBinding.instance.addPostFrameCallback((_) => _fit(points));
          }
          final markers = <Marker>{
            for (final v in shown)
              Marker(
                markerId: MarkerId('${v['vehicleId']}'),
                position: LatLng(_opsNum(v['lat']), _opsNum(v['lng'])),
                icon: BitmapDescriptor.defaultMarkerWithHue(
                    _status(v) == 'moving'
                        ? BitmapDescriptor.hueGreen
                        : _status(v) == 'stopped'
                            ? BitmapDescriptor.hueOrange
                            : BitmapDescriptor.hueRed),
                infoWindow: InfoWindow(
                    title: '${v['vehicleNo']}',
                    snippet: '${_opsNum(v['speedKmh']).toStringAsFixed(0)} km/h'
                        ' · ${_opsAgo(_opsTime(v['fixTime']))}'),
              ),
          };
          return Column(children: [
            Expanded(
              flex: 3,
              child: Stack(children: [
                GoogleMap(
                  initialCameraPosition: const CameraPosition(
                      target: LatLng(23.3, 84.5), zoom: 6),
                  markers: markers,
                  onMapCreated: (c) {
                    _map = c;
                    if (points.isNotEmpty) {
                      _fitted = true;
                      _fit(points);
                    }
                  },
                  zoomControlsEnabled: true,
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: FloatingActionButton.small(
                    heroTag: 'ops_fit',
                    backgroundColor: Colors.white,
                    onPressed: () => _fit(points),
                    child: const Icon(Icons.zoom_out_map_rounded,
                        color: _opsDark),
                  ),
                ),
              ]),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(children: [
                for (final f in ['all', 'moving', 'stopped', 'offline'])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(f == 'all'
                          ? 'All ${all.length}'
                          : '${f[0].toUpperCase()}${f.substring(1)} ${counts[f]}'),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ]),
            ),
            Expanded(
              flex: 2,
              child: shown.isEmpty
                  ? _opsEmpty(all.isEmpty
                      ? 'No tracker data yet. Link trackers in Control Room → Trackers.'
                      : 'No vehicles in this filter.')
                  : ListView.separated(
                      itemCount: shown.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final v = shown[i];
                        final s = _status(v);
                        final fuel = v['fuelL'];
                        return ListTile(
                          dense: true,
                          leading: CircleAvatar(
                              radius: 6, backgroundColor: _color(s)),
                          title: Text('${v['vehicleNo']}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                              '${_opsNum(v['speedKmh']).toStringAsFixed(0)} km/h'
                              '${v['ignition'] == true ? ' · ignition on' : ''}'
                              '${fuel != null ? ' · fuel ${_opsNum(fuel).toStringAsFixed(0)} L' : ''}'
                              ' · ${_opsAgo(_opsTime(v['fixTime']))}'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            _map?.animateCamera(CameraUpdate.newLatLngZoom(
                                LatLng(_opsNum(v['lat']), _opsNum(v['lng'])),
                                14));
                            Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => OpsVehicleScreen(
                                        vehicleId: '${v['vehicleId']}',
                                        vehicleNo: '${v['vehicleNo']}')));
                          },
                        );
                      },
                    ),
            ),
          ]);
        },
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// ONE VEHICLE: live status, route playback, stops
// ══════════════════════════════════════════════════════════════════
class OpsVehicleScreen extends StatefulWidget {
  final String vehicleId;
  final String vehicleNo;
  const OpsVehicleScreen(
      {super.key, required this.vehicleId, required this.vehicleNo});
  @override
  State<OpsVehicleScreen> createState() => _OpsVehicleScreenState();
}

class _OpsVehicleScreenState extends State<OpsVehicleScreen> {
  GoogleMapController? _map;
  int _day = 0; // 0 = today, 1 = yesterday
  bool _loading = false;
  String _error = '';
  List<LatLng> _track = [];
  List<Map<String, dynamic>> _stops = [];
  Map<String, dynamic>? _summary;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!OpsApi.configured) {
      setState(() => _error = 'Tracking server not connected yet.');
      return;
    }
    setState(() {
      _loading = true;
      _error = '';
    });
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: _day));
    final end = _day == 0 ? now : start.add(const Duration(days: 1));
    final r = OpsApi.range(start, end);
    try {
      final h = await OpsApi.call('history', {'vehicleId': widget.vehicleId, ...r});
      final s = await OpsApi.call(
          'report', {'vehicleId': widget.vehicleId, 'type': 'stops', ...r});
      final sum = await OpsApi.call(
          'report', {'vehicleId': widget.vehicleId, 'type': 'summary', ...r});
      final pts = (h['points'] as List? ?? [])
          .whereType<Map>()
          .map((p) => LatLng(_opsNum(p['lat']), _opsNum(p['lng'])))
          .toList();
      final sumRows = (sum['rows'] as List? ?? []).whereType<Map>().toList();
      if (!mounted) return;
      setState(() {
        _track = pts;
        _stops = (s['rows'] as List? ?? [])
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        _summary =
            sumRows.isEmpty ? null : Map<String, dynamic>.from(sumRows.first);
      });
      if (pts.length > 1 && _map != null) {
        double minLat = pts.first.latitude, maxLat = pts.first.latitude;
        double minLng = pts.first.longitude, maxLng = pts.first.longitude;
        for (final p in pts) {
          minLat = math.min(minLat, p.latitude);
          maxLat = math.max(maxLat, p.latitude);
          minLng = math.min(minLng, p.longitude);
          maxLng = math.max(maxLng, p.longitude);
        }
        _map!.animateCamera(CameraUpdate.newLatLngBounds(
            LatLngBounds(
                southwest: LatLng(minLat, minLng),
                northeast: LatLng(maxLat + 0.001, maxLng + 0.001)),
            50));
      }
    } catch (e) {
      if (mounted) setState(() => _error = _opsError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final distKm = _opsNum(_summary?['distance']) / 1000;
    final maxKmh = _opsNum(_summary?['maxSpeed']) * 1.852;
    final engineH = _opsNum(_summary?['engineHours']) / 3600000;
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.vehicleNo),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      body: Column(children: [
        StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _opsDoc('vehicleLive/${widget.vehicleId}').snapshots(),
          builder: (context, snap) {
            final v = snap.data?.data();
            if (v == null) return const SizedBox.shrink();
            return Container(
              width: double.infinity,
              color: const Color(0xFFF1F5F9),
              padding: const EdgeInsets.all(10),
              child: Text(
                  'Now: ${_opsNum(v['speedKmh']).toStringAsFixed(0)} km/h'
                  '${v['ignition'] == true ? ' · ignition on' : v['ignition'] == false ? ' · ignition off' : ''}'
                  '${v['fuelL'] != null ? ' · fuel ${_opsNum(v['fuelL']).toStringAsFixed(0)} L' : ''}'
                  '${v['odometerKm'] != null ? ' · odo ${_opsNum(v['odometerKm']).toStringAsFixed(0)} km' : ''}'
                  ' · ${_opsAgo(_opsTime(v['fixTime']))}',
                  style: const TextStyle(fontSize: 13)),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(children: [
            ChoiceChip(
                label: const Text('Today'),
                selected: _day == 0,
                onSelected: (_) {
                  setState(() => _day = 0);
                  _load();
                }),
            const SizedBox(width: 6),
            ChoiceChip(
                label: const Text('Yesterday'),
                selected: _day == 1,
                onSelected: (_) {
                  setState(() => _day = 1);
                  _load();
                }),
            const Spacer(),
            if (_loading)
              const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
        ),
        if (_error.isNotEmpty)
          Padding(
              padding: const EdgeInsets.all(8),
              child: Text(_error, style: const TextStyle(color: _opsRed))),
        if (_summary != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
                '${distKm.toStringAsFixed(1)} km driven · max '
                '${maxKmh.toStringAsFixed(0)} km/h · engine '
                '${engineH.toStringAsFixed(1)} h · ${_stops.length} stops',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        Expanded(
          flex: 3,
          child: GoogleMap(
            initialCameraPosition:
                const CameraPosition(target: LatLng(23.3, 84.5), zoom: 6),
            onMapCreated: (c) => _map = c,
            polylines: _track.length > 1
                ? {
                    Polyline(
                        polylineId: const PolylineId('track'),
                        points: _track,
                        color: const Color(0xFF0EA5E9),
                        width: 4)
                  }
                : const <Polyline>{},
            markers: {
              if (_track.isNotEmpty)
                Marker(
                    markerId: const MarkerId('start'),
                    position: _track.first,
                    icon: BitmapDescriptor.defaultMarkerWithHue(
                        BitmapDescriptor.hueGreen),
                    infoWindow: const InfoWindow(title: 'Start')),
              if (_track.length > 1)
                Marker(
                    markerId: const MarkerId('end'),
                    position: _track.last,
                    infoWindow: const InfoWindow(title: 'Last position')),
              for (var i = 0; i < _stops.length; i++)
                if (_stops[i]['latitude'] != null)
                  Marker(
                      markerId: MarkerId('stop$i'),
                      position: LatLng(_opsNum(_stops[i]['latitude']),
                          _opsNum(_stops[i]['longitude'])),
                      icon: BitmapDescriptor.defaultMarkerWithHue(
                          BitmapDescriptor.hueOrange),
                      infoWindow: InfoWindow(
                          title: 'Stop ${i + 1}',
                          snippet:
                              '${(_opsNum(_stops[i]['duration']) / 60000).round()} min')),
            },
          ),
        ),
        Expanded(
          flex: 2,
          child: _stops.isEmpty
              ? _opsEmpty(_loading ? 'Loading…' : 'No stops in this period.')
              : ListView.builder(
                  itemCount: _stops.length,
                  itemBuilder: (context, i) {
                    final s = _stops[i];
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.local_parking_rounded,
                          color: _opsAmber),
                      title: Text(
                          '${(_opsNum(s['duration']) / 60000).round()} min stop'),
                      subtitle: Text(
                          '${_opsWhen(_opsTime(s['startTime']))} → ${_opsWhen(_opsTime(s['endTime']))}'
                          '${(s['address'] ?? '').toString().isNotEmpty ? '\n${s['address']}' : ''}'),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// ALERTS (control room inbox)
// ══════════════════════════════════════════════════════════════════
class OpsAlertsScreen extends StatefulWidget {
  const OpsAlertsScreen({super.key});
  @override
  State<OpsAlertsScreen> createState() => _OpsAlertsScreenState();
}

class _OpsAlertsScreenState extends State<OpsAlertsScreen> {
  String _filter = 'open'; // open | high | all

  static IconData _icon(String type) {
    switch (type) {
      case 'route_deviation':
        return Icons.alt_route_rounded;
      case 'unauthorised_stop':
        return Icons.do_not_disturb_on_rounded;
      case 'overspeed':
        return Icons.speed_rounded;
      case 'fuel_drop':
      case 'refuel':
        return Icons.local_gas_station_rounded;
      case 'tamper':
        return Icons.power_off_rounded;
      case 'sos':
        return Icons.sos_rounded;
      case 'geofence_enter':
      case 'geofence_exit':
        return Icons.place_rounded;
      case 'engine_health':
        return Icons.engineering_rounded;
      case 'driver_safety':
        return Icons.videocam_rounded;
      default:
        return Icons.notifications_rounded;
    }
  }

  static Color _color(String sev) => sev == 'high'
      ? _opsRed
      : sev == 'medium'
          ? _opsAmber
          : Colors.blueGrey;

  Future<void> _ack(DocumentReference<Map<String, dynamic>> ref) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Mark as handled'),
        content: TextField(
            controller: note,
            decoration: const InputDecoration(
                labelText: 'What was done? (optional)',
                hintText: 'e.g. Called driver — tyre puncture')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Handled')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.update({
        'acknowledged': true,
        'ackNote': note.text.trim(),
        'ackBy': FirebaseService.currentUser?.uid ?? '',
        'ackAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      if (mounted) _opsSnack(context, _opsError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alerts'),
        backgroundColor: _opsDark,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
              tooltip: 'Daily reports',
              icon: const Icon(Icons.summarize_rounded),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const OpsDailyReportsScreen()))),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            for (final f in ['open', 'high', 'all'])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(f == 'open'
                      ? 'Not handled'
                      : f == 'high'
                          ? 'Serious'
                          : 'All'),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
              ),
          ]),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _opsCol('alerts')
                .orderBy('createdAt', descending: true)
                .limit(300)
                .snapshots(),
            builder: (context, snap) {
              if (snap.hasError) {
                return _opsEmpty('Could not load alerts: ${snap.error}');
              }
              final docs = (snap.data?.docs ?? []).where((d) {
                final a = d.data();
                if (_filter == 'open') {
                  return a['acknowledged'] != true && a['severity'] != 'info';
                }
                if (_filter == 'high') return a['severity'] == 'high';
                return true;
              }).toList();
              if (docs.isEmpty) {
                return _opsEmpty(snap.hasData
                    ? 'Nothing here. Alerts appear when trucks leave routes, '
                        'stop outside sites, lose fuel or speed.'
                    : 'Loading…');
              }
              return ListView.separated(
                itemCount: docs.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final a = docs[i].data();
                  final sev = '${a['severity'] ?? 'info'}';
                  final done = a['acknowledged'] == true;
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFFF1F5F9),
                      child: Icon(_icon('${a['type']}'), color: _color(sev)),
                    ),
                    title: Text('${a['message'] ?? ''}',
                        style: TextStyle(
                            fontWeight:
                                done ? FontWeight.w400 : FontWeight.w700)),
                    subtitle: Text(
                        '${a['vehicleNo'] ?? ''} · ${_opsWhen(_opsTime(a['at']) ?? _opsTime(a['createdAt']))}'
                        '${done ? '\nHandled${(a['ackNote'] ?? '').toString().isNotEmpty ? ': ${a['ackNote']}' : ''}' : ''}'),
                    isThreeLine: done,
                    trailing: done || sev == 'info' || !OpsSession.canWrite
                        ? null
                        : TextButton(
                            onPressed: () => _ack(docs[i].reference),
                            child: const Text('Handle')),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}

class OpsDailyReportsScreen extends StatelessWidget {
  const OpsDailyReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('Daily reports'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _opsCol('reports')
            .orderBy('date', descending: true)
            .limit(31)
            .snapshots(),
        builder: (context, snap) {
          final docs = snap.data?.docs ?? [];
          if (docs.isEmpty) {
            return _opsEmpty(
                'Reports appear here every morning at 07:00 once trackers are live.');
          }
          return ListView(children: [
            for (final d in docs)
              Builder(builder: (context) {
                final r = d.data();
                final counts = Map<String, dynamic>.from(
                    (r['counts'] as Map?) ?? <String, dynamic>{});
                final top = (r['top'] as List? ?? []).whereType<Map>().toList();
                return ExpansionTile(
                  title: Text('${r['date']}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                      '${r['high'] ?? 0} serious · ${r['unacked'] ?? 0} not handled · ${r['total'] ?? 0} events'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final e in counts.entries)
                          Chip(label: Text('${e.key}: ${e.value}')),
                      ]),
                    ),
                    for (final t in top)
                      ListTile(
                        dense: true,
                        leading: Icon(
                            t['acknowledged'] == true
                                ? Icons.check_circle_rounded
                                : Icons.error_rounded,
                            color: t['acknowledged'] == true
                                ? _opsGreen
                                : _opsRed),
                        title: Text('${t['message']}'),
                        subtitle: Text('${t['vehicleNo']}'),
                      ),
                  ],
                );
              }),
          ]);
        },
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// MAP PICKER (used by geofences and routes)
// ══════════════════════════════════════════════════════════════════
Future<LatLng?> _opsMyLocation(BuildContext context) async {
  try {
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      if (context.mounted) {
        _opsSnack(context, 'Location permission is off.', error: true);
      }
      return null;
    }
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    ).timeout(const Duration(seconds: 20));
    return LatLng(p.latitude, p.longitude);
  } catch (e) {
    if (context.mounted) {
      _opsSnack(context, 'Could not get location: ${_opsError(e)}',
          error: true);
    }
    return null;
  }
}

// ══════════════════════════════════════════════════════════════════
// GEOFENCES: mines, sidings, washeries, plants, depots
// ══════════════════════════════════════════════════════════════════
const Map<String, String> _opsSiteTypes = {
  'mine': 'Mine',
  'siding': 'Railway siding',
  'washery': 'Washery',
  'plant': 'Plant / customer',
  'depot': 'Depot / parking',
  'fuel': 'Fuel pump',
  'other': 'Other approved stop',
};

class OpsGeofencesScreen extends StatelessWidget {
  const OpsGeofencesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('Mines & sites'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      floatingActionButton: OpsSession.canWrite
          ? FloatingActionButton.extended(
              backgroundColor: _opsTeal,
              foregroundColor: Colors.white,
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const OpsGeofenceEditScreen())),
              icon: const Icon(Icons.add_location_alt_rounded),
              label: const Text('Add site'))
          : null,
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _opsCol('geofences').snapshots(),
        builder: (context, snap) {
          final docs = snap.data?.docs ?? [];
          if (docs.isEmpty) {
            return _opsEmpty(
                'Add every mine, siding, washery, plant, depot and fuel pump '
                'you use. Stops inside these sites are allowed; stops '
                'anywhere else raise an alert.');
          }
          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final g = docs[i].data();
              return ListTile(
                leading: const Icon(Icons.place_rounded, color: _opsAmber),
                title: Text('${g['name']}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${_opsSiteTypes[g['type']] ?? 'Site'} · radius ${_opsNum(g['radiusM'], 500).toStringAsFixed(0)} m'),
                trailing: const Icon(Icons.edit_rounded),
                onTap: OpsSession.canWrite
                    ? () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => OpsGeofenceEditScreen(
                                id: docs[i].id, data: g)))
                    : null,
              );
            },
          );
        },
      ),
    );
  }
}

class OpsGeofenceEditScreen extends StatefulWidget {
  final String? id;
  final Map<String, dynamic>? data;
  const OpsGeofenceEditScreen({super.key, this.id, this.data});
  @override
  State<OpsGeofenceEditScreen> createState() => _OpsGeofenceEditScreenState();
}

class _OpsGeofenceEditScreenState extends State<OpsGeofenceEditScreen> {
  final _name = TextEditingController();
  String _type = 'mine';
  double _radius = 800;
  LatLng? _center;
  GoogleMapController? _map;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    if (d != null) {
      _name.text = '${d['name'] ?? ''}';
      _type = _opsSiteTypes.containsKey(d['type']) ? '${d['type']}' : 'other';
      _radius = _opsNum(d['radiusM'], 800).clamp(100, 5000).toDouble();
      _center = LatLng(_opsNum(d['lat']), _opsNum(d['lng']));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _useMyLocation() async {
    final p = await _opsMyLocation(context);
    if (p == null || !mounted) return;
    setState(() => _center = p);
    _map?.animateCamera(CameraUpdate.newLatLngZoom(p, 15));
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _center == null) {
      _opsSnack(context, 'Enter a name and tap the map to place the site.',
          error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final ref = widget.id == null
          ? _opsCol('geofences').doc()
          : _opsCol('geofences').doc(widget.id);
      await ref.set({
        'name': _name.text.trim(),
        'type': _type,
        'lat': _center!.latitude,
        'lng': _center!.longitude,
        'radiusM': _radius.round(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) _opsSnack(context, _opsError(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('Delete this site?'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Delete')),
              ],
            ));
    if (ok != true || widget.id == null) return;
    await _opsCol('geofences').doc(widget.id).delete();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.id == null ? 'Add site' : 'Edit site'),
        backgroundColor: _opsDark,
        foregroundColor: Colors.white,
        actions: [
          if (widget.id != null)
            IconButton(
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: _delete),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: GoogleMap(
            initialCameraPosition: CameraPosition(
                target: _center ?? const LatLng(23.3, 84.5),
                zoom: _center == null ? 6 : 14),
            onMapCreated: (c) => _map = c,
            onTap: (p) => setState(() => _center = p),
            markers: {
              if (_center != null)
                Marker(markerId: const MarkerId('c'), position: _center!),
            },
            circles: {
              if (_center != null)
                Circle(
                    circleId: const CircleId('r'),
                    center: _center!,
                    radius: _radius,
                    fillColor: const Color(0x33D97706),
                    strokeColor: _opsAmber,
                    strokeWidth: 2),
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            const Text('Tap the map to place the site, or use your location.',
                style: TextStyle(fontSize: 12, color: Colors.black54)),
            TextField(
                controller: _name,
                decoration: const InputDecoration(
                    labelText: 'Name (e.g. Gevra Mine Gate 2)')),
            const SizedBox(height: 8),
            Row(children: [
              const Text('Type: '),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: _type,
                  items: [
                    for (final e in _opsSiteTypes.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setState(() => _type = v ?? 'other'),
                ),
              ),
            ]),
            Row(children: [
              Text('Radius ${_radius.round()} m'),
              Expanded(
                child: Slider(
                    value: _radius,
                    min: 100,
                    max: 5000,
                    divisions: 49,
                    onChanged: (v) => setState(() => _radius = v)),
              ),
            ]),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                    onPressed: _useMyLocation,
                    icon: const Icon(Icons.my_location_rounded),
                    label: const Text('My location')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving…' : 'Save site')),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// APPROVED ROUTES (corridors)
// ══════════════════════════════════════════════════════════════════
class OpsCorridorsScreen extends StatelessWidget {
  final List<Asset> fleet;
  const OpsCorridorsScreen({super.key, required this.fleet});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('Approved routes'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      floatingActionButton: OpsSession.canWrite
          ? FloatingActionButton.extended(
              backgroundColor: _opsTeal,
              foregroundColor: Colors.white,
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => OpsCorridorEditScreen(fleet: fleet))),
              icon: const Icon(Icons.add_road_rounded),
              label: const Text('Add route'))
          : null,
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _opsCol('corridors').snapshots(),
        builder: (context, snap) {
          final docs = snap.data?.docs ?? [];
          if (docs.isEmpty) {
            return _opsEmpty(
                'Draw the roads your trucks must use (mine → siding → plant). '
                'A truck that goes outside the allowed width raises a '
                'route-deviation alert.');
          }
          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final c = docs[i].data();
              final ids = (c['vehicleIds'] as List? ?? []);
              return ListTile(
                leading: const Icon(Icons.alt_route_rounded,
                    color: Color(0xFF6366F1)),
                title: Text('${c['name']}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${(c['points'] as List? ?? []).length} points · width '
                    '${(_opsNum(c['widthM'], 2000) / 1000).toStringAsFixed(1)} km · '
                    '${ids.isEmpty ? 'all vehicles' : '${ids.length} vehicles'}'),
                trailing: Switch(
                  value: c['active'] != false,
                  onChanged: OpsSession.canWrite
                      ? (v) => docs[i].reference.update({'active': v})
                      : null,
                ),
                onTap: OpsSession.canWrite
                    ? () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => OpsCorridorEditScreen(
                                fleet: fleet, id: docs[i].id, data: c)))
                    : null,
              );
            },
          );
        },
      ),
    );
  }
}

class OpsCorridorEditScreen extends StatefulWidget {
  final List<Asset> fleet;
  final String? id;
  final Map<String, dynamic>? data;
  const OpsCorridorEditScreen(
      {super.key, required this.fleet, this.id, this.data});
  @override
  State<OpsCorridorEditScreen> createState() => _OpsCorridorEditScreenState();
}

class _OpsCorridorEditScreenState extends State<OpsCorridorEditScreen> {
  final _name = TextEditingController();
  final List<LatLng> _pts = [];
  final Set<String> _vehicles = {};
  double _widthKm = 2;
  bool _saving = false;
  List<Map<String, dynamic>> _sites = [];

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    if (d != null) {
      _name.text = '${d['name'] ?? ''}';
      _widthKm = _opsNum(d['widthM'], 2000) / 1000;
      for (final p in (d['points'] as List? ?? []).whereType<Map>()) {
        _pts.add(LatLng(_opsNum(p['lat']), _opsNum(p['lng'])));
      }
      _vehicles.addAll((d['vehicleIds'] as List? ?? []).map((e) => '$e'));
    }
    _opsCol('geofences').get().then((s) {
      if (mounted) setState(() => _sites = s.docs.map((d) => d.data()).toList());
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _pts.length < 2) {
      _opsSnack(context, 'Enter a name and tap at least 2 points on the road.',
          error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final ref = widget.id == null
          ? _opsCol('corridors').doc()
          : _opsCol('corridors').doc(widget.id);
      await ref.set({
        'name': _name.text.trim(),
        'points': [
          for (final p in _pts) {'lat': p.latitude, 'lng': p.longitude}
        ],
        'widthM': (_widthKm * 1000).round(),
        'vehicleIds': _vehicles.toList(),
        'active': widget.data?['active'] ?? true,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) _opsSnack(context, _opsError(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    if (widget.id == null) return;
    await _opsCol('corridors').doc(widget.id).delete();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _pickVehicles() async {
    final chosen = Set<String>.from(_vehicles);
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Which vehicles?'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              const Text('Leave all unticked to apply to every vehicle.',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
              for (final a in widget.fleet)
                CheckboxListTile(
                  dense: true,
                  value: chosen.contains(a.id),
                  title: Text(a.number),
                  onChanged: (v) => setD(() =>
                      v == true ? chosen.add(a.id) : chosen.remove(a.id)),
                ),
            ]),
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(c), child: const Text('Done')),
          ],
        ),
      ),
    );
    setState(() {
      _vehicles
        ..clear()
        ..addAll(chosen);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.id == null ? 'Add approved route' : 'Edit route'),
        backgroundColor: _opsDark,
        foregroundColor: Colors.white,
        actions: [
          if (_pts.isNotEmpty)
            IconButton(
                tooltip: 'Undo last point',
                icon: const Icon(Icons.undo_rounded),
                onPressed: () => setState(() => _pts.removeLast())),
          if (widget.id != null)
            IconButton(
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: _delete),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: GoogleMap(
            initialCameraPosition: CameraPosition(
                target: _pts.isNotEmpty ? _pts.first : const LatLng(23.3, 84.5),
                zoom: _pts.isNotEmpty ? 11 : 6),
            onTap: (p) => setState(() => _pts.add(p)),
            polylines: _pts.length > 1
                ? {
                    Polyline(
                        polylineId: const PolylineId('route'),
                        points: _pts,
                        color: const Color(0xFF6366F1),
                        width: 5)
                  }
                : const <Polyline>{},
            markers: {
              for (var i = 0; i < _pts.length; i++)
                Marker(
                    markerId: MarkerId('p$i'),
                    position: _pts[i],
                    icon: BitmapDescriptor.defaultMarkerWithHue(i == 0
                        ? BitmapDescriptor.hueGreen
                        : BitmapDescriptor.hueViolet)),
            },
            circles: {
              for (var i = 0; i < _sites.length; i++)
                Circle(
                    circleId: CircleId('s$i'),
                    center: LatLng(
                        _opsNum(_sites[i]['lat']), _opsNum(_sites[i]['lng'])),
                    radius: _opsNum(_sites[i]['radiusM'], 500),
                    fillColor: const Color(0x33D97706),
                    strokeColor: _opsAmber,
                    strokeWidth: 1),
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            const Text(
                'Tap along the road from start to end. Orange circles are your sites.',
                style: TextStyle(fontSize: 12, color: Colors.black54)),
            TextField(
                controller: _name,
                decoration: const InputDecoration(
                    labelText: 'Route name (e.g. Gevra Mine → Korba Siding)')),
            Row(children: [
              Text('Allowed width ${_widthKm.toStringAsFixed(1)} km'),
              Expanded(
                child: Slider(
                    value: _widthKm.clamp(0.5, 5).toDouble(),
                    min: 0.5,
                    max: 5,
                    divisions: 9,
                    onChanged: (v) => setState(() => _widthKm = v)),
              ),
            ]),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                    onPressed: _pickVehicles,
                    child: Text(_vehicles.isEmpty
                        ? 'All vehicles'
                        : '${_vehicles.length} vehicles')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving…' : 'Save route')),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// COAL TRIPS: loading/unloading weight, shortage, deduction
// ══════════════════════════════════════════════════════════════════
class OpsCoalTripsScreen extends StatefulWidget {
  final List<TripLedger> ledgers;
  final VoidCallback onLedgersChanged;
  const OpsCoalTripsScreen(
      {super.key, required this.ledgers, required this.onLedgersChanged});
  @override
  State<OpsCoalTripsScreen> createState() => _OpsCoalTripsScreenState();
}

class _OpsCoalCalc {
  final double loaded, unloaded, allowedPct, rate;
  _OpsCoalCalc(this.loaded, this.unloaded, this.allowedPct, this.rate);
  double get shortage => math.max(0.0, loaded - unloaded);
  double get allowed => loaded * allowedPct / 100;
  double get excess => math.max(0.0, shortage - allowed);
  double get deduction => excess * rate;
  bool get complete => loaded > 0 && unloaded > 0;
}

class _OpsCoalTripsScreenState extends State<OpsCoalTripsScreen> {
  double _defPct = 0.2;
  double _defRate = 0;

  @override
  void initState() {
    super.initState();
    _opsDoc('opsSettings/main').get().then((s) {
      final d = s.data() ?? {};
      if (!mounted) return;
      setState(() {
        _defPct = _opsNum(d['allowedShortagePct'], 0.2);
        _defRate = _opsNum(d['deductionRatePerMT'], 0);
      });
    }).catchError((_) {});
  }

  _OpsCoalCalc _calc(Map<String, dynamic>? c, TripLedger l) => _OpsCoalCalc(
        _opsNum(c?['loadedMT'], l.weightTons),
        _opsNum(c?['unloadedMT']),
        _opsNum(c?['allowedPct'], _defPct),
        _opsNum(c?['ratePerMT'], _defRate),
      );

  Future<void> _edit(TripLedger l, Map<String, dynamic>? c) async {
    final loaded = TextEditingController(
        text: _opsNum(c?['loadedMT'], l.weightTons) > 0
            ? _opsNum(c?['loadedMT'], l.weightTons).toString()
            : '');
    final unloaded = TextEditingController(
        text: c?['unloadedMT'] != null ? '${c!['unloadedMT']}' : '');
    final pct = TextEditingController(
        text: '${_opsNum(c?['allowedPct'], _defPct)}');
    final rate = TextEditingController(
        text: '${_opsNum(c?['ratePerMT'], _defRate)}');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final calc = _OpsCoalCalc(_opsNum(loaded.text), _opsNum(unloaded.text),
            _opsNum(pct.text), _opsNum(rate.text));
        Widget field(TextEditingController t, String label) => TextField(
              controller: t,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: label),
              onChanged: (_) => setD(() {}),
            );
        return AlertDialog(
          title: Text('${l.vehicleNo} · ${l.date}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              field(loaded, 'Loaded weight at mine (MT)'),
              field(unloaded, 'Unloaded weight at siding/plant (MT)'),
              field(pct, 'Allowed shortage (%)'),
              field(rate, 'Deduction rate (₹ per MT)'),
              const SizedBox(height: 12),
              Text(
                  'Shortage ${calc.shortage.toStringAsFixed(3)} MT · allowed '
                  '${calc.allowed.toStringAsFixed(3)} MT\nExcess '
                  '${calc.excess.toStringAsFixed(3)} MT · deduction '
                  '${_opsMoney(calc.deduction)}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, 'save'),
                child: const Text('Save')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, 'apply'),
                child: const Text('Save & apply to trip')),
          ],
        );
      }),
    );
    if (result == null) return;
    final calc = _OpsCoalCalc(_opsNum(loaded.text), _opsNum(unloaded.text),
        _opsNum(pct.text), _opsNum(rate.text));
    try {
      await _opsCol('coalTrips').doc(l.id).set({
        'ledgerId': l.id,
        'vehicleNo': l.vehicleNo,
        'date': l.date,
        'loadedMT': calc.loaded,
        'unloadedMT': calc.unloaded,
        'allowedPct': calc.allowedPct,
        'ratePerMT': calc.rate,
        'shortageMT': calc.shortage,
        'excessMT': calc.excess,
        'deduction': calc.deduction,
        'appliedToTrip': result == 'apply',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (result == 'apply') {
        l.materialLoss = calc.deduction;
        widget.onLedgersChanged();
      }
      if (mounted) {
        _opsSnack(
            context,
            result == 'apply'
                ? 'Saved. ${_opsMoney(calc.deduction)} set as material loss on the trip.'
                : 'Saved.');
      }
    } catch (e) {
      if (mounted) _opsSnack(context, _opsError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final trips = [...widget.ledgers]..sort((a, b) => b.date.compareTo(a.date));
    final recent = trips.take(200).toList();
    return Scaffold(
      appBar: AppBar(
          title: const Text('Coal trips'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _opsCol('coalTrips').snapshots(),
        builder: (context, snap) {
          final byId = <String, Map<String, dynamic>>{
            for (final d in snap.data?.docs ?? []) d.id: d.data()
          };
          double sumShort = 0, sumDed = 0;
          int n = 0;
          for (final l in recent) {
            final c = byId[l.id];
            if (c == null) continue;
            final calc = _calc(c, l);
            if (!calc.complete) continue;
            n++;
            sumShort += calc.shortage;
            sumDed += calc.deduction;
          }
          final report = StringBuffer('NavGati coal trips report\n');
          for (final l in recent) {
            final c = byId[l.id];
            if (c == null) continue;
            final calc = _calc(c, l);
            if (!calc.complete) continue;
            report.writeln('${l.date} ${l.vehicleNo} ${l.partyName}: loaded '
                '${calc.loaded} MT, unloaded ${calc.unloaded} MT, shortage '
                '${calc.shortage.toStringAsFixed(3)} MT, deduction '
                '${_opsMoney(calc.deduction)}');
          }
          return Column(children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: _opsDark, borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Expanded(
                  child: Text(
                      '$n trips weighed\nShortage ${sumShort.toStringAsFixed(2)} MT · '
                      'deductions ${_opsMoney(sumDed)}',
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w700)),
                ),
                IconButton(
                  tooltip: 'Copy report',
                  icon: const Icon(Icons.copy_rounded, color: Colors.white),
                  onPressed: () async {
                    await Clipboard.setData(
                        ClipboardData(text: report.toString()));
                    if (context.mounted) {
                      _opsSnack(context, 'Report copied — paste it anywhere.');
                    }
                  },
                ),
              ]),
            ),
            Expanded(
              child: recent.isEmpty
                  ? _opsEmpty('No trips yet.')
                  : ListView.separated(
                      itemCount: recent.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final l = recent[i];
                        final c = byId[l.id];
                        final calc = _calc(c, l);
                        final status = !calc.complete
                            ? 'Weights not entered'
                            : 'Short ${calc.shortage.toStringAsFixed(3)} MT · '
                                '${calc.excess > 0 ? 'deduct ${_opsMoney(calc.deduction)}' : 'within allowance'}';
                        return ListTile(
                          title: Text('${l.vehicleNo} · ${l.partyName}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${l.date} · ${l.route}\n$status'),
                          isThreeLine: true,
                          trailing: Icon(
                              !calc.complete
                                  ? Icons.scale_outlined
                                  : calc.excess > 0
                                      ? Icons.warning_amber_rounded
                                      : Icons.check_circle_rounded,
                              color: !calc.complete
                                  ? Colors.black38
                                  : calc.excess > 0
                                      ? _opsAmber
                                      : _opsGreen),
                          onTap: OpsSession.canWrite ? () => _edit(l, c) : null,
                        );
                      },
                    ),
            ),
          ]);
        },
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// FUEL
// ══════════════════════════════════════════════════════════════════
class OpsFuelScreen extends StatefulWidget {
  final List<Asset> fleet;
  const OpsFuelScreen({super.key, required this.fleet});
  @override
  State<OpsFuelScreen> createState() => _OpsFuelScreenState();
}

class _OpsFuelScreenState extends State<OpsFuelScreen> {
  int _days = 7;
  Map<String, double> _kmByVehicle = {};
  bool _loadingKm = false;

  Future<void> _loadKm() async {
    setState(() => _loadingKm = true);
    try {
      final now = DateTime.now();
      final r = await OpsApi.call('report', {
        'type': 'summary',
        ...OpsApi.range(now.subtract(Duration(days: _days)), now),
      });
      final m = <String, double>{};
      for (final row in (r['rows'] as List? ?? []).whereType<Map>()) {
        m['${row['deviceName']}'] = _opsNum(row['distance']) / 1000;
      }
      if (mounted) setState(() => _kmByVehicle = m);
    } catch (e) {
      if (mounted) _opsSnack(context, _opsError(e), error: true);
    } finally {
      if (mounted) setState(() => _loadingKm = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final since = DateTime.now().subtract(Duration(days: _days));
    return Scaffold(
      appBar: AppBar(
          title: const Text('Fuel'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _opsCol('fuelEvents')
            .orderBy('at', descending: true)
            .limit(1000)
            .snapshots(),
        builder: (context, snap) {
          final events = (snap.data?.docs ?? [])
              .map((d) => d.data())
              .where((e) => (_opsTime(e['at']) ?? DateTime(2000)).isAfter(since))
              .toList();
          final refuel = <String, double>{};
          final drop = <String, double>{};
          for (final e in events) {
            final v = '${e['vehicleNo']}';
            if (e['kind'] == 'refuel') {
              refuel[v] = (refuel[v] ?? 0) + _opsNum(e['litres']);
            } else {
              drop[v] = (drop[v] ?? 0) + _opsNum(e['litres']);
            }
          }
          final vehicles = {...refuel.keys, ...drop.keys, ..._kmByVehicle.keys}
              .toList()
            ..sort();
          return ListView(children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                for (final d in [7, 30])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                        label: Text('Last $d days'),
                        selected: _days == d,
                        onSelected: (_) => setState(() {
                              _days = d;
                              _kmByVehicle = {};
                            })),
                  ),
                const Spacer(),
                TextButton.icon(
                    onPressed: _loadingKm ? null : _loadKm,
                    icon: const Icon(Icons.route_rounded),
                    label: Text(_loadingKm ? 'Loading…' : 'Add km/l')),
              ]),
            ),
            if (vehicles.isEmpty)
              _opsEmpty('No fuel events yet. They appear once fuel sensors '
                  'report through the trackers (set tank size in Trackers).'),
            for (final v in vehicles)
              Builder(builder: (context) {
                final km = _kmByVehicle[v];
                final lit = refuel[v] ?? 0;
                final kmpl = km != null && lit > 0 ? km / lit : null;
                return ListTile(
                  leading: Icon(Icons.local_gas_station_rounded,
                      color: (drop[v] ?? 0) > 0 ? _opsRed : _opsGreen),
                  title: Text(v,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('Refuelled ${lit.toStringAsFixed(0)} L'
                      '${(drop[v] ?? 0) > 0 ? ' · suspicious drops ${drop[v]!.toStringAsFixed(0)} L' : ''}'
                      '${km != null ? ' · ${km.toStringAsFixed(0)} km' : ''}'
                      '${kmpl != null ? ' · ${kmpl.toStringAsFixed(2)} km/l' : ''}'),
                );
              }),
            if (events.isNotEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text('Events',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            for (final e in events.take(100))
              ListTile(
                dense: true,
                leading: Icon(
                    e['kind'] == 'refuel'
                        ? Icons.add_circle_rounded
                        : Icons.remove_circle_rounded,
                    color: e['kind'] == 'refuel' ? _opsGreen : _opsRed),
                title: Text(
                    '${e['vehicleNo']} · ${e['kind'] == 'refuel' ? 'refuel' : 'drop'} '
                    '${_opsNum(e['litres']).toStringAsFixed(0)} L'),
                subtitle: Text(_opsWhen(_opsTime(e['at']))),
              ),
          ]);
        },
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// DRIVER SCORES
// ══════════════════════════════════════════════════════════════════
class OpsDriverScoresScreen extends StatefulWidget {
  final List<TripLedger> ledgers;
  const OpsDriverScoresScreen({super.key, required this.ledgers});
  @override
  State<OpsDriverScoresScreen> createState() => _OpsDriverScoresScreenState();
}

class _OpsDriverScoresScreenState extends State<OpsDriverScoresScreen> {
  int _back = 0; // 0 = this month, 1 = last month

  String get _month {
    final n = DateTime.now();
    final d = DateTime(n.year, n.month - _back, 1);
    return '${d.year}-${_opsTwo(d.month)}';
  }

  String _driverFor(String vehicleNo) {
    final trips = widget.ledgers
        .where((l) =>
            l.vehicleNo == vehicleNo && (l.driverName ?? '').trim().isNotEmpty)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return trips.isEmpty ? 'Driver not set' : trips.first.driverName!;
  }

  static double _score(Map<String, dynamic> s) {
    final km = _opsNum(s['km']);
    final penalty = _opsNum(s['harshBrake']) * 3 +
        _opsNum(s['harshAccel']) * 2 +
        _opsNum(s['harshCorner']) * 2 +
        _opsNum(s['overspeed']) * 1 +
        _opsNum(s['nightMin']) / 60 * 2;
    final per100 = km >= 50 ? penalty * 100 / km : penalty;
    return (100 - per100).clamp(0, 100).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('Driver scores'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ChoiceChip(
                label: const Text('This month'),
                selected: _back == 0,
                onSelected: (_) => setState(() => _back = 0)),
            const SizedBox(width: 6),
            ChoiceChip(
                label: const Text('Last month'),
                selected: _back == 1,
                onSelected: (_) => setState(() => _back = 1)),
          ]),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _opsCol('driverScores')
                .where('month', isEqualTo: _month)
                .snapshots(),
            builder: (context, snap) {
              final rows = (snap.data?.docs ?? []).map((d) => d.data()).toList()
                ..sort((a, b) => _score(a).compareTo(_score(b)));
              if (rows.isEmpty) {
                return _opsEmpty(
                    'Scores build up from tracker data: harsh braking, harsh '
                    'acceleration, sharp turns, over-speeding and night driving.');
              }
              return ListView.separated(
                itemCount: rows.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final s = rows[i];
                  final score = _score(s);
                  final c = score >= 80
                      ? _opsGreen
                      : score >= 60
                          ? _opsAmber
                          : _opsRed;
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: c,
                      child: Text(score.toStringAsFixed(0),
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800)),
                    ),
                    title: Text('${_driverFor('${s['vehicleNo']}')} · ${s['vehicleNo']}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        '${_opsNum(s['km']).toStringAsFixed(0)} km · braking ${_opsNum(s['harshBrake']).toStringAsFixed(0)}'
                        ' · accel ${_opsNum(s['harshAccel']).toStringAsFixed(0)}'
                        ' · turns ${_opsNum(s['harshCorner']).toStringAsFixed(0)}'
                        ' · speeding ${_opsNum(s['overspeed']).toStringAsFixed(0)}'
                        ' · night ${(_opsNum(s['nightMin']) / 60).toStringAsFixed(1)} h'),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// MAINTENANCE & TYRES PLANNER
// ══════════════════════════════════════════════════════════════════
const List<String> _opsServiceItems = [
  'Engine oil & filter',
  'Air filter',
  'Fuel filter',
  'Gear & differential oil',
  'Brake check',
  'Tyre rotation',
  'Tyre replacement check',
  'Greasing',
  'Battery check',
  'Fitness renewal',
];

class OpsMaintenanceScreen extends StatelessWidget {
  final List<Asset> fleet;
  const OpsMaintenanceScreen({super.key, required this.fleet});

  Future<void> _add(BuildContext context) async {
    if (fleet.isEmpty) {
      _opsSnack(context, 'Add vehicles first.', error: true);
      return;
    }
    String vehicleId = fleet.first.id;
    String item = _opsServiceItems.first;
    final everyKm = TextEditingController(text: '20000');
    final everyDays = TextEditingController(text: '90');
    final lastKm = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Add service schedule'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButton<String>(
                isExpanded: true,
                value: vehicleId,
                items: [
                  for (final a in fleet)
                    DropdownMenuItem(value: a.id, child: Text(a.number)),
                ],
                onChanged: (v) => setD(() => vehicleId = v ?? vehicleId),
              ),
              DropdownButton<String>(
                isExpanded: true,
                value: item,
                items: [
                  for (final s in _opsServiceItems)
                    DropdownMenuItem(value: s, child: Text(s)),
                ],
                onChanged: (v) => setD(() => item = v ?? item),
              ),
              TextField(
                  controller: everyKm,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Every … km (0 = no)')),
              TextField(
                  controller: everyDays,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Every … days (0 = no)')),
              TextField(
                  controller: lastKm,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Odometer when last done (km, optional)')),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final a = fleet.firstWhere((x) => x.id == vehicleId);
    await _opsCol('serviceSchedules').add({
      'vehicleId': a.id,
      'vehicleNo': a.number,
      'item': item,
      'everyKm': _opsNum(everyKm.text),
      'everyDays': _opsNum(everyDays.text),
      'lastDoneKm': _opsNum(lastKm.text),
      'lastDoneAt': Timestamp.now(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('Maintenance & tyres'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      floatingActionButton: OpsSession.canWrite
          ? FloatingActionButton.extended(
              backgroundColor: _opsTeal,
              foregroundColor: Colors.white,
              onPressed: () => _add(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add schedule'))
          : null,
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _opsCol('vehicleLive').snapshots(),
        builder: (context, liveSnap) {
          final odo = <String, double>{
            for (final d in liveSnap.data?.docs ?? [])
              d.id: _opsNum(d.data()['odometerKm'], -1)
          };
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _opsCol('serviceSchedules').snapshots(),
            builder: (context, snap) {
              final docs = snap.data?.docs ?? [];
              if (docs.isEmpty) {
                return _opsEmpty(
                    'Add schedules like "Engine oil every 20,000 km or 90 days". '
                    'Km due is worked out from the tracker odometer.');
              }
              final rows = docs.map((d) {
                final s = d.data();
                final now = odo[s['vehicleId']] ?? -1;
                final everyKm = _opsNum(s['everyKm']);
                final everyDays = _opsNum(s['everyDays']);
                final lastAt = _opsTime(s['lastDoneAt']);
                double? kmLeft;
                if (everyKm > 0 && now >= 0) {
                  kmLeft = _opsNum(s['lastDoneKm']) + everyKm - now;
                }
                int? daysLeft;
                if (everyDays > 0 && lastAt != null) {
                  daysLeft = lastAt
                      .add(Duration(days: everyDays.round()))
                      .difference(DateTime.now())
                      .inDays;
                }
                final overdue =
                    (kmLeft != null && kmLeft <= 0) || (daysLeft != null && daysLeft <= 0);
                final soon = !overdue &&
                    ((kmLeft != null && kmLeft < 1000) ||
                        (daysLeft != null && daysLeft < 7));
                return (doc: d, s: s, kmLeft: kmLeft, daysLeft: daysLeft,
                    overdue: overdue, soon: soon, odo: now);
              }).toList()
                ..sort((a, b) => (a.overdue ? 0 : a.soon ? 1 : 2)
                    .compareTo(b.overdue ? 0 : b.soon ? 1 : 2));
              return ListView.separated(
                itemCount: rows.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final r = rows[i];
                  final c = r.overdue
                      ? _opsRed
                      : r.soon
                          ? _opsAmber
                          : _opsGreen;
                  final parts = <String>[
                    if (r.kmLeft != null)
                      r.kmLeft! <= 0
                          ? '${(-r.kmLeft!).toStringAsFixed(0)} km overdue'
                          : '${r.kmLeft!.toStringAsFixed(0)} km left',
                    if (r.daysLeft != null)
                      r.daysLeft! <= 0
                          ? '${-r.daysLeft!} days overdue'
                          : '${r.daysLeft} days left',
                  ];
                  return ListTile(
                    leading: Icon(Icons.build_circle_rounded, color: c),
                    title: Text('${r.s['vehicleNo']} · ${r.s['item']}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(parts.isEmpty
                        ? 'Waiting for odometer from tracker'
                        : parts.join(' · ')),
                    trailing: OpsSession.canWrite
                        ? TextButton(
                            onPressed: () async {
                              await r.doc.reference.update({
                                'lastDoneAt': Timestamp.now(),
                                if (r.odo >= 0) 'lastDoneKm': r.odo,
                              });
                              if (context.mounted) {
                                _opsSnack(context, 'Marked as done today.');
                              }
                            },
                            child: const Text('Done'))
                        : null,
                    onLongPress: OpsSession.canWrite
                        ? () => r.doc.reference.delete()
                        : null,
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// TRACKERS: link IMEI, on/off, interval, fuel tank
// ══════════════════════════════════════════════════════════════════
class OpsTrackersScreen extends StatelessWidget {
  final List<Asset> fleet;
  const OpsTrackersScreen({super.key, required this.fleet});

  Future<void> _run(BuildContext context, String action,
      Map<String, dynamic> data, String done) async {
    try {
      final r = await OpsApi.call(action, data);
      if (context.mounted) {
        _opsSnack(
            context,
            r['commandSent'] == false && data.containsKey('intervalSec')
                ? '$done (interval saved; set the tracker command in Alert settings to push it to the device).'
                : done);
      }
    } catch (e) {
      if (context.mounted) _opsSnack(context, _opsError(e), error: true);
    }
  }

  Future<void> _link(BuildContext context, Asset a) async {
    final imei = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Link tracker to ${a.number}'),
        content: TextField(
            controller: imei,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                labelText: 'Tracker IMEI (15 digits, on the device label)')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Link')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(context, 'linkTracker',
        {'vehicleId': a.id, 'vehicleNo': a.number, 'imei': imei.text.trim()},
        'Tracker linked to ${a.number}.');
  }

  Future<void> _fuel(BuildContext context, Asset a, Map<String, dynamic> t) async {
    final tank = TextEditingController(
        text: t['tankLitres'] != null ? '${t['tankLitres']}' : '');
    final maxRaw = TextEditingController(
        text: t['fuelMaxRaw'] != null ? '${t['fuelMaxRaw']}' : '');
    final attr = TextEditingController(text: '${t['fuelAttr'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Fuel sensor · ${a.number}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: tank,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Tank size (litres)')),
            TextField(
                controller: maxRaw,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Sensor reading when tank is full',
                    helperText: 'From the installer, e.g. 4095')),
            TextField(
                controller: attr,
                decoration: const InputDecoration(
                    labelText: 'Sensor field name (advanced)',
                    helperText: 'Leave empty for automatic')),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(
        context,
        'setTracking',
        {
          'vehicleId': a.id,
          'tankLitres': _opsNum(tank.text),
          'fuelMaxRaw': _opsNum(maxRaw.text),
          'fuelAttr': attr.text.trim(),
        },
        'Fuel sensor settings saved.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('Trackers'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _opsCol('trackers').snapshots(),
        builder: (context, snap) {
          final byVehicle = <String, Map<String, dynamic>>{
            for (final d in snap.data?.docs ?? []) d.id: d.data()
          };
          if (fleet.isEmpty) return _opsEmpty('Add vehicles first.');
          return ListView(children: [
            if (!OpsApi.configured)
              Padding(
                padding: const EdgeInsets.all(12),
                child: _opsBanner(
                    Icons.info_outline_rounded,
                    'Linking needs the tracking server (FLEET_API_URL in keys.json).',
                    const Color(0xFFFEF3C7),
                    const Color(0xFF92400E)),
              ),
            for (final a in fleet)
              Builder(builder: (context) {
                final t = byVehicle[a.id];
                if (t == null) {
                  return ListTile(
                    leading: const Icon(Icons.sensors_off_rounded,
                        color: Colors.black38),
                    title: Text(a.number,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('No tracker linked'),
                    trailing: OpsSession.canManage
                        ? FilledButton(
                            onPressed: () => _link(context, a),
                            child: const Text('Link'))
                        : null,
                  );
                }
                final enabled = t['trackingEnabled'] != false;
                final interval = _opsNum(t['intervalSec'], 30).round();
                const options = [10, 30, 60, 120, 300];
                return ExpansionTile(
                  leading: Icon(Icons.sensors_rounded,
                      color: enabled ? _opsGreen : Colors.black38),
                  title: Text(a.number,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      'IMEI ${t['imei']} · ${enabled ? 'tracking on' : 'tracking off'} · every $interval s'),
                  children: [
                    SwitchListTile(
                      title: const Text('Tracking on'),
                      value: enabled,
                      onChanged: OpsSession.canManage
                          ? (v) => _run(context, 'setTracking',
                              {'vehicleId': a.id, 'enabled': v},
                              v ? 'Tracking turned on.' : 'Tracking turned off.')
                          : null,
                    ),
                    ListTile(
                      title: const Text('Report every'),
                      trailing: DropdownButton<int>(
                        value: options.contains(interval) ? interval : 30,
                        items: [
                          for (final s in options)
                            DropdownMenuItem(
                                value: s,
                                child: Text(s < 60 ? '$s s' : '${s ~/ 60} min')),
                        ],
                        onChanged: OpsSession.canManage
                            ? (v) => _run(context, 'setTracking',
                                {'vehicleId': a.id, 'intervalSec': v ?? 30},
                                'Reporting interval saved.')
                            : null,
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.local_gas_station_rounded),
                      title: Text(t['tankLitres'] != null
                          ? 'Fuel sensor: ${t['tankLitres']} L tank'
                          : 'Fuel sensor: not set up'),
                      onTap: OpsSession.canManage
                          ? () => _fuel(context, a, t)
                          : null,
                    ),
                    if (OpsSession.canManage)
                      TextButton.icon(
                        onPressed: () => _run(context, 'unlinkTracker',
                            {'vehicleId': a.id}, 'Tracker removed.'),
                        icon: const Icon(Icons.link_off_rounded,
                            color: _opsRed),
                        label: const Text('Remove tracker',
                            style: TextStyle(color: _opsRed)),
                      ),
                  ],
                );
              }),
          ]);
        },
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// STAFF LOGINS
// ══════════════════════════════════════════════════════════════════
const Map<String, String> _opsRoles = {
  'manager': 'Manager — everything except staff & billing',
  'dispatcher': 'Dispatcher — trips, tracking, alerts',
  'accounts': 'Accounts — trips, payments, reports',
  'viewer': 'Viewer — read only',
};

class OpsStaffScreen extends StatelessWidget {
  const OpsStaffScreen({super.key});

  Future<void> _invite(BuildContext context) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    String role = 'dispatcher';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Add staff login'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name')),
              TextField(
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  decoration:
                      const InputDecoration(labelText: 'Mobile number')),
              const SizedBox(height: 8),
              DropdownButton<String>(
                isExpanded: true,
                value: role,
                items: [
                  for (final e in _opsRoles.entries)
                    DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setD(() => role = v ?? role),
              ),
              const SizedBox(height: 8),
              const Text(
                  'They sign in to NavGati with this number (OTP) as a fleet '
                  'owner and will see your company data.',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await OpsApi.call('inviteStaff',
          {'name': name.text.trim(), 'phone': phone.text.trim(), 'role': role});
      if (context.mounted) _opsSnack(context, 'Staff login added.');
    } catch (e) {
      if (context.mounted) _opsSnack(context, _opsError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final owner = !OpsSession.isStaff;
    return Scaffold(
      appBar: AppBar(
          title: const Text('Staff logins'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      floatingActionButton: owner && OpsApi.configured
          ? FloatingActionButton.extended(
              backgroundColor: _opsTeal,
              foregroundColor: Colors.white,
              onPressed: () => _invite(context),
              icon: const Icon(Icons.person_add_rounded),
              label: const Text('Add staff'))
          : null,
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _opsCol('staff').snapshots(),
        builder: (context, snap) {
          final docs = (snap.data?.docs ?? [])
              .where((d) => d.data()['status'] != 'removed')
              .toList();
          if (!OpsApi.configured) {
            return _opsEmpty(
                'Staff logins need the NavGati server (FLEET_API_URL in keys.json).');
          }
          if (docs.isEmpty) {
            return _opsEmpty(
                'Give your managers, dispatchers and accountants their own '
                'login instead of sharing yours.');
          }
          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final s = docs[i].data();
              return ListTile(
                leading: const Icon(Icons.person_rounded),
                title: Text('${s['name'] ?? ''} · ${s['phone10'] ?? docs[i].id}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${s['role']} · ${s['status'] == 'active' ? 'active' : 'invited — not signed in yet'}'),
                trailing: owner
                    ? IconButton(
                        icon: const Icon(Icons.person_remove_rounded,
                            color: _opsRed),
                        onPressed: () async {
                          try {
                            await OpsApi.call(
                                'removeStaff', {'phone10': docs[i].id});
                            if (context.mounted) {
                              _opsSnack(context, 'Staff login removed.');
                            }
                          } catch (e) {
                            if (context.mounted) {
                              _opsSnack(context, _opsError(e), error: true);
                            }
                          }
                        })
                    : null,
              );
            },
          );
        },
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// ALERT SETTINGS
// ══════════════════════════════════════════════════════════════════
class OpsSettingsScreen extends StatefulWidget {
  const OpsSettingsScreen({super.key});
  @override
  State<OpsSettingsScreen> createState() => _OpsSettingsScreenState();
}

class _OpsSettingsScreenState extends State<OpsSettingsScreen> {
  static const _fields = <String, String>{
    'stopAlertMin': 'Unauthorised stop alert after (minutes)',
    'overspeedKmh': 'Over-speed limit (km/h)',
    'fuelDropL': 'Fuel drop alert while parked (litres)',
    'fuelRiseL': 'Count as refuel above (litres)',
    'corridorWidthM': 'Default route width (metres)',
    'allowedShortagePct': 'Allowed coal shortage (%)',
    'deductionRatePerMT': 'Shortage deduction (₹ per MT)',
  };
  static const _defaults = <String, num>{
    'stopAlertMin': 20,
    'overspeedKmh': 60,
    'fuelDropL': 15,
    'fuelRiseL': 20,
    'corridorWidthM': 2000,
    'allowedShortagePct': 0.2,
    'deductionRatePerMT': 0,
  };
  final Map<String, TextEditingController> _c = {};
  final _command = TextEditingController();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    for (final k in _fields.keys) {
      _c[k] = TextEditingController(text: '${_defaults[k]}');
    }
    _opsDoc('opsSettings/main').get().then((s) {
      final d = s.data() ?? {};
      for (final k in _fields.keys) {
        if (d[k] != null) _c[k]!.text = '${d[k]}';
      }
      _command.text = '${d['intervalCommand'] ?? ''}';
    }).catchError((_) {}).whenComplete(() {
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    _command.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await _opsDoc('opsSettings/main').set({
        for (final k in _fields.keys)
          k: _opsNum(_c[k]!.text, _defaults[k]!.toDouble()),
        'intervalCommand': _command.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (mounted) _opsSnack(context, 'Settings saved. They apply within a minute.');
    } catch (e) {
      if (mounted) _opsSnack(context, _opsError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('Alert settings'),
          backgroundColor: _opsDark,
          foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              for (final e in _fields.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: _c[e.key],
                    enabled: OpsSession.canManage,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                        labelText: e.value,
                        border: const OutlineInputBorder()),
                  ),
                ),
              TextField(
                controller: _command,
                enabled: OpsSession.canManage,
                decoration: const InputDecoration(
                    labelText: 'Tracker interval command (advanced)',
                    helperText:
                        'From your tracker supplier; {sec} is replaced by the seconds.',
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 16),
              if (OpsSession.canManage)
                FilledButton(onPressed: _save, child: const Text('Save')),
            ]),
    );
  }
}
