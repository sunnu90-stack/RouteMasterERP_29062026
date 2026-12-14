// ============================================================
// fleet_market.dart — part of liquid_logistics main library
// Fleet Market: buy and sell used commercial vehicles.
//   • Browse ads (demo ads too when the team switches demo mode on)
//   • Interstate cost estimate when the truck is in another state
//   • Chat with masked numbers, offers, UPI token (confirmed by the team)
//   • Paid services: NavGati Assured inspection, RC transfer
//   • Sell from My Fleet, My ads, Mark sold, Wanted posts
//   • First-time animated intro + "How it works" flowchart
// Settings come from appConfig/market (RouteMaster Admin › Fleet Market).
// Lists load when opened and on pull-to-refresh (no live listeners)
// except an open chat.
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

class _MK {
  static const navy = Color(0xFF0B1F33);
  static const navy2 = Color(0xFF12314F);
  static const sky = Color(0xFF0EA5E9);
  static const skyDark = Color(0xFF0369A1);
  static const skyBg = Color(0xFFE0F2FE);
  static const green = Color(0xFF10B981);
  static const greenDark = Color(0xFF047857);
  static const greenBg = Color(0xFFDCFCE7);
  static const amber = Color(0xFFF59E0B);
  static const amberDark = Color(0xFF92400E);
  static const amberBg = Color(0xFFFFFBEB);
  static const red = Color(0xFFB91C1C);
  static const ink = Color(0xFF0F172A);
  static const slate = Color(0xFF475569);
  static const muted = Color(0xFF64748B);
  static const line = Color(0xFFE2E8F0);
  static const bg = Color(0xFFF1F5F9);
  static const demoUid = 'navgati-demo';
}

// ── States and the interstate estimate ─────────────────────────
const List<List<Object>> _mkStates = [
  ['AP', 'Andhra Pradesh', 8], ['AR', 'Arunachal Pradesh', 4], ['AS', 'Assam', 5], ['BR', 'Bihar', 7],
  ['CG', 'Chhattisgarh', 6], ['GA', 'Goa', 6], ['GJ', 'Gujarat', 6], ['HR', 'Haryana', 5],
  ['HP', 'Himachal Pradesh', 4], ['JH', 'Jharkhand', 6], ['KA', 'Karnataka', 10], ['KL', 'Kerala', 9],
  ['MP', 'Madhya Pradesh', 7], ['MH', 'Maharashtra', 7], ['MN', 'Manipur', 4], ['ML', 'Meghalaya', 4],
  ['MZ', 'Mizoram', 4], ['NL', 'Nagaland', 4], ['OD', 'Odisha', 6], ['PB', 'Punjab', 6],
  ['RJ', 'Rajasthan', 6], ['SK', 'Sikkim', 4], ['TN', 'Tamil Nadu', 8], ['TS', 'Telangana', 8],
  ['TR', 'Tripura', 4], ['UP', 'Uttar Pradesh', 6], ['UK', 'Uttarakhand', 5], ['WB', 'West Bengal', 5],
  ['DL', 'Delhi', 5], ['CH', 'Chandigarh', 4], ['JK', 'Jammu & Kashmir', 5],
];
String _mkStateName(String code) {
  for (final s in _mkStates) {
    if (s[0] == code) return s[1] as String;
  }
  return code;
}

/// Best guess of a state from free text such as "Ahmedabad, Gujarat".
String _mkGuessState(String text) {
  final t = text.toLowerCase();
  for (final s in _mkStates) {
    if (t.contains((s[1] as String).toLowerCase())) return s[0] as String;
  }
  const cities = {
    'mumbai': 'MH', 'pune': 'MH', 'nagpur': 'MH', 'ahmedabad': 'GJ', 'surat': 'GJ', 'vadodara': 'GJ',
    'rajkot': 'GJ', 'bengaluru': 'KA', 'bangalore': 'KA', 'chennai': 'TN', 'hyderabad': 'TS',
    'kolkata': 'WB', 'jaipur': 'RJ', 'lucknow': 'UP', 'indore': 'MP', 'bhopal': 'MP', 'patna': 'BR',
  };
  for (final e in cities.entries) {
    if (t.contains(e.key)) return e.value;
  }
  return '';
}

String _mkMoney(num v) => '₹${NumberFormat('#,##,##0', 'en_IN').format(v.round())}';
String _mkLakh(num rupees) => rupees >= 100000
    ? '₹${(rupees / 100000).toStringAsFixed(2)} L'
    : '₹${(rupees / 1000).round()}k';
String _mkPriceL(num l) => '₹${l % 1 == 0 ? l.toStringAsFixed(0) : l.toStringAsFixed(2)} L';
String _mkKm(int km) => km >= 100000
    ? '${(km / 100000).toStringAsFixed(1)} L km'
    : '${NumberFormat('#,##,##0', 'en_IN').format(km)} km';

const Map<String, String> _mkBodies = {
  'tipper': 'Tipper', 'container': 'Container', 'trailer': 'Trailer / tractor',
  'tanker': 'Tanker', 'open': 'Open body', 'lcv': 'Light truck',
};

class MarketConfig {
  final bool enabled, demo;
  final int tokenAmount, bookingFee, holdHours, inspectionFee, transferFeeSame, transferFeeInter;
  final int maxPhotos, reviewHours;
  final List<double> successFeePct;
  final List<int> adLimits;
  final Map<String, double> fixedFees;
  final Map<String, double> stateRates;
  final double refundShare;
  final String upiId, payeeName;

  const MarketConfig({
    this.enabled = true, this.demo = false, this.tokenAmount = 10000, this.bookingFee = 499,
    this.holdHours = 72, this.inspectionFee = 1499, this.transferFeeSame = 2999,
    this.transferFeeInter = 9999, this.maxPhotos = 6, this.reviewHours = 24,
    this.successFeePct = const [1, 0.75, 0.75, 0.5], this.adLimits = const [1, 5, 10, 100],
    this.fixedFees = const {'noc': 1000, 'rereg': 1700, 'fitness': 2500, 'hsrp': 1500, 'permit': 21500},
    this.stateRates = const {}, this.refundShare = 0.5, this.upiId = '', this.payeeName = 'NavGati',
  });

  static double _d(Object? v, double def) => v is num ? v.toDouble() : def;
  static int _i(Object? v, int def) => v is num ? v.toInt() : def;

  factory MarketConfig.from(Map<String, dynamic>? m, Map<String, dynamic>? pay) {
    m ??= {};
    pay ??= {};
    const base = MarketConfig();
    final rates = <String, double>{for (final s in _mkStates) s[0] as String: (s[2] as int).toDouble()};
    if (m['stateRates'] is Map) {
      (m['stateRates'] as Map).forEach((k, v) {
        if (v is num) rates[k.toString()] = v.toDouble();
      });
    }
    final fixed = Map<String, double>.from(base.fixedFees);
    if (m['fixedFees'] is Map) {
      (m['fixedFees'] as Map).forEach((k, v) {
        if (v is num) fixed[k.toString()] = v.toDouble();
      });
    }
    List<double> dl(Object? v, List<double> def) =>
        v is List && v.length == 4 && v.every((x) => x is num) ? v.map((x) => (x as num).toDouble()).toList() : def;
    List<int> il(Object? v, List<int> def) =>
        v is List && v.length == 4 && v.every((x) => x is num) ? v.map((x) => (x as num).toInt()).toList() : def;
    return MarketConfig(
      enabled: m['enabled'] != false,
      demo: m['demo'] == true,
      tokenAmount: _i(m['tokenAmount'], base.tokenAmount),
      bookingFee: _i(m['bookingFee'], base.bookingFee),
      holdHours: _i(m['holdHours'], base.holdHours),
      inspectionFee: _i(m['inspectionFee'], base.inspectionFee),
      transferFeeSame: _i(m['transferFeeSame'], base.transferFeeSame),
      transferFeeInter: _i(m['transferFeeInter'], base.transferFeeInter),
      maxPhotos: _i(m['maxPhotos'], base.maxPhotos).clamp(1, 10),
      reviewHours: _i(m['reviewHours'], base.reviewHours),
      successFeePct: dl(m['successFeePct'], base.successFeePct),
      adLimits: il(m['adLimits'], base.adLimits),
      fixedFees: fixed,
      stateRates: rates,
      refundShare: _d(m['refundShare'], base.refundShare).clamp(0, 1).toDouble(),
      upiId: (pay['upiId'] ?? '').toString(),
      payeeName: (pay['payeeName'] ?? '').toString().isEmpty ? 'NavGati' : pay['payeeName'].toString(),
    );
  }

  static Future<MarketConfig> load() async {
    try {
      final db = FirebaseFirestore.instance;
      final r = await Future.wait([
        db.collection('appConfig').doc('market').get(),
        db.collection('appConfig').doc('payments').get(),
      ]);
      return MarketConfig.from(r[0].data(), r[1].data());
    } catch (_) {
      return const MarketConfig();
    }
  }

  int adLimitFor(int tier) => adLimits[tier.clamp(0, 3)];
  double successPctFor(int tier) => successFeePct[tier.clamp(0, 3)];
}

class InterstateEstimate {
  final List<MapEntry<String, double>> rows;
  final double total, refund;
  const InterstateEstimate(this.rows, this.total, this.refund);

  /// Extra cost for a buyer in [to] when the truck is registered in [from].
  /// Null when both are the same state or a state is unknown.
  static InterstateEstimate? of(MarketConfig c, String from, String to, double priceL, int year, bool national) {
    if (from.isEmpty || to.isEmpty || from == to) return null;
    final age = DateTime.now().year - year;
    final rem = ((15 - age) / 15).clamp(0.2, 1.0);
    final value = priceL * 100000;
    final tax = value * (c.stateRates[to] ?? 6) / 100 * rem;
    final f = c.fixedFees;
    final rows = <MapEntry<String, double>>[
      MapEntry('Road tax in ${_mkStateName(to)} (pro-rata, ${(rem * 15).round()} of 15 yrs left)', tax),
      MapEntry('NOC from ${_mkStateName(from)} RTO (Form 28)', f['noc'] ?? 0),
      MapEntry('New registration + smart-card RC (Form 27)', f['rereg'] ?? 0),
      MapEntry('Fitness test at ATS', f['fitness'] ?? 0),
      MapEntry('New number plates (HSRP)', f['hsrp'] ?? 0),
      if (national) MapEntry('National permit: home-state permit + 1 yr authorisation', f['permit'] ?? 0),
    ];
    final total = rows.fold<double>(0, (a, r) => a + r.value);
    final refund = value * (c.stateRates[from] ?? 6) / 100 * rem * c.refundShare;
    return InterstateEstimate(rows, total, refund);
  }
}

// ── Data ────────────────────────────────────────────────────────
class MarketPhoto {
  final String url, credit, source;
  const MarketPhoto(this.url, [this.credit = '', this.source = '']);
  Map<String, dynamic> toMap() => {'url': url, 'credit': credit, 'source': source};
  static MarketPhoto? from(Object? o) {
    if (o is! Map) return null;
    final u = (o['url'] ?? '').toString();
    if (!u.startsWith('https://')) return null;
    return MarketPhoto(u, (o['credit'] ?? '').toString(), (o['source'] ?? '').toString());
  }
}

class MarketAd {
  final String id, make, model, body, city, state, permit, sellerUid, sellerName, sellerKind;
  final String description, regMasked, photoMatch, status, review, reviewNote, assetId;
  final int year, km, leads, createdAtMs;
  final double gvwT, priceL;
  final bool demo, featured;
  final List<MarketPhoto> photos;

  const MarketAd({
    required this.id, required this.make, required this.model, required this.body, required this.city,
    required this.state, required this.permit, required this.sellerUid, required this.sellerName,
    this.sellerKind = 'owner', this.description = '', this.regMasked = '', this.photoMatch = 'own',
    this.status = 'live', this.review = 'pending', this.reviewNote = '', this.assetId = '',
    required this.year, required this.km, this.leads = 0, this.createdAtMs = 0, required this.gvwT,
    required this.priceL, this.demo = false, this.featured = false, this.photos = const [],
  });

  String get title => '$make $model'.trim();
  bool get national => permit == 'national';
  bool get isMine => sellerUid == (FirebaseService.currentUser?.uid ?? '-');
  bool get open => (status == 'live' || status == 'reserved') && review != 'down';

  static int _ms(Object? v) => v is Timestamp ? v.millisecondsSinceEpoch : 0;
  static double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

  factory MarketAd.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data() ?? {};
    return MarketAd(
      id: d.id,
      make: (x['make'] ?? '').toString(),
      model: (x['model'] ?? '').toString(),
      body: (x['body'] ?? 'container').toString(),
      city: (x['city'] ?? '').toString(),
      state: (x['state'] ?? '').toString(),
      permit: (x['permit'] ?? 'state').toString(),
      sellerUid: (x['sellerUid'] ?? '').toString(),
      sellerName: (x['sellerName'] ?? 'Seller').toString(),
      sellerKind: (x['sellerKind'] ?? 'owner').toString(),
      description: (x['description'] ?? '').toString(),
      regMasked: (x['regMasked'] ?? '').toString(),
      photoMatch: (x['photoMatch'] ?? 'own').toString(),
      status: (x['status'] ?? 'live').toString(),
      review: (x['review'] ?? 'pending').toString(),
      reviewNote: (x['reviewNote'] ?? '').toString(),
      assetId: (x['assetId'] ?? '').toString(),
      year: _num(x['year']).toInt(),
      km: _num(x['km']).toInt(),
      leads: _num(x['leads']).toInt(),
      createdAtMs: _ms(x['createdAt']),
      gvwT: _num(x['gvwT']),
      priceL: _num(x['priceL']),
      demo: x['demo'] == true,
      featured: x['featured'] == true,
      photos: (x['photos'] is List ? x['photos'] as List : const [])
          .map(MarketPhoto.from)
          .whereType<MarketPhoto>()
          .toList(),
    );
  }
}

class MarketChat {
  final String id, adId, adTitle, adPhoto, sellerUid, sellerName, buyerUid, buyerName;
  final String lastText, lastBy, offerBy, offerStatus, tokenStatus;
  final double offerL, priceL;
  final int lastAtMs;
  final bool demo;
  final Map<String, String> phones;
  const MarketChat({
    required this.id, required this.adId, required this.adTitle, this.adPhoto = '', required this.sellerUid,
    required this.sellerName, required this.buyerUid, required this.buyerName, this.lastText = '',
    this.lastBy = '', this.offerBy = '', this.offerStatus = '', this.tokenStatus = '', this.offerL = 0,
    this.priceL = 0, this.lastAtMs = 0, this.demo = false, this.phones = const {},
  });
  String get me => FirebaseService.currentUser?.uid ?? '';
  bool get iAmSeller => sellerUid == me;
  String get otherName => iAmSeller ? buyerName : sellerName;
  String get otherUid => iAmSeller ? buyerUid : sellerUid;
  bool get unlocked => tokenStatus == 'held' || tokenStatus == 'released';

  factory MarketChat.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data() ?? {};
    final ph = x['phones'] is Map ? x['phones'] as Map : const {};
    return MarketChat(
      id: d.id,
      adId: (x['adId'] ?? '').toString(),
      adTitle: (x['adTitle'] ?? '').toString(),
      adPhoto: (x['adPhoto'] ?? '').toString(),
      sellerUid: (x['sellerUid'] ?? '').toString(),
      sellerName: (x['sellerName'] ?? 'Seller').toString(),
      buyerUid: (x['buyerUid'] ?? '').toString(),
      buyerName: (x['buyerName'] ?? 'Buyer').toString(),
      lastText: (x['lastText'] ?? '').toString(),
      lastBy: (x['lastBy'] ?? '').toString(),
      offerBy: (x['offerBy'] ?? '').toString(),
      offerStatus: (x['offerStatus'] ?? '').toString(),
      tokenStatus: (x['tokenStatus'] ?? '').toString(),
      offerL: MarketAd._num(x['offerL']),
      priceL: MarketAd._num(x['priceL']),
      lastAtMs: MarketAd._ms(x['lastAt']),
      demo: x['demo'] == true,
      phones: {for (final e in ph.entries) e.key.toString(): e.value.toString()},
    );
  }
}

class MarketWanted {
  final String id, uid, name, need, body, state, area, needBy, notes;
  final double budgetL;
  final bool demo;
  const MarketWanted(this.id, this.uid, this.name, this.need, this.body, this.state, this.area, this.needBy,
      this.notes, this.budgetL, this.demo);
  factory MarketWanted.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data() ?? {};
    String s(String k) => (x[k] ?? '').toString();
    return MarketWanted(d.id, s('uid'), s('name'), s('need'), s('body'), s('state'), s('area'), s('needBy'),
        s('notes'), MarketAd._num(x['budgetL']), x['demo'] == true);
  }
}

// ── Firestore helpers ───────────────────────────────────────────
class MarketStore {
  MarketStore._();
  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static String get uid => FirebaseService.currentUser?.uid ?? '';
  static CollectionReference<Map<String, dynamic>> get ads => _db.collection('marketAds');
  static CollectionReference<Map<String, dynamic>> get chats => _db.collection('marketChats');

  /// Open ads (live + reserved). Demo ads only while demo mode is on.
  static Future<List<MarketAd>> openAds(MarketConfig cfg) async {
    final snap = await ads.where('status', whereIn: ['live', 'reserved']).limit(300).get();
    return snap.docs
        .map(MarketAd.fromDoc)
        .where((a) => a.review != 'down' && (cfg.demo || !a.demo))
        .toList();
  }

  static Future<List<MarketAd>> myAds() async {
    if (uid.isEmpty) return [];
    final snap = await ads.where('sellerUid', isEqualTo: uid).limit(200).get();
    final list = snap.docs.map(MarketAd.fromDoc).where((a) => a.status != 'removed').toList();
    list.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    return list;
  }

  static Future<List<MarketChat>> myChats() async {
    if (uid.isEmpty) return [];
    final snap = await chats.where('parts', arrayContains: uid).limit(200).get();
    final list = snap.docs.map(MarketChat.fromDoc).toList();
    list.sort((a, b) => b.lastAtMs.compareTo(a.lastAtMs));
    return list;
  }

  static Future<List<MarketWanted>> wanted(MarketConfig cfg) async {
    final snap = await _db.collection('marketWanted').where('status', isEqualTo: 'open').limit(100).get();
    return snap.docs.map(MarketWanted.fromDoc).where((w) => cfg.demo || !w.demo).toList();
  }

  /// In-app message for the other person (skipped for demo sellers).
  static Future<void> notify(String toUid, String title, String body) async {
    if (toUid.isEmpty || toUid == _MK.demoUid || toUid == uid) return;
    try {
      await _db.collection('users').doc(toUid).collection('notifications').add({
        'type': 'market_chat',
        'title': title,
        'body': body,
        'message': '$title: $body',
        'action': {'kind': 'market'},
        'timestamp': FieldValue.serverTimestamp(),
        'isRead': false,
      });
    } catch (_) {}
  }

  /// Opens (or creates) the chat between me as buyer and the ad's seller.
  static Future<String> chatFor(MarketAd ad, String myName) async {
    final id = '${ad.id}_$uid';
    final ref = chats.doc(id);
    final snap = await ref.get();
    if (snap.exists) return id;
    final batch = _db.batch();
    batch.set(ref, {
      'adId': ad.id, 'adTitle': ad.title, 'adPhoto': ad.photos.isNotEmpty ? ad.photos.first.url : '',
      'priceL': ad.priceL, 'sellerUid': ad.sellerUid, 'sellerName': ad.sellerName,
      'buyerUid': uid, 'buyerName': myName, 'parts': [ad.sellerUid, uid], 'demo': ad.demo,
      'lastText': 'Chat started', 'lastBy': uid, 'lastAt': FieldValue.serverTimestamp(),
      'offerL': 0, 'offerBy': '', 'offerStatus': '', 'tokenStatus': '',
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(ads.doc(ad.id), {'leads': FieldValue.increment(1)});
    await batch.commit();
    await notify(ad.sellerUid, 'New buyer for ${ad.title}', '$myName started a chat on Fleet Market.');
    return id;
  }

  /// Phone numbers and UPI handles are hidden in chat until the token is held.
  static String mask(String text) => text
      .replaceAll(RegExp(r'(\+?91[\s-]?)?[6-9](?:[\s-]?\d){9}'), '••••••••••')
      .replaceAll(RegExp(r'[A-Za-z0-9._-]{2,}@[A-Za-z]{2,}\b'), '••••@••••');

  static Future<void> send(MarketChat c, String text, {String kind = 'text', double amountL = 0}) async {
    final ref = chats.doc(c.id);
    final clean = kind == 'text' ? mask(text) : text;
    final batch = _db.batch();
    batch.set(ref.collection('msgs').doc(), {
      'from': uid, 'kind': kind, 'text': clean, 'amountL': amountL, 'at': FieldValue.serverTimestamp(),
    });
    batch.update(ref, {
      'lastText': clean, 'lastBy': uid, 'lastAt': FieldValue.serverTimestamp(),
      if (kind == 'offer') ...{'offerL': amountL, 'offerBy': uid, 'offerStatus': 'sent'},
      if (kind == 'accept') 'offerStatus': 'accepted',
      if (kind == 'decline') 'offerStatus': 'declined',
    });
    await batch.commit();
    await notify(c.otherUid, c.adTitle, clean);
  }

  static Future<void> claimToken(MarketChat c, MarketConfig cfg, String utr, String myName) async {
    final batch = _db.batch();
    batch.set(_db.collection('marketTokens').doc(), {
      'chatId': c.id, 'adId': c.adId, 'adTitle': c.adTitle, 'buyerUid': uid, 'buyerName': myName,
      'sellerUid': c.sellerUid, 'sellerName': c.sellerName, 'amount': cfg.tokenAmount, 'utr': utr,
      'status': 'pending', 'demo': c.demo, 'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(chats.doc(c.id), {
      'tokenStatus': 'pending',
      'lastText': 'Token of ${_mkMoney(cfg.tokenAmount)} paid. Waiting for NavGati to confirm.',
      'lastBy': uid, 'lastAt': FieldValue.serverTimestamp(),
    });
    batch.set(chats.doc(c.id).collection('msgs').doc(), {
      'from': uid, 'kind': 'system',
      'text': 'Token of ${_mkMoney(cfg.tokenAmount)} paid by UPI (UTR $utr). NavGati confirms it, usually within a few hours.',
      'at': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    await notify(c.sellerUid, 'Token paid for ${c.adTitle}', '$myName paid the token. NavGati is confirming it.');
  }

  static Future<void> request(Map<String, dynamic> data) => _db.collection('marketRequests').add({
        ...data, 'uid': uid, 'status': 'open', 'createdAt': FieldValue.serverTimestamp(),
      });

  static Future<void> report(MarketAd ad, String reason, String myName) async {
    await request({'kind': 'report', 'adId': ad.id, 'adTitle': ad.title, 'name': myName, 'reason': reason});
    try {
      await ads.doc(ad.id).update({'reports': FieldValue.increment(1)});
    } catch (_) {}
  }

  static Future<String> uploadPhoto(String adId, int n, XFile file) async {
    final bytes = await SlimUpload.fileForUpload(file.path, maxSide: 1280, quality: 72);
    final ref = FirebaseStorage.instance
        .ref('$uid/market/$adId/${DateTime.now().millisecondsSinceEpoch}_$n.jpg');
    final task = await ref.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
    return task.ref.getDownloadURL();
  }
}

// ── Shared small widgets ────────────────────────────────────────
class _MkPhoto extends StatelessWidget {
  final String url;
  final double height;
  final BorderRadius radius;
  const _MkPhoto(this.url, {this.height = 96, this.radius = const BorderRadius.all(Radius.circular(12))});
  @override
  Widget build(BuildContext context) {
    final fallback = Container(
        height: height,
        color: _MK.skyBg,
        alignment: Alignment.center,
        child: const Icon(Icons.local_shipping_rounded, color: _MK.skyDark, size: 36));
    if (url.isEmpty) return ClipRRect(borderRadius: radius, child: fallback);
    return ClipRRect(
      borderRadius: radius,
      child: Image.network(url,
          height: height,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback,
          loadingBuilder: (c, child, p) => p == null
              ? child
              : Container(height: height, color: _MK.bg, alignment: Alignment.center,
                  child: const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))),
    );
  }
}

Widget _mkTag(String text, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
    child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)));

Widget _mkButton(String label, VoidCallback? onTap,
        {bool primary = true, IconData? icon, Color color = _MK.sky}) =>
    SizedBox(
      height: 48,
      child: primary
          ? ElevatedButton.icon(
              onPressed: onTap,
              icon: Icon(icon ?? Icons.arrow_forward_rounded, size: 18),
              label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: color, foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))))
          : OutlinedButton.icon(
              onPressed: onTap,
              icon: Icon(icon ?? Icons.chevron_right_rounded, size: 18),
              label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
              style: OutlinedButton.styleFrom(
                  foregroundColor: _MK.ink, side: const BorderSide(color: Color(0xFFCBD5E1)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)))),
    );

void _mkSnack(BuildContext context, String msg, {bool bad = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), backgroundColor: bad ? _MK.red : _MK.navy));
}

Future<bool> _mkConfirm(BuildContext context, String title, String body, String ok) async =>
    await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text(title),
              content: Text(body),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                ElevatedButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
              ],
            )) ==
    true;

// ── Entry point ─────────────────────────────────────────────────
class FleetMarket extends StatefulWidget {
  final List<Asset> fleet;
  final int tier;
  final String companyName, address;
  const FleetMarket({super.key, required this.fleet, required this.tier, required this.companyName, required this.address});

  /// Card on the home dashboard.
  static Widget homeBanner(VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: _MK.navy, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Container(
                width: 48, height: 48,
                decoration: BoxDecoration(color: _MK.sky, borderRadius: BorderRadius.circular(14)),
                child: const Icon(Icons.storefront_rounded, color: Colors.white)),
            const SizedBox(width: 12),
            const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Fleet Market', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
              SizedBox(height: 2),
              Text('Buy & sell used trucks across India', style: TextStyle(color: Color(0xFFBAE6FD), fontSize: 12.5)),
            ])),
            const Icon(Icons.chevron_right_rounded, color: Colors.white70),
          ]),
        ),
      );

  @override
  State<FleetMarket> createState() => _FleetMarketState();
}

class _FleetMarketState extends State<FleetMarket> {
  MarketConfig cfg = const MarketConfig();
  bool loading = true, introSeen = true;
  int tab = 0;
  String myState = '';
  final _browseKey = GlobalKey<_MkBrowseState>();

  String get myName => widget.companyName.isNotEmpty
      ? widget.companyName
      : (FirebaseService.currentUser?.displayName ?? 'NavGati user');

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final prefs = await SharedPreferences.getInstance();
    final c = await MarketConfig.load();
    if (!mounted) return;
    setState(() {
      cfg = c;
      introSeen = prefs.getBool('mk_intro_seen') ?? false;
      myState = prefs.getString('mk_my_state') ?? _mkGuessState(widget.address);
      loading = false;
    });
  }

  Future<void> _setState(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mk_my_state', code);
    if (mounted) setState(() => myState = code);
  }

  Future<void> _pickState() async {
    final picked = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
            child: SizedBox(
                height: MediaQuery.of(c).size.height * 0.7,
                child: Column(children: [
                  const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Where will the truck be registered?',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                  Expanded(
                      child: ListView(children: [
                    for (final s in _mkStates)
                      ListTile(
                          title: Text(s[1] as String),
                          trailing: s[0] == myState ? const Icon(Icons.check_rounded, color: _MK.sky) : null,
                          onTap: () => Navigator.pop(c, s[0] as String)),
                  ])),
                ]))));
    if (picked != null) await _setState(picked);
  }

  Future<void> _finishIntro() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('mk_intro_seen', true);
    if (mounted) setState(() => introSeen = true);
  }

  void openHowItWorks() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MarketHowItWorks(cfg: cfg, onBrowse: () => setState(() => tab = 0), onSell: () => setState(() => tab = 2))));

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(backgroundColor: _MK.bg, body: Center(child: CircularProgressIndicator()));
    }
    if (!introSeen) return _MarketIntro(onDone: _finishIntro);
    if (!cfg.enabled) {
      return Scaffold(
          appBar: AppBar(title: const Text('Fleet Market')),
          body: const Center(
              child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Fleet Market is paused for now. Please check back soon.', textAlign: TextAlign.center))));
    }
    final pages = [
      _MkBrowse(key: _browseKey, host: this),
      _MkChats(host: this),
      _MkMyAds(host: this),
      _MkWantedTab(host: this),
    ];
    return Scaffold(
      backgroundColor: _MK.bg,
      appBar: AppBar(
        backgroundColor: _MK.navy,
        foregroundColor: Colors.white,
        title: const Text('Fleet Market', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          TextButton.icon(
              onPressed: _pickState,
              icon: const Icon(Icons.place_rounded, color: Color(0xFFBAE6FD), size: 18),
              label: Text(myState.isEmpty ? 'My state' : myState,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          IconButton(
              tooltip: 'How it works', onPressed: openHowItWorks, icon: const Icon(Icons.help_outline_rounded)),
        ],
      ),
      body: Column(children: [
        if (cfg.demo)
          Container(
              width: double.infinity,
              color: _MK.amber,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: const Text('DEMO MODE · sample ads are tagged SAMPLE',
                  style: TextStyle(color: Color(0xFF451A03), fontSize: 12, fontWeight: FontWeight.w800))),
        Expanded(child: IndexedStack(index: tab, children: pages)),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.search_rounded), label: 'Browse'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline_rounded), label: 'Chats'),
          NavigationDestination(icon: Icon(Icons.sell_outlined), label: 'My ads'),
          NavigationDestination(icon: Icon(Icons.campaign_outlined), label: 'Wanted'),
        ],
      ),
    );
  }
}

// ── Browse ──────────────────────────────────────────────────────
class _MkBrowse extends StatefulWidget {
  final _FleetMarketState host;
  const _MkBrowse({super.key, required this.host});
  @override
  State<_MkBrowse> createState() => _MkBrowseState();
}

class _MkBrowseState extends State<_MkBrowse> {
  List<MarketAd> all = [];
  bool loading = true;
  String? error;
  String query = '', body = '', sort = 'new';
  bool myStateOnly = false;
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final list = await MarketStore.openAds(widget.host.cfg);
      if (mounted) setState(() => all = list);
    } catch (e) {
      if (mounted) setState(() => error = 'Could not load ads. Pull down to try again.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void onlyMyState() => setState(() => myStateOnly = true);

  double _extra(MarketAd a) =>
      InterstateEstimate.of(widget.host.cfg, a.state, widget.host.myState, a.priceL, a.year, a.national)?.total ?? 0;

  List<MarketAd> get shown {
    final me = widget.host.myState;
    final q = query.toLowerCase();
    final list = all.where((a) {
      if (body.isNotEmpty && a.body != body) return false;
      if (myStateOnly && me.isNotEmpty && a.state != me) return false;
      if (q.isEmpty) return true;
      return '${a.title} ${a.city} ${_mkStateName(a.state)} ${a.sellerName}'.toLowerCase().contains(q);
    }).toList();
    switch (sort) {
      case 'low':
        list.sort((a, b) => a.priceL.compareTo(b.priceL));
        break;
      case 'high':
        list.sort((a, b) => b.priceL.compareTo(a.priceL));
        break;
      case 'extra':
        list.sort((a, b) => (a.priceL * 100000 + _extra(a)).compareTo(b.priceL * 100000 + _extra(b)));
        break;
      default:
        list.sort((a, b) {
          if (a.featured != b.featured) return a.featured ? -1 : 1;
          final sa = a.state == me, sb = b.state == me;
          if (sa != sb) return sa ? -1 : 1;
          return b.createdAtMs.compareTo(a.createdAtMs);
        });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final list = shown;
    final me = widget.host.myState;
    final same = me.isEmpty ? 0 : list.where((a) => a.state == me).length;
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        Container(
          color: _MK.navy,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _q,
              onChanged: (v) => setState(() => query = v.trim()),
              style: const TextStyle(color: _MK.ink),
              decoration: InputDecoration(
                hintText: 'Search make, model or city',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _q.clear();
                          setState(() => query = '');
                        }),
                filled: true,
                fillColor: Colors.white,
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final e in {'': 'All', ..._mkBodies}.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(e.value),
                      selected: body == e.key,
                      onSelected: (_) => setState(() => body = e.key),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
          child: Row(children: [
            Expanded(
                child: Text(
                    me.isEmpty
                        ? '${list.length} trucks · set My state to see transfer costs'
                        : '${list.length} trucks · $same in ${_mkStateName(me)}',
                    style: const TextStyle(fontSize: 12.5, color: _MK.slate))),
            PopupMenuButton<String>(
              tooltip: 'Sort',
              initialValue: sort,
              onSelected: (v) => setState(() => sort = v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'new', child: Text('Recommended')),
                PopupMenuItem(value: 'low', child: Text('Price: low to high')),
                PopupMenuItem(value: 'high', child: Text('Price: high to low')),
                PopupMenuItem(value: 'extra', child: Text('Lowest total incl. transfer')),
              ],
              child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Row(children: [
                    Icon(Icons.sort_rounded, size: 18, color: _MK.skyDark),
                    SizedBox(width: 4),
                    Text('Sort', style: TextStyle(color: _MK.skyDark, fontWeight: FontWeight.w700)),
                  ])),
            ),
          ]),
        ),
        SwitchListTile(
          dense: true,
          value: myStateOnly,
          onChanged: me.isEmpty
              ? null
              : (v) => setState(() => myStateOnly = v),
          title: Text(me.isEmpty ? 'My state only (set My state first)' : 'Only trucks in ${_mkStateName(me)}',
              style: const TextStyle(fontSize: 13.5)),
        ),
        if (loading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (!loading && error != null)
          Padding(padding: const EdgeInsets.all(24), child: Text(error!, textAlign: TextAlign.center)),
        if (!loading && error == null && list.isEmpty)
          const Padding(
              padding: EdgeInsets.all(32),
              child: Text('No trucks match. Try another filter, or post a Wanted request.',
                  textAlign: TextAlign.center, style: TextStyle(color: _MK.slate))),
        for (final a in list) _adCard(a),
      ]),
    );
  }

  Widget _adCard(MarketAd a) {
    final est = InterstateEstimate.of(widget.host.cfg, a.state, widget.host.myState, a.priceL, a.year, a.national);
    return GestureDetector(
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MarketAdScreen(ad: a, host: widget.host)));
        load();
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 124,
            child: Stack(children: [
              _MkPhoto(a.photos.isNotEmpty ? a.photos.first.url : '',
                  height: 112, radius: const BorderRadius.horizontal(left: Radius.circular(14))),
              if (a.demo)
                Positioned(top: 6, left: 6, child: _mkTag('SAMPLE', const Color(0xCC0B1F33), Colors.white)),
              if (a.status == 'reserved')
                Positioned(bottom: 6, left: 6, child: _mkTag('Reserved', _MK.greenBg, _MK.greenDark)),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                      child: Text(a.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _MK.ink))),
                  if (a.featured) const Icon(Icons.star_rounded, color: _MK.amber, size: 18),
                ]),
                const SizedBox(height: 2),
                Text('${a.year} · ${_mkKm(a.km)} · ${a.gvwT.toStringAsFixed(0)} t',
                    style: const TextStyle(fontSize: 12, color: _MK.muted)),
                const SizedBox(height: 4),
                Text(_mkPriceL(a.priceL),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: _MK.skyDark)),
                Text('${a.city}, ${_mkStateName(a.state)}', style: const TextStyle(fontSize: 12, color: _MK.slate)),
                const SizedBox(height: 6),
                if (widget.host.myState.isNotEmpty)
                  est == null
                      ? _mkTag('Same state · no transfer tax', _MK.greenBg, _MK.greenDark)
                      : _mkTag('Interstate · about +${_mkLakh(est.total)}', const Color(0xFFFEF3C7), _MK.amberDark),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

// ── One ad ──────────────────────────────────────────────────────
class MarketAdScreen extends StatefulWidget {
  final MarketAd ad;
  final _FleetMarketState host;
  const MarketAdScreen({super.key, required this.ad, required this.host});
  @override
  State<MarketAdScreen> createState() => _MarketAdScreenState();
}

class _MarketAdScreenState extends State<MarketAdScreen> with SingleTickerProviderStateMixin {
  int photo = 0, option = 0;
  bool busy = false;
  late final AnimationController _drop =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 450))..forward();

  MarketAd get ad => widget.ad;
  MarketConfig get cfg => widget.host.cfg;

  @override
  void dispose() {
    _drop.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
    } catch (e) {
      if (mounted) _mkSnack(context, 'Something went wrong. Please try again.', bad: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _chat({double? offerL, String? firstText}) => _run(() async {
        final id = await MarketStore.chatFor(ad, widget.host.myName);
        final snap = await MarketStore.chats.doc(id).get();
        final c = MarketChat.fromDoc(snap);
        if (offerL != null) await MarketStore.send(c, 'Offer: ${_mkPriceL(offerL)}', kind: 'offer', amountL: offerL);
        if (firstText != null) await MarketStore.send(c, firstText);
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => MarketChatScreen(chatId: id, host: widget.host)));
      });

  Future<void> _offer() async {
    final ctl = TextEditingController(text: (ad.priceL * 0.95).toStringAsFixed(1));
    final v = await showDialog<double>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('Make an offer'),
              content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Asking price ${_mkPriceL(ad.priceL)}', style: const TextStyle(color: _MK.slate)),
                const SizedBox(height: 10),
                TextField(
                    controller: ctl,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Your offer (₹ lakh)', suffixText: 'L')),
              ]),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                ElevatedButton(
                    onPressed: () {
                      final x = double.tryParse(ctl.text.trim());
                      if (x == null || x <= 0) return;
                      Navigator.pop(c, x);
                    },
                    child: const Text('Send offer')),
              ],
            ));
    if (v != null) await _chat(offerL: v);
  }

  Future<void> _inspection() async {
    final ok = await _mkConfirm(
        context,
        'Book NavGati Assured inspection',
        'An inspector checks the truck against the ad: chassis and engine numbers, RC, km (GPS history where available), tyres and body. '
            'Fee ${_mkMoney(cfg.inspectionFee)}, paid when the inspector is assigned. The team will call you.',
        'Book');
    if (!ok) return;
    await _run(() async {
      await MarketStore.request({
        'kind': 'inspection', 'adId': ad.id, 'adTitle': ad.title, 'name': widget.host.myName,
        'fee': cfg.inspectionFee, 'toState': widget.host.myState, 'fromState': ad.state,
      });
      if (mounted) _mkSnack(context, 'Inspection booked. NavGati will call you.');
    });
  }

  Future<void> _transfer(InterstateEstimate? est) async {
    final fee = est == null ? cfg.transferFeeSame : cfg.transferFeeInter;
    final ok = await _mkConfirm(
        context,
        'NavGati RC transfer service',
        est == null
            ? 'We do the ownership transfer (Form 29/30) at the RTO for you. Service fee ${_mkMoney(fee)} + government charges.'
            : 'We get the NOC from ${_mkStateName(ad.state)}, pay the new state tax, book fitness, fit new plates and deliver the new RC. '
                'Service fee ${_mkMoney(fee)} + government charges of about ${_mkLakh(est.total)}.',
        'Book service');
    if (!ok) return;
    await _run(() async {
      await MarketStore.request({
        'kind': 'transfer', 'adId': ad.id, 'adTitle': ad.title, 'name': widget.host.myName,
        'fromState': ad.state, 'toState': widget.host.myState, 'estimate': est?.total.round() ?? 0, 'fee': fee,
      });
      if (mounted) _mkSnack(context, 'Transfer service booked. NavGati will call you.');
    });
  }

  Future<void> _report() async {
    const reasons = ['Looks like fraud / asks for advance', 'Already sold', 'Wrong details or photos', 'Duplicate ad', 'Other'];
    final r = await showModalBottomSheet<String>(
        context: context,
        builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Report this ad', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
              for (final x in reasons) ListTile(title: Text(x), onTap: () => Navigator.pop(c, x)),
            ])));
    if (r == null) return;
    await _run(() async {
      await MarketStore.report(ad, r, widget.host.myName);
      if (mounted) _mkSnack(context, 'Thanks. The NavGati team will check this ad.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final est = InterstateEstimate.of(cfg, ad.state, widget.host.myState, ad.priceL, ad.year, ad.national);
    final mine = ad.isMine;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: _MK.navy,
        foregroundColor: Colors.white,
        title: Text(ad.title, overflow: TextOverflow.ellipsis),
        actions: [
          if (!mine) IconButton(tooltip: 'Report', onPressed: busy ? null : _report, icon: const Icon(Icons.flag_outlined)),
          IconButton(
              tooltip: 'Share',
              onPressed: () => SharePlus.instance.share(ShareParams(
                  text: '${ad.title} (${ad.year}) for ${_mkPriceL(ad.priceL)} in ${ad.city}, ${_mkStateName(ad.state)} — on NavGati Fleet Market')),
              icon: const Icon(Icons.share_rounded)),
        ],
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        if (est != null)
          SlideTransition(
            position: Tween(begin: const Offset(0, -0.4), end: Offset.zero)
                .animate(CurvedAnimation(parent: _drop, curve: Curves.easeOutBack)),
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: _MK.amberDark, borderRadius: BorderRadius.circular(14)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.warning_amber_rounded, color: Color(0xFFFDE68A)),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Interstate purchase: ${_mkStateName(ad.state)} → ${_mkStateName(widget.host.myState)}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(
                      'This truck is registered in ${_mkStateName(ad.state)}. Moving it to ${_mkStateName(widget.host.myState)} adds about '
                      '${_mkLakh(est.total)} in road tax and RTO charges, on top of the listed price. Interstate taxes and transfer charges '
                      'are the buyer\'s unless agreed otherwise.',
                      style: const TextStyle(color: Color(0xFFFEF3C7), fontSize: 12.5, height: 1.35)),
                ])),
              ]),
            ),
          ),
        // Photos
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Stack(children: [
            SizedBox(
              height: 220,
              child: ad.photos.isEmpty
                  ? const _MkPhoto('', height: 220)
                  : PageView.builder(
                      itemCount: ad.photos.length,
                      onPageChanged: (i) => setState(() => photo = i),
                      itemBuilder: (_, i) => _MkPhoto(ad.photos[i].url, height: 220)),
            ),
            if (ad.demo) Positioned(top: 10, left: 10, child: _mkTag('SAMPLE', const Color(0xCC0B1F33), Colors.white)),
            if (ad.photos.length > 1)
              Positioned(
                  bottom: 10, right: 10,
                  child: _mkTag('${photo + 1} / ${ad.photos.length}', const Color(0xCC0B1F33), Colors.white)),
          ]),
        ),
        if (ad.photos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Row(children: [
              if (ad.photoMatch == 'series' || ad.photoMatch == 'similar')
                Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _mkTag(ad.photoMatch == 'series' ? 'Photo: same series' : 'Photo: similar model',
                        const Color(0xFFFEF3C7), _MK.amberDark)),
              Expanded(
                child: GestureDetector(
                  onTap: ad.photos[photo].source.isEmpty
                      ? null
                      : () => launchUrl(Uri.parse(ad.photos[photo].source), mode: LaunchMode.externalApplication),
                  child: Text(ad.photos[photo].credit.isEmpty ? '' : 'Photo: ${ad.photos[photo].credit}',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: _MK.muted, decoration: TextDecoration.underline)),
                ),
              ),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ad.title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: _MK.ink)),
            const SizedBox(height: 4),
            Text(
                '${ad.year} · ${_mkKm(ad.km)} · ${ad.gvwT.toStringAsFixed(0)} t GVW · ${_mkBodies[ad.body] ?? ad.body} · '
                '${ad.national ? 'National permit' : 'State permit'}',
                style: const TextStyle(color: _MK.muted, fontSize: 13)),
            const SizedBox(height: 8),
            Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 10, children: [
              Text(_mkPriceL(ad.priceL),
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: _MK.skyDark)),
              if (est != null)
                Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('+ about ${_mkLakh(est.total)} to bring to ${_mkStateName(widget.host.myState)}',
                        style: const TextStyle(color: _MK.amberDark, fontWeight: FontWeight.w700, fontSize: 13))),
            ]),
            const SizedBox(height: 4),
            Text('${ad.city}, ${_mkStateName(ad.state)} · ${ad.sellerName} (${ad.sellerKind == 'dealer' ? 'dealer' : 'fleet owner'})',
                style: const TextStyle(color: _MK.slate, fontSize: 13)),
            if (ad.status == 'reserved')
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _mkTag('Reserved by a buyer\'s token', _MK.greenBg, _MK.greenDark)),
            if (widget.host.myState.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: OutlinedButton.icon(
                    onPressed: () async {
                      await widget.host._pickState();
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.place_rounded),
                    label: const Text('Set my state to see transfer costs')),
              ),
          ]),
        ),
        // Specs
        Container(
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          decoration: BoxDecoration(border: Border.all(color: _MK.line), borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            _spec('Registration', ad.regMasked.isEmpty ? 'Shown after chat' : '${ad.regMasked} (full no. after token)'),
            _spec('Body', _mkBodies[ad.body] ?? ad.body),
            _spec('Gross weight', '${ad.gvwT.toStringAsFixed(0)} t'),
            _spec('Odometer', _mkKm(ad.km)),
            _spec('Permit', ad.national ? 'National' : 'State'),
            _spec('Leads so far', '${ad.leads}', last: true),
          ]),
        ),
        if (ad.description.isNotEmpty)
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Text(ad.description, style: const TextStyle(fontSize: 14, height: 1.45, color: _MK.ink))),
        if (est != null) _estimateCard(est),
        if (!mine && ad.open) _actions(est),
        if (mine)
          Padding(
              padding: const EdgeInsets.all(16),
              child: Text('This is your ad. Manage it from My ads.',
                  style: const TextStyle(color: _MK.slate), textAlign: TextAlign.center)),
      ]),
    );
  }

  Widget _spec(String k, String v, {bool last = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: Color(0xFFF1F5F9)))),
        child: Row(children: [
          Expanded(child: Text(k, style: const TextStyle(color: _MK.slate, fontSize: 13))),
          Flexible(child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
        ]),
      );

  Widget _estimateCard(InterstateEstimate est) => Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: _MK.amberBg, border: Border.all(color: const Color(0xFFFDE68A)), borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Estimated extra cost', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (final r in est.rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(r.key, style: const TextStyle(fontSize: 12.5, color: Color(0xFF334155)))),
                const SizedBox(width: 8),
                Text(_mkMoney(r.value), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              ]),
            ),
          const Divider(color: Color(0xFFFDE68A)),
          Row(children: [
            const Expanded(child: Text('Total extra (approx.)', style: TextStyle(fontWeight: FontWeight.w900))),
            Text(_mkMoney(est.total), style: const TextStyle(fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 6),
          Text('${_mkStateName(ad.state)} may refund up to ${_mkLakh(est.refund)} of unused tax after re-registration '
              '(not guaranteed, often slow).',
              style: const TextStyle(fontSize: 12, color: _MK.greenDark, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          const Text('Tentative estimate on NavGati\'s working rates, not a quote. Each state\'s RTO sets the final amounts. '
              'When the seller is a dealer, GST (18% on the dealer\'s margin) is already in the price.',
              style: TextStyle(fontSize: 11, color: Color(0xFF78350F))),
        ]),
      );

  Widget _actions(InterstateEstimate? est) {
    final opts = est == null
        ? const <List<String>>[]
        : [
            ['NavGati Transfer Service', 'We get the NOC, pay the new state\'s tax, book fitness, fit plates and deliver the new RC.',
              'Service ${_mkMoney(cfg.transferFeeInter)} + govt charges ${_mkLakh(est.total)}', 'Recommended'],
            ['I\'ll do the paperwork myself', 'Checklist: Form 28 NOC, Form 27, tax, fitness, HSRP. Finish within 12 months (Sec. 47).',
              'Govt charges ${_mkLakh(est.total)}', ''],
            ['Ask the seller to share the cost', 'Sends an offer with the transfer cost split 50:50. The seller can accept or counter.',
              'You pay about ${_mkLakh(est.total / 2)}', ''],
            ['Show me trucks in my state only', 'Turns on the "My state only" filter. No transfer tax on those.', 'No extra tax', ''],
          ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (opts.isNotEmpty) ...[
          const Text('How do you want to handle the transfer?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (var i = 0; i < opts.length; i++)
            GestureDetector(
              onTap: () => setState(() => option = i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: option == i ? const Color(0xFFF0F9FF) : Colors.white,
                    border: Border.all(color: option == i ? _MK.sky : _MK.line, width: 2),
                    borderRadius: BorderRadius.circular(14)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(option == i ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      color: option == i ? _MK.sky : _MK.muted),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Flexible(child: Text(opts[i][0], style: const TextStyle(fontWeight: FontWeight.w800))),
                      if (opts[i][3].isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(opts[i][3], style: const TextStyle(fontSize: 11, color: _MK.greenDark, fontWeight: FontWeight.w700)),
                      ],
                    ]),
                    const SizedBox(height: 2),
                    Text(opts[i][1], style: const TextStyle(fontSize: 12, color: _MK.slate, height: 1.35)),
                    const SizedBox(height: 3),
                    Text(opts[i][2], style: const TextStyle(fontSize: 13, color: _MK.skyDark, fontWeight: FontWeight.w800)),
                  ])),
                ]),
              ),
            ),
          const SizedBox(height: 4),
          _mkButton(
              ['Chat with seller + book transfer', 'Chat with seller', 'Send offer with cost split', 'Show my-state trucks'][option],
              busy
                  ? null
                  : () async {
                      if (option == 0) {
                        await _transfer(est);
                        await _chat();
                      } else if (option == 1) {
                        await _chat();
                      } else if (option == 2) {
                        await _chat(
                            offerL: double.parse((ad.priceL - est!.total / 2 / 100000).toStringAsFixed(2)),
                            firstText: 'I\'m in ${_mkStateName(widget.host.myState)}. Transfer costs about ${_mkLakh(est.total)}; '
                                'can we share it 50:50?');
                      } else {
                        widget.host._browseKey.currentState?.onlyMyState();
                        Navigator.pop(context);
                      }
                    },
              icon: Icons.chat_rounded),
          const SizedBox(height: 10),
        ] else ...[
          _mkButton('Chat with seller', busy ? null : () => _chat(), icon: Icons.chat_rounded),
          const SizedBox(height: 10),
        ],
        Row(children: [
          Expanded(child: _mkButton('Make offer', busy ? null : _offer, primary: false, icon: Icons.local_offer_outlined)),
          const SizedBox(width: 8),
          Expanded(child: _mkButton('Inspection', busy ? null : _inspection, primary: false, icon: Icons.verified_outlined)),
        ]),
        const SizedBox(height: 8),
        _mkButton('Check challans on this truck', () => ChallanCheck.show(context, adId: ad.id),
            primary: false, icon: Icons.receipt_long_rounded),
        if (est == null) ...[
          const SizedBox(height: 8),
          _mkButton('RC transfer service (${_mkMoney(cfg.transferFeeSame)})', busy ? null : () => _transfer(null),
              primary: false, icon: Icons.description_outlined),
        ],
        const SizedBox(height: 12),
        const Text('Never pay the seller anything before the NavGati token. Numbers unlock once the token is confirmed.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: _MK.muted)),
      ]),
    );
  }
}

// ── Chats ───────────────────────────────────────────────────────
class _MkChats extends StatefulWidget {
  final _FleetMarketState host;
  const _MkChats({required this.host});
  @override
  State<_MkChats> createState() => _MkChatsState();
}

class _MkChatsState extends State<_MkChats> {
  List<MarketChat> list = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final l = await MarketStore.myChats();
      if (mounted) setState(() => list = l);
    } catch (_) {
      if (mounted) _mkSnack(context, 'Could not load chats.', bad: true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
        if (loading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (!loading && list.isEmpty)
          const Padding(
              padding: EdgeInsets.all(32),
              child: Text('No chats yet. Open a truck and tap Chat with seller.',
                  textAlign: TextAlign.center, style: TextStyle(color: _MK.slate))),
        for (final c in list)
          ListTile(
            onTap: () async {
              await Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => MarketChatScreen(chatId: c.id, host: widget.host)));
              load();
            },
            leading: SizedBox(width: 56, child: _MkPhoto(c.adPhoto, height: 44, radius: BorderRadius.circular(8))),
            title: Text(c.adTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('${c.iAmSeller ? 'Buyer' : 'Seller'}: ${c.otherName}\n${c.lastText}',
                maxLines: 2, overflow: TextOverflow.ellipsis),
            isThreeLine: true,
            trailing: c.tokenStatus.isEmpty
                ? (c.offerStatus == 'sent' ? _mkTag('Offer', const Color(0xFFFEF3C7), _MK.amberDark) : null)
                : _mkTag(_tokenLabel(c.tokenStatus), _MK.skyBg, _MK.skyDark),
          ),
      ]),
    );
  }
}

String _tokenLabel(String s) => const {
      'pending': 'Token checking',
      'held': 'Reserved',
      'released': 'Sold',
      'refunded': 'Refunded',
      'rejected': 'Token failed',
    }[s] ??
    s;

class MarketChatScreen extends StatefulWidget {
  final String chatId;
  final _FleetMarketState host;
  const MarketChatScreen({super.key, required this.chatId, required this.host});
  @override
  State<MarketChatScreen> createState() => _MarketChatScreenState();
}

class _MarketChatScreenState extends State<MarketChatScreen> {
  final _text = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  DocumentReference<Map<String, dynamic>> get ref => MarketStore.chats.doc(widget.chatId);

  Future<void> _do(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
    } catch (_) {
      if (mounted) _mkSnack(context, 'Could not send. Check your internet and try again.', bad: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _counter(MarketChat c) async {
    final ctl = TextEditingController(text: c.offerL > 0 ? c.offerL.toStringAsFixed(1) : c.priceL.toStringAsFixed(1));
    final v = await showDialog<double>(
        context: context,
        builder: (d) => AlertDialog(
              title: Text(c.iAmSeller ? 'Counter offer' : 'New offer'),
              content: TextField(
                  controller: ctl,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Price (₹ lakh)', suffixText: 'L')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                ElevatedButton(
                    onPressed: () {
                      final x = double.tryParse(ctl.text.trim());
                      if (x != null && x > 0) Navigator.pop(d, x);
                    },
                    child: const Text('Send')),
              ],
            ));
    if (v != null) await _do(() => MarketStore.send(c, 'Offer: ${_mkPriceL(v)}', kind: 'offer', amountL: v));
  }

  Future<void> _payToken(MarketChat c) async {
    final cfg = widget.host.cfg;
    final utrCtl = TextEditingController();
    final done = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (s) => Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(s).viewInsets.bottom),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('Pay ${_mkMoney(cfg.tokenAmount)} token', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    Text(
                        'Held by NavGati, not the seller. Reserves the truck for ${cfg.holdHours} hours and unlocks both phone numbers. '
                        'Full refund if the seller cancels or the truck doesn\'t match the ad (${_mkMoney(cfg.bookingFee)} booking fee is kept only on a completed sale).',
                        style: const TextStyle(color: _MK.slate, height: 1.4)),
                    const SizedBox(height: 14),
                    if (cfg.upiId.isEmpty)
                      const Text('NavGati\'s UPI ID is not set up yet. Please ask the NavGati team.',
                          style: TextStyle(color: _MK.red, fontWeight: FontWeight.w700))
                    else ...[
                      _mkButton('1. Pay with a UPI app', () async {
                        final uri = Uri.parse('upi://pay?pa=${Uri.encodeComponent(cfg.upiId)}'
                            '&pn=${Uri.encodeComponent(cfg.payeeName)}&am=${cfg.tokenAmount}&cu=INR'
                            '&tn=${Uri.encodeComponent('Fleet Market token ${c.adId}')}');
                        final ok = await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
                        if (!ok && s.mounted) {
                          ScaffoldMessenger.of(s).showSnackBar(
                              SnackBar(content: Text('No UPI app found. Pay ${_mkMoney(cfg.tokenAmount)} to ${cfg.upiId}.')));
                        }
                      }, icon: Icons.account_balance_wallet_rounded),
                      const SizedBox(height: 6),
                      Text('UPI ID: ${cfg.upiId} · ${cfg.payeeName}', textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12, color: _MK.muted)),
                      const SizedBox(height: 14),
                      TextField(
                          controller: utrCtl,
                          keyboardType: TextInputType.number,
                          maxLength: 12,
                          decoration: const InputDecoration(
                              labelText: '2. UPI reference (UTR, 12 digits)', border: OutlineInputBorder())),
                      _mkButton('3. I have paid', () {
                        if (!RegExp(r'^\d{12}$').hasMatch(utrCtl.text.trim())) {
                          ScaffoldMessenger.of(s)
                              .showSnackBar(const SnackBar(content: Text('Enter the 12-digit UTR from your UPI app.')));
                          return;
                        }
                        Navigator.pop(s, true);
                      }, color: _MK.green, icon: Icons.check_rounded),
                    ],
                  ]),
                ),
              ),
            ));
    if (done == true) {
      await _do(() => MarketStore.claimToken(c, cfg, utrCtl.text.trim(), widget.host.myName));
      if (mounted) _mkSnack(context, 'Thanks! NavGati will confirm the token and tell you both.');
    }
  }

  Future<void> _markSold(MarketChat c) async {
    final ctl = TextEditingController(text: (c.offerStatus == 'accepted' && c.offerL > 0 ? c.offerL : c.priceL).toStringAsFixed(2));
    final cfg = widget.host.cfg;
    final v = await showDialog<double>(
        context: context,
        builder: (d) => AlertDialog(
              title: Text('Sold to ${c.buyerName}?'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: ctl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Final price (₹ lakh)', suffixText: 'L')),
                const SizedBox(height: 8),
                Text('NavGati success fee: ${cfg.successPctFor(widget.host.widget.tier)}% of the price, taken from the token.',
                    style: const TextStyle(fontSize: 12, color: _MK.slate)),
              ]),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                ElevatedButton(
                    onPressed: () {
                      final x = double.tryParse(ctl.text.trim());
                      if (x != null && x > 0) Navigator.pop(d, x);
                    },
                    child: const Text('Mark sold')),
              ],
            ));
    if (v == null) return;
    await _do(() async {
      final fee = (v * 100000 * cfg.successPctFor(widget.host.widget.tier) / 100).round();
      await MarketStore.ads.doc(c.adId).update({
        'status': 'sold', 'soldToUid': c.buyerUid, 'soldToName': c.buyerName, 'soldPriceL': v,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await MarketStore.request({
        'kind': 'sold', 'adId': c.adId, 'adTitle': c.adTitle, 'name': widget.host.myName,
        'soldToName': c.buyerName, 'soldToUid': c.buyerUid, 'soldPriceL': v, 'successFee': fee,
      });
      await MarketStore.send(c, 'Marked as sold to ${c.buyerName} for ${_mkPriceL(v)}. Thank you!', kind: 'system');
    });
    if (mounted) _mkSnack(context, 'Marked sold. NavGati will release the token after its fees.');
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: ref.snapshots(),
      builder: (context, cs) {
        if (!cs.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        if (!cs.data!.exists) {
          return Scaffold(appBar: AppBar(), body: const Center(child: Text('This chat no longer exists.')));
        }
        final c = MarketChat.fromDoc(cs.data!);
        final otherPhone = c.phones[c.iAmSeller ? 'buyer' : 'seller'] ?? '';
        return Scaffold(
          backgroundColor: _MK.bg,
          appBar: AppBar(
            backgroundColor: _MK.navy,
            foregroundColor: Colors.white,
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.otherName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Text(c.adTitle, style: const TextStyle(fontSize: 12, color: Color(0xFFBAE6FD))),
            ]),
            actions: [
              IconButton(
                tooltip: c.unlocked && otherPhone.isNotEmpty ? 'Call' : 'Calls unlock after the token',
                icon: Icon(c.unlocked && otherPhone.isNotEmpty ? Icons.call_rounded : Icons.phone_locked_rounded),
                onPressed: c.unlocked && otherPhone.isNotEmpty
                    ? () => launchUrl(Uri.parse('tel:$otherPhone'))
                    : () => _mkSnack(context,
                        'Numbers stay hidden until the buyer pays the NavGati token. Keep talking here — it\'s your record if anything goes wrong.'),
              ),
              IconButton(
                  tooltip: 'Open the ad',
                  icon: const Icon(Icons.local_shipping_outlined),
                  onPressed: () async {
                    final s = await MarketStore.ads.doc(c.adId).get();
                    if (!s.exists || !context.mounted) return;
                    Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => MarketAdScreen(ad: MarketAd.fromDoc(s), host: widget.host)));
                  }),
            ],
          ),
          body: Column(children: [
            _statusBar(c, otherPhone),
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: ref.collection('msgs').orderBy('at', descending: true).limit(80).snapshots(),
                builder: (context, ms) {
                  final docs = ms.data?.docs ?? const [];
                  if (docs.isEmpty) {
                    return const Center(
                        child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('Say hello and ask about the truck. Phone numbers are hidden until the token.',
                                textAlign: TextAlign.center, style: TextStyle(color: _MK.slate))));
                  }
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: docs.length,
                    itemBuilder: (_, i) => _bubble(docs[i].data()),
                  );
                },
              ),
            ),
            _composer(c),
          ]),
        );
      },
    );
  }

  Widget _statusBar(MarketChat c, String phone) {
    String text;
    Color bg = _MK.skyBg, fg = _MK.skyDark;
    switch (c.tokenStatus) {
      case 'pending':
        text = 'Token paid · NavGati is confirming it.';
        break;
      case 'held':
        text = 'Token confirmed · truck reserved. ${phone.isEmpty ? '' : 'Phone: $phone'}';
        bg = _MK.greenBg;
        fg = _MK.greenDark;
        break;
      case 'released':
        text = 'Deal closed. Thank you for using NavGati!';
        bg = _MK.greenBg;
        fg = _MK.greenDark;
        break;
      case 'refunded':
        text = 'The token was refunded.';
        break;
      case 'rejected':
        text = 'The token payment could not be confirmed. Check the UTR and try again.';
        bg = const Color(0xFFFEE2E2);
        fg = _MK.red;
        break;
      default:
        text = c.offerStatus == 'accepted'
            ? 'Offer of ${_mkPriceL(c.offerL)} accepted. ${c.iAmSeller ? 'Waiting for the buyer\'s token.' : 'Pay the token to reserve.'}'
            : c.offerStatus == 'sent'
                ? 'Offer on the table: ${_mkPriceL(c.offerL)}'
                : 'Asking ${_mkPriceL(c.priceL)} · numbers unlock after the token';
    }
    return Container(
        width: double.infinity,
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(text, style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w700)));
  }

  Widget _bubble(Map<String, dynamic> m) {
    final me = MarketStore.uid;
    final from = (m['from'] ?? '').toString();
    final kind = (m['kind'] ?? 'text').toString();
    final text = (m['text'] ?? '').toString();
    if (kind == 'system' || from == 'system') {
      return Center(
          child: Container(
              margin: const EdgeInsets.symmetric(vertical: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(10)),
              child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: _MK.amberDark))));
    }
    final mine = from == me;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
            color: kind == 'offer' ? const Color(0xFFFFFBEB) : (mine ? _MK.sky : Colors.white),
            border: kind == 'offer' ? Border.all(color: _MK.amber) : null,
            borderRadius: BorderRadius.circular(14)),
        child: Text(text,
            style: TextStyle(
                color: kind == 'offer' ? _MK.amberDark : (mine ? Colors.white : _MK.ink),
                fontWeight: kind == 'offer' ? FontWeight.w800 : FontWeight.w500)),
      ),
    );
  }

  Widget _composer(MarketChat c) {
    final canPayToken = !c.iAmSeller && ['', 'rejected', 'refunded'].contains(c.tokenStatus);
    final offerForMe = c.offerStatus == 'sent' && c.offerBy != MarketStore.uid;
    return SafeArea(
      top: false,
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              if (offerForMe) ...[
                ActionChip(
                    avatar: const Icon(Icons.check_rounded, size: 16),
                    label: Text('Accept ${_mkPriceL(c.offerL)}'),
                    onPressed: busy ? null : () => _do(() => MarketStore.send(c, 'Accepted ${_mkPriceL(c.offerL)}.', kind: 'accept'))),
                const SizedBox(width: 6),
                ActionChip(
                    label: const Text('Decline'),
                    onPressed: busy ? null : () => _do(() => MarketStore.send(c, 'Declined the offer.', kind: 'decline'))),
                const SizedBox(width: 6),
              ],
              ActionChip(
                  avatar: const Icon(Icons.local_offer_outlined, size: 16),
                  label: Text(c.iAmSeller ? 'Counter offer' : 'Make offer'),
                  onPressed: busy ? null : () => _counter(c)),
              const SizedBox(width: 6),
              if (canPayToken)
                ActionChip(
                    avatar: const Icon(Icons.lock_rounded, size: 16, color: Colors.white),
                    backgroundColor: _MK.green,
                    label: Text('Pay ${_mkMoney(widget.host.cfg.tokenAmount)} token',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    onPressed: busy ? null : () => _payToken(c)),
              if (c.iAmSeller && c.tokenStatus == 'held')
                ActionChip(
                    avatar: const Icon(Icons.sell_rounded, size: 16, color: Colors.white),
                    backgroundColor: _MK.green,
                    label: const Text('Mark sold to this buyer', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    onPressed: busy ? null : () => _markSold(c)),
            ]),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _text,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                    hintText: 'Message',
                    isDense: true,
                    filled: true,
                    fillColor: _MK.bg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none)),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: _MK.sky),
              onPressed: busy
                  ? null
                  : () {
                      final t = _text.text.trim();
                      if (t.isEmpty) return;
                      _text.clear();
                      _do(() => MarketStore.send(c, t));
                    },
              icon: const Icon(Icons.send_rounded, color: Colors.white),
            ),
          ]),
        ]),
      ),
    );
  }
}

// ── My ads + Sell ───────────────────────────────────────────────
class _MkMyAds extends StatefulWidget {
  final _FleetMarketState host;
  const _MkMyAds({required this.host});
  @override
  State<_MkMyAds> createState() => _MkMyAdsState();
}

class _MkMyAdsState extends State<_MkMyAds> {
  List<MarketAd> mine = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final l = await MarketStore.myAds();
      if (mounted) setState(() => mine = l);
    } catch (_) {
      if (mounted) _mkSnack(context, 'Could not load your ads.', bad: true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  int get liveCount => mine.where((a) => a.status == 'live' || a.status == 'reserved').length;
  int get limit => widget.host.cfg.adLimitFor(widget.host.widget.tier);

  Future<void> _sell([MarketAd? edit]) async {
    if (edit == null && liveCount >= limit) {
      _mkSnack(context, 'Your plan allows $limit live ad${limit == 1 ? '' : 's'}. Pause or sell one, or upgrade your plan.');
      return;
    }
    final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => MarketSellScreen(host: widget.host, edit: edit)));
    if (saved == true) load();
  }

  Future<void> _setStatus(MarketAd a, String status) async {
    try {
      await MarketStore.ads.doc(a.id).update({'status': status, 'updatedAt': FieldValue.serverTimestamp()});
      load();
    } catch (_) {
      if (mounted) _mkSnack(context, 'Could not update the ad.', bad: true);
    }
  }

  Future<void> _soldElsewhere(MarketAd a) async {
    final chats = (await MarketStore.myChats()).where((c) => c.adId == a.id && c.iAmSeller).toList();
    if (!mounted) return;
    final pick = await showModalBottomSheet<MarketChat?>(
        context: context,
        builder: (s) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Who bought it?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
              for (final c in chats)
                ListTile(
                    leading: const Icon(Icons.person_rounded),
                    title: Text(c.buyerName),
                    subtitle: Text(c.lastText, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => Navigator.pop(s, c)),
              ListTile(
                  leading: const Icon(Icons.storefront_outlined),
                  title: const Text('Someone outside NavGati'),
                  onTap: () => Navigator.pop(s, null)),
            ])));
    if (!mounted) return;
    if (pick != null) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => MarketChatScreen(chatId: pick.id, host: widget.host)));
      _mkSnack(context, 'Use "Mark sold to this buyer" once their token is confirmed.');
      return;
    }
    final ok = await _mkConfirm(context, 'Sold outside NavGati?',
        'The ad is closed. If the buyer chatted with you here first, the success fee in the seller terms still applies.', 'Close ad');
    if (!ok) return;
    try {
      await MarketStore.ads.doc(a.id).update({'status': 'sold', 'soldToName': 'Outside NavGati', 'updatedAt': FieldValue.serverTimestamp()});
      await MarketStore.request({'kind': 'sold', 'adId': a.id, 'adTitle': a.title, 'name': widget.host.myName,
        'soldToName': 'Outside NavGati', 'soldPriceL': a.priceL, 'successFee': 0});
      load();
    } catch (_) {
      if (mounted) _mkSnack(context, 'Could not update the ad.', bad: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tier = widget.host.widget.tier;
    return Scaffold(
      backgroundColor: _MK.bg,
      floatingActionButton: FloatingActionButton.extended(
          backgroundColor: _MK.sky,
          foregroundColor: Colors.white,
          onPressed: () => _sell(),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Sell a vehicle', style: TextStyle(fontWeight: FontWeight.w800))),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              _stat('${mine.length}', 'ads'),
              _stat('${mine.fold<int>(0, (s, a) => s + a.leads)}', 'leads'),
              _stat('${mine.where((a) => a.status == 'reserved').length}', 'reserved'),
              _stat('${mine.where((a) => a.status == 'sold').length}', 'sold'),
            ]),
          ),
          const SizedBox(height: 8),
          Text('$liveCount of $limit live ads used on your plan · success fee ${widget.host.cfg.successPctFor(tier)}% when sold',
              style: const TextStyle(fontSize: 12, color: _MK.muted)),
          if (loading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (!loading && mine.isEmpty)
            const Padding(
                padding: EdgeInsets.all(32),
                child: Text('You have no ads yet. Tap "Sell a vehicle" to list one from your fleet.',
                    textAlign: TextAlign.center, style: TextStyle(color: _MK.slate))),
          for (final a in mine) _card(a),
        ]),
      ),
    );
  }

  Widget _stat(String n, String l) => Expanded(
      child: Column(children: [
        Text(n, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        Text(l, style: const TextStyle(fontSize: 11, color: _MK.slate)),
      ]));

  Widget _card(MarketAd a) {
    final (String label, Color bg, Color fg) = a.review == 'down'
        ? ('Taken down', const Color(0xFFFEE2E2), _MK.red)
        : a.review == 'fix'
            ? ('Fix needed', const Color(0xFFFEF3C7), _MK.amberDark)
            : switch (a.status) {
                'reserved' => ('Reserved', _MK.greenBg, _MK.greenDark),
                'sold' => ('Sold', _MK.greenBg, _MK.greenDark),
                'paused' => ('Paused', _MK.bg, _MK.slate),
                _ => a.review == 'pending' ? ('Live · in review', const Color(0xFFFEF3C7), _MK.amberDark) : ('Live', _MK.skyBg, _MK.skyDark),
              };
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 84, child: _MkPhoto(a.photos.isNotEmpty ? a.photos.first.url : '', height: 64, radius: BorderRadius.circular(10))),
          const SizedBox(width: 10),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w800))),
              _mkTag(label, bg, fg),
            ]),
            Text(_mkPriceL(a.priceL), style: const TextStyle(fontWeight: FontWeight.w900, color: _MK.skyDark)),
            Text('${a.leads} leads · ${a.city}, ${_mkStateName(a.state)}', style: const TextStyle(fontSize: 12, color: _MK.muted)),
          ])),
        ]),
        if (a.reviewNote.isNotEmpty)
          Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(8)),
              child: Text('NavGati: ${a.reviewNote}', style: const TextStyle(fontSize: 12, color: _MK.amberDark))),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (a.status != 'sold' && a.review != 'down')
            OutlinedButton(onPressed: () => _sell(a), child: Text(a.review == 'fix' ? 'Fix & resubmit' : 'Edit / price')),
          if (a.status == 'live')
            OutlinedButton(onPressed: () => _setStatus(a, 'paused'), child: const Text('Pause')),
          if (a.status == 'paused')
            OutlinedButton(
                onPressed: liveCount >= limit
                    ? () => _mkSnack(context, 'Your plan allows $limit live ads.')
                    : () => _setStatus(a, 'live'),
                child: const Text('Resume')),
          if (a.status == 'live' || a.status == 'reserved' || a.status == 'paused')
            OutlinedButton(onPressed: () => _soldElsewhere(a), child: const Text('Mark sold')),
          OutlinedButton(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => MarketAdScreen(ad: a, host: widget.host))),
              child: const Text('View')),
          OutlinedButton(
              onPressed: () => ChallanCheck.show(context, adId: a.id, vehicleId: a.assetId),
              child: const Text('Challans')),
          if (a.status != 'reserved')
            TextButton(
                onPressed: () async {
                  if (await _mkConfirm(context, 'Delete this ad?', 'It disappears from Fleet Market.', 'Delete')) {
                    await _setStatus(a, 'removed');
                  }
                },
                child: const Text('Delete', style: TextStyle(color: _MK.red))),
        ]),
      ]),
    );
  }
}

class MarketSellScreen extends StatefulWidget {
  final _FleetMarketState host;
  final MarketAd? edit;
  const MarketSellScreen({super.key, required this.host, this.edit});
  @override
  State<MarketSellScreen> createState() => _MarketSellScreenState();
}

class _MarketSellScreenState extends State<MarketSellScreen> {
  final _form = GlobalKey<FormState>();
  final make = TextEditingController(), model = TextEditingController(), year = TextEditingController();
  final gvw = TextEditingController(), km = TextEditingController(), price = TextEditingController();
  final city = TextEditingController(), desc = TextEditingController();
  String body = 'container', state = '', permit = 'national', assetId = '', reg = '';
  List<MarketPhoto> kept = [];
  final List<XFile> added = [];
  bool saving = false;
  String progress = '';

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      make.text = e.make;
      model.text = e.model;
      year.text = '${e.year}';
      gvw.text = e.gvwT.toStringAsFixed(0);
      km.text = '${e.km}';
      price.text = e.priceL.toString();
      city.text = e.city;
      desc.text = e.description;
      body = e.body;
      state = e.state;
      permit = e.permit;
      assetId = e.assetId;
      reg = e.regMasked;
      kept = List.of(e.photos);
    } else {
      state = widget.host.myState;
      year.text = '${DateTime.now().year - 3}';
    }
  }

  @override
  void dispose() {
    for (final c in [make, model, year, gvw, km, price, city, desc]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fromFleet(Asset a) {
    final t = a.type.toLowerCase();
    setState(() {
      assetId = a.id;
      final n = a.number.replaceAll(' ', '').toUpperCase();
      reg = n.length > 6 ? '${n.substring(0, 4)}·· ··${n.substring(n.length - 4)}' : n;
      body = t.contains('tip') ? 'tipper' : t.contains('trail') ? 'trailer' : t.contains('tank') ? 'tanker'
          : t.contains('open') ? 'open' : t.contains('lcv') || t.contains('pick') ? 'lcv' : 'container';
      final p = double.tryParse(a.payload.replaceAll(RegExp(r'[^0-9.]'), ''));
      if (p != null && p > 0) gvw.text = p.toStringAsFixed(0);
      final st = a.number.length >= 2 ? a.number.substring(0, 2).toUpperCase() : '';
      if (_mkStates.any((s) => s[0] == st)) state = st;
    });
    _mkSnack(context, 'Filled from ${a.number}. Add make, model, price and photos.');
  }

  Future<void> _addPhoto(ImageSource src) async {
    final max = widget.host.cfg.maxPhotos;
    if (kept.length + added.length >= max) {
      _mkSnack(context, 'Up to $max photos.');
      return;
    }
    final f = await SlimUpload.pickDocPhoto(src);
    if (f != null && mounted) setState(() => added.add(f));
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (state.isEmpty) {
      _mkSnack(context, 'Pick the state where the truck is registered.', bad: true);
      return;
    }
    if (kept.isEmpty && added.isEmpty) {
      _mkSnack(context, 'Add at least one photo of the truck.', bad: true);
      return;
    }
    setState(() => saving = true);
    try {
      final ref = widget.edit == null ? MarketStore.ads.doc() : MarketStore.ads.doc(widget.edit!.id);
      final photos = List<MarketPhoto>.of(kept);
      for (var i = 0; i < added.length; i++) {
        setState(() => progress = 'Uploading photo ${i + 1} of ${added.length}…');
        final url = await MarketStore.uploadPhoto(ref.id, i, added[i]);
        photos.add(MarketPhoto(url, widget.host.myName));
      }
      final data = <String, dynamic>{
        'make': make.text.trim(), 'model': model.text.trim(), 'title': '${make.text.trim()} ${model.text.trim()}',
        'body': body, 'year': int.parse(year.text.trim()), 'gvwT': double.parse(gvw.text.trim()),
        'km': int.parse(km.text.trim()), 'priceL': double.parse(price.text.trim()), 'city': city.text.trim(),
        'state': state, 'permit': permit, 'description': desc.text.trim(), 'regMasked': reg, 'assetId': assetId,
        'photos': photos.map((p) => p.toMap()).toList(), 'photoMatch': 'own',
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (widget.edit == null) {
        await ref.set({
          ...data,
          'sellerUid': MarketStore.uid, 'sellerName': widget.host.myName,
          'sellerKind': widget.host.widget.tier >= 3 ? 'dealer' : 'owner',
          'status': 'live', 'review': 'pending', 'leads': 0, 'reports': 0,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        await ref.update({...data, if (widget.edit!.review == 'fix') 'review': 'pending'});
      }
      if (!mounted) return;
      _mkSnack(context, widget.edit == null
          ? 'Your ad is live. The NavGati team checks it within ${widget.host.cfg.reviewHours} hours.'
          : 'Ad updated.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _mkSnack(context, 'Could not save the ad. Check your internet and try again.', bad: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  InputDecoration _dec(String label, {String? suffix}) =>
      InputDecoration(labelText: label, suffixText: suffix, border: const OutlineInputBorder(), isDense: true);

  String? _req(String? v) => (v ?? '').trim().isEmpty ? 'Required' : null;
  String? _num(String? v, {double min = 0, double max = 1e9}) {
    final x = double.tryParse((v ?? '').trim());
    if (x == null) return 'Enter a number';
    if (x < min || x > max) return 'Between ${min.toStringAsFixed(0)} and ${max.toStringAsFixed(0)}';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final fleet = widget.host.widget.fleet;
    final total = kept.length + added.length;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
          backgroundColor: _MK.navy,
          foregroundColor: Colors.white,
          title: Text(widget.edit == null ? 'Sell a vehicle' : 'Edit ad')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (widget.edit == null && fleet.isNotEmpty) ...[
            const Text('Pick from My Fleet', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            SizedBox(
              height: 44,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final a in fleet)
                  Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(label: Text(a.number), selected: assetId == a.id, onSelected: (_) => _fromFleet(a))),
              ]),
            ),
            const SizedBox(height: 14),
          ],
          Row(children: [
            Expanded(child: TextFormField(controller: make, decoration: _dec('Make (e.g. Tata)'), validator: _req)),
            const SizedBox(width: 8),
            Expanded(child: TextFormField(controller: model, decoration: _dec('Model (e.g. Signa 4825)'), validator: _req)),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in _mkBodies.entries)
              ChoiceChip(label: Text(e.value), selected: body == e.key, onSelected: (_) => setState(() => body = e.key)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextFormField(
                    controller: year,
                    keyboardType: TextInputType.number,
                    decoration: _dec('Year'),
                    validator: (v) => _num(v, min: 1990, max: DateTime.now().year.toDouble()))),
            const SizedBox(width: 8),
            Expanded(
                child: TextFormField(
                    controller: gvw, keyboardType: TextInputType.number, decoration: _dec('GVW', suffix: 't'),
                    validator: (v) => _num(v, min: 1, max: 80))),
            const SizedBox(width: 8),
            Expanded(
                child: TextFormField(
                    controller: km, keyboardType: TextInputType.number, decoration: _dec('Km run'),
                    validator: (v) => _num(v, max: 5000000))),
          ]),
          const SizedBox(height: 10),
          TextFormField(
              controller: price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('Asking price', suffix: 'lakh ₹'),
              validator: (v) => _num(v, min: 0.5, max: 500)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextFormField(controller: city, decoration: _dec('City'), validator: _req)),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('mk-state-$state'),
                initialValue: state.isEmpty ? null : state,
                isExpanded: true,
                decoration: _dec('Registered in'),
                items: [for (final s in _mkStates) DropdownMenuItem(value: s[0] as String, child: Text(s[1] as String))],
                onChanged: (v) => setState(() => state = v ?? ''),
              ),
            ),
          ]),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('National permit'),
              value: permit == 'national',
              onChanged: (v) => setState(() => permit = v ? 'national' : 'state')),
          TextFormField(
              controller: desc, maxLines: 4, maxLength: 600,
              decoration: _dec('About the truck (service, tyres, loan, papers)')),
          const SizedBox(height: 6),
          Text('Photos ($total of ${widget.host.cfg.maxPhotos}) · shrunk before upload to save data',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in kept)
              _thumb(Image.network(p.url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
                  () => setState(() => kept.remove(p))),
            for (final f in added)
              _thumb(Image.file(File(f.path), fit: BoxFit.cover), () => setState(() => added.remove(f))),
            _addTile(Icons.photo_camera_rounded, 'Camera', () => _addPhoto(ImageSource.camera)),
            _addTile(Icons.photo_library_rounded, 'Gallery', () => _addPhoto(ImageSource.gallery)),
          ]),
          const SizedBox(height: 18),
          if (saving && progress.isNotEmpty)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(progress, textAlign: TextAlign.center)),
          _mkButton(saving ? 'Saving…' : (widget.edit == null ? 'Publish ad' : 'Save changes'), saving ? null : _save,
              icon: Icons.check_rounded),
          const SizedBox(height: 8),
          Text('Your ad goes live at once. The NavGati team reviews every ad within ${widget.host.cfg.reviewHours} hours. '
              'Your number stays hidden until a buyer pays the token.',
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: _MK.muted)),
        ]),
      ),
    );
  }

  Widget _thumb(Widget img, VoidCallback remove) => SizedBox(
        width: 88, height: 70,
        child: Stack(fit: StackFit.expand, children: [
          ClipRRect(borderRadius: BorderRadius.circular(10), child: img),
          Positioned(
              top: 2, right: 2,
              child: GestureDetector(
                  onTap: remove,
                  child: const CircleAvatar(
                      radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 14, color: Colors.white)))),
        ]),
      );

  Widget _addTile(IconData icon, String label, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 88, height: 70,
          decoration: BoxDecoration(border: Border.all(color: _MK.line), borderRadius: BorderRadius.circular(10)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: _MK.skyDark),
            Text(label, style: const TextStyle(fontSize: 11, color: _MK.skyDark)),
          ]),
        ),
      );
}

// ── Wanted ──────────────────────────────────────────────────────
class _MkWantedTab extends StatefulWidget {
  final _FleetMarketState host;
  const _MkWantedTab({required this.host});
  @override
  State<_MkWantedTab> createState() => _MkWantedTabState();
}

class _MkWantedTabState extends State<_MkWantedTab> {
  List<MarketWanted> list = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final l = await MarketStore.wanted(widget.host.cfg);
      if (mounted) setState(() => list = l);
    } catch (_) {
      if (mounted) _mkSnack(context, 'Could not load Wanted posts.', bad: true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _post() async {
    final need = TextEditingController(), budget = TextEditingController(), area = TextEditingController();
    final notes = TextEditingController(), by = TextEditingController(text: 'Within 30 days');
    String body = 'container', st = widget.host.myState;
    final ok = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (s) => StatefulBuilder(
              builder: (s, set) => Padding(
                padding: EdgeInsets.only(bottom: MediaQuery.of(s).viewInsets.bottom),
                child: SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const Text('Post a Wanted request', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      const Text('Sellers with a matching truck answer you in Chats.', style: TextStyle(color: _MK.slate)),
                      const SizedBox(height: 12),
                      TextField(controller: need, decoration: const InputDecoration(labelText: 'What do you need? (e.g. 32 ft container)', border: OutlineInputBorder())),
                      const SizedBox(height: 10),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final e in _mkBodies.entries)
                          ChoiceChip(label: Text(e.value), selected: body == e.key, onSelected: (_) => set(() => body = e.key)),
                      ]),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(
                            child: TextField(
                                controller: budget,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(labelText: 'Max budget', suffixText: 'L', border: OutlineInputBorder()))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: by, decoration: const InputDecoration(labelText: 'Need by', border: OutlineInputBorder()))),
                      ]),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(child: TextField(controller: area, decoration: const InputDecoration(labelText: 'City / area', border: OutlineInputBorder()))),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: st.isEmpty ? null : st,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'State', border: OutlineInputBorder()),
                            items: [for (final x in _mkStates) DropdownMenuItem(value: x[0] as String, child: Text(x[1] as String))],
                            onChanged: (v) => set(() => st = v ?? ''),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes for sellers', border: OutlineInputBorder())),
                      const SizedBox(height: 14),
                      _mkButton('Post Wanted request', () {
                        if (need.text.trim().isEmpty || st.isEmpty) {
                          ScaffoldMessenger.of(s).showSnackBar(const SnackBar(content: Text('Write what you need and pick a state.')));
                          return;
                        }
                        Navigator.pop(s, true);
                      }, icon: Icons.campaign_rounded),
                    ]),
                  ),
                ),
              ),
            ));
    if (ok != true) return;
    try {
      await FirebaseFirestore.instance.collection('marketWanted').add({
        'uid': MarketStore.uid, 'name': widget.host.myName, 'need': need.text.trim(), 'body': body,
        'budgetL': double.tryParse(budget.text.trim()) ?? 0, 'state': st, 'area': area.text.trim(),
        'needBy': by.text.trim(), 'notes': notes.text.trim(), 'alerts': true, 'status': 'open',
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (mounted) _mkSnack(context, 'Posted. Sellers with a matching truck can now answer you.');
      load();
    } catch (_) {
      if (mounted) _mkSnack(context, 'Could not post. Try again.', bad: true);
    }
  }

  Future<void> _offerMine(MarketWanted w) async {
    if (w.uid == MarketStore.uid) return;
    final mine = (await MarketStore.myAds()).where((a) => a.open).toList();
    if (!mounted) return;
    if (mine.isEmpty) {
      _mkSnack(context, 'List a truck first (My ads › Sell a vehicle), then offer it here.');
      return;
    }
    final ad = await showModalBottomSheet<MarketAd>(
        context: context,
        builder: (s) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Offer which truck?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
              for (final a in mine)
                ListTile(title: Text(a.title), subtitle: Text(_mkPriceL(a.priceL)), onTap: () => Navigator.pop(s, a)),
            ])));
    if (ad == null) return;
    if (w.demo || w.uid == _MK.demoUid) {
      if (mounted) _mkSnack(context, 'Sample request: in a real one, ${w.name} gets a chat with your ${ad.title}.');
      return;
    }
    try {
      final id = '${ad.id}_${w.uid}';
      final ref = MarketStore.chats.doc(id);
      if (!(await ref.get()).exists) {
        await ref.set({
          'adId': ad.id, 'adTitle': ad.title, 'adPhoto': ad.photos.isNotEmpty ? ad.photos.first.url : '',
          'priceL': ad.priceL, 'sellerUid': MarketStore.uid, 'sellerName': widget.host.myName,
          'buyerUid': w.uid, 'buyerName': w.name, 'parts': [MarketStore.uid, w.uid], 'demo': false,
          'lastText': 'Seller answered your Wanted post', 'lastBy': MarketStore.uid,
          'lastAt': FieldValue.serverTimestamp(), 'offerL': 0, 'offerBy': '', 'offerStatus': '', 'tokenStatus': '',
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      final c = MarketChat.fromDoc(await ref.get());
      await MarketStore.send(c, 'Hi! You wanted "${w.need}". I have a ${ad.title} for ${_mkPriceL(ad.priceL)} in ${ad.city}.');
      if (!mounted) return;
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => MarketChatScreen(chatId: id, host: widget.host)));
    } catch (_) {
      if (mounted) _mkSnack(context, 'Could not start the chat.', bad: true);
    }
  }

  Future<void> _close(MarketWanted w) async {
    try {
      await FirebaseFirestore.instance.collection('marketWanted').doc(w.id).update({'status': 'closed'});
      load();
    } catch (_) {
      if (mounted) _mkSnack(context, 'Could not close it.', bad: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _MK.bg,
      floatingActionButton: FloatingActionButton.extended(
          backgroundColor: _MK.sky,
          foregroundColor: Colors.white,
          onPressed: _post,
          icon: const Icon(Icons.campaign_rounded),
          label: const Text('Post Wanted', style: TextStyle(fontWeight: FontWeight.w800))),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
          const Text('What buyers are looking for', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          const Text('Have a matching truck? Offer it and a chat starts.', style: TextStyle(color: _MK.slate, fontSize: 12.5)),
          if (loading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (!loading && list.isEmpty)
            const Padding(
                padding: EdgeInsets.all(32),
                child: Text('No Wanted posts yet.', textAlign: TextAlign.center, style: TextStyle(color: _MK.slate))),
          for (final w in list)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(w.need, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5))),
                  if (w.demo) _mkTag('SAMPLE', _MK.bg, _MK.slate),
                ]),
                const SizedBox(height: 2),
                Text('${w.name} · ${w.area.isEmpty ? '' : '${w.area}, '}${_mkStateName(w.state)} · ${w.needBy}',
                    style: const TextStyle(fontSize: 12, color: _MK.muted)),
                if (w.budgetL > 0)
                  Text('Budget up to ${_mkPriceL(w.budgetL)}',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: _MK.skyDark)),
                if (w.notes.isNotEmpty) Text(w.notes, style: const TextStyle(fontSize: 12.5, color: _MK.slate)),
                const SizedBox(height: 8),
                if (w.uid == MarketStore.uid)
                  OutlinedButton(onPressed: () => _close(w), child: const Text('Close my request'))
                else
                  ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: _MK.sky, foregroundColor: Colors.white),
                      onPressed: () => _offerMine(w),
                      icon: const Icon(Icons.local_shipping_rounded, size: 18),
                      label: const Text('Offer my vehicle')),
              ]),
            ),
        ]),
      ),
    );
  }
}

// ── First-time intro (animated) ─────────────────────────────────
class _MarketIntro extends StatefulWidget {
  final VoidCallback onDone;
  const _MarketIntro({required this.onDone});
  @override
  State<_MarketIntro> createState() => _MarketIntroState();
}

class _MarketIntroState extends State<_MarketIntro> with SingleTickerProviderStateMixin {
  final _pages = PageController();
  int i = 0;
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();

  static const _slides = [
    ['Buy and sell used trucks across India',
      'Tippers, containers, trailers and tankers from fleet owners and dealers. The NavGati team checks every ad.'],
    ['Book safely with a refundable token',
      'Chat inside the app. Pay the token by UPI to hold the truck. Full refund if the deal does not happen.'],
    ['Buying from another state? We handle it',
      'See the extra tax and RTO cost before you buy. NavGati can do the NOC, new RC, tax and plates for you.'],
  ];

  @override
  void dispose() {
    _loop.dispose();
    _pages.dispose();
    super.dispose();
  }

  Widget _art(int k) => AnimatedBuilder(
        animation: _loop,
        builder: (_, __) {
          final t = _loop.value;
          final bob = math.sin(t * 2 * math.pi) * 6;
          if (k == 0) {
            return Stack(children: [
              Positioned(left: 0, right: 0, bottom: 40, child: Container(height: 56, color: const Color(0xFF1E3A5F))),
              Positioned(
                  left: -140 + t * 520, bottom: 62,
                  child: const Icon(Icons.local_shipping_rounded, size: 96, color: _MK.sky)),
              Positioned(
                  left: 36, top: 40 + bob,
                  child: const CircleAvatar(radius: 30, backgroundColor: _MK.green,
                      child: Text('₹', style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)))),
              Positioned(
                  right: 30, top: 50 - bob,
                  child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                      child: const Text('SOLD', style: TextStyle(color: _MK.navy, fontWeight: FontWeight.w900)))),
            ]);
          }
          if (k == 1) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Transform.translate(
                    offset: Offset(0, bob),
                    child: Transform.scale(
                        scale: 1 + 0.05 * math.sin(t * 2 * math.pi),
                        child: const Icon(Icons.verified_user_rounded, size: 140, color: _MK.sky))),
                const SizedBox(height: 16),
                Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    decoration: BoxDecoration(color: _MK.green, borderRadius: BorderRadius.circular(22)),
                    child: const Text('Refundable token', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900))),
              ]),
            );
          }
          return Center(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Transform.translate(offset: Offset(0, bob), child: _rc('KA')),
              SizedBox(
                  width: 70,
                  child: Stack(alignment: Alignment.center, children: [
                    Container(height: 4, color: const Color(0x33FDE68A)),
                    Align(
                        alignment: Alignment(-1 + t * 2, 0),
                        child: const Icon(Icons.arrow_forward_rounded, color: Color(0xFFFDE68A))),
                  ])),
              Transform.translate(offset: Offset(0, -bob), child: _rc('MH')),
            ]),
          );
        },
      );

  Widget _rc(String s) => Container(
        width: 96, height: 124,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(width: 60, height: 7, color: const Color(0xFFCBD5E1)),
          const SizedBox(height: 8),
          Container(width: 44, height: 7, color: const Color(0xFFCBD5E1)),
          const SizedBox(height: 16),
          Text(s, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: _MK.navy)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _MK.navy,
      body: SafeArea(
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Padding(
                padding: EdgeInsets.all(16),
                child: Text('NAVGATI FLEET MARKET',
                    style: TextStyle(color: Color(0xFF7DD3FC), fontWeight: FontWeight.w800, letterSpacing: 1.2, fontSize: 12.5))),
            TextButton(onPressed: widget.onDone, child: const Text('Skip', style: TextStyle(color: Color(0xFFBAE6FD)))),
          ]),
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: _slides.length,
              onPageChanged: (k) => setState(() => i = k),
              itemBuilder: (_, k) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                      child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(color: _MK.navy2, borderRadius: BorderRadius.circular(28)),
                          clipBehavior: Clip.antiAlias,
                          child: _art(k))),
                  const SizedBox(height: 22),
                  Text(_slides[k][0], style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900, height: 1.15)),
                  const SizedBox(height: 10),
                  Text(_slides[k][1], style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 15, height: 1.45)),
                ]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 22),
            child: Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var k = 0; k < _slides.length; k++)
                  AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: k == i ? 28 : 8, height: 8,
                      decoration: BoxDecoration(color: k == i ? _MK.sky : const Color(0xFF335577), borderRadius: BorderRadius.circular(4))),
              ]),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: _mkButton(i < _slides.length - 1 ? 'Next' : 'Start exploring', () {
                  if (i < _slides.length - 1) {
                    _pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
                  } else {
                    widget.onDone();
                  }
                }),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ── How it works (animated flowchart) ───────────────────────────
class MarketHowItWorks extends StatefulWidget {
  final MarketConfig cfg;
  final VoidCallback onBrowse, onSell;
  const MarketHowItWorks({super.key, required this.cfg, required this.onBrowse, required this.onSell});
  @override
  State<MarketHowItWorks> createState() => _MarketHowItWorksState();
}

class _MarketHowItWorksState extends State<MarketHowItWorks> with TickerProviderStateMixin {
  bool buy = true;
  late AnimationController _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..forward();
  late final AnimationController _flow = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void dispose() {
    _in.dispose();
    _flow.dispose();
    super.dispose();
  }

  void _switch(bool b) {
    if (b == buy) return;
    _in.dispose();
    setState(() {
      buy = b;
      _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..forward();
    });
  }

  List<(IconData, String, String, String, int)> get _steps {
    final c = widget.cfg;
    return buy
        ? [
            (Icons.search_rounded, 'Find a truck', 'Filter by type and budget. Trucks in your state show first.', 'Free', 0),
            (Icons.visibility_rounded, 'Check the listing', 'Photos, RC and permit status, km from the GPS tracker where available.', 'Free', 0),
            (Icons.map_rounded, 'See interstate cost', 'If the truck is in another state, the app shows the extra tax and RTO charges up front.', 'Estimate', 1),
            (Icons.chat_rounded, 'Chat and make an offer', 'Numbers stay hidden. Talk, share documents and send offers inside the app.', 'Free', 0),
            (Icons.lock_rounded, 'Pay the token', '${_mkMoney(c.tokenAmount)} by UPI holds the truck for ${c.holdHours} hrs and unlocks the seller\'s number.', 'Refundable', 2),
            (Icons.verified_rounded, 'Inspect (optional)', 'Book a NavGati Assured check: km, RC, chassis and tyres verified on site.', _mkMoney(c.inspectionFee), 1),
            (Icons.description_rounded, 'Pay seller, transfer RC', 'Pay the seller directly. NavGati can do the RC transfer, NOC and tax for you.', 'Optional service', 1),
            (Icons.local_shipping_rounded, 'Truck joins My Fleet', 'Add it to your NavGati fleet with GPS, trips and reports.', 'Done', 2),
          ]
        : [
            (Icons.local_shipping_rounded, 'Pick from My Fleet', 'Details fill in from your fleet record.', 'Free', 0),
            (Icons.photo_camera_rounded, 'Add photos and price', 'Photos are shrunk before upload to save data.', 'Plan quota', 1),
            (Icons.notifications_active_rounded, 'Goes live at once', 'Buyers can see it now. The team reviews it within ${c.reviewHours} hrs.', 'Live', 2),
            (Icons.chat_rounded, 'Answer leads', 'Reply to chats and offers. Your number stays hidden until a buyer pays a token.', 'Free', 0),
            (Icons.lock_rounded, 'Buyer pays token', 'Truck shows as Reserved. NavGati holds the token.', 'Held', 1),
            (Icons.sell_rounded, 'Mark sold', 'Pick the buyer from your chats. The token comes to you minus the success fee.', 'Success fee', 1),
            (Icons.star_rounded, 'Rate and move on', 'Good deals rank your next ad higher.', 'Done', 2),
          ];
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    const tones = [(Color(0xFFF1F5F9), Color(0xFF475569)), (Color(0xFFFEF3C7), _MK.amberDark), (_MK.greenBg, Color(0xFF166534))];
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(backgroundColor: _MK.navy, foregroundColor: Colors.white, title: const Text('How it works')),
      body: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        Container(
          color: _MK.navy,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('I want to buy'), icon: Icon(Icons.shopping_cart_outlined)),
                ButtonSegment(value: false, label: Text('I want to sell'), icon: Icon(Icons.sell_outlined)),
              ],
              selected: {buy},
              onSelectionChanged: (s) => _switch(s.first),
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : _MK.navy2),
                foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? _MK.navy : const Color(0xFFBAE6FD)),
              ),
            ),
            const SizedBox(height: 10),
            Text(
                buy
                    ? '${steps.length} steps from search to your fleet. Your money is protected until you decide.'
                    : '${steps.length} steps from your fleet to a sale. You pay a success fee only when it sells.',
                style: const TextStyle(color: Color(0xFFBAE6FD), fontSize: 13)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: Column(children: [
            for (var k = 0; k < steps.length; k++) ...[
              AnimatedBuilder(
                animation: _in,
                builder: (_, child) {
                  final start = k / (steps.length + 2);
                  final v = Curves.easeOut.transform(((_in.value - start) / 0.3).clamp(0.0, 1.0));
                  return Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: child));
                },
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: steps[k].$5 == 2 ? const Color(0xFFA7F3D0) : _MK.line),
                      borderRadius: BorderRadius.circular(16)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                        width: 48, height: 48,
                        decoration: BoxDecoration(color: k == 0 ? _MK.sky : _MK.skyBg, borderRadius: BorderRadius.circular(14)),
                        child: Icon(steps[k].$1, color: k == 0 ? Colors.white : _MK.skyDark)),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(child: Text('${k + 1}. ${steps[k].$2}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
                        _mkTag(steps[k].$4, tones[steps[k].$5].$1, tones[steps[k].$5].$2),
                      ]),
                      const SizedBox(height: 3),
                      Text(steps[k].$3, style: const TextStyle(fontSize: 13, color: _MK.slate, height: 1.4)),
                    ])),
                  ]),
                ),
              ),
              if (k < steps.length - 1)
                AnimatedBuilder(
                  animation: _flow,
                  builder: (_, __) => SizedBox(
                      height: 26,
                      child: CustomPaint(size: const Size(3, 26), painter: _MkFlowPainter(_flow.value))),
                ),
            ],
          ]),
        ),
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: _MK.navy, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Why stay inside NavGati', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            for (final w in const [
              'Token is refunded in full if the truck does not match the ad',
              'Only deals done in the app get NavGati Assured protection and ratings',
              'RC transfer, NOC and interstate tax handled for you',
              'Loan and insurance help through NavGati partners',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.check_circle_rounded, color: _MK.green, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(w, style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 13))),
                ]),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(
                child: _mkButton('Browse trucks', () {
              widget.onBrowse();
              Navigator.pop(context);
            }, icon: Icons.search_rounded)),
            const SizedBox(width: 8),
            Expanded(
                child: _mkButton('Sell a vehicle', () {
              widget.onSell();
              Navigator.pop(context);
            }, primary: false, icon: Icons.sell_outlined)),
          ]),
        ),
      ]),
    );
  }
}

class _MkFlowPainter extends CustomPainter {
  final double t;
  _MkFlowPainter(this.t);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = _MK.sky
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    const dash = 6.0, gap = 6.0;
    var y = -((dash + gap) * (1 - t));
    final x = size.width / 2;
    while (y < size.height) {
      final a = y.clamp(0.0, size.height), b = (y + dash).clamp(0.0, size.height);
      if (b > a) canvas.drawLine(Offset(x, a), Offset(x, b), p);
      y += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_MkFlowPainter old) => old.t != t;
}
