import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/user_profile.dart';

class FirebaseSyncService {
  static final FirebaseSyncService _instance = FirebaseSyncService._internal();
  factory FirebaseSyncService() => _instance;
  FirebaseSyncService._internal();

  bool _isInitialized = false;
  bool get isAvailable => _isInitialized;

  FirebaseAuth? _auth;
  FirebaseDatabase? _database;
  FirebaseStorage? _storage;
  FirebaseAnalytics? _analytics;
  FirebaseCrashlytics? _crashlytics;
  final GoogleSignIn _googleSignIn = GoogleSignIn(scopes: ['email', 'profile']);

  StreamSubscription<DatabaseEvent>? _userDataSubscription;
  StreamSubscription<User?>? _authSubscription;
  String? _activeUid;

  // Callbacks for live remote sync updates -> consumed by StorageService
  Function(UserProfile profile)? onRemoteProfileUpdated;
  Function(ReadingProgress progress)? onRemoteProgressUpdated;
  Function(List<int> surahBookmarks, List<String> ayahBookmarks, int updatedAt)?
      onRemoteBookmarksUpdated;
  Function(UserPreferences preferences)? onRemotePreferencesUpdated;
  Function(PrayerPreferences prayerPreferences)? onRemotePrayerPreferencesUpdated;
  VoidCallback? onAuthSessionEnded;

  Future<void> init() async {
    if (_isInitialized) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _auth = FirebaseAuth.instance;
      _database = FirebaseDatabase.instance;
      _storage = FirebaseStorage.instance;
      _analytics = FirebaseAnalytics.instance;
      _crashlytics = FirebaseCrashlytics.instance;

      try {
        _database!.setPersistenceEnabled(true);
      } catch (e) {
        debugPrint('[FirebaseSyncService] Note on persistence: $e');
      }

      _configureCrashlytics();

      _isInitialized = true;
      debugPrint(
          '[FirebaseSyncService] Firebase initialized (Auth, RTDB, Storage, Analytics, Crashlytics).');

      _authSubscription?.cancel();
      _authSubscription = _auth!.authStateChanges().listen(_handleAuthStateChange);

      // Hydrate immediately if an authenticated user already exists on startup
      if (_auth!.currentUser != null) {
        _handleAuthStateChange(_auth!.currentUser);
      }
    } catch (e) {
      debugPrint(
          '[FirebaseSyncService] Firebase initialization deferred (google-services.json required for live cloud): $e');
      _isInitialized = false;
    }
  }

  void _configureCrashlytics() {
    if (kIsWeb || _crashlytics == null) return;
    _crashlytics!.setCrashlyticsCollectionEnabled(!kDebugMode);
    FlutterError.onError = (errorDetails) {
      _crashlytics?.recordFlutterFatalError(errorDetails);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      _crashlytics?.recordError(error, stack, fatal: true);
      return true;
    };
  }

  Future<void> logEvent(String name, [Map<String, Object>? parameters]) async {
    if (!_isInitialized || _analytics == null) return;
    try {
      await _analytics!.logEvent(name: name, parameters: parameters);
    } catch (_) {}
  }

  void _handleAuthStateChange(User? user) {
    final newUid = user?.uid;
    if (_activeUid != null && newUid != _activeUid) {
      // Account switched or signed out
      _userDataSubscription?.cancel();
      _userDataSubscription = null;
      if (newUid == null) {
        onAuthSessionEnded?.call();
      }
    }
    _activeUid = newUid;
    if (user != null && _isInitialized && _database != null) {
      _attachUserDataListener(user.uid);
    }
  }

  void _attachUserDataListener(String uid) {
    _userDataSubscription?.cancel();
    final userRef = _database!.ref('users/$uid');
    _userDataSubscription = userRef.onValue.listen(
      (DatabaseEvent event) {
        final data = event.snapshot.value;
        if (data is Map) {
          _dispatchSnapshotMap(uid, Map<String, dynamic>.from(data));
        }
      },
      onError: (err) {
        debugPrint('[FirebaseSyncService] Error listening to user data: $err');
      },
    );
  }

  void _dispatchSnapshotMap(String uid, Map<String, dynamic> map) {
    if (map['profile'] is Map && onRemoteProfileUpdated != null) {
      final profile = UserProfile.fromMap(
        Map<String, dynamic>.from(map['profile'] as Map),
        fallbackUid: uid,
      );
      onRemoteProfileUpdated!(profile);
    }

    if (map['reading_progress'] is Map && onRemoteProgressUpdated != null) {
      final prog = ReadingProgress.fromMap(
        Map<String, dynamic>.from(map['reading_progress'] as Map),
      );
      onRemoteProgressUpdated!(prog);
    }

    if (map['bookmarks'] is Map && onRemoteBookmarksUpdated != null) {
      final bmarks = Map<String, dynamic>.from(map['bookmarks'] as Map);
      final surahs = _parseIntList(bmarks['surahs']);
      final ayahs = _parseStringList(bmarks['ayahs']);
      final updatedAt = (bmarks['updatedAt'] as num?)?.toInt() ?? 0;
      onRemoteBookmarksUpdated!(surahs, ayahs, updatedAt);
    }

    if (map['preferences'] is Map && onRemotePreferencesUpdated != null) {
      final prefs = UserPreferences.fromMap(
        Map<String, dynamic>.from(map['preferences'] as Map),
      );
      onRemotePreferencesUpdated!(prefs);
    }

    if (map['prayer_preferences'] is Map &&
        onRemotePrayerPreferencesUpdated != null) {
      final pPrefs = PrayerPreferences.fromMap(
        Map<String, dynamic>.from(map['prayer_preferences'] as Map),
      );
      onRemotePrayerPreferencesUpdated!(pPrefs);
    }
  }

  static List<int> _parseIntList(dynamic raw) {
    final result = <int>[];
    if (raw is List) {
      for (final item in raw) {
        final val = int.tryParse(item.toString());
        if (val != null) result.add(val);
      }
    } else if (raw is Map) {
      for (final valRaw in raw.values) {
        final val = int.tryParse(valRaw.toString());
        if (val != null) result.add(val);
      }
    }
    return result;
  }

  static List<String> _parseStringList(dynamic raw) {
    final result = <String>[];
    if (raw is List) {
      for (final item in raw) {
        if (item != null) result.add(item.toString());
      }
    } else if (raw is Map) {
      for (final valRaw in raw.values) {
        if (valRaw != null) result.add(valRaw.toString());
      }
    }
    return result;
  }

  User? get currentUser => _isInitialized ? _auth?.currentUser : null;
  String? get currentUid => currentUser?.uid;
  bool get isAuthenticated => currentUser != null && !(currentUser?.isAnonymous ?? true);
  Stream<User?>? get authStateChanges =>
      _isInitialized ? _auth?.authStateChanges() : null;

  DatabaseReference? get databaseRoot =>
      (_isInitialized && _database != null) ? _database!.ref() : null;

  void _requireFirebaseConfigured() {
    if (!_isInitialized || _auth == null || _database == null) {
      throw FirebaseAuthException(
        code: 'firebase-not-configured',
        message:
            'Cloud authentication requires Firebase configuration (google-services.json) for com.piustech.my_quran.',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Authentication Operations (Real Firebase Auth — never simulated)
  // ---------------------------------------------------------------------------

  Future<UserCredential> signInWithEmail(String email, String password) async {
    _requireFirebaseConfigured();
    final cred = await _auth!.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    if (cred.user != null) {
      await _ensureProfileExistsAndTouchLastActive(cred.user!);
      await hydrateUserDataFromCloud(cred.user!.uid);
      await logEvent('login', {'method': 'email'});
    }
    return cred;
  }

  Future<UserCredential> signUpWithEmail({
    required String name,
    required String email,
    required String password,
    UserPreferences? initialPreferences,
  }) async {
    _requireFirebaseConfigured();
    final cred = await _auth!.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = cred.user!;
    await user.updateDisplayName(name.trim());
    try {
      await user.sendEmailVerification();
    } catch (e) {
      debugPrint('[FirebaseSyncService] Email verification send error: $e');
    }

    await _createInitialUserTree(
      uid: user.uid,
      name: name.trim(),
      email: email.trim(),
      emailVerified: user.emailVerified,
      photoUrl: user.photoURL,
      preferences: initialPreferences,
    );
    await logEvent('sign_up', {'method': 'email'});
    return cred;
  }

  Future<UserCredential> signInWithGoogle({
    UserPreferences? initialPreferences,
  }) async {
    _requireFirebaseConfigured();
    final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
    if (googleUser == null) {
      throw FirebaseAuthException(
        code: 'sign-in-cancelled',
        message: 'Google sign-in was cancelled.',
      );
    }

    final GoogleSignInAuthentication googleAuth =
        await googleUser.authentication;
    final OAuthCredential credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    final cred = await _auth!.signInWithCredential(credential);
    final user = cred.user!;
    final isNew = cred.additionalUserInfo?.isNewUser ?? false;

    if (isNew) {
      await _createInitialUserTree(
        uid: user.uid,
        name: user.displayName ?? googleUser.displayName ?? 'Reader',
        email: user.email ?? googleUser.email,
        emailVerified: user.emailVerified,
        photoUrl: user.photoURL ?? googleUser.photoUrl,
        preferences: initialPreferences,
      );
      await logEvent('sign_up', {'method': 'google'});
    } else {
      await _ensureProfileExistsAndTouchLastActive(user);
      await hydrateUserDataFromCloud(user.uid);
      await logEvent('login', {'method': 'google'});
    }
    return cred;
  }

  Future<void> sendPasswordReset(String email) async {
    _requireFirebaseConfigured();
    await _auth!.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> resendEmailVerification() async {
    _requireFirebaseConfigured();
    final user = _auth!.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'no-current-user',
        message: 'No signed-in user found.',
      );
    }
    await user.sendEmailVerification();
  }

  Future<bool> reloadUserAndCheckVerified() async {
    if (!_isInitialized || _auth?.currentUser == null) return false;
    await _auth!.currentUser!.reload();
    final refreshed = _auth!.currentUser;
    final verified = refreshed?.emailVerified ?? false;
    if (refreshed != null && _database != null) {
      await _database!
          .ref('users/${refreshed.uid}/profile/emailVerified')
          .set(verified);
    }
    return verified;
  }

  Future<void> updateDisplayName(String newName) async {
    _requireFirebaseConfigured();
    final user = _auth!.currentUser;
    if (user == null) return;
    final clean = newName.trim();
    if (clean.isEmpty) return;

    await user.updateDisplayName(clean);
    final now = DateTime.now().millisecondsSinceEpoch;
    await _database!.ref('users/${user.uid}/profile').update({
      'displayName': clean,
      'updatedAt': now,
    });
    await _database!.ref('users/${user.uid}/updated_at').set(now);
  }

  Future<String?> uploadProfilePhoto(File imageFile) async {
    _requireFirebaseConfigured();
    final user = _auth!.currentUser;
    if (user == null || _storage == null) return null;

    final ref = _storage!.ref('users/${user.uid}/profile/avatar.jpg');
    await ref.putFile(
      imageFile,
      SettableMetadata(contentType: 'image/jpeg'),
    );
    final url = await ref.getDownloadURL();
    await user.updatePhotoURL(url);

    final now = DateTime.now().millisecondsSinceEpoch;
    await _database!.ref('users/${user.uid}/profile').update({
      'photoUrl': url,
      'updatedAt': now,
    });
    await _database!.ref('users/${user.uid}/updated_at').set(now);
    return url;
  }

  Future<void> signOut() async {
    _userDataSubscription?.cancel();
    _userDataSubscription = null;
    _activeUid = null;
    try {
      if (await _googleSignIn.isSignedIn()) {
        await _googleSignIn.signOut();
      }
    } catch (_) {}
    if (_isInitialized && _auth != null) {
      await _auth!.signOut();
    }
  }

  /// Deletes the user's Realtime Database records, profile image (if any), and Firebase Auth account.
  /// May throw `FirebaseAuthException(code: 'requires-recent-login')` if password re-auth is needed.
  Future<void> deleteAccountAndData({String? passwordForReauth}) async {
    _requireFirebaseConfigured();
    final user = _auth!.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'no-current-user',
        message: 'No signed-in user to delete.',
      );
    }

    if (passwordForReauth != null &&
        passwordForReauth.isNotEmpty &&
        user.email != null) {
      final cred = EmailAuthProvider.credential(
        email: user.email!,
        password: passwordForReauth,
      );
      await user.reauthenticateWithCredential(cred);
    }

    final uid = user.uid;

    // 1. Cancel realtime listeners before removing cloud tree
    _userDataSubscription?.cancel();
    _userDataSubscription = null;

    // 2. Remove profile image in Storage (ignore if none exists)
    try {
      await _storage?.ref('users/$uid/profile/avatar.jpg').delete();
    } catch (_) {}

    // 3. Remove user records from Realtime Database
    await _database!.ref('users/$uid').remove();

    // 4. Delete Firebase Auth account
    await user.delete();

    // 5. Clear Google Sign-In cached grant if applicable
    try {
      if (await _googleSignIn.isSignedIn()) {
        await _googleSignIn.disconnect();
      }
    } catch (_) {}
    _activeUid = null;
  }

  // ---------------------------------------------------------------------------
  // Cloud Initialization & Hydration Helpers
  // ---------------------------------------------------------------------------

  Future<void> _createInitialUserTree({
    required String uid,
    required String name,
    required String email,
    required bool emailVerified,
    String? photoUrl,
    UserPreferences? preferences,
  }) async {
    if (!_isInitialized || _database == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final profile = UserProfile(
      uid: uid,
      displayName: name,
      email: email,
      photoUrl: photoUrl,
      emailVerified: emailVerified,
      role: 'user',
      status: 'active',
      createdAt: now,
      updatedAt: now,
      lastActiveAt: now,
    );

    final updates = <String, Object?>{
      'users/$uid/profile': profile.toMap(),
      'users/$uid/created_at': now,
      'users/$uid/updated_at': now,
    };

    if (preferences != null) {
      updates['users/$uid/preferences'] = preferences.toMap();
    }

    await _database!.ref().update(updates);
  }

  Future<void> _ensureProfileExistsAndTouchLastActive(User user) async {
    if (!_isInitialized || _database == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final profileRef = _database!.ref('users/${user.uid}/profile');
    final snap = await profileRef.get();

    if (!snap.exists || snap.value == null) {
      await _createInitialUserTree(
        uid: user.uid,
        name: user.displayName ?? user.email?.split('@').first ?? 'Reader',
        email: user.email ?? '',
        emailVerified: user.emailVerified,
        photoUrl: user.photoURL,
      );
    } else {
      await profileRef.update({
        'emailVerified': user.emailVerified,
        'lastActiveAt': now,
      });
      await _database!.ref('users/${user.uid}/updated_at').set(now);
    }
  }

  Future<Map<String, dynamic>?> hydrateUserDataFromCloud(String uid) async {
    if (!_isInitialized || _database == null) return null;
    try {
      final snapshot = await _database!.ref('users/$uid').get();
      if (snapshot.exists && snapshot.value is Map) {
        final map = Map<String, dynamic>.from(snapshot.value as Map);
        _dispatchSnapshotMap(uid, map);
        return map;
      }
    } catch (e) {
      debugPrint('[FirebaseSyncService] Cloud hydration error: $e');
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Bidirectional Sync & Conflict Resolution
  // ---------------------------------------------------------------------------

  /// Resolves conflicts between local and cloud reading progress strictly by `updatedAt`
  /// timestamp so newer cloud state is never clobbered by older local state or defaults.
  static ReadingProgress? resolveProgressConflict(
    ReadingProgress? local,
    ReadingProgress? cloud,
  ) {
    if (local == null) return cloud;
    if (cloud == null) return local;
    return cloud.updatedAt >= local.updatedAt ? cloud : local;
  }

  Future<void> syncReadingProgress(ReadingProgress progress) async {
    final uid = currentUid;
    if (!_isInitialized || _database == null || uid == null) return;
    try {
      await _database!.ref().update({
        'users/$uid/reading_progress': progress.toMap(),
        'users/$uid/updated_at': progress.updatedAt,
      });
    } catch (e) {
      debugPrint('[FirebaseSyncService] Error syncing reading progress: $e');
    }
  }

  Future<void> appendReadingHistory(ReadingHistoryEntry entry) async {
    final uid = currentUid;
    if (!_isInitialized || _database == null || uid == null) return;
    try {
      await _database!.ref('users/$uid/reading_history').push().set(entry.toMap());
    } catch (e) {
      debugPrint('[FirebaseSyncService] Error appending reading history: $e');
    }
  }

  Future<void> syncBookmarks({
    required List<int> surahs,
    required List<String> ayahs,
  }) async {
    final uid = currentUid;
    if (!_isInitialized || _database == null || uid == null) return;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _database!.ref().update({
        'users/$uid/bookmarks': {
          'surahs': surahs,
          'ayahs': ayahs,
          'updatedAt': now,
        },
        'users/$uid/updated_at': now,
      });
    } catch (e) {
      debugPrint('[FirebaseSyncService] Error syncing bookmarks: $e');
    }
  }

  Future<void> syncPreferences(UserPreferences preferences) async {
    final uid = currentUid;
    if (!_isInitialized || _database == null || uid == null) return;
    try {
      await _database!.ref().update({
        'users/$uid/preferences': preferences.toMap(),
        'users/$uid/updated_at': preferences.updatedAt,
      });
    } catch (e) {
      debugPrint('[FirebaseSyncService] Error syncing preferences: $e');
    }
  }

  Future<void> syncPrayerPreferences(PrayerPreferences prayerPrefs) async {
    final uid = currentUid;
    if (!_isInitialized || _database == null || uid == null) return;
    try {
      await _database!.ref().update({
        'users/$uid/prayer_preferences': prayerPrefs.toMap(),
        'users/$uid/updated_at': prayerPrefs.updatedAt,
      });
    } catch (e) {
      debugPrint('[FirebaseSyncService] Error syncing prayer preferences: $e');
    }
  }

  /// Safe cloud merge executed after login: inspects existing cloud state first
  /// so newer cloud progress & bookmarks are preserved rather than overwritten.
  Future<void> mergeLocalDataSafely({
    required ReadingProgress? localProgress,
    required List<int> localSurahBookmarks,
    required List<String> localAyahBookmarks,
  }) async {
    final uid = currentUid;
    if (!_isInitialized || _database == null || uid == null) return;

    try {
      final cloudMap = await hydrateUserDataFromCloud(uid);

      // 1. Reading progress: only upload local if it is strictly newer than cloud
      ReadingProgress? cloudProgress;
      if (cloudMap?['reading_progress'] is Map) {
        cloudProgress = ReadingProgress.fromMap(
          Map<String, dynamic>.from(cloudMap!['reading_progress'] as Map),
        );
      }
      final winner = resolveProgressConflict(localProgress, cloudProgress);
      if (winner != null &&
          (cloudProgress == null || winner.updatedAt > cloudProgress.updatedAt)) {
        await syncReadingProgress(winner);
      }

      // 2. Bookmarks: union local + cloud without erasing cloud entries
      final cloudBookmarksRaw = cloudMap?['bookmarks'];
      final cloudSurahs = cloudBookmarksRaw is Map
          ? _parseIntList(cloudBookmarksRaw['surahs'])
          : <int>[];
      final cloudAyahs = cloudBookmarksRaw is Map
          ? _parseStringList(cloudBookmarksRaw['ayahs'])
          : <String>[];

      final mergedSurahs = {...cloudSurahs, ...localSurahBookmarks}.toList()..sort();
      final mergedAyahs = {...cloudAyahs, ...localAyahBookmarks}.toList();

      if (mergedSurahs.length != cloudSurahs.length ||
          mergedAyahs.length != cloudAyahs.length) {
        await syncBookmarks(surahs: mergedSurahs, ayahs: mergedAyahs);
      }
    } catch (e) {
      debugPrint('[FirebaseSyncService] Error in safe cloud merge: $e');
    }
  }

  static String mapAuthErrorMessage(Object error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'firebase-not-configured':
          return error.message ??
              'Firebase is not yet configured for this build.';
        case 'sign-in-cancelled':
          return 'Sign in was cancelled.';
        case 'user-not-found':
        case 'invalid-credential':
          return 'Invalid email or password. Please check your credentials.';
        case 'wrong-password':
          return 'Incorrect password. Please try again.';
        case 'email-already-in-use':
          return 'An account already exists with this email. Please sign in instead.';
        case 'invalid-email':
          return 'Please enter a valid email address.';
        case 'weak-password':
          return 'Password is too weak. Use at least 8 characters with letters and numbers.';
        case 'too-many-requests':
          return 'Too many attempts. Please wait a few minutes and try again.';
        case 'network-request-failed':
          return 'Network error. Please check your internet connection.';
        case 'requires-recent-login':
          return 'For security, please re-enter your password before deleting your account.';
        default:
          return error.message ?? 'Authentication failed (${error.code}).';
      }
    }
    return 'Unable to complete request. Please try again.';
  }

  void dispose() {
    _userDataSubscription?.cancel();
    _authSubscription?.cancel();
  }
}
