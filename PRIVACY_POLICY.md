# Privacy Policy for My Quran

**Application:** My Quran (`com.piustech.my_quran`)  
**Developer:** PiusTech  
**Last Updated:** December 7, 2026  
**Web Version:** [https://piustech1.github.io/my-quran/](https://piustech1.github.io/my-quran/)

---

## 1. Overview
My Quran is committed to transparency and protecting your privacy. You can use the Quran reader and core features without signing in, or optionally sign in with Firebase Authentication to synchronize your reading progress, bookmarks, and preferences across devices. We never sell personal data to third parties or data brokers.

## 2. Information We Process

### A. Account & Cloud Sync Data (Optional Sign-In)
If you create an account or sign in via Email/Password or Google Sign-In using **Firebase Authentication**, we store under your unique user ID (`uid`):
- Account email address, display name, and optional uploaded profile photo (stored in **Firebase Storage**).
- Reading progress (last read Surah, Ayah, Juz, Page, reader mode), reading history, bookmarked Surahs, and reading/prayer/theme/currency preferences (stored in **Firebase Realtime Database**).

You can sign out at any time from your Profile screen (preserving your synced cloud data for your next login), or permanently delete your account and all associated cloud data directly from **Profile -> Delete Account & Cloud Data**.

### B. App Diagnostics, Analytics & Advertising
- **Firebase Crashlytics & Firebase Analytics:** Collects anonymized crash stack traces, device metadata, and basic interaction events to improve app reliability and performance.
- **Google AdMob & Consent (UMP):** Displays non-intrusive banner, interstitial, and app-open advertisements outside of sacred Quran reading, audio recitation, prayer, authentication, and Zakat screens. On Android, Google Mobile Ads may access the Advertising ID (`com.google.android.gms.permission.AD_ID`) subject to User Messaging Platform (UMP) consent preferences.

### C. Device Permissions
- **Location Data (`ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION` / IP-Based):** Used solely to determine your city and coordinates for accurate local prayer times, Qibla calculation, weather, and regional currency defaults. Never sold or shared for cross-app location tracking.
- **Exact Alarms (`SCHEDULE_EXACT_ALARM`):** Used to trigger Adhan and prayer reminder alerts on time.
- **Notifications (`POST_NOTIFICATIONS`):** Used to deliver prayer reminders, Daily Ayah alerts, and audio playback controls.
- **Foreground Media Service (`FOREGROUND_SERVICE_MEDIA_PLAYBACK`):** Allows uninterrupted Quran audio recitation while the screen is locked or in the background.
- **Network Access (`INTERNET`):** Used for Quranic text/transliteration/audio streams, weather/prayer calculation, Firebase sync, and Google AdMob.

## 3. Local Data Storage
Even when signed out, preferences, cached Quran chapters (Arabic, English translation, Latin transliteration), bookmarks, and recent reading progress are cached locally using Android SharedPreferences for offline access. When you sign out, private session data is isolated and cleared cleanly on the device.

## 4. Third-Party Services & Open APIs
- **Google Firebase:** Authentication, Realtime Database, Storage, Crashlytics, Analytics (`firebase.google.com/support/privacy`).
- **Google AdMob:** Advertising & UMP consent management (`policies.google.com/privacy`).
- **Quran Text & Transliteration:** Open-source CDN endpoints (`cdn.jsdelivr.net/gh/fawazahmed0/quran-api`).
- **Recitation Audio:** Public audio files streamed from `everyayah.com`.
- **Islamic Media & Environmental Data:** `api3.islamhouse.com`, `open-meteo.com`, `ipwho.is`.

## 5. Account & Data Deletion
Registered users can delete their Firebase account and all synchronized Realtime Database data at any time in-app via **Profile -> Delete Account & Cloud Data**, or by emailing `support@piustech.com` from their registered email address.

## 6. Children's Privacy
My Quran is appropriate for general audiences and families. We do not knowingly collect personal registration details from children under 13 without parental consent.

## 7. Contact Us
- **Developer:** PiusTech
- **Email:** support@piustech.com
- **Repository:** [https://github.com/piustech1/my-quran](https://github.com/piustech1/my-quran)
