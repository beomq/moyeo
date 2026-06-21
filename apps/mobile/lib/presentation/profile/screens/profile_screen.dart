import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/avatar_helper.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  final VoidCallback? onGoToTrips;
  const ProfileScreen({super.key, this.onGoToTrips});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _picker = ImagePicker();
  final _nameController = TextEditingController();
  bool _isSaving = false;
  File? _selectedImage;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      _loadInitialProfile();
      ref.read(myPageStatsProvider.notifier).loadStats();
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _loadInitialProfile() {
    final userId = ref.read(currentUserProvider)?.id;
    if (userId != null) {
      ref.read(profileViewModelProvider.notifier).loadProfile(userId);
    }
  }

  Future<void> _pickAvatarImage(ImageSource source) async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: source,
        maxWidth: 500,
        maxHeight: 500,
        imageQuality: 85,
      );

      if (pickedFile == null) return;

      setState(() {
        _selectedImage = File(pickedFile.path);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('이미지 선택 중 오류 발생: $e')));
      }
    }
  }

  void _showPickerBottomSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library),
                title: const Text('앨범에서 선택'),
                onTap: () {
                  Navigator.pop(context);
                  _pickAvatarImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: const Text('카메라로 촬영'),
                onTap: () {
                  Navigator.pop(context);
                  _pickAvatarImage(ImageSource.camera);
                },
              ),
              if (_selectedImage != null)
                ListTile(
                  leading: const Icon(Icons.delete, color: Colors.red),
                  title: const Text(
                    '선택한 이미지 취소',
                    style: TextStyle(color: Colors.red),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() {
                      _selectedImage = null;
                    });
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _saveProfile(String userId, String currentAvatarUrl) async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('닉네임을 입력해 주세요.')));
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      String? avatarUrl;

      if (_selectedImage != null) {
        final uploadResult = await ref
            .read(profileViewModelProvider.notifier)
            .uploadAvatar(userId: userId, file: _selectedImage!);

        uploadResult.when(
          success: (path) {
            avatarUrl = path;
          },
          failure: (error) {
            throw Exception('아바타 업로드 실패: $error');
          },
        );
      }

      final updateResult = await ref
          .read(profileViewModelProvider.notifier)
          .updateProfile(userId: userId, name: name, avatarUrl: avatarUrl);

      updateResult.when(
        success: (_) {
          setState(() {
            _selectedImage = null;
          });
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('프로필이 저장되었습니다.')));
          }
        },
        failure: (error) {
          throw Exception(error.toString().replaceAll('Exception: ', ''));
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('저장 실패: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  void _showCurrencyPicker(String currentCurrency) {
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null) return;
    const currencies = ['KRW', 'JPY', 'USD', 'EUR', 'CNY', 'TWD'];
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        final colors = AppColors.of(sheetContext);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '기준 통화 선택',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
              ...currencies.map(
                (c) => ListTile(
                  title: Text(
                    c,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight:
                          c == currentCurrency
                              ? FontWeight.bold
                              : FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                  trailing:
                      c == currentCurrency
                          ? Icon(
                            Icons.check_rounded,
                            color: colors.primary,
                            size: 20,
                          )
                          : null,
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    if (c == currentCurrency) return;
                    await ref
                        .read(profileViewModelProvider.notifier)
                        .updateProfile(userId: userId, baseCurrency: c);
                    await ref.read(myPageStatsProvider.notifier).loadStats();
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(profileViewModelProvider);
    final stats = ref.watch(myPageStatsProvider);
    final tripListState = ref.watch(tripListViewModelProvider);
    final userId = ref.watch(currentUserProvider)?.id;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (userId == null) {
      return const Scaffold(body: Center(child: Text('로그인이 필요한 화면입니다.')));
    }

    String activeTripBadge = '활성 여행 없음';
    if (tripListState.runtimeType.toString().contains('Success') ||
        tripListState.toString().startsWith('TripListState.success')) {
      try {
        final trips = (tripListState as dynamic).trips as List<dynamic>;
        final today = DateTime.now();
        final todayMidnight = DateTime(today.year, today.month, today.day);
        final upcoming =
            trips.where((t) {
              final s =
                  DateTime.tryParse((t as dynamic).startDate as String) ??
                  todayMidnight;
              return s.isAfter(todayMidnight) ||
                  s.isAtSameMomentAs(todayMidnight);
            }).toList();
        if (upcoming.isNotEmpty) {
          upcoming.sort(
            (a, b) => ((a as dynamic).startDate as String).compareTo(
              (b as dynamic).startDate as String,
            ),
          );
          final nearestStart =
              DateTime.tryParse(
                (upcoming.first as dynamic).startDate as String,
              ) ??
              todayMidnight;
          final diff = nearestStart.difference(todayMidnight).inDays;
          if (diff == 0) {
            activeTripBadge = 'D-Day 활성 여행 보유';
          } else {
            activeTripBadge = 'D-$diff 활성 여행 보유';
          }
        }
      } catch (_) {}
    }

    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      body: SafeArea(
        child: profileState.when(
          initial: () => const Center(child: LoadingIndicator()),
          loading:
              () => const Center(
                child: LoadingIndicator(message: '프로필을 불러오는 중...'),
              ),
          error:
              (message) => Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      message,
                      style: const TextStyle(color: Colors.red, fontSize: 16),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _loadInitialProfile,
                      child: const Text('다시 시도'),
                    ),
                  ],
                ),
              ),
          success: (profile) {
            if (_nameController.text.isEmpty && !_isSaving) {
              _nameController.text = profile.name ?? '';
            }

            final avatarUrl = profile.avatarUrl;
            final displayName = profile.name ?? profile.email.split('@').first;

            return RefreshIndicator(
              onRefresh: () async {
                _loadInitialProfile();
                await ref.read(myPageStatsProvider.notifier).loadStats();
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24.0,
                  vertical: 16.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'GLOBAL PROFILES',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textLight,
                            letterSpacing: 0.8,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          '마이페이지',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: AppColors.of(context).surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: AppColors.of(
                            context,
                          ).border.withValues(alpha: 0.5),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.02),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Center(
                            child: Stack(
                              children: [
                                CircleAvatar(
                                  radius: 50,
                                  backgroundColor:
                                      AppColors.of(context).background,
                                  backgroundImage:
                                      _selectedImage != null
                                          ? FileImage(_selectedImage!)
                                          : (avatarUrl != null &&
                                                  getAvatarUrl(
                                                    avatarUrl,
                                                  ).isNotEmpty
                                              ? NetworkImage(
                                                    getAvatarUrl(avatarUrl),
                                                  )
                                                  as ImageProvider
                                              : null),
                                  child:
                                      _selectedImage == null &&
                                              (avatarUrl == null ||
                                                  getAvatarUrl(
                                                    avatarUrl,
                                                  ).isEmpty)
                                          ? Text(
                                            displayName.isNotEmpty
                                                ? displayName
                                                    .substring(0, 1)
                                                    .toUpperCase()
                                                : 'U',
                                            style: TextStyle(
                                              fontSize: 32,
                                              fontWeight: FontWeight.bold,
                                              color:
                                                  AppColors.of(
                                                    context,
                                                  ).textPrimary,
                                            ),
                                          )
                                          : null,
                                ),
                                Positioned(
                                  bottom: 0,
                                  right: 0,
                                  child: GestureDetector(
                                    onTap: _showPickerBottomSheet,
                                    child: Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: const BoxDecoration(
                                        color: Colors.black,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.camera_alt,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            displayName,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.of(context).textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            profile.email,
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.of(context).textLight,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      isDark
                                          ? const Color(0xFF1E1E24)
                                          : const Color(0xFFF3F4F6),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '정회원',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color:
                                        isDark
                                            ? AppColors.of(
                                              context,
                                            ).textSecondary
                                            : const Color(0xFF4B5563),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      isDark
                                          ? const Color(0xFF2D2214)
                                          : const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  activeTripBadge,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color:
                                        isDark
                                            ? const Color(0xFFF59E0B)
                                            : const Color(0xFFD97706),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Divider(
                            height: 32,
                            color: AppColors.of(context).border,
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '표시 이름 수정',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.of(context).textSecondary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _nameController,
                                maxLength: 10,
                                style: TextStyle(
                                  color: AppColors.of(context).textPrimary,
                                ),
                                decoration: InputDecoration(
                                  counterText: '',
                                  hintText: '이름을 입력해 주세요',
                                  filled: true,
                                  fillColor:
                                      isDark
                                          ? const Color(0xFF1E1E24)
                                          : const Color(0xFFF9FAFB),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  suffixIcon: Icon(
                                    Icons.people_outline,
                                    color: AppColors.of(context).textLight,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide.none,
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(
                                      color: AppColors.of(context).primary,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _isSaving
                              ? const LoadingIndicator()
                              : SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor:
                                        isDark ? Colors.white : Colors.black,
                                    foregroundColor:
                                        isDark ? Colors.black : Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed:
                                      () =>
                                          _saveProfile(userId, avatarUrl ?? ''),
                                  child: const Text(
                                    '프로필 변경 내역 저장',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.of(context).surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: AppColors.of(
                            context,
                          ).border.withValues(alpha: 0.5),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.02),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ACCUMULATED BUDGET',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textLight,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Expanded(
                                child: Text(
                                  '여행 누적 총 지출',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                              Text(
                                stats.isLoading
                                    ? "..."
                                    : CurrencyUtil.formatAmount(
                                      stats.totalSpending,
                                      stats.baseCurrency,
                                    ),
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '등록된 모든 여행 경비의 합산(기준 통화 환산)',
                            style: TextStyle(
                              fontSize: 10,
                              color: AppColors.textLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.of(context).surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: AppColors.of(
                            context,
                          ).border.withValues(alpha: 0.5),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.02),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '카테고리별 지출 통계',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          stats.isLoading
                              ? const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(12.0),
                                  child: LoadingIndicator(),
                                ),
                              )
                              : (stats.totalSpending == 0
                                  ? const Center(
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 12.0,
                                      ),
                                      child: Text(
                                        '등록된 지출 내역이 없습니다.',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ),
                                  )
                                  : _buildCategoryBreakdown(stats)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.of(context).surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: AppColors.of(
                            context,
                          ).border.withValues(alpha: 0.5),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.02),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '함께한 동행자 목록',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          stats.isLoading
                              ? const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(12.0),
                                  child: LoadingIndicator(),
                                ),
                              )
                              : (stats.companions.isEmpty
                                  ? const Center(
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 12.0,
                                      ),
                                      child: Text(
                                        '아직 등록된 다른 멤버가 없습니다.',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ),
                                  )
                                  : _buildCompanionsList(stats.companions)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    Container(
                      decoration: BoxDecoration(
                        color: AppColors.of(context).surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: AppColors.of(
                            context,
                          ).border.withValues(alpha: 0.5),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.02),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 4,
                            ),
                            title: Text(
                              '다크 모드',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.of(context).textPrimary,
                              ),
                            ),
                            trailing: Switch(
                              value:
                                  ref.watch(themeModeProvider) ==
                                  ThemeMode.dark,
                              onChanged: (isDark) {
                                ref.read(themeModeProvider.notifier).state =
                                    isDark ? ThemeMode.dark : ThemeMode.light;
                              },
                              activeTrackColor: AppColors.of(context).primary,
                              activeThumbColor: Colors.white,
                            ),
                          ),
                          Divider(
                            height: 1,
                            indent: 20,
                            endIndent: 20,
                            color: AppColors.of(context).border,
                          ),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 4,
                            ),
                            title: Text(
                              '기준 통화',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.of(context).textPrimary,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  profile.baseCurrency,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.of(context).primary,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  color: AppColors.of(context).textSecondary,
                                  size: 16,
                                ),
                              ],
                            ),
                            onTap:
                                () => _showCurrencyPicker(profile.baseCurrency),
                          ),
                          Divider(
                            height: 1,
                            indent: 20,
                            endIndent: 20,
                            color: AppColors.of(context).border,
                          ),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 4,
                            ),
                            title: Text(
                              '메인 여정 리스트로 가기',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.of(context).textPrimary,
                              ),
                            ),
                            trailing: const Icon(
                              Icons.arrow_forward_rounded,
                              color:
                                  AppColors
                                      .textSecondary, // 나중에 of(context)로 교체됨
                              size: 16,
                            ),
                            onTap: widget.onGoToTrips,
                          ),
                          const Divider(
                            height: 1,
                            indent: 20,
                            endIndent: 20,
                            color: AppColors.border,
                          ),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 4,
                            ),
                            title: const Text(
                              '로그아웃',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            trailing: const Icon(
                              Icons.logout_rounded,
                              color: AppColors.textSecondary,
                              size: 16,
                            ),
                            onTap: () async {
                              final isDark =
                                  Theme.of(context).brightness ==
                                  Brightness.dark;
                              final confirm = await showDialog<bool>(
                                context: context,
                                builder:
                                    (context) => Dialog(
                                      backgroundColor:
                                          isDark
                                              ? const Color(0xFF161619)
                                              : Colors.white,
                                      elevation: 8,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(28),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 24,
                                          vertical: 28,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            // 상단 경고 그래픽 배지
                                            Container(
                                              width: 56,
                                              height: 56,
                                              decoration: const BoxDecoration(
                                                color: AppColors.dangerLight,
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Center(
                                                child: Icon(
                                                  Icons.logout_rounded,
                                                  color: AppColors.danger,
                                                  size: 28,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 20),
                                            // 타이틀
                                            const Text(
                                              '로그아웃 하시겠습니까?',
                                              style: TextStyle(
                                                fontSize: 18,
                                                fontWeight: FontWeight.w800,
                                                color: AppColors.textPrimary,
                                                letterSpacing: -0.5,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            // 상세 안내 설명문
                                            const Text(
                                              '로그아웃하시면 현재 계정의 여행 정보 동기화가 중단되며 로그인 화면으로 이동합니다.',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: AppColors.textSecondary,
                                                height: 1.5,
                                              ),
                                            ),
                                            const SizedBox(height: 28),
                                            // 하단 버튼 구성
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton(
                                                    onPressed:
                                                        () => Navigator.pop(
                                                          context,
                                                          false,
                                                        ),
                                                    style: OutlinedButton.styleFrom(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            vertical: 14,
                                                          ),
                                                      side: const BorderSide(
                                                        color: Color(
                                                          0xFFE5E7EB,
                                                        ),
                                                        width: 1.5,
                                                      ),
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              16,
                                                            ),
                                                      ),
                                                      foregroundColor:
                                                          AppColors
                                                              .textSecondary,
                                                    ),
                                                    child: const Text(
                                                      '취소',
                                                      style: TextStyle(
                                                        fontSize: 14,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: ElevatedButton(
                                                    onPressed:
                                                        () => Navigator.pop(
                                                          context,
                                                          true,
                                                        ),
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor:
                                                          AppColors.danger,
                                                      foregroundColor:
                                                          Colors.white,
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            vertical: 14,
                                                          ),
                                                      elevation: 0,
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              16,
                                                            ),
                                                      ),
                                                    ),
                                                    child: const Text(
                                                      '로그아웃',
                                                      style: TextStyle(
                                                        fontSize: 14,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                              );
                              if (confirm == true) {
                                final result =
                                    await ref
                                        .read(authRepositoryProvider)
                                        .signOut();

                                result.when(
                                  success: (_) {
                                    if (context.mounted) {
                                      context.go('/login');
                                    }
                                  },
                                  failure: (error) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            error.toString().replaceAll(
                                              'Exception: ',
                                              '',
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildCategoryBreakdown(MyPageStats stats) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final List<Map<String, dynamic>> items = [];
    final categoryColors = {
      '식비': const Color(0xFFEF4444),
      '쇼핑': const Color(0xFF10B981),
      '교통': const Color(0xFF3B82F6),
      '숙박': const Color(0xFFEC4899),
      '기타': const Color(0xFF9CA3AF),
    };

    stats.categorySpending.forEach((key, val) {
      final percentage =
          stats.totalSpending > 0
              ? (val / stats.totalSpending * 100).round()
              : 0;
      items.add({'category': key, 'amount': val, 'percentage': percentage});
    });

    items.sort(
      (a, b) => (b['amount'] as double).compareTo(a['amount'] as double),
    );

    return Column(
      children:
          items.map((item) {
            final category = item['category'] as String;
            final amount = item['amount'] as double;
            final percentage = item['percentage'] as int;
            final color = categoryColors[category] ?? const Color(0xFF9CA3AF);

            return Padding(
              padding: const EdgeInsets.only(bottom: 14.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        category,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '${CurrencyUtil.formatAmount(amount, stats.baseCurrency)} ($percentage%)',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? const Color(0xFF1E1E24)
                              : const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: AppColors.of(
                          context,
                        ).border.withValues(alpha: 0.5),
                      ),
                    ),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: percentage / 100.0,
                      child: Container(
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
    );
  }

  Widget _buildCompanionsList(List<CompanionInfo> companions) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children:
          companions.map((comp) {
            return Container(
              padding: const EdgeInsets.symmetric(vertical: 10.0),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: AppColors.border,
                    width: 0.5,
                    style: BorderStyle.solid,
                  ),
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: AppColors.background,
                    backgroundImage:
                        comp.avatarUrl != null &&
                                getAvatarUrl(comp.avatarUrl!).isNotEmpty
                            ? NetworkImage(getAvatarUrl(comp.avatarUrl!))
                                as ImageProvider
                            : null,
                    child:
                        comp.avatarUrl == null ||
                                getAvatarUrl(comp.avatarUrl!).isEmpty
                            ? Text(
                              comp.name.isNotEmpty
                                  ? comp.name.substring(0, 1).toUpperCase()
                                  : 'U',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            )
                            : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          comp.name,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '함께한 여행: ${comp.trips.join(", ")}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textLight,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? const Color(0xFF14202D)
                              : const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${comp.count}회',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color:
                            isDark
                                ? const Color(0xFF60A5FA)
                                : const Color(0xFF1D4ED8),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
    );
  }
}

// getAvatarUrl helper imported from avatar_helper.dart
