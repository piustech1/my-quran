import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ayah.dart';

class QuranApiService {
  static const String _primaryBaseUrl =
      'https://cdn.jsdelivr.net/gh/fawazahmed0/quran-api@1';
  static const String _fallbackBaseUrl =
      'https://raw.githubusercontent.com/fawazahmed0/quran-api/1';

  static const String defaultArabicEdition = 'ara-quranuthmanienc';
  static const String defaultEnglishEdition = 'eng-abdelhaleem';
  static const String defaultTransliterationEdition = 'ara-quran-la';

  /// Fetches all Ayahs (Arabic, English translation, and authentic Latin transliteration)
  /// for a given chapter (Surah).
  /// Checks local cache first; if missing or missing transliteration, fetches from API and caches locally.
  Future<List<Ayah>> getChapterAyahs(int chapterNumber) async {
    final prefs = await SharedPreferences.getInstance();
    final cacheKeyV2 = 'cache_chapter_${chapterNumber}_v2';
    final cacheKeyV1 = 'cache_chapter_${chapterNumber}_v1';

    // 1. Try reading v2 cache (contains Arabic + English + Latin Transliteration)
    final cachedV2 = prefs.getString(cacheKeyV2);
    if (cachedV2 != null) {
      try {
        final List<dynamic> list = jsonDecode(cachedV2);
        final parsed = list
            .map((e) => Ayah.fromMap(e as Map<String, dynamic>))
            .toList();
        if (parsed.isNotEmpty &&
            parsed.any((a) => (a.transliteration ?? '').isNotEmpty)) {
          return parsed;
        }
      } catch (_) {
        // Corrupted cache, will refetch
      }
    }

    // 2. Fetch Arabic text, English translation, and Latin transliteration concurrently
    try {
      final responses = await Future.wait([
        _fetchEndpoint('/editions/$defaultArabicEdition/$chapterNumber.json'),
        _fetchEndpoint('/editions/$defaultEnglishEdition/$chapterNumber.json'),
        _fetchEndpointOptional(
            '/editions/$defaultTransliterationEdition/$chapterNumber.json'),
      ]);

      final arabicJson = responses[0]!;
      final englishJson = responses[1]!;
      final translitJson = responses[2];

      final List<dynamic> arabicVerses =
          arabicJson['chapter'] as List<dynamic>? ?? [];
      final List<dynamic> englishVerses =
          englishJson['chapter'] as List<dynamic>? ?? [];
      final List<dynamic> translitVerses =
          translitJson?['chapter'] as List<dynamic>? ?? [];

      final ayahs = mergeChapterEditions(
        chapterNumber: chapterNumber,
        arabicVerses: arabicVerses,
        englishVerses: englishVerses,
        transliterationVerses: translitVerses,
      );

      // Save to v2 cache only when transliteration is populated, or fallback cache
      if (ayahs.isNotEmpty) {
        final cacheData = ayahs.map((a) => a.toMap()).toList();
        final encoded = jsonEncode(cacheData);
        if (ayahs.any((a) => (a.transliteration ?? '').isNotEmpty)) {
          await prefs.setString(cacheKeyV2, encoded);
        } else {
          await prefs.setString(cacheKeyV1, encoded);
        }
      }

      return ayahs;
    } catch (e) {
      // Offline fallback: return legacy v1 cache if present so users can still read offline
      final cachedV1 = prefs.getString(cacheKeyV1);
      if (cachedV1 != null) {
        try {
          final List<dynamic> list = jsonDecode(cachedV1);
          return list
              .map((e) => Ayah.fromMap(e as Map<String, dynamic>))
              .toList();
        } catch (_) {}
      }

      // If network fails and it's Surah 1 (Al-Fatiha), provide built-in fallback
      if (chapterNumber == 1) {
        return _getFallbackAlFatiha();
      }
      rethrow;
    }
  }

  /// Merges Arabic, Translation, and Transliteration verse lists strictly by `verse` number
  /// so verse mapping stays exact across all 114 Surahs.
  static List<Ayah> mergeChapterEditions({
    required int chapterNumber,
    required List<dynamic> arabicVerses,
    required List<dynamic> englishVerses,
    required List<dynamic> transliterationVerses,
  }) {
    final englishByVerse = <int, Map<String, dynamic>>{};
    for (final item in englishVerses) {
      if (item is Map<String, dynamic>) {
        final v = (item['verse'] as num?)?.toInt();
        if (v != null) englishByVerse[v] = item;
      }
    }

    final translitByVerse = <int, Map<String, dynamic>>{};
    for (final item in transliterationVerses) {
      if (item is Map<String, dynamic>) {
        final v = (item['verse'] as num?)?.toInt();
        if (v != null) translitByVerse[v] = item;
      }
    }

    final List<Ayah> ayahs = [];
    for (int i = 0; i < arabicVerses.length; i++) {
      final a = arabicVerses[i] as Map<String, dynamic>;
      final verseNum = (a['verse'] as num?)?.toInt() ?? (i + 1);
      final e = englishByVerse[verseNum] ??
          (i < englishVerses.length
              ? englishVerses[i] as Map<String, dynamic>
              : null);
      final t = translitByVerse[verseNum] ??
          (i < transliterationVerses.length
              ? transliterationVerses[i] as Map<String, dynamic>
              : null);

      ayahs.add(Ayah.fromJson(
        arabicJson: a,
        translationJson: e,
        transliterationJson: t,
      ));
    }

    return ayahs;
  }

  /// Helper to fetch from primary CDN with fallback to GitHub Raw
  Future<Map<String, dynamic>> _fetchEndpoint(String endpoint) async {
    try {
      final response = await http
          .get(Uri.parse('$_primaryBaseUrl$endpoint'))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {
      // Fallback to secondary source
    }

    final fallbackResponse = await http
        .get(Uri.parse('$_fallbackBaseUrl$endpoint'))
        .timeout(const Duration(seconds: 10));
    if (fallbackResponse.statusCode == 200) {
      return jsonDecode(fallbackResponse.body) as Map<String, dynamic>;
    }

    throw Exception('Failed to load Quran data for $endpoint');
  }

  /// Optional endpoint fetch (returns null if network/source fails so Arabic/English still load)
  Future<Map<String, dynamic>?> _fetchEndpointOptional(String endpoint) async {
    try {
      return await _fetchEndpoint(endpoint);
    } catch (_) {
      return null;
    }
  }

  /// Built-in fallback for Al-Fatiha in case the app is opened without internet
  List<Ayah> _getFallbackAlFatiha() {
    return [
      Ayah(
        chapter: 1,
        verse: 1,
        arabicText: "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَـٰنِ ٱلرَّحِیمِ",
        translation:
            "In the name of God, the Lord of Mercy, the Giver of Mercy",
        transliteration: "Bismi Allahi alrrahmani alrraheemi",
      ),
      Ayah(
        chapter: 1,
        verse: 2,
        arabicText: "ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَـٰلَمِینَ",
        translation: "Praise belongs to God, Lord of the Worlds",
        transliteration: "Alhamdu lillahi rabbi alAAalameena",
      ),
      Ayah(
        chapter: 1,
        verse: 3,
        arabicText: "ٱلرَّحۡمَـٰنِ ٱلرَّحِیمِ",
        translation: "The Lord of Mercy, the Giver of Mercy",
        transliteration: "Alrrahmani alrraheemi",
      ),
      Ayah(
        chapter: 1,
        verse: 4,
        arabicText: "مَـٰلِكِ یَوۡمِ ٱلدِّینِ",
        translation: "Master of the Day of Judgement",
        transliteration: "Maliki yawmi alddeeni",
      ),
      Ayah(
        chapter: 1,
        verse: 5,
        arabicText: "إِیَّاكَ نَعۡبُدُ وَإِیَّاكَ نَسۡتَعِینُ",
        translation: "It is You we worship; it is You we ask for help",
        transliteration: "Iyyaka naAAbudu waiyyaka nastaAAeenu",
      ),
      Ayah(
        chapter: 1,
        verse: 6,
        arabicText: "ٱهۡدِنَا ٱلصِّرَٰطَ ٱلۡمُسۡتَقِیمَ",
        translation: "Guide us to the straight path",
        transliteration: "Ihdina alssirata almustaqeema",
      ),
      Ayah(
        chapter: 1,
        verse: 7,
        arabicText:
            "صِرَٰطَ ٱلَّذِینَ أَنۡعَمۡتَ عَلَیۡهِمۡ غَیۡرِ ٱلۡمَغۡضُوبِ عَلَیۡهِمۡ وَلَا ٱلضَّآلِّینَ",
        translation:
            "The path of those You have blessed, not of those against whom there is anger, nor of those who are misguided",
        transliteration:
            "Sirata allatheena anAAamta AAalayhim ghayri almaghdoobi AAalayhim wala alddalleena",
      ),
    ];
  }
}
