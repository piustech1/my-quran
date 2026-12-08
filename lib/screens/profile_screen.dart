import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../constants/app_colors.dart';
import '../models/user_profile.dart';
import '../services/firebase_sync_service.dart';
import '../services/storage_service.dart';
import '../services/theme_service.dart';
import '../widgets/user_avatar_widget.dart';
import 'auth/login_screen.dart';
import 'auth/signup_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final StorageService _storage = StorageService();
  final FirebaseSyncService _firebase = FirebaseSyncService();
  final ThemeService _theme = ThemeService();
  final ImagePicker _picker = ImagePicker();

  bool _isBusy = false;

  static const List<String> _supportedCurrencies = [
    'UGX',
    'USD',
    'EUR',
    'GBP',
    'AED',
    'SAR',
  ];

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.plusJakartaSans(color: Colors.white),
        ),
        backgroundColor:
            isError ? const Color(0xFFC0392B) : const Color(0xFF103C30),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Future<void> _pickAndUploadPhoto() async {
    if (!_firebase.isAuthenticated) {
      _showSnack('Sign in with a cloud account to upload a profile photo.',
          isError: true);
      return;
    }

    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 85,
      );
      if (picked == null) return;

      setState(() => _isBusy = true);
      final url = await _firebase.uploadProfilePhoto(File(picked.path));
      if (url != null) {
        final current = _storage.userProfileNotifier.value;
        if (current != null) {
          _storage.userProfileNotifier.value = current.copyWith(photoUrl: url);
        }
        _showSnack('Profile photo updated.');
      }
    } catch (e) {
      _showSnack(FirebaseSyncService.mapAuthErrorMessage(e), isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _editDisplayName(String currentName) async {
    final controller = TextEditingController(text: currentName);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Edit Display Name',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold),
        ),
        content: TextField(
          controller: controller,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            hintText: 'Your name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.deepEmerald,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (newName == null || newName.length < 2) return;

    setState(() => _isBusy = true);
    try {
      await _firebase.updateDisplayName(newName);
      final current = _storage.userProfileNotifier.value;
      if (current != null) {
        _storage.userProfileNotifier.value =
            current.copyWith(displayName: newName);
      }
      _showSnack('Name updated.');
    } catch (e) {
      _showSnack(FirebaseSyncService.mapAuthErrorMessage(e), isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleResendVerification() async {
    setState(() => _isBusy = true);
    try {
      await _firebase.resendEmailVerification();
      _showSnack('Verification email sent. Check your inbox.');
    } catch (e) {
      _showSnack(FirebaseSyncService.mapAuthErrorMessage(e), isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleRefreshVerification() async {
    setState(() => _isBusy = true);
    try {
      final verified = await _firebase.reloadUserAndCheckVerified();
      final current = _storage.userProfileNotifier.value;
      if (current != null) {
        _storage.userProfileNotifier.value =
            current.copyWith(emailVerified: verified);
      }
      _showSnack(
        verified
            ? 'Email address is verified.'
            : 'Email not verified yet. Please click the link in your inbox.',
        isError: !verified,
      );
    } catch (e) {
      _showSnack('Could not refresh status.', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleSignOut() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Sign Out',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold)),
        content: Text(
          'Your cloud bookmarks and Quran reading progress remain safely saved in your account.',
          style: GoogleFonts.plusJakartaSans(fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.deepEmerald,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _isBusy = true);
    await _storage.clearUserSession();
    if (!mounted) return;
    setState(() => _isBusy = false);
    _showSnack('Signed out. Reading continues in Guest mode.');
  }

  Future<void> _handleDeleteAccount() async {
    final user = _firebase.currentUser;
    final hasPasswordProvider = user?.providerData
            .any((p) => p.providerId == 'password') ??
        false;
    final passwordController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Delete Account Permanently',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.bold,
            color: const Color(0xFFC0392B),
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This permanently deletes your My Quran account, profile, synced bookmarks, and cloud reading history. This action cannot be undone.',
              style: GoogleFonts.plusJakartaSans(fontSize: 13.5),
            ),
            if (hasPasswordProvider) ...[
              const SizedBox(height: 14),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm Password',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFC0392B),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete Forever'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isBusy = true);
    try {
      await _firebase.deleteAccountAndData(
        passwordForReauth:
            hasPasswordProvider ? passwordController.text : null,
      );
      await _storage.clearLocalPrivateSession();
      if (!mounted) return;
      _showSnack('Account and cloud data deleted.');
      Navigator.of(context).pop();
    } on FirebaseAuthException catch (e) {
      _showSnack(FirebaseSyncService.mapAuthErrorMessage(e), isError: true);
    } catch (e) {
      _showSnack('Could not delete account: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkBackground : AppColors.lightBackground;
    final cardBg = isDark ? AppColors.darkCard : Colors.white;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Profile & Sync',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.bold,
            color: textPrimary,
          ),
        ),
        centerTitle: true,
      ),
      body: ValueListenableBuilder<UserProfile?>(
        valueListenable: _storage.userProfileNotifier,
        builder: (context, profile, _) {
          final firebaseUser = _firebase.currentUser;
          final isAuthenticated = _firebase.isAuthenticated && firebaseUser != null;
          final displayName = isAuthenticated
              ? (profile?.displayName.isNotEmpty == true
                  ? profile!.displayName
                  : (firebaseUser.displayName ?? 'Reader'))
              : 'Guest Reader';
          final email = isAuthenticated
              ? (profile?.email.isNotEmpty == true
                  ? profile!.email
                  : (firebaseUser.email ?? ''))
              : 'Local-only device progress';
          final photoUrl = isAuthenticated
              ? (profile?.photoUrl ?? firebaseUser.photoURL)
              : null;
          final emailVerified = isAuthenticated &&
              (firebaseUser.emailVerified || (profile?.emailVerified ?? false));

          return Stack(
            children: [
              SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Profile Summary Card
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withOpacity(isDark ? 0.35 : 0.05),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          GestureDetector(
                            onTap: isAuthenticated ? _pickAndUploadPhoto : null,
                            child: Stack(
                              alignment: Alignment.bottomRight,
                              children: [
                                UserAvatarWidget(
                                  photoUrl: photoUrl,
                                  size: 84,
                                  borderColor: AppColors.quranGold,
                                  borderWidth: 2,
                                ),
                                if (isAuthenticated)
                                  Container(
                                    width: 28,
                                    height: 28,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: AppColors.deepEmerald,
                                    ),
                                    child: const Icon(
                                      Icons.camera_alt_rounded,
                                      color: AppColors.quranGold,
                                      size: 15,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  displayName,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    color: textPrimary,
                                  ),
                                ),
                              ),
                              if (isAuthenticated) ...[
                                const SizedBox(width: 6),
                                IconButton(
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                    color: AppColors.accentGoldDark,
                                  ),
                                  onPressed: () =>
                                      _editDisplayName(displayName),
                                ),
                              ],
                            ],
                          ),
                          Text(
                            email,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              color: textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (isAuthenticated)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: emailVerified
                                    ? const Color(0xFF166534).withOpacity(0.12)
                                    : const Color(0xFFD4AF37).withOpacity(0.15),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    emailVerified
                                        ? Icons.verified_rounded
                                        : Icons.mark_email_unread_outlined,
                                    size: 15,
                                    color: emailVerified
                                        ? const Color(0xFF166534)
                                        : const Color(0xFFB8892B),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    emailVerified
                                        ? 'Verified & Cloud Synced'
                                        : 'Email Verification Pending',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: emailVerified
                                          ? const Color(0xFF166534)
                                          : const Color(0xFFB8892B),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.deepEmerald,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 13),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    onPressed: () {
                                      HapticFeedback.lightImpact();
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                            builder: (_) => const LoginScreen()),
                                      );
                                    },
                                    child: Text(
                                      'Sign In',
                                      style: GoogleFonts.plusJakartaSans(
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppColors.deepEmerald,
                                      side: const BorderSide(
                                          color: AppColors.deepEmerald),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 13),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    onPressed: () {
                                      HapticFeedback.lightImpact();
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                            builder: (_) =>
                                                const SignUpScreen()),
                                      );
                                    },
                                    child: Text(
                                      'Create Account',
                                      style: GoogleFonts.plusJakartaSans(
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          if (isAuthenticated && !emailVerified) ...[
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                TextButton(
                                  onPressed: _handleResendVerification,
                                  child: const Text('Resend Email'),
                                ),
                                TextButton(
                                  onPressed: _handleRefreshVerification,
                                  child: const Text('I Verified'),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),

                    // Preferences Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withOpacity(isDark ? 0.35 : 0.05),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Preferences',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ValueListenableBuilder<bool>(
                            valueListenable: _storage.showTransliterationNotifier,
                            builder: (context, showTranslit, _) {
                              return SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                activeColor: AppColors.deepEmerald,
                                title: Text(
                                  'Latin Transliteration in Reader',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary,
                                  ),
                                ),
                                subtitle: Text(
                                  'Show phonetic reading aid alongside verses',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    color: textSecondary,
                                  ),
                                ),
                                value: showTranslit,
                                onChanged: (val) =>
                                    _storage.saveShowTransliteration(val),
                              );
                            },
                          ),
                          const Divider(height: 12),
                          ValueListenableBuilder<ThemeMode>(
                            valueListenable: _theme.themeModeNotifier,
                            builder: (context, mode, _) {
                              return SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                activeColor: AppColors.deepEmerald,
                                title: Text(
                                  'Dark Theme',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary,
                                  ),
                                ),
                                value: mode == ThemeMode.dark,
                                onChanged: (val) => _theme.setTheme(
                                  val ? ThemeMode.dark : ThemeMode.light,
                                ),
                              );
                            },
                          ),
                          const Divider(height: 12),
                          ValueListenableBuilder<String>(
                            valueListenable: _storage.currencyNotifier,
                            builder: (context, currency, _) {
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  'Default Contribution Currency',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary,
                                  ),
                                ),
                                trailing: DropdownButton<String>(
                                  value: _supportedCurrencies.contains(currency)
                                      ? currency
                                      : 'USD',
                                  underline: const SizedBox.shrink(),
                                  items: _supportedCurrencies
                                      .map((c) => DropdownMenuItem(
                                            value: c,
                                            child: Text(c,
                                                style: GoogleFonts.plusJakartaSans(
                                                    fontWeight:
                                                        FontWeight.bold)),
                                          ))
                                      .toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      _storage.saveCurrency(val);
                                    }
                                  },
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    if (isAuthenticated) ...[
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(22),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black
                                  .withOpacity(isDark ? 0.35 : 0.05),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.logout_rounded,
                                  color: AppColors.deepEmerald),
                              title: Text(
                                'Sign Out',
                                style: GoogleFonts.plusJakartaSans(
                                  fontWeight: FontWeight.w600,
                                  color: textPrimary,
                                ),
                              ),
                              onTap: _handleSignOut,
                            ),
                            const Divider(height: 8),
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.delete_forever_rounded,
                                  color: Color(0xFFC0392B)),
                              title: Text(
                                'Delete Account & Cloud Data',
                                style: GoogleFonts.plusJakartaSans(
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFFC0392B),
                                ),
                              ),
                              subtitle: Text(
                                'Permanently remove profile, progress & bookmarks',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: textSecondary,
                                ),
                              ),
                              onTap: _handleDeleteAccount,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_isBusy)
                Container(
                  color: Colors.black38,
                  child: const Center(
                    child: CircularProgressIndicator(color: AppColors.quranGold),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
