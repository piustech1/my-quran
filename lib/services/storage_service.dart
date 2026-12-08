import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/surah_data.dart';
import '../models/juz.dart';
import '../models/quran_navigation_data.dart';
import '../models/user_profile.dart';
import 'firebase_sync_service.dart';

class StorageService {
  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;

  StorageService._internal() {
    _initNotifiers();
    _hookFirebaseSync();
  }

  static const String _keyLastReadSurah = 'last_read_surah';
  static const String _keyLastReadSurahName = 'last_read_surah_name';
  static const String _keyLastReadAyah = 'last_read_ayah';
  static const String _keyLastReadPage = 'last_read_page';
  static const String _keyLastReadJuz = 'last_read_juz';
  static const String _keyLastReadReaderMode = 'last_read_reader_mode';
  static const String _keyLastReadUpdatedAt = 'last_read_updated_at';

  static const String _keyBookmarks = 'saved_bookmarks';
  static const String _keyDailyAyahBookmarks = 'saved_daily_ayah_bookmarks';
  static const String _keyReadingHistory = 'reading_history_v1';

  static const String _keyArabicFontSize = 'arabic_font_size';
  static const String _keyDailyAyahFontSize = 'daily_ayah_font_size';
  static const String _keyShowTranslation = 'show_translation';
  static const String _keyShowTransliteration = 'show_transliteration';
  static const String _keyTranslationMode = 'translation_mode';
  static const String _keyReciterId = 'selected_reciter_id';
  static const String _keyAutoPlayNext = 'auto_play_next';
  static const String _keyCurrency = 'user_currency';

  static const String _keyCompletedOnboarding = 'has_completed_onboarding';
  static const String _keyIsLoggedIn = 'is_logged_in';
  static const String _keyUserUid = 'user_uid';
  static const String _keyUserName = 'user_name';
  static const String _keyUserEmail = 'user_email';
  static const String _keyUserPhotoUrl = 'user_photo_url';

  // ---------------------------------------------------------------------------
  // Reactive Notifiers for immediate app-level UI updates
  // ---------------------------------------------------------------------------
  final ValueNotifier<Map<String, dynamic>?> lastReadNotifier =
      ValueNotifier<Map<String, dynamic>?>(null);
  final ValueNotifier<List<int>> bookmarksNotifier =
      ValueNotifier<List<int>>(<int>[]);
  final ValueNotifier<List<String>> dailyBookmarksNotifier =
      ValueNotifier<List<String>>(<String>[]);
  final ValueNotifier<UserProfile?> userProfileNotifier =
      ValueNotifier<UserProfile?>(null);
  final ValueNotifier<bool> showTransliterationNotifier =
      ValueNotifier<bool>(true);
  final ValueNotifier<String> currencyNotifier = ValueNotifier<String>('USD');
  final ValueNotifier<List<ReadingHistoryEntry>> readingHistoryNotifier =
      ValueNotifier<List<ReadingHistoryEntry>>(<ReadingHistoryEntry>[]);

  Future<void> refreshNotifiers() => _initNotifiers();

  Future<void> _initNotifiers() async {
    final prefs = await SharedPreferences.getInstance();

    lastReadNotifier.value = await getLastRead();
    bookmarksNotifier.value = await getBookmarkedSurahs();
    dailyBookmarksNotifier.value = await getDailyAyahBookmarks();
    showTransliterationNotifier.value =
        prefs.getBool(_keyShowTransliteration) ?? true;
    currencyNotifier.value = prefs.getString(_keyCurrency) ?? 'USD';
    readingHistoryNotifier.value = await getReadingHistory();

    final isLogged = prefs.getBool(_keyIsLoggedIn) ?? false;
    if (isLogged) {
      final uid = prefs.getString(_keyUserUid) ?? '';
      final name = prefs.getString(_keyUserName) ?? '';
      final email = prefs.getString(_keyUserEmail) ?? '';
      final photoUrl = prefs.getString(_keyUserPhotoUrl);
      if (name.isNotEmpty || email.isNotEmpty) {
        final now = DateTime.now().millisecondsSinceEpoch;
        userProfileNotifier.value = UserProfile(
          uid: uid,
          displayName: name,
          email: email,
          photoUrl: photoUrl,
          createdAt: now,
          updatedAt: now,
          lastActiveAt: now,
        );
      }
    }
  }

  void _hookFirebaseSync() {
    final sync = FirebaseSyncService();

    sync.onRemoteProfileUpdated = (profile) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyIsLoggedIn, true);
      await prefs.setString(_keyUserUid, profile.uid);
      await prefs.setString(_keyUserName, profile.displayName);
      await prefs.setString(_keyUserEmail, profile.email);
      if (profile.photoUrl != null && profile.photoUrl!.isNotEmpty) {
        await prefs.setString(_keyUserPhotoUrl, profile.photoUrl!);
      } else {
        await prefs.remove(_keyUserPhotoUrl);
      }
      await prefs.setBool(_keyCompletedOnboarding, true);
      userProfileNotifier.value = profile;
    };

    sync.onRemoteProgressUpdated = (prog) async {
      final local = await getLastReadProgress();
      final winner = FirebaseSyncService.resolveProgressConflict(local, prog);
      if (winner == null) return;
      await _persistLastReadLocally(winner);
    };

    sync.onRemoteBookmarksUpdated = (surahs, ayahs, updatedAt) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _keyBookmarks,
        surahs.map((s) => s.toString()).toList(),
      );
      bookmarksNotifier.value = List<int>.from(surahs);

      await prefs.setStringList(_keyDailyAyahBookmarks, ayahs);
      dailyBookmarksNotifier.value = List<String>.from(ayahs);
    };

    sync.onRemotePreferencesUpdated = (remotePrefs) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_keyArabicFontSize, remotePrefs.arabicFontSize);
      await prefs.setDouble(_keyDailyAyahFontSize, remotePrefs.dailyAyahFontSize);
      await prefs.setBool(_keyShowTranslation, remotePrefs.showTranslation);
      await prefs.setBool(
          _keyShowTransliteration, remotePrefs.showTransliteration);
      await prefs.setString(_keyTranslationMode, remotePrefs.translationMode);
      await prefs.setString(_keyReciterId, remotePrefs.reciterId);
      await prefs.setBool(_keyAutoPlayNext, remotePrefs.autoPlayNext);
      await prefs.setString(_keyCurrency, remotePrefs.currency);

      showTransliterationNotifier.value = remotePrefs.showTransliteration;
      currencyNotifier.value = remotePrefs.currency;
    };

    sync.onAuthSessionEnded = () async {
      await clearLocalPrivateSession();
    };
  }

  /// Resolves the accurate Quranic Juz (1–30) for a given Surah and Ayah.
  static int resolveJuzForAyah(int surahNum, int ayahNum) {
    int juz = 1;
    for (final j in kAllJuzs) {
      if (j.startSurahNumber < surahNum ||
          (j.startSurahNumber == surahNum && j.startAyah <= ayahNum)) {
        juz = j.number;
      } else {
        break;
      }
    }
    return juz;
  }

  /// Resolves an accurate Madani Mushaf Page (1–604) for a given Surah and Ayah.
  static int resolvePageForAyah(int surahNum, int ayahNum) {
    final surahPages = QuranPageCatalog.allPages
        .where((p) => p.surahNumber == surahNum)
        .toList();
    if (surahPages.isEmpty) return 1;
    if (surahPages.length == 1) return surahPages.first.pageNumber;

    final surahMeta = kAllSurahs.firstWhere(
      (s) => s.number == surahNum,
      orElse: () => kAllSurahs.first,
    );
    final totalAyahs =
        surahMeta.numberOfAyahs > 0 ? surahMeta.numberOfAyahs : 1;
    final ratio = ((ayahNum - 1) / totalAyahs).clamp(0.0, 0.9999);
    final offset = (ratio * surahPages.length).floor();
    return surahPages[offset.clamp(0, surahPages.length - 1)].pageNumber;
  }

  Future<void> _persistLastReadLocally(ReadingProgress prog) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyLastReadSurah, prog.surahNumber);
    await prefs.setString(_keyLastReadSurahName, prog.surahName);
    await prefs.setInt(_keyLastReadAyah, prog.ayahNumber);
    if (prog.pageNumber != null) {
      await prefs.setInt(_keyLastReadPage, prog.pageNumber!);
    }
    if (prog.juzNumber != null) {
      await prefs.setInt(_keyLastReadJuz, prog.juzNumber!);
    }
    await prefs.setString(_keyLastReadReaderMode, prog.readerMode);
    await prefs.setInt(_keyLastReadUpdatedAt, prog.updatedAt);

    lastReadNotifier.value = prog.toUiMap();
  }

  Future<void> saveLastRead({
    required int surahNumber,
    required String surahName,
    required int ayahNumber,
    int? pageNumber,
    int? juzNumber,
    String readerMode = 'pageTurn',
    bool recordHistory = false,
  }) async {
    final cleanSurah = surahNumber.clamp(1, 114);
    final cleanAyah = ayahNumber < 1 ? 1 : ayahNumber;
    final resolvedJuz = juzNumber ?? resolveJuzForAyah(cleanSurah, cleanAyah);
    final resolvedPage =
        pageNumber ?? resolvePageForAyah(cleanSurah, cleanAyah);
    final now = DateTime.now().millisecondsSinceEpoch;

    final progress = ReadingProgress(
      surahNumber: cleanSurah,
      surahName: surahName,
      ayahNumber: cleanAyah,
      pageNumber: resolvedPage,
      juzNumber: resolvedJuz,
      readerMode: readerMode,
      updatedAt: now,
    );

    await _persistLastReadLocally(progress);

    // Trigger cloud synchronization if authenticated
    await FirebaseSyncService().syncReadingProgress(progress);

    if (recordHistory) {
      await addReadingHistoryEntry(
        surahNumber: cleanSurah,
        surahName: surahName,
        ayahNumber: cleanAyah,
      );
    }
  }

  Future<ReadingProgress?> getLastReadProgress() async {
    final prefs = await SharedPreferences.getInstance();
    final surah = prefs.getInt(_keyLastReadSurah);
    if (surah == null) return null;
    final ayah = prefs.getInt(_keyLastReadAyah) ?? 1;
    final surahName = prefs.getString(_keyLastReadSurahName) ?? 'Al-Fatiha';
    return ReadingProgress(
      surahNumber: surah,
      surahName: surahName,
      ayahNumber: ayah,
      pageNumber: prefs.getInt(_keyLastReadPage) ?? resolvePageForAyah(surah, ayah),
      juzNumber: prefs.getInt(_keyLastReadJuz) ?? resolveJuzForAyah(surah, ayah),
      readerMode: prefs.getString(_keyLastReadReaderMode) ?? 'pageTurn',
      updatedAt: prefs.getInt(_keyLastReadUpdatedAt) ?? 0,
    );
  }

  Future<Map<String, dynamic>?> getLastRead() async {
    final prog = await getLastReadProgress();
    return prog?.toUiMap();
  }

  Future<void> addReadingHistoryEntry({
    required int surahNumber,
    required String surahName,
    required int ayahNumber,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = ReadingHistoryEntry(
      surahNumber: surahNumber,
      surahName: surahName,
      ayahNumber: ayahNumber,
      timestamp: now,
    );

    final current = await getReadingHistory();
    // Avoid back-to-back duplicate entry for the exact same verse within 10s
    if (current.isNotEmpty &&
        current.first.surahNumber == surahNumber &&
        current.first.ayahNumber == ayahNumber &&
        (now - current.first.timestamp) < 10000) {
      return;
    }

    final updated = [entry, ...current];
    if (updated.length > 50) {
      updated.removeRange(50, updated.length);
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyReadingHistory,
      jsonEncode(updated.map((e) => e.toMap()).toList()),
    );
    readingHistoryNotifier.value = updated;

    await FirebaseSyncService().appendReadingHistory(entry);
  }

  Future<List<ReadingHistoryEntry>> getReadingHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyReadingHistory);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(ReadingHistoryEntry.fromMap)
          .toList();
    } catch (_) {
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // Bookmarks (strictly separate from last reading position & history)
  // ---------------------------------------------------------------------------

  Future<List<int>> getBookmarkedSurahs() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_keyBookmarks);
    if (list == null) return [];
    return list.map((e) => int.tryParse(e) ?? 0).where((n) => n > 0).toList();
  }

  Future<bool> toggleBookmark(int surahNumber) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_keyBookmarks) ?? [];
    final str = surahNumber.toString();
    final exists = list.contains(str);
    if (exists) {
      list.remove(str);
    } else {
      list.add(str);
    }
    await prefs.setStringList(_keyBookmarks, list);

    final updatedInts =
        list.map((e) => int.tryParse(e) ?? 0).where((n) => n > 0).toList();
    bookmarksNotifier.value = updatedInts;

    final daily = await getDailyAyahBookmarks();
    await FirebaseSyncService().syncBookmarks(surahs: updatedInts, ayahs: daily);

    return !exists;
  }

  Future<bool> isBookmarked(int surahNumber) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_keyBookmarks) ?? [];
    return list.contains(surahNumber.toString());
  }

  Future<List<String>> getDailyAyahBookmarks() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_keyDailyAyahBookmarks) ?? [];
  }

  Future<bool> toggleDailyAyahBookmark(int chapter, int verse) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_keyDailyAyahBookmarks) ?? [];
    final id = '$chapter:$verse';
    final exists = list.contains(id);
    if (exists) {
      list.remove(id);
    } else {
      list.add(id);
    }
    await prefs.setStringList(_keyDailyAyahBookmarks, list);
    dailyBookmarksNotifier.value = List<String>.from(list);

    final surahs = await getBookmarkedSurahs();
    await FirebaseSyncService().syncBookmarks(surahs: surahs, ayahs: list);

    return !exists;
  }

  Future<bool> isDailyAyahBookmarked(int chapter, int verse) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_keyDailyAyahBookmarks) ?? [];
    return list.contains('$chapter:$verse');
  }

  // ---------------------------------------------------------------------------
  // User Preferences (synced to Firebase `users/{uid}/preferences`)
  // ---------------------------------------------------------------------------

  Future<UserPreferences> getUserPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    return UserPreferences(
      arabicFontSize: prefs.getDouble(_keyArabicFontSize) ?? 24.0,
      dailyAyahFontSize: prefs.getDouble(_keyDailyAyahFontSize) ?? 26.0,
      showTranslation: prefs.getBool(_keyShowTranslation) ?? false,
      showTransliteration: prefs.getBool(_keyShowTransliteration) ?? true,
      translationMode:
          prefs.getString(_keyTranslationMode) ?? 'arabicOnly',
      reciterId: prefs.getString(_keyReciterId) ?? 'Alafasy_128kbps',
      autoPlayNext: prefs.getBool(_keyAutoPlayNext) ?? true,
      themeMode: prefs.getString('app_theme_mode') ?? 'light',
      currency: prefs.getString(_keyCurrency) ?? 'USD',
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> _syncPrefsToCloud() async {
    final currentPrefs = await getUserPreferences();
    await FirebaseSyncService().syncPreferences(currentPrefs);
  }

  Future<double> getArabicFontSize() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_keyArabicFontSize) ?? 24.0;
  }

  Future<void> saveArabicFontSize(double size) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyArabicFontSize, size);
    await _syncPrefsToCloud();
  }

  Future<double> getDailyAyahFontSize() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_keyDailyAyahFontSize) ?? 26.0;
  }

  Future<void> saveDailyAyahFontSize(double size) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyDailyAyahFontSize, size);
    await _syncPrefsToCloud();
  }

  Future<bool> getShowTranslation() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyShowTranslation) ?? false;
  }

  Future<void> saveShowTranslation(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowTranslation, value);
    await _syncPrefsToCloud();
  }

  Future<bool> getShowTransliteration() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyShowTransliteration) ?? true;
  }

  Future<void> saveShowTransliteration(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowTransliteration, value);
    showTransliterationNotifier.value = value;
    await _syncPrefsToCloud();
  }

  Future<String> getTranslationMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyTranslationMode) ??
        ((prefs.getBool(_keyShowTranslation) ?? false)
            ? 'arabicAndEnglish'
            : 'arabicOnly');
  }

  Future<void> saveTranslationMode(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyTranslationMode, mode);
    await prefs.setBool(_keyShowTranslation, mode != 'arabicOnly');
    await _syncPrefsToCloud();
  }

  Future<String> getCurrency() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyCurrency) ?? 'USD';
  }

  Future<void> saveCurrency(String currency) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCurrency, currency);
    currencyNotifier.value = currency;
    await _syncPrefsToCloud();
  }

  /// Auto-sets currency once if the user hasn't picked one yet (e.g. Uganda -> UGX).
  Future<void> ensureDefaultCurrencyForCountry(String? country) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keyCurrency)) return;
    final clean = (country ?? '').toLowerCase();
    final inferred = clean.contains('uganda') ? 'UGX' : 'USD';
    await prefs.setString(_keyCurrency, inferred);
    currencyNotifier.value = inferred;
  }

  // ---------------------------------------------------------------------------
  // Onboarding & Auth State
  // ---------------------------------------------------------------------------

  Future<bool> hasCompletedOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyCompletedOnboarding) ?? false;
  }

  Future<void> setOnboardingCompleted(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyCompletedOnboarding, value);
  }

  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyIsLoggedIn) ?? false;
  }

  Future<String?> getUserName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyUserName);
  }

  Future<String?> getUserEmail() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyUserEmail);
  }

  Future<String?> getUserPhotoUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyUserPhotoUrl);
  }

  Future<void> saveUserSession({
    String? uid,
    required String name,
    required String email,
    String? photoUrl,
    bool emailVerified = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final effectiveUid =
        uid ?? FirebaseSyncService().currentUid ?? prefs.getString(_keyUserUid) ?? '';
    await prefs.setBool(_keyIsLoggedIn, true);
    await prefs.setString(_keyUserUid, effectiveUid);
    await prefs.setString(_keyUserName, name);
    await prefs.setString(_keyUserEmail, email);
    if (photoUrl != null && photoUrl.isNotEmpty) {
      await prefs.setString(_keyUserPhotoUrl, photoUrl);
    } else {
      await prefs.remove(_keyUserPhotoUrl);
    }
    await prefs.setBool(_keyCompletedOnboarding, true);

    final now = DateTime.now().millisecondsSinceEpoch;
    userProfileNotifier.value = UserProfile(
      uid: effectiveUid,
      displayName: name,
      email: email,
      photoUrl: photoUrl,
      emailVerified: emailVerified,
      createdAt: now,
      updatedAt: now,
      lastActiveAt: now,
    );

    // Conflict-safe merge: respects newer cloud progress & merges bookmarks
    final lr = await getLastReadProgress();
    final surahs = await getBookmarkedSurahs();
    final daily = await getDailyAyahBookmarks();
    await FirebaseSyncService().mergeLocalDataSafely(
      localProgress: lr,
      localSurahBookmarks: surahs,
      localAyahBookmarks: daily,
    );
  }

  /// Clears private in-memory and user-scoped cached session data so account switching
  /// or logging out never exposes one user's data to another user, while leaving cloud data intact.
  Future<void> clearLocalPrivateSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyIsLoggedIn);
    await prefs.remove(_keyUserUid);
    await prefs.remove(_keyUserName);
    await prefs.remove(_keyUserEmail);
    await prefs.remove(_keyUserPhotoUrl);

    // Isolate user-owned synced records on logout so another user cannot see them
    await prefs.remove(_keyLastReadSurah);
    await prefs.remove(_keyLastReadSurahName);
    await prefs.remove(_keyLastReadAyah);
    await prefs.remove(_keyLastReadPage);
    await prefs.remove(_keyLastReadJuz);
    await prefs.remove(_keyLastReadReaderMode);
    await prefs.remove(_keyLastReadUpdatedAt);
    await prefs.remove(_keyBookmarks);
    await prefs.remove(_keyDailyAyahBookmarks);
    await prefs.remove(_keyReadingHistory);

    userProfileNotifier.value = null;
    lastReadNotifier.value = null;
    bookmarksNotifier.value = <int>[];
    dailyBookmarksNotifier.value = <String>[];
    readingHistoryNotifier.value = <ReadingHistoryEntry>[];
  }

  Future<void> clearUserSession() async {
    await clearLocalPrivateSession();
    await FirebaseSyncService().signOut();
  }
}
