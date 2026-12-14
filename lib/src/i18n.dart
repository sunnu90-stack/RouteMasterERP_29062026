// ============================================================
// i18n.dart — part of liquid_logistics main library
// App languages with Bhashini.
//
// • Every `Text('…')` in this app goes through the Text class below
//   (it replaces Flutter's Text inside this library), so fixed on-screen
//   English is shown in the chosen language when a translation exists.
//   Names, numbers and anything typed by users are not in the list, so
//   they stay as they are.
// • Translations are made with Bhashini and reviewed in RouteMaster
//   Admin › App languages (Firestore i18n/{lang}). The app downloads a
//   language once and again only when its version changes; it is kept on
//   the phone, so it works offline.
// • AppI18n.live() translates other text (AI answers) through the
//   "bhashini" Cloud Function.
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

class AppI18n {
  AppI18n._();
  static final ValueNotifier<int> revision = ValueNotifier(0);
  static Map<String, String> _dict = const {};
  static String _lang = 'en';
  static bool _listening = false;

  static String get lang => _lang;

  /// Call once at start-up, after the saved language is set.
  static Future<void> init() async {
    await _loadLocal(appLocale.value.languageCode);
    if (!_listening) {
      _listening = true;
      appLocale.addListener(() {
        final l = appLocale.value.languageCode;
        if (l != _lang) _loadLocal(l).then((_) => refresh());
      });
    }
    refresh();
  }

  static Future<void> _loadLocal(String lang) async {
    _lang = lang;
    _dict = const {};
    if (lang != 'en') {
      try {
        final p = await SharedPreferences.getInstance();
        final raw = p.getString('i18n_$lang');
        if (raw != null) {
          final j = jsonDecode(raw) as Map<String, dynamic>;
          _dict = Map<String, String>.from(j['map'] as Map);
        }
      } catch (_) {}
    }
    revision.value++;
  }

  /// Downloads the language from the server if its version changed.
  static Future<void> refresh() async {
    final lang = _lang;
    if (lang == 'en') return;
    try {
      final db = FirebaseFirestore.instance;
      final meta = await db.collection('i18n').doc(lang).get();
      final version = (meta.data()?['version'] as num?)?.toInt() ?? 0;
      if (version == 0) return;
      final p = await SharedPreferences.getInstance();
      if (p.getInt('i18n_${lang}_v') == version && _dict.isNotEmpty) return;
      final parts = await db.collection('i18n').doc(lang).collection('parts').get();
      final map = <String, String>{};
      for (final d in parts.docs) {
        final en = List<String>.from((d.data()['en'] as List?) ?? const []);
        final tr = List<String>.from((d.data()['tr'] as List?) ?? const []);
        for (var i = 0; i < en.length && i < tr.length; i++) {
          if (tr[i].isNotEmpty) map[en[i]] = tr[i];
        }
      }
      await p.setString('i18n_$lang', jsonEncode({'map': map}));
      await p.setInt('i18n_${lang}_v', version);
      if (_lang == lang) {
        _dict = map;
        revision.value++;
      }
    } catch (e) {
      debugPrint('i18n refresh: $e');
    }
  }

  /// Fixed app text in the chosen language (or unchanged).
  static String tr(String s) {
    if (_lang == 'en' || _dict.isEmpty) return s;
    return _dict[s] ?? s;
  }

  /// Live Bhashini translation of free text (e.g. an AI answer) from
  /// English into the app language. Returns the text unchanged when the
  /// language is English, the text is already in another script, or
  /// Bhashini isn't connected.
  static Future<String> live(String text) async {
    final lang = _lang;
    if (lang == 'en' || text.trim().isEmpty) return text;
    final latin = RegExp(r'[A-Za-z]').allMatches(text).length;
    final letters = RegExp(r'\p{L}', unicode: true).allMatches(text).length;
    if (letters == 0 || latin / letters < 0.6) return text; // already translated
    final lines = text.split('\n');
    final idx = <int>[];
    for (var i = 0; i < lines.length; i++) {
      if (RegExp(r'[A-Za-z]{2,}').hasMatch(lines[i])) idx.add(i);
    }
    try {
      for (var s = 0; s < idx.length; s += 25) {
        final chunk = idx.sublist(s, math.min(s + 25, idx.length));
        final r = await VerifyService._call('bhashini', {
          'task': 'translate',
          'target': lang,
          'texts': [for (final i in chunk) lines[i]],
        });
        if (r['available'] != true) return text;
        final out = List<String>.from(r['texts'] as List);
        for (var k = 0; k < chunk.length && k < out.length; k++) {
          lines[chunk[k]] = out[k];
        }
      }
      return lines.join('\n');
    } catch (e) {
      debugPrint('Bhashini live: $e');
      return text;
    }
  }
}

/// Rebuilds the app's text when a language finishes downloading.
class AppI18nScope extends InheritedNotifier<ValueNotifier<int>> {
  AppI18nScope({super.key, required super.child}) : super(notifier: AppI18n.revision);
}

/// Replaces Flutter's Text inside this app: same constructor and options,
/// but fixed English text is shown in the app language.
class Text extends StatelessWidget {
  const Text(
    String this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : textSpan = null;

  const Text.rich(
    InlineSpan this.textSpan, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : data = null;

  final String? data;
  final InlineSpan? textSpan;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final TextWidthBasis? textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final Color? selectionColor;

  @override
  Widget build(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<AppI18nScope>();
    if (textSpan != null) {
      return fw.Text.rich(textSpan!,
          style: style, strutStyle: strutStyle, textAlign: textAlign, textDirection: textDirection,
          locale: locale, softWrap: softWrap, overflow: overflow, textScaler: textScaler, maxLines: maxLines,
          semanticsLabel: semanticsLabel, textWidthBasis: textWidthBasis,
          textHeightBehavior: textHeightBehavior, selectionColor: selectionColor);
    }
    return fw.Text(AppI18n.tr(data!),
        style: style, strutStyle: strutStyle, textAlign: textAlign, textDirection: textDirection,
        locale: locale, softWrap: softWrap, overflow: overflow, textScaler: textScaler, maxLines: maxLines,
        semanticsLabel: semanticsLabel, textWidthBasis: textWidthBasis,
        textHeightBehavior: textHeightBehavior, selectionColor: selectionColor);
  }
}
