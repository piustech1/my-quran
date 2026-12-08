// Production Firebase Realtime Database models designed for cross-device sync
// and future administrator dashboard management.

class UserProfile {
  final String uid;
  final String displayName;
  final String email;
  final String? photoUrl;
  final bool emailVerified;
  final String role;
  final String status;
  final int createdAt;
  final int updatedAt;
  final int lastActiveAt;

  const UserProfile({
    required this.uid,
    required this.displayName,
    required this.email,
    this.photoUrl,
    this.emailVerified = false,
    this.role = 'user',
    this.status = 'active',
    required this.createdAt,
    required this.updatedAt,
    required this.lastActiveAt,
  });

  UserProfile copyWith({
    String? displayName,
    String? email,
    String? photoUrl,
    bool clearPhotoUrl = false,
    bool? emailVerified,
    String? role,
    String? status,
    int? createdAt,
    int? updatedAt,
    int? lastActiveAt,
  }) {
    return UserProfile(
      uid: uid,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      photoUrl: clearPhotoUrl ? null : (photoUrl ?? this.photoUrl),
      emailVerified: emailVerified ?? this.emailVerified,
      role: role ?? this.role,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastActiveAt: lastActiveAt ?? this.lastActiveAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'displayName': displayName,
      'email': email,
      if (photoUrl != null && photoUrl!.isNotEmpty) 'photoUrl': photoUrl,
      'emailVerified': emailVerified,
      'role': role,
      'status': status,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      'lastActiveAt': lastActiveAt,
    };
  }

  factory UserProfile.fromMap(Map<String, dynamic> map, {String fallbackUid = ''}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return UserProfile(
      uid: (map['uid'] as String?) ?? fallbackUid,
      displayName: (map['displayName'] ?? map['name'] ?? '') as String,
      email: (map['email'] as String?) ?? '',
      photoUrl: map['photoUrl'] as String?,
      emailVerified: map['emailVerified'] as bool? ?? false,
      role: (map['role'] as String?) ?? 'user',
      status: (map['status'] as String?) ?? 'active',
      createdAt: (map['createdAt'] as num?)?.toInt() ?? now,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ??
          (map['lastActive'] as num?)?.toInt() ??
          now,
      lastActiveAt: (map['lastActiveAt'] as num?)?.toInt() ??
          (map['lastActive'] as num?)?.toInt() ??
          now,
    );
  }
}

class ReadingProgress {
  final int surahNumber;
  final String surahName;
  final int ayahNumber;
  final int? pageNumber;
  final int? juzNumber;
  final String readerMode;
  final int updatedAt;

  const ReadingProgress({
    required this.surahNumber,
    required this.surahName,
    required this.ayahNumber,
    this.pageNumber,
    this.juzNumber,
    this.readerMode = 'pageTurn',
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'surahNumber': surahNumber,
      'surahName': surahName,
      'ayahNumber': ayahNumber,
      if (pageNumber != null) 'pageNumber': pageNumber,
      if (juzNumber != null) 'juzNumber': juzNumber,
      'readerMode': readerMode,
      'updatedAt': updatedAt,
    };
  }

  /// Legacy UI helper map representation used by existing listeners.
  Map<String, dynamic> toUiMap() {
    return {
      'surah': surahNumber,
      'surahName': surahName,
      'ayah': ayahNumber,
      if (pageNumber != null) 'page': pageNumber,
      if (juzNumber != null) 'juz': juzNumber,
      'readerMode': readerMode,
      'updatedAt': updatedAt,
    };
  }

  factory ReadingProgress.fromMap(Map<String, dynamic> map) {
    final surah = (map['surahNumber'] as num?)?.toInt() ??
        (map['surah'] as num?)?.toInt() ??
        1;
    final ayah = (map['ayahNumber'] as num?)?.toInt() ??
        (map['ayah'] as num?)?.toInt() ??
        1;
    final ts = (map['updatedAt'] as num?)?.toInt() ??
        (map['timestamp'] as num?)?.toInt() ??
        0;
    return ReadingProgress(
      surahNumber: surah.clamp(1, 114),
      surahName: (map['surahName'] as String?) ?? 'Al-Fatiha',
      ayahNumber: ayah < 1 ? 1 : ayah,
      pageNumber:
          (map['pageNumber'] as num?)?.toInt() ?? (map['page'] as num?)?.toInt(),
      juzNumber:
          (map['juzNumber'] as num?)?.toInt() ?? (map['juz'] as num?)?.toInt(),
      readerMode: (map['readerMode'] as String?) ?? 'pageTurn',
      updatedAt: ts,
    );
  }
}

class UserPreferences {
  final double arabicFontSize;
  final double dailyAyahFontSize;
  final bool showTranslation;
  final bool showTransliteration;
  final String translationMode;
  final String reciterId;
  final bool autoPlayNext;
  final String themeMode;
  final String currency;
  final int updatedAt;

  const UserPreferences({
    this.arabicFontSize = 24.0,
    this.dailyAyahFontSize = 26.0,
    this.showTranslation = false,
    this.showTransliteration = true,
    this.translationMode = 'arabicOnly',
    this.reciterId = 'Alafasy_128kbps',
    this.autoPlayNext = true,
    this.themeMode = 'light',
    this.currency = 'USD',
    this.updatedAt = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      'arabicFontSize': arabicFontSize,
      'dailyAyahFontSize': dailyAyahFontSize,
      'showTranslation': showTranslation,
      'showTransliteration': showTransliteration,
      'translationMode': translationMode,
      'reciterId': reciterId,
      'autoPlayNext': autoPlayNext,
      'themeMode': themeMode,
      'currency': currency,
      'updatedAt': updatedAt,
    };
  }

  factory UserPreferences.fromMap(Map<String, dynamic> map) {
    return UserPreferences(
      arabicFontSize: (map['arabicFontSize'] as num?)?.toDouble() ?? 24.0,
      dailyAyahFontSize: (map['dailyAyahFontSize'] as num?)?.toDouble() ?? 26.0,
      showTranslation: map['showTranslation'] as bool? ?? false,
      showTransliteration: map['showTransliteration'] as bool? ?? true,
      translationMode: (map['translationMode'] as String?) ?? 'arabicOnly',
      reciterId: (map['reciterId'] as String?) ?? 'Alafasy_128kbps',
      autoPlayNext: map['autoPlayNext'] as bool? ?? true,
      themeMode: (map['themeMode'] as String?) ?? 'light',
      currency: (map['currency'] as String?) ?? 'USD',
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class PrayerPreferences {
  final Map<String, bool> reminders;
  final String city;
  final String country;
  final double lat;
  final double lon;
  final int updatedAt;

  const PrayerPreferences({
    required this.reminders,
    required this.city,
    required this.country,
    required this.lat,
    required this.lon,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'reminders': reminders,
      'city': city,
      'country': country,
      'lat': lat,
      'lon': lon,
      'updatedAt': updatedAt,
    };
  }

  factory PrayerPreferences.fromMap(Map<String, dynamic> map) {
    final rawReminders = map['reminders'];
    final parsedReminders = <String, bool>{
      'Fajr': true,
      'Sunrise': false,
      'Dhuhr': true,
      'Asr': true,
      'Maghrib': true,
      'Isha': true,
    };
    if (rawReminders is Map) {
      rawReminders.forEach((k, v) {
        if (k != null && v is bool) {
          parsedReminders[k.toString()] = v;
        }
      });
    }
    return PrayerPreferences(
      reminders: parsedReminders,
      city: (map['city'] as String?) ?? 'Kampala',
      country: (map['country'] as String?) ?? 'Uganda',
      lat: (map['lat'] as num?)?.toDouble() ?? 0.3476,
      lon: (map['lon'] as num?)?.toDouble() ?? 32.5825,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class ReadingHistoryEntry {
  final int surahNumber;
  final String surahName;
  final int ayahNumber;
  final int timestamp;

  const ReadingHistoryEntry({
    required this.surahNumber,
    required this.surahName,
    required this.ayahNumber,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() {
    return {
      'surahNumber': surahNumber,
      'surahName': surahName,
      'ayahNumber': ayahNumber,
      'timestamp': timestamp,
    };
  }

  factory ReadingHistoryEntry.fromMap(Map<String, dynamic> map) {
    return ReadingHistoryEntry(
      surahNumber: (map['surahNumber'] as num?)?.toInt() ?? 1,
      surahName: (map['surahName'] as String?) ?? 'Al-Fatiha',
      ayahNumber: (map['ayahNumber'] as num?)?.toInt() ?? 1,
      timestamp: (map['timestamp'] as num?)?.toInt() ?? 0,
    );
  }
}

enum ZakatPaymentStatus {
  idle,
  awaitingVerifiedBackend,
  validating,
  initiating,
  pendingVerification,
  verifiedSuccess,
  failed,
  cancelled,
  expired,
}

class ZakatContributionRecord {
  final String txRef;
  final String? uid;
  final double amount;
  final String currency;
  final ZakatPaymentStatus status;
  final String gateway;
  final String recipientName;
  final int createdAt;
  final int updatedAt;
  final int? verifiedAt;
  final String? failureReason;

  const ZakatContributionRecord({
    required this.txRef,
    this.uid,
    required this.amount,
    required this.currency,
    required this.status,
    required this.gateway,
    required this.recipientName,
    required this.createdAt,
    required this.updatedAt,
    this.verifiedAt,
    this.failureReason,
  });

  Map<String, dynamic> toMap() {
    return {
      'txRef': txRef,
      if (uid != null) 'uid': uid,
      'amount': amount,
      'currency': currency,
      'status': status.name,
      'gateway': gateway,
      'recipientName': recipientName,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      if (verifiedAt != null) 'verifiedAt': verifiedAt,
      if (failureReason != null) 'failureReason': failureReason,
    };
  }

  factory ZakatContributionRecord.fromMap(Map<String, dynamic> map) {
    final statusName = (map['status'] as String?) ?? 'pendingVerification';
    final parsedStatus = ZakatPaymentStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => ZakatPaymentStatus.pendingVerification,
    );
    return ZakatContributionRecord(
      txRef: (map['txRef'] as String?) ?? '',
      uid: map['uid'] as String?,
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      currency: (map['currency'] as String?) ?? 'UGX',
      status: parsedStatus,
      gateway: (map['gateway'] as String?) ?? '',
      recipientName: (map['recipientName'] as String?) ?? '',
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
      verifiedAt: (map['verifiedAt'] as num?)?.toInt(),
      failureReason: map['failureReason'] as String?,
    );
  }
}
