import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_colors.dart';
import '../constants/surah_data.dart';
import '../models/ayah.dart';
import '../services/audio_service.dart';
import '../services/quran_api_service.dart';
import '../services/storage_service.dart';
import '../widgets/audio_frequency_wave.dart';
import '../widgets/ayah_card.dart';
import '../widgets/bismillah_banner.dart';
import '../widgets/mufta_header.dart';
import '../widgets/page_turn_view.dart';

enum ReaderMode {
  pageTurn, // 3D Book Page-Turning Mode
  verseList, // Clean vertical scroll study mode
}

class ReaderScreen extends StatefulWidget {
  final SurahMeta surah;
  final int? initialAyah;
  final String? initialReaderMode;

  const ReaderScreen({
    super.key,
    required this.surah,
    this.initialAyah,
    this.initialReaderMode,
  });

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final QuranApiService _apiService = QuranApiService();
  final StorageService _storage = StorageService();
  final QuranAudioService _audioService = QuranAudioService();
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _ayahKeys = {};

  List<Ayah> _ayahs = [];
  bool _isLoading = true;
  String? _errorMessage;

  ReaderMode _readerMode = ReaderMode.pageTurn;
  double _arabicFontSize = 24.0;
  TranslationMode _translationMode = TranslationMode.arabicOnly;
  bool _showTransliteration = true;
  bool _isBookmarked = false;
  late SurahMeta _activeSurah;
  bool _hasUserScrolledList = false;

  @override
  void initState() {
    super.initState();
    _activeSurah = widget.surah;
    if (widget.initialReaderMode == 'verseList') {
      _readerMode = ReaderMode.verseList;
    }
    _loadPreferences();
    _fetchAyahs();

    // Auto-scroll to active playing ayah when in verse list mode
    _audioService.currentPlayingAyah.addListener(_handleAudioAyahChange);
    // Listen to Surah changes when continuous recitation advances to next Surah
    _audioService.currentPlayingSurah.addListener(_handleAudioSurahChange);

    // Track scroll position to auto-persist reading progress as the user scrolls
    _scrollController.addListener(_handleUserScroll);
  }

  Timer? _scrollDebounceTimer;

  GlobalKey _getAyahKey(int verseNumber) {
    return _ayahKeys.putIfAbsent(verseNumber, () => GlobalKey());
  }

  int _detectVisibleVerseInList() {
    if (_ayahs.isEmpty) return 1;
    final headerCutoff = MediaQuery.of(context).padding.top + 156.0;
    int? bestVerse;
    double bestDistance = double.infinity;

    for (final entry in _ayahKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null || !ctx.mounted) continue;
      final renderObject = ctx.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.attached) continue;
      final topY = renderObject.localToGlobal(Offset.zero).dy;
      final bottomY = topY + renderObject.size.height;
      if (bottomY <= headerCutoff) continue;

      final distance = (topY - headerCutoff).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        bestVerse = entry.key;
      }
    }

    if (bestVerse != null) return bestVerse;

    final offset = _scrollController.hasClients ? _scrollController.offset : 0.0;
    final avgHeight = _estimatedAyahExtent();
    final idx = ((offset - 40.0) / avgHeight).floor().clamp(0, _ayahs.length - 1);
    return _ayahs[idx].verse;
  }

  double _estimatedAyahExtent() {
    double base = 140.0 + (_arabicFontSize - 24.0) * 2.5;
    if (_showTransliteration) base += 54.0;
    if (_translationMode != TranslationMode.arabicOnly) base += 68.0;
    return base;
  }

  void _scrollToAyah(int targetVerse, {bool animate = true}) {
    if (!mounted || _readerMode != ReaderMode.verseList) return;
    final keyCtx = _ayahKeys[targetVerse]?.currentContext;
    if (keyCtx != null && keyCtx.mounted) {
      Scrollable.ensureVisible(
        keyCtx,
        duration: animate ? const Duration(milliseconds: 420) : Duration.zero,
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
      return;
    }

    if (!_scrollController.hasClients || _ayahs.isEmpty) return;
    final index = _ayahs.indexWhere((a) => a.verse == targetVerse);
    if (index < 0) return;

    final estimatedOffset = (index * _estimatedAyahExtent())
        .clamp(0.0, _scrollController.position.maxScrollExtent);
    if (animate) {
      _scrollController.animateTo(
        estimatedOffset,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      ).then((_) {
        if (!mounted) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final resolved = _ayahKeys[targetVerse]?.currentContext;
          if (resolved != null && resolved.mounted) {
            Scrollable.ensureVisible(
              resolved,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              alignment: 0.08,
            );
          }
        });
      });
    } else {
      _scrollController.jumpTo(estimatedOffset);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final resolved = _ayahKeys[targetVerse]?.currentContext;
        if (resolved != null && resolved.mounted) {
          Scrollable.ensureVisible(
            resolved,
            duration: Duration.zero,
            alignment: 0.08,
          );
        }
      });
    }
  }

  void _handleUserScroll() {
    if (_readerMode != ReaderMode.verseList ||
        !_scrollController.hasClients ||
        _ayahs.isEmpty ||
        !_hasUserScrolledList) {
      return;
    }
    _scrollDebounceTimer?.cancel();
    _scrollDebounceTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted || !_scrollController.hasClients || _ayahs.isEmpty) return;
      final visibleVerse = _detectVisibleVerseInList();
      _storage.saveLastRead(
        surahNumber: _activeSurah.number,
        surahName: _activeSurah.englishName,
        ayahNumber: visibleVerse,
        readerMode: 'verseList',
        recordHistory: true,
      );
    });
  }

  void _handleAudioSurahChange() async {
    final playingSurahNum = _audioService.currentPlayingSurah.value;
    if (playingSurahNum != null && playingSurahNum != _activeSurah.number) {
      final newSurah = kAllSurahs.firstWhere(
        (s) => s.number == playingSurahNum,
        orElse: () => kAllSurahs[playingSurahNum - 1],
      );
      final bookmarked = await _storage.isBookmarked(newSurah.number);
      if (mounted) {
        setState(() {
          _activeSurah = newSurah;
          _isBookmarked = bookmarked;
          _ayahKeys.clear();
        });
        _fetchAyahs(newSurah.number);
      }
    }
  }

  void _handleAudioAyahChange() {
    final playingAyah = _audioService.currentPlayingAyah.value;
    if (playingAyah != null) {
      _storage.saveLastRead(
        surahNumber: _activeSurah.number,
        surahName: _activeSurah.englishName,
        ayahNumber: playingAyah,
        readerMode: _readerMode == ReaderMode.pageTurn ? 'pageTurn' : 'verseList',
        recordHistory: true,
      );
      if (_readerMode == ReaderMode.verseList && _scrollController.hasClients) {
        _scrollToAyah(playingAyah, animate: true);
      }
    }
  }

  @override
  void dispose() {
    _scrollDebounceTimer?.cancel();
    _scrollController.removeListener(_handleUserScroll);
    _audioService.currentPlayingAyah.removeListener(_handleAudioAyahChange);
    _audioService.currentPlayingSurah.removeListener(_handleAudioSurahChange);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadPreferences() async {
    final size = await _storage.getArabicFontSize();
    final modeStr = await _storage.getTranslationMode();
    final transliteration = await _storage.getShowTransliteration();
    final bookmarked = await _storage.isBookmarked(_activeSurah.number);
    TranslationMode mode;
    switch (modeStr) {
      case 'englishOnly':
        mode = TranslationMode.englishOnly;
        break;
      case 'arabicAndEnglish':
        mode = TranslationMode.arabicAndEnglish;
        break;
      default:
        mode = TranslationMode.arabicOnly;
        break;
    }

    if (mounted) {
      setState(() {
        _arabicFontSize = size;
        _translationMode = mode;
        _showTransliteration = transliteration;
        _isBookmarked = bookmarked;
      });
    }
  }

  Future<void> _fetchAyahs([int? targetSurahNumber]) async {
    final surahNum = targetSurahNumber ?? _activeSurah.number;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final data = await _apiService.getChapterAyahs(surahNum);
      if (mounted) {
        setState(() {
          _ayahs = data;
          _isLoading = false;
        });

        final targetAyah =
            surahNum == widget.surah.number ? widget.initialAyah : null;
        if (targetAyah != null && targetAyah > 1) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_readerMode == ReaderMode.verseList) {
              _scrollToAyah(targetAyah, animate: false);
            }
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage =
              'Could not load verses. Check your internet connection.';
        });
      }
    }
  }

  void _showReciterSelectionModal() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(28),
              topRight: Radius.circular(28),
            ),
            border: Border.all(color: border, width: 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Select Reciter (Qari)',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ...QuranAudioService.availableReciters.map((reciter) {
                final isSelected =
                    _audioService.selectedReciter.id == reciter.id;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    onTap: () {
                      _audioService.setReciter(reciter);
                      setState(() {});
                      Navigator.of(context).pop();
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.warmGold.withOpacity(0.18)
                            : (isDark
                                ? AppColors.darkSurfaceSubtle
                                : AppColors.lightSurfaceSubtle),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: Image.asset(
                              reciter.imageAsset,
                              width: 42,
                              height: 42,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const CircleAvatar(
                                radius: 21,
                                backgroundColor: AppColors.forestGreen,
                                child: Icon(Icons.mic_rounded,
                                    color: Colors.white, size: 20),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  reciter.name,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: isSelected
                                        ? AppColors.accentGoldDark
                                        : textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  reciter.description,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    color: textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isSelected)
                            const Icon(Icons.check_circle_rounded,
                                color: AppColors.accentGold, size: 22),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }

  void _showSettingsModal() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(28),
                  topRight: Radius.circular(28),
                ),
                border: Border.all(color: border, width: 1),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Reading Preferences',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: textPrimary,
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: textSecondary),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Arabic Font Size Slider
                  Text(
                    'Arabic Font Size: ${_arabicFontSize.toInt()} pt',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      color: textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: AppColors.accentGold,
                      inactiveTrackColor: AppColors.accentGold.withOpacity(0.2),
                      thumbColor: AppColors.accentGold,
                    ),
                    child: Slider(
                      value: _arabicFontSize,
                      min: 18.0,
                      max: 38.0,
                      divisions: 10,
                      onChanged: (val) {
                        setModalState(() => _arabicFontSize = val);
                        setState(() => _arabicFontSize = val);
                        _storage.saveArabicFontSize(val);
                      },
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Show Translation Switch
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Show English Translation',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          color: textPrimary,
                        ),
                      ),
                      Switch(
                        value: _translationMode != TranslationMode.arabicOnly,
                        activeColor: AppColors.accentGold,
                        onChanged: (val) {
                          final newMode = val
                              ? TranslationMode.arabicAndEnglish
                              : TranslationMode.arabicOnly;
                          setModalState(() => _translationMode = newMode);
                          setState(() => _translationMode = newMode);
                          _storage.saveTranslationMode(newMode.name);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Show Transliteration Switch
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Show Latin Transliteration',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          color: textPrimary,
                        ),
                      ),
                      Switch(
                        value: _showTransliteration,
                        activeColor: AppColors.accentGold,
                        onChanged: (val) {
                          setModalState(() => _showTransliteration = val);
                          setState(() => _showTransliteration = val);
                          _storage.saveShowTransliteration(val);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Auto Play Next Ayah Switch
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Continuous Recitation Auto-Play',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          color: textPrimary,
                        ),
                      ),
                      Switch(
                        value: _audioService.autoPlayNext,
                        activeColor: AppColors.accentGold,
                        onChanged: (val) {
                          setModalState(() => _audioService.autoPlayNext = val);
                          setState(() => _audioService.autoPlayNext = val);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkBackground : AppColors.lightBackground;
    final topPadding = MediaQuery.of(context).padding.top;
    final headerHeight = topPadding + 154.0;

    return Scaffold(
      backgroundColor: const Color(0xFF0D2F1F),
      body: Stack(
        children: [
          // 1. HD 4K Arabesque Mufta Dome Header with Golden Audio Frequency Wave
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _buildCurvedHeader(context),
          ),

          // 2. Main Reader Body with Curved Top Arch (curves over Mufta backdrop)
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(top: headerHeight - 14),
              child: Container(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(32),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(isDark ? 0.40 : 0.12),
                      blurRadius: 16,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: _buildBody(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurvedHeader(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final headerHeight = topPadding + 148.0;

    return MuftaHeader(
      height: headerHeight,
      padding: EdgeInsets.only(
        top: topPadding + 4,
        left: 10,
        right: 10,
        bottom: 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Top Row: Back button, Surah English & Arabic titles, Reciter avatar, Play/Pause, Menu
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded,
                    size: 20, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),

              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _activeSurah.englishName,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _activeSurah.name,
                          style: GoogleFonts.amiri(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.warmGold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_activeSurah.revelationType} • ${_activeSurah.numberOfAyahs} Ayahs',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        color: Colors.white.withOpacity(0.8),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),

              // Reciter Avatar button
              ValueListenableBuilder<Reciter>(
                valueListenable: _audioService.selectedReciterNotifier,
                builder: (context, reciter, _) {
                  return Tooltip(
                    message: 'Select Reciter: ${reciter.name}',
                    child: InkWell(
                      onTap: _showReciterSelectionModal,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border:
                              Border.all(color: AppColors.warmGold, width: 1.5),
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            reciter.imageAsset,
                            width: 28,
                            height: 28,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const CircleAvatar(
                              radius: 14,
                              backgroundColor: AppColors.forestGreenSurface,
                              child: Icon(Icons.person,
                                  size: 16, color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 4),

              // Audio Play / Pause in header
              ValueListenableBuilder<bool>(
                valueListenable: _audioService.isPlayingNotifier,
                builder: (context, isPlaying, _) {
                  return IconButton(
                    icon: Icon(
                      isPlaying
                          ? Icons.pause_circle_filled_rounded
                          : Icons.play_circle_filled_rounded,
                      color: AppColors.warmGold,
                      size: 28,
                    ),
                    tooltip: isPlaying ? 'Pause Recitation' : 'Play Surah',
                    onPressed: () {
                      if (isPlaying) {
                        _audioService.pause();
                      } else {
                        if (_audioService.currentPlayingSurah.value ==
                                _activeSurah.number &&
                            _audioService.isPaused) {
                          _audioService.resume();
                        } else {
                          _audioService.playAyah(
                            surahNumber: _activeSurah.number,
                            ayahNumber: 1,
                            maxVerses: _activeSurah.numberOfAyahs,
                          );
                        }
                      }
                    },
                  );
                },
              ),

              // Glassmorphic Options Dropdown Menu Button
              InkWell(
                onTap: _showReaderOptionsMenu,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.more_horiz_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),

          const SizedBox(height: 6),

          // 2. Audio Frequency Visualizer Wave in golden curves (animates when reciting)
          AudioFrequencyWave(totalVerses: _activeSurah.numberOfAyahs),

          const SizedBox(height: 8),

          // 3. Clean Reading Modes Row: [ Arabic Only ] [ English Only ] [ Ar + En ] [ Translit ]
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildTranslationSegment(
                    'Arabic Only', TranslationMode.arabicOnly),
                const SizedBox(width: 6),
                _buildTranslationSegment(
                    'English Only', TranslationMode.englishOnly),
                const SizedBox(width: 6),
                _buildTranslationSegment(
                    'Ar + En', TranslationMode.arabicAndEnglish),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () {
                    final next = !_showTransliteration;
                    setState(() => _showTransliteration = next);
                    _storage.saveShowTransliteration(next);
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: _showTransliteration
                          ? AppColors.warmGold
                          : Colors.white.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      'Translit',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: _showTransliteration
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: _showTransliteration
                            ? const Color(0xFF143825)
                            : Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTranslationSegment(String label, TranslationMode mode) {
    final isActive = _translationMode == mode;
    return InkWell(
      onTap: () => _setTranslationMode(mode),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: isActive ? AppColors.warmGold : Colors.white.withOpacity(0.12),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11,
            fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
            color: isActive ? const Color(0xFF143825) : Colors.white,
          ),
        ),
      ),
    );
  }

  void _setTranslationMode(TranslationMode mode) {
    setState(() => _translationMode = mode);
    _storage.saveTranslationMode(mode.name);
  }

  void _showReaderOptionsMenu() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(28),
              topRight: Radius.circular(28),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withOpacity(0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Reading & Display Options',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 16),

              // View Mode: 3D Book Page vs Vertical List
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  _readerMode == ReaderMode.pageTurn
                      ? Icons.menu_book_rounded
                      : Icons.view_headline_rounded,
                  color: AppColors.warmGold,
                ),
                title: Text(
                  _readerMode == ReaderMode.pageTurn
                      ? 'Switch to Vertical Study List'
                      : 'Switch to 3D Mushaf Page Turn',
                  style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w600, color: textPrimary),
                ),
                subtitle: Text(
                  _readerMode == ReaderMode.pageTurn
                      ? 'Currently in authentic 3D Mushaf Book'
                      : 'Currently in vertical list mode',
                  style: GoogleFonts.plusJakartaSans(
                      fontSize: 12, color: textSecondary),
                ),
                onTap: () {
                  setState(() {
                    _readerMode = _readerMode == ReaderMode.pageTurn
                        ? ReaderMode.verseList
                        : ReaderMode.pageTurn;
                  });
                  Navigator.of(context).pop();
                },
              ),

              // Bookmark
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  _isBookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: AppColors.warmGold,
                ),
                title: Text(
                  _isBookmarked ? 'Remove Bookmark' : 'Bookmark this Surah',
                  style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w600, color: textPrimary),
                ),
                onTap: () async {
                  final newStatus =
                      await _storage.toggleBookmark(_activeSurah.number);
                  if (mounted) {
                    setState(() => _isBookmarked = newStatus);
                  }
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),

              // Reciter selection
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.record_voice_over_rounded,
                    color: AppColors.warmGold),
                title: Text('Change Reciter (Qari)',
                    style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w600, color: textPrimary)),
                subtitle: Text(_audioService.selectedReciter.name,
                    style: GoogleFonts.plusJakartaSans(
                        fontSize: 12, color: textSecondary)),
                onTap: () {
                  Navigator.of(context).pop();
                  _showReciterSelectionModal();
                },
              ),

              // Font & Audio Preferences
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading:
                    const Icon(Icons.tune_rounded, color: AppColors.warmGold),
                title: Text('Font Size & Recitation Prefs',
                    style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w600, color: textPrimary)),
                onTap: () {
                  Navigator.of(context).pop();
                  _showSettingsModal();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: AppColors.accentGold),
            const SizedBox(height: 16),
            Text(
              'Loading Surah ${_activeSurah.englishName}...',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                color: Theme.of(context).brightness == Brightness.dark
                    ? AppColors.darkTextSecondary
                    : AppColors.lightTextSecondary,
              ),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded,
                  size: 48, color: AppColors.accentGold),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accentGold,
                  foregroundColor: AppColors.lightPillButton,
                ),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try Again'),
                onPressed: _fetchAyahs,
              ),
            ],
          ),
        ),
      );
    }

    // 1. Authentic Mushaf Book Page-Turn Mode (3D Open/Curl Transition)
    if (_readerMode == ReaderMode.pageTurn) {
      return PageTurnView(
        ayahs: _ayahs,
        surahNameArabic: _activeSurah.name,
        surahNameEnglish: _activeSurah.englishName,
        surahNumber: _activeSurah.number,
        numberOfAyahs: _activeSurah.numberOfAyahs,
        arabicFontSize: _arabicFontSize,
        translationMode: _translationMode,
        showTransliteration: _showTransliteration,
        initialAyah: widget.initialAyah,
      );
    }

    // 2. Study Mode (Clean Vertical Scroll with Ayah Cards)
    return ValueListenableBuilder<int?>(
      valueListenable: _audioService.currentPlayingAyah,
      builder: (context, playingAyah, _) {
        return Listener(
          onPointerDown: (_) => _hasUserScrolledList = true,
          child: ListView.builder(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.only(top: 8, bottom: 120),
            itemCount: _ayahs.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return BismillahBanner(surahNumber: _activeSurah.number);
              }

              final ayah = _ayahs[index - 1];
              final isCurrentPlaying = playingAyah == ayah.verse;

              return AyahCard(
                key: _getAyahKey(ayah.verse),
                ayah: ayah,
                arabicFontSize: _arabicFontSize,
                showTranslation: _translationMode != TranslationMode.arabicOnly,
                showTransliteration: _showTransliteration,
                isPlaying: isCurrentPlaying,
                onPlay: () {
                  _storage.saveLastRead(
                    surahNumber: _activeSurah.number,
                    surahName: _activeSurah.englishName,
                    ayahNumber: ayah.verse,
                    readerMode: 'verseList',
                    recordHistory: true,
                  );
                  if (isCurrentPlaying &&
                      _audioService.isPlayingNotifier.value) {
                    _audioService.pause();
                  } else if (isCurrentPlaying &&
                      !_audioService.isPlayingNotifier.value) {
                    _audioService.resume();
                  } else {
                    _audioService.playAyah(
                      surahNumber: _activeSurah.number,
                      ayahNumber: ayah.verse,
                      maxVerses: _activeSurah.numberOfAyahs,
                    );
                  }
                },
              );
            },
          ),
        );
      },
    );
  }
}
