import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_quran/models/ayah.dart';
import 'package:my_quran/models/user_profile.dart';
import 'package:my_quran/screens/zakat_screen.dart';
import 'package:my_quran/services/firebase_sync_service.dart';
import 'package:my_quran/services/quran_api_service.dart';
import 'package:my_quran/services/storage_service.dart';
import 'package:my_quran/widgets/ayah_card.dart';
import 'package:my_quran/widgets/page_turn_view.dart';
import 'package:my_quran/widgets/user_avatar_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    await storage.clearLocalPrivateSession();
  });

  group('QuranApiService Transliteration Merge', () {
    test('aligns Arabic, English translation, and ara-quran-la by verse number',
        () {
      final merged = QuranApiService.mergeChapterEditions(
        chapterNumber: 112,
        arabicVerses: const [
          {'chapter': 112, 'verse': 1, 'text': 'قُلْ هُوَ اللَّهُ أَحَدٌ'},
          {'chapter': 112, 'verse': 2, 'text': 'اللَّهُ الصَّمَدُ'},
        ],
        englishVerses: const [
          {'chapter': 112, 'verse': 2, 'text': 'God the Eternal Refuge.'},
          {'chapter': 112, 'verse': 1, 'text': 'Say, He is God, the One.'},
        ],
        transliterationVerses: const [
          {'chapter': 112, 'verse': 2, 'text': 'Allahu as-samad'},
          {'chapter': 112, 'verse': 1, 'text': 'Qul huwa Allahu ahad'},
        ],
      );

      expect(merged.length, 2);
      expect(merged[0].verse, 1);
      expect(merged[0].arabicText, 'قُلْ هُوَ اللَّهُ أَحَدٌ');
      expect(merged[0].translation, 'Say, He is God, the One.');
      expect(merged[0].transliteration, 'Qul huwa Allahu ahad');

      expect(merged[1].verse, 2);
      expect(merged[1].translation, 'God the Eternal Refuge.');
      expect(merged[1].transliteration, 'Allahu as-samad');
    });
  });

  group('Continue Reading, History Separation & Session Isolation', () {
    test('resolves accurate Juz and Madani page numbers for Surah & Ayah', () {
      expect(StorageService.resolveJuzForAyah(1, 1), 1);
      expect(StorageService.resolveJuzForAyah(2, 255), 3);
      expect(StorageService.resolveJuzForAyah(114, 1), 30);

      expect(StorageService.resolvePageForAyah(1, 1), 1);
      expect(StorageService.resolvePageForAyah(114, 1), 604);
    });

    test('separates reading history from bookmarks & clears cleanly on logout',
        () async {
      final storage = StorageService();
      await storage.saveLastRead(
        surahNumber: 18,
        surahName: 'Al-Kahf',
        ayahNumber: 10,
        readerMode: 'verseList',
        recordHistory: true,
      );
      await storage.toggleBookmark(18);
      await storage.saveShowTransliteration(false);
      await storage.saveCurrency('UGX');

      expect(storage.lastReadNotifier.value?['surah'], 18);
      expect(storage.lastReadNotifier.value?['ayah'], 10);
      expect(storage.lastReadNotifier.value?['readerMode'], 'verseList');
      expect(storage.bookmarksNotifier.value, contains(18));
      expect(storage.readingHistoryNotifier.value.length, 1);
      expect(storage.showTransliterationNotifier.value, isFalse);
      expect(storage.currencyNotifier.value, 'UGX');

      await storage.clearLocalPrivateSession();
      expect(storage.userProfileNotifier.value, isNull);
      expect(storage.lastReadNotifier.value, isNull);
      expect(storage.bookmarksNotifier.value, isEmpty);
      expect(storage.readingHistoryNotifier.value, isEmpty);
    });
  });

  group('Firebase Conflict Resolution & Error Mapping', () {
    test('resolveProgressConflict chooses newer timestamp accurately', () {
      const older = ReadingProgress(
        surahNumber: 2,
        surahName: 'Al-Baqarah',
        ayahNumber: 10,
        updatedAt: 1000,
      );
      const newer = ReadingProgress(
        surahNumber: 36,
        surahName: 'Ya-Sin',
        ayahNumber: 12,
        updatedAt: 2000,
      );

      final winnerA =
          FirebaseSyncService.resolveProgressConflict(older, newer);
      final winnerB =
          FirebaseSyncService.resolveProgressConflict(newer, older);

      expect(winnerA?.surahNumber, 36);
      expect(winnerA?.ayahNumber, 12);
      expect(winnerB?.surahNumber, 36);
    });

    test('mapAuthErrorMessage returns readable messages', () {
      expect(
        FirebaseSyncService.mapAuthErrorMessage(
          FirebaseAuthException(code: 'email-already-in-use'),
        ),
        contains('already exists'),
      );
      expect(
        FirebaseSyncService.mapAuthErrorMessage(
          FirebaseAuthException(code: 'wrong-password'),
        ),
        contains('Incorrect'),
      );
    });
  });

  group('Transliteration UI, Universal Avatar & Zakat Screen Widgets', () {
    final sampleAyah = Ayah(
      chapter: 1,
      verse: 1,
      arabicText: 'بِسۡمِ ٱللَّهِ ٱلرَّحۡمَـٰنِ ٱلرَّحِیمِ',
      translation: 'In the name of God, the Lord of Mercy, the Giver of Mercy.',
      transliteration: 'Bismi Allahi alrrahmani alrraheemi',
    );

    testWidgets('AyahCard renders transliteration when enabled and hides when off',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AyahCard(
                ayah: sampleAyah,
                arabicFontSize: 24,
                showTranslation: true,
                showTransliteration: true,
                isPlaying: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bismi Allahi alrrahmani alrraheemi'), findsOneWidget);
      expect(
        find.text('In the name of God, the Lord of Mercy, the Giver of Mercy.'),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AyahCard(
                ayah: sampleAyah,
                arabicFontSize: 24,
                showTranslation: true,
                showTransliteration: false,
                isPlaying: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bismi Allahi alrrahmani alrraheemi'), findsNothing);
    });

    testWidgets('PageTurnView displays transliteration cleanly in interlinear mode',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PageTurnView(
              ayahs: [sampleAyah],
              surahNameArabic: 'الفاتحة',
              surahNameEnglish: 'Al-Fatiha',
              surahNumber: 1,
              numberOfAyahs: 7,
              translationMode: TranslationMode.arabicAndEnglish,
              showTransliteration: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bismi Allahi alrrahmani alrraheemi'), findsOneWidget);
    });

    testWidgets('UserAvatarWidget renders neutral silhouette when no photoUrl',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: UserAvatarWidget(photoUrl: null, size: 48),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    });

    testWidgets(
        'ZakatScreen shows Quran verse, validates empty amount, and shows gateway gate',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ZakatScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Give what you can'), findsOneWidget);
      expect(find.text('Surah Al-Baqarah 2:261'), findsOneWidget);
      expect(find.text('Contribute'), findsOneWidget);

      // Submitting empty amount shows validation error
      final contributeBtn = find.text('Contribute');
      await tester.ensureVisible(contributeBtn);
      await tester.tap(contributeBtn);
      await tester.pumpAndSettle();

      expect(find.text('Please enter an amount greater than 0.'), findsOneWidget);

      // Entering amount displays honest unconfigured-gateway disclosure (never fake success)
      await tester.enterText(find.byType(TextField), '25000');
      await tester.pumpAndSettle();
      await tester.tap(contributeBtn);
      await tester.pumpAndSettle();

      expect(find.text('Payment Gateway Not Yet Active'), findsOneWidget);
      expect(find.textContaining('No money was charged.'), findsOneWidget);
    });
  });
}
