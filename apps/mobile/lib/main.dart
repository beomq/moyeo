import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:firebase_core/firebase_core.dart';
import 'core/util/push_notification_helper.dart';

import 'core/config.dart';
import 'core/theme/app_theme.dart';
import 'core/util/go_router_refresh_stream.dart';
import 'core/di/injection_container.dart';
import 'core/util/result.dart';
import 'core/util/avatar_helper.dart';
import 'data/providers/auth_provider.dart';
import 'presentation/common_widgets/custom_button.dart';
import 'presentation/common_widgets/app_card.dart';
import 'presentation/common_widgets/app_logo.dart';
import 'presentation/common_widgets/loading_indicator.dart';
import 'presentation/common_widgets/custom_dropdown.dart';
import 'presentation/trips/viewmodels/trip_list_viewmodel.dart';
import 'presentation/trips/viewmodels/trip_list_state.dart';
import 'presentation/trips/screens/trip_workspace_screen.dart';
import 'presentation/notification/viewmodels/notification_viewmodel.dart';
import 'presentation/notification/screens/notification_screen.dart';
import 'presentation/profile/screens/profile_screen.dart';
import 'presentation/trips/screens/trip_schedule_detail_screen.dart';
import 'presentation/trips/screens/add_schedule_screen.dart';
import 'presentation/trips/screens/add_expense_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // .env 파일 에셋 로드
  await dotenv.load(fileName: ".env");

  // 환경 변수 검증
  Config.validate();

  // Supabase 초기화
  await Supabase.initialize(
    url: Config.supabaseUrl,
    publishableKey: Config.supabaseAnonKey,
  );

  // Firebase 초기화 (FCM)
  try {
    await Firebase.initializeApp();
    await PushNotificationHelper.initialize();
  } catch (e) {
    debugPrint('Firebase/FCM initialization skipped or failed: $e');
  }

  // 의존성 주입 (DI) 초기화
  await initDI();

  // 카카오 SDK 초기화 (카카오 로그인 사용 시 설정값 체크 후 활성화)
  if (Config.kakaoNativeAppKey.isNotEmpty &&
      Config.kakaoNativeAppKey != "YOUR_KAKAO_NATIVE_APP_KEY") {
    KakaoSdk.init(nativeAppKey: Config.kakaoNativeAppKey);
  }

  runApp(const ProviderScope(child: MyApp()));
}

// GoRouter 라우터 설정
final _router = GoRouter(
  initialLocation: '/',
  // 세션 변화(딥링크 OAuth 콜백 포함) 시 redirect 재평가
  refreshListenable: GoRouterRefreshStream(
    Supabase.instance.client.auth.onAuthStateChange,
  ),
  // 인증 가드: 세션 없이는 보호 경로 진입 차단, 세션 생기면 로그인 화면에서 자동 진입
  redirect: (context, state) {
    final loggedIn = Supabase.instance.client.auth.currentSession != null;
    final loc = state.matchedLocation;
    final atLogin = loc == '/login';
    final atSplash = loc == '/';

    // 스플래시는 콜드스타트 세션 복원을 자체 처리하므로 통과
    if (atSplash) return null;
    // 미로그인 상태로 보호 경로 접근 → 로그인 페이지
    if (!loggedIn && !atLogin) return '/login';
    // 로그인 상태에서 로그인 페이지 → 여행 목록
    if (loggedIn && atLogin) return '/trips';
    return null;
  },
  routes: [
    GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
    GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
    GoRoute(
      path: '/notifications',
      builder: (context, state) => const NotificationScreen(),
    ),
    GoRoute(
      path: '/profile',
      builder: (context, state) => const ProfileScreen(),
    ),
    GoRoute(
      path: '/trips',
      builder: (context, state) => const TripListScreen(),
      routes: [
        GoRoute(
          path: ':tripId',
          builder: (context, state) {
            final tripId = state.pathParameters['tripId']!;
            return TripWorkspaceScreen(tripId: tripId);
          },
          routes: [
            GoRoute(
              path: 'schedule/add',
              builder: (context, state) {
                final tripId = state.pathParameters['tripId']!;
                final day = state.uri.queryParameters['day'] ?? '';
                return AddScheduleScreen(
                  tripId: tripId,
                  initialDay: day,
                );
              },
            ),
            GoRoute(
              path: 'schedule/:scheduleId',
              builder: (context, state) {
                final tripId = state.pathParameters['tripId']!;
                final scheduleId = state.pathParameters['scheduleId']!;
                return TripScheduleDetailScreen(
                  tripId: tripId,
                  scheduleId: scheduleId,
                );
              },
            ),
            GoRoute(
              path: 'expense/add',
              builder: (context, state) {
                final tripId = state.pathParameters['tripId']!;
                final scheduleId = state.uri.queryParameters['scheduleId'];
                return AddExpenseScreen(
                  tripId: tripId,
                  scheduleId: scheduleId,
                );
              },
            ),
          ],
        ),
      ],
    ),
  ],
);

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    AppColors.globalThemeMode = themeMode;

    return MaterialApp.router(
      title: 'Moyeo',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      routerConfig: _router,
    );
  }
}

// 1. 스플래시 화면
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    await Future.delayed(const Duration(milliseconds: 400)); // 로고 노출용 최소 딜레이
    if (!mounted) return;

    final session = Supabase.instance.client.auth.currentSession;
    if (session != null) {
      context.go('/trips');
    } else {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const AppLogo(size: 92),
            const SizedBox(height: 14),
            Text(
              '메이트와 함께하는 스마트한 여행',
              style: TextStyle(fontSize: 14, color: colors.textSecondary),
            ),
            const SizedBox(height: 36),
            const LoadingIndicator(),
          ],
        ),
      ),
    );
  }
}

// 2. 로그인 화면
class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authRepository = ref.watch(authRepositoryProvider);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              const Center(child: AppLogo(size: 96)),
              const SizedBox(height: 14),
              Center(
                child: Text(
                  '일정, 경비, 사진을 멤버들과 실시간 공유하세요',
                  style: TextStyle(
                    fontSize: 14,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
              const Spacer(),
              // 카카오 로그인 공통 버튼
              CustomButton.kakao(
                text: '카카오톡으로 시작하기',
                onPressed: () async {
                  final result = await authRepository.signInWithKakao();

                  // Result 패턴을 통해 컴파일 타임 안전성 확보
                  result.when(
                    success: (_) async {
                      await PushNotificationHelper.registerOnLogin();
                      if (context.mounted) {
                        context.go('/trips');
                      }
                    },
                    failure: (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              error.toString().replaceAll('Exception: ', ''),
                            ),
                          ),
                        );
                      }
                    },
                  );
                },
              ),
              const SizedBox(height: 12),
              // 구글 로그인 공통 버튼
              CustomButton.google(
                text: 'Google 계정으로 시작하기',
                onPressed: () async {
                  final result = await authRepository.signInWithGoogle();

                  result.when(
                    success: (_) async {
                      await PushNotificationHelper.registerOnLogin();
                      if (context.mounted) {
                        context.go('/trips');
                      }
                    },
                    failure: (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              error.toString().replaceAll('Exception: ', ''),
                            ),
                          ),
                        );
                      }
                    },
                  );
                },
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

class TripListScreen extends ConsumerStatefulWidget {
  const TripListScreen({super.key});

  @override
  ConsumerState<TripListScreen> createState() => _TripListScreenState();
}

class _TripListScreenState extends ConsumerState<TripListScreen> {
  int _currentTabIndex = 0;
  List<TripMember>? _mainTripMembers;
  String? _loadedTripId;

  void _loadMainTripMembers(String tripId) async {
    if (_loadedTripId == tripId) return;
    _loadedTripId = tripId;

    try {
      final List<dynamic> memberRows = await Supabase.instance.client
          .from('trip_members')
          .select('*, profiles(name, email, avatar_url)')
          .eq('trip_id', tripId)
          .eq('status', 'accepted');

      // 아바타 경로 수집 및 정규화
      final List<String> avatarPaths = [];
      for (final row in memberRows) {
        final profile = row['profiles'] as Map<String, dynamic>?;
        final rawAvatar = profile?['avatar_url'] as String?;
        final norm = normalizeAvatarPath(rawAvatar);
        if (norm != null) {
          avatarPaths.add(norm);
        }
      }

      // 서명 URL 생성
      final Map<String, String> signedUrls = {};
      if (avatarPaths.isNotEmpty) {
        try {
          final List<SignedUrl> signedList = await Supabase.instance.client.storage
              .from('trip-assets')
              .createSignedUrls(avatarPaths.toSet().toList(), 60 * 60 * 24);
          for (final item in signedList) {
            signedUrls[item.path] = item.signedUrl;
          }
        } catch (_) {}
      }

      final List<TripMember> members = [];
      for (final row in memberRows) {
        final profile = row['profiles'] as Map<String, dynamic>?;
        final rawAvatar = profile?['avatar_url'] as String?;
        final norm = normalizeAvatarPath(rawAvatar);
        final avatarUrl = (norm != null) ? signedUrls[norm] ?? rawAvatar : rawAvatar;

        members.add(TripMember(
          id: row['id'] as String? ?? '',
          name: profile?['name'] as String? ?? '사용자',
          avatarUrl: avatarUrl,
          role: row['role'] as String? ?? 'viewer',
          status: row['status'] as String? ?? 'accepted',
        ));
      }

      if (mounted) {
        setState(() {
          _mainTripMembers = members;
        });
      }
    } catch (_) {
      // 무음 처리
    }
  }

  void _showInviteJoinDialog(BuildContext context, WidgetRef ref) {
    final inviteController = TextEditingController();
    bool isLoading = false;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final colors = AppColors.of(context);
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => Dialog(
          backgroundColor: isDark ? const Color(0xFF161619) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '초대 코드로 여행 참가 🔗',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF1F5F9),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  '공유받은 웹 초대 링크 또는 초대 코드를 입력해 주세요.',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.textSecondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: inviteController,
                  maxLines: 1,
                  style: TextStyle(
                    color: isDark ? Colors.white : colors.textPrimary,
                    fontSize: 14,
                  ),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
                    hintText: 'https://.../invite/토큰 또는 토큰값 입력',
                    hintStyle: TextStyle(
                      color: isDark ? Colors.white38 : colors.textSecondary,
                      fontSize: 13,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: isLoading ? null : () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          side: BorderSide(
                            color: isDark ? const Color(0xFF2A2A38) : Colors.grey.shade300,
                          ),
                        ),
                        child: Text(
                          '취소',
                          style: TextStyle(
                            color: isDark ? Colors.white70 : colors.textSecondary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        onPressed: isLoading
                            ? null
                            : () async {
                                final input = inviteController.text.trim();
                                if (input.isEmpty) return;

                                String token = input;
                                final regExp = RegExp(
                                    r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}');
                                final match = regExp.firstMatch(input);
                                if (match != null) {
                                  token = match.group(0)!;
                                }

                                setStateDialog(() {
                                  isLoading = true;
                                });

                                try {
                                  final response = await Supabase.instance.client.rpc(
                                    'accept_trip_invite',
                                    params: {'p_token': token},
                                  );

                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('여행 초대를 수락하고 참여하였습니다!')),
                                    );
                                    await ref.read(tripListViewModelProvider.notifier).loadTrips();

                                    if (Navigator.canPop(context)) {
                                      Navigator.pop(context);
                                    }

                                    if (response != null) {
                                      final newTripId = response as String;
                                      context.push('/trips/$newTripId');
                                    }
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content:
                                              Text('참가 실패: 유효하지 않거나 만료된 초대장입니다. ($e)')),
                                    );
                                  }
                                } finally {
                                  setStateDialog(() {
                                    isLoading = false;
                                  });
                                }
                              },
                        child: isLoading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Text(
                                '참가하기',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final notifications = ref.watch(notificationViewModelProvider);
    final unreadCount = notifications.where((n) => !n.isRead).length;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      body: SafeArea(
        child: IndexedStack(
          index: _currentTabIndex,
          children: [
            _buildTripListBody(context, ref, unreadCount),
            ProfileScreen(
              onGoToTrips: () {
                setState(() {
                  _currentTabIndex = 0;
                });
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF161619) : Colors.white,
          border: Border(
            top: BorderSide(
              color: isDark ? const Color(0xFF1E1E24) : AppColors.border.withOpacity(0.5),
              width: 0.5,
            ),
          ),
        ),
        child: BottomNavigationBar(
          currentIndex: _currentTabIndex,
          onTap: (index) {
            setState(() {
              _currentTabIndex = index;
            });
          },
          backgroundColor: isDark ? const Color(0xFF161619) : Colors.white,
          selectedItemColor: colors.primary,
          unselectedItemColor: isDark ? const Color(0xFF6B6B80) : colors.textLight,
          selectedLabelStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
          unselectedLabelStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.normal,
          ),
          type: BottomNavigationBarType.fixed,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.explore_outlined),
              activeIcon: Icon(Icons.explore),
              label: '여정들',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person),
              label: '마이 페이지',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTripListBody(BuildContext context, WidgetRef ref, int unreadCount) {
    final tripListState = ref.watch(tripListViewModelProvider);
    final colors = AppColors.of(context);

    return Column(
      children: [
        _buildHeader(context, ref, unreadCount),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.read(tripListViewModelProvider.notifier).loadTrips(),
            child: tripListState.when(
              initial: () => const Center(child: LoadingIndicator()),
              loading: () => const Center(child: LoadingIndicator()),
              error: (message) => Center(child: Text(message)),
              success: (trips) {
                if (trips.isEmpty) {
                  return SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: SizedBox(
                      height: MediaQuery.of(context).size.height * 0.7,
                      child: _buildEmptyState(context),
                    ),
                  );
                }

                final today = DateTime.now();
                final todayMidnight = DateTime(today.year, today.month, today.day);

                // 메인 여행 탐색: 진행 중이거나 가장 가까운 여정
                Trip? mainTrip;
                final liveTrips = trips.where((t) {
                  final s = DateTime.tryParse(t.startDate) ?? todayMidnight;
                  final e = DateTime.tryParse(t.endDate) ?? todayMidnight;
                  return (todayMidnight.isAfter(s) || todayMidnight.isAtSameMomentAs(s)) &&
                         (todayMidnight.isBefore(e) || todayMidnight.isAtSameMomentAs(e));
                }).toList();

                if (liveTrips.isNotEmpty) {
                  mainTrip = liveTrips.first;
                } else {
                  final upcomingTrips = trips.where((t) {
                    final s = DateTime.tryParse(t.startDate) ?? todayMidnight;
                    return s.isAfter(todayMidnight);
                  }).toList();

                  if (upcomingTrips.isNotEmpty) {
                    upcomingTrips.sort((a, b) => a.startDate.compareTo(b.startDate));
                    mainTrip = upcomingTrips.first;
                  }
                }

                mainTrip ??= trips.first;

                // 다가오는 여정
                final upcomingList = trips.where((t) {
                  if (t.id == mainTrip?.id) return false;
                  final s = DateTime.tryParse(t.startDate) ?? todayMidnight;
                  return s.isAfter(todayMidnight);
                }).toList();
                upcomingList.sort((a, b) => a.startDate.compareTo(b.startDate));

                // 지난 여정
                final pastList = trips.where((t) {
                  if (t.id == mainTrip?.id) return false;
                  final e = DateTime.tryParse(t.endDate) ?? todayMidnight;
                  return e.isBefore(todayMidnight);
                }).toList();
                pastList.sort((a, b) => b.endDate.compareTo(a.endDate));

                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    _buildSectionHeader(
                      context,
                      title: '진행 중 / 가장 가까운 여정',
                      isActive: true,
                      rightWidget: Text(
                        '총 ${trips.length}개 계획',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: colors.textLight,
                        ),
                      ),
                    ),
                    _buildMainTripCard(context, mainTrip, todayMidnight),
                    _buildNewJournalCard(context),
                    if (upcomingList.isNotEmpty) ...[
                      _buildSectionHeader(context, title: '다가오는 여정 계획', isActive: false),
                      ...upcomingList.map((trip) => _buildSubTripCard(context, trip, todayMidnight, isPast: false)),
                    ],
                    if (pastList.isNotEmpty) ...[
                      _buildSectionHeader(context, title: '지난 여행 히스토리', isActive: false),
                      ...pastList.map((trip) => _buildSubTripCard(context, trip, todayMidnight, isPast: true)),
                    ],
                    const SizedBox(height: 32),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context, WidgetRef ref, int unreadCount) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'CURATED JOURNEYS',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: colors.textLight,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '나의 여정들',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
          Row(
            children: [
              GestureDetector(
                onTap: () => _showInviteJoinDialog(context, ref),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF161619) : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.border),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.03),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.add_link,
                    size: 20,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  GestureDetector(
                    onTap: () {
                      context.push('/notifications');
                    },
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF161619) : Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.border),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.03),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.notifications_none_outlined,
                        size: 20,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      top: -2,
                      right: -2,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        child: Text(
                          unreadCount > 9 ? '9+' : '$unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context, {
    required String title,
    required bool isActive,
    Widget? rightWidget,
  }) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 24.0, right: 24.0, top: 20.0, bottom: 12.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: isActive ? colors.primary : colors.textSecondary,
              letterSpacing: -0.2,
            ),
          ),
          if (rightWidget != null) rightWidget,
        ],
      ),
    );
  }

  Widget _buildMainTripCard(BuildContext context, Trip trip, DateTime today) {
    String? imageUrl;
    try {
      if (trip.description.startsWith('{')) {
        final parsed = jsonDecode(trip.description);
        if (parsed is Map && parsed.containsKey('coverImageUrl')) {
          imageUrl = parsed['coverImageUrl'] as String?;
        }
      }
    } catch (_) {}

    final start = DateTime.tryParse(trip.startDate) ?? today;
    final end = DateTime.tryParse(trip.endDate) ?? today;

    bool isLive = false;
    String dDayText = '';
    if ((today.isAfter(start) || today.isAtSameMomentAs(start)) &&
        (today.isBefore(end) || today.isAtSameMomentAs(end))) {
      isLive = true;
      dDayText = 'LIVE NOW';
    } else {
      final diff = start.difference(today).inDays;
      dDayText = 'D-$diff';
    }

    final formattedStart = trip.startDate.replaceAll('-', '.');
    final formattedEnd = trip.endDate.replaceAll('-', '.');

    final engTitle = _getEnglishTitle(trip.title);

    _loadMainTripMembers(trip.id);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    return AppCard(
      margin: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 4.0),
      padding: EdgeInsets.zero,
      onTap: () => context.go('/trips/${trip.id}'),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppCard.defaultRadius),
        child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Stack(
                  children: [
                    Container(
                      height: 220,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            colors.primary,
                            colors.primary.withOpacity(0.7),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: imageUrl != null && imageUrl.isNotEmpty
                          ? Image.network(
                              imageUrl,
                              width: double.infinity,
                              height: 220,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) {
                                return const Center(
                                  child: Icon(
                                    Icons.flight_takeoff,
                                    size: 48,
                                    color: Colors.white,
                                  ),
                                );
                              },
                            )
                          : const Center(
                              child: Icon(
                                Icons.flight_takeoff,
                                size: 48,
                                color: Colors.white,
                              ),
                            ),
                    ),
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.transparent,
                              Colors.black.withOpacity(0.75),
                            ],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 16,
                      left: 16,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: isLive ? AppColors.live : AppColors.upcoming,
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: [
                            BoxShadow(
                              color: (isLive ? AppColors.live : AppColors.upcoming).withOpacity(0.3),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Text(
                          dDayText,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 20,
                      left: 20,
                      right: 20,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$formattedStart — $formattedEnd',
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.85),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                trip.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              if (engTitle.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Text(
                                  engTitle,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 14,
                                    fontStyle: FontStyle.italic,
                                    fontFamily: 'serif',
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Row(
                    children: [
                      if (_mainTripMembers != null && _mainTripMembers!.isNotEmpty)
                        _buildAvatarStack(_mainTripMembers!)
                      else
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1E1E24) : Colors.grey[200],
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.person, size: 14, color: AppColors.textSecondary),
                        ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _mainTripMembers != null
                              ? _getMemberLabel(_mainTripMembers!)
                              : '동행자 정보를 불러오는 중...',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.border),
                        ),
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          color: colors.textSecondary,
                          size: 16,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
      ),
    );
  }

  String _getEnglishTitle(String title) {
    if (title.contains('가고시마')) return 'Kagoshima';
    if (title.contains('도쿄')) return 'Tokyo';
    if (title.contains('제주')) return 'Jeju';
    if (title.contains('서울')) return 'Seoul';
    if (title.contains('오사카')) return 'Osaka';
    if (title.contains('후쿠오카')) return 'Fukuoka';
    return '';
  }

  Widget _buildAvatarStack(List<TripMember> members) {
    if (members.isEmpty) return const SizedBox.shrink();
    final colors = AppColors.of(context);

    final displayMembers = members.take(3).toList();
    final remainingCount = members.length - 3;

    return SizedBox(
      height: 28,
      width: (displayMembers.length * 18.0) + (remainingCount > 0 ? 24.0 : 0.0),
      child: Stack(
        children: [
          ...List.generate(displayMembers.length, (index) {
            final member = displayMembers[index];
            final initials = member.name.isNotEmpty ? member.name.substring(0, 1).toUpperCase() : 'U';

            return Positioned(
              left: index * 16.0,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                  color: Colors.grey[300],
                ),
                child: ClipOval(
                  child: member.avatarUrl != null && member.avatarUrl!.isNotEmpty
                      ? Image.network(getAvatarUrl(member.avatarUrl), fit: BoxFit.cover)
                      : Center(
                          child: Text(
                            initials,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                ),
              ),
            );
          }),
          if (remainingCount > 0)
            Positioned(
              left: displayMembers.length * 16.0,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.grey[200],
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                alignment: Alignment.center,
                child: Text(
                  '+$remainingCount',
                  style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _getMemberLabel(List<TripMember> members) {
    if (members.isEmpty) return '동행자 없음';
    if (members.length == 1) return '${members.first.name} 님 동행 중';
    return '${members.first.name} 님 외 ${members.length - 1}명 동행 중';
  }

  void _showAddTripDialog() {
    final titleController = TextEditingController();
    String startDateStr = DateTime.now().toString().substring(0, 10);
    String endDateStr = DateTime.now().add(const Duration(days: 3)).toString().substring(0, 10);
    String selectedCountry = "일본";
    String selectedCity = "도쿄";
    String selectedCurrency = "KRW";
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: StatefulBuilder(
          builder: (modalContext, setModalState) {
            InputDecoration inputDeco(String label, String hint) {
              return InputDecoration(
                filled: true,
                fillColor: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
                labelText: label,
                hintText: hint,
                labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                hintStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              );
            }

            Widget buildDateSelector(String label, String dateStr, VoidCallback onTap) {
              return Expanded(
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: isDark ? const Color(0xFF2A2A38) : Colors.grey.shade100),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.calendar_today_outlined, size: 16, color: AppColors.textSecondary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                dateStr,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return Padding(
              padding: const EdgeInsets.all(24.0),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          '새 여행 만들기',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pop(modalContext),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF1F5F9),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close,
                              size: 18,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: titleController,
                      style: const TextStyle(fontSize: 14),
                      decoration: inputDeco('여행 제목 *', '예: 도쿄 맛집 탐방'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        buildDateSelector('시작일', startDateStr, () async {
                          final picked = await showDatePicker(
                            context: modalContext,
                            initialDate: DateTime.tryParse(startDateStr) ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2030),
                          );
                          if (picked != null) {
                            setModalState(() {
                              startDateStr = "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
                            });
                          }
                        }),
                        const SizedBox(width: 12),
                        buildDateSelector('종료일', endDateStr, () async {
                          final picked = await showDatePicker(
                            context: modalContext,
                            initialDate: DateTime.tryParse(endDateStr) ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2030),
                          );
                          if (picked != null) {
                            setModalState(() {
                              endDateStr = "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
                            });
                          }
                        }),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            style: const TextStyle(fontSize: 14),
                            decoration: inputDeco('여행 국가', '예: 일본'),
                            onChanged: (val) {
                              selectedCountry = val;
                            },
                            controller: TextEditingController(text: selectedCountry),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            style: const TextStyle(fontSize: 14),
                            decoration: inputDeco('여행 도시', '예: 도쿄'),
                            onChanged: (val) {
                              selectedCity = val;
                            },
                            controller: TextEditingController(text: selectedCity),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    CustomDropdownFormField<String>(
                      value: selectedCurrency,
                      decoration: inputDeco('기준 통화', ''),
                      items: ['KRW', 'JPY', 'USD', 'EUR', 'CNY', 'TWD']
                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          selectedCurrency = val;
                        }
                      },
                    ),
                    const SizedBox(height: 24),
                    CustomButton(
                      text: '여행 생성하기',
                      onPressed: () async {
                        if (titleController.text.trim().isEmpty) return;
                        Navigator.pop(modalContext);
                        await _createTrip(
                          title: titleController.text.trim(),
                          startDate: startDateStr,
                          endDate: endDateStr,
                          country: selectedCountry.trim(),
                          city: selectedCity.trim(),
                          currency: selectedCurrency,
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _createTrip({
    required String title,
    required String startDate,
    required String endDate,
    required String country,
    required String city,
    required String currency,
  }) async {
    final client = Supabase.instance.client;
    final currentUserId = client.auth.currentUser?.id;
    if (currentUserId == null) return;

    final description = jsonEncode({
      'country': country,
      'city': city,
      'coverImageUrl': '',
      'treasurerId': currentUserId,
    });

    try {
      final response = await client.rpc('create_trip_with_owner', params: {
        'p_title': title,
        'p_start_date': startDate,
        'p_end_date': endDate,
        'p_description': description,
        'p_base_currency': currency,
        'p_gphotos_album_url': '',
      });

      if (response != null) {
        ref.read(tripListViewModelProvider.notifier).loadTrips();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('새 여행이 성공적으로 생성되었습니다!')),
          );
          context.go('/trips/$response');
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('여행 생성 실패: $e')),
        );
      }
    }
  }

  Widget _buildNewJournalCard(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    return AppCard(
      margin: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 8.0),
      padding: const EdgeInsets.all(16.0),
      onTap: _showAddTripDialog,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E24) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border.withOpacity(0.5)),
            ),
            child: Icon(
              Icons.flight_takeoff,
              color: colors.textPrimary,
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '새로운 로컬 저널 작성',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '동행자들과 감성 지도를 그리세요',
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E24) : colors.textPrimary,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.add,
              color: isDark ? colors.textPrimary : Colors.white,
              size: 16,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubTripCard(BuildContext context, Trip trip, DateTime today, {required bool isPast}) {
    String? imageUrl;
    try {
      if (trip.description.startsWith('{')) {
        final parsed = jsonDecode(trip.description);
        if (parsed is Map && parsed.containsKey('coverImageUrl')) {
          imageUrl = parsed['coverImageUrl'] as String?;
        }
      }
    } catch (_) {}

    final start = DateTime.tryParse(trip.startDate) ?? today;

    String dDayText = '';
    final diff = start.difference(today).inDays;
    if (diff == 0) {
      dDayText = 'D-Day';
    } else {
      dDayText = 'D-$diff';
    }

    final formattedStart = trip.startDate.replaceAll('-', '.');
    final formattedEnd = trip.endDate.replaceAll('-', '.');
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final colors = AppColors.of(context);

    return AppCard(
      margin: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 6.0),
      padding: const EdgeInsets.all(14.0),
      onTap: () => context.go('/trips/${trip.id}'),
      child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: isPast
                        ? ColorFiltered(
                            colorFilter: const ColorFilter.mode(
                              Colors.grey,
                              BlendMode.saturation,
                            ),
                            child: _buildThumbnailImage(imageUrl),
                          )
                        : _buildThumbnailImage(imageUrl),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trip.title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: isPast ? colors.textSecondary : colors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$formattedStart — $formattedEnd',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (isDark)
                    const SizedBox.shrink(),
                  if (isPast)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '완료됨',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isDark ? const Color(0xFF6B6B80) : const Color(0xFF9CA3AF),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.check,
                          size: 14,
                          color: isDark ? const Color(0xFF6B6B80) : const Color(0xFF9CA3AF),
                        ),
                      ],
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        dDayText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isDark ? colors.textSecondary : const Color(0xFF4B5563),
                        ),
                      ),
                    ),
                ],
              ),
    );
  }

  Widget _buildThumbnailImage(String? imageUrl) {
    return Container(
      width: 60,
      height: 60,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.primary,
            AppColors.primary.withOpacity(0.7),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: imageUrl != null && imageUrl.isNotEmpty
          ? Image.network(
              imageUrl,
              width: 60,
              height: 60,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                return const Center(
                  child: Icon(
                    Icons.flight_takeoff,
                    size: 20,
                    color: Colors.white,
                  ),
                );
              },
            )
          : const Center(
              child: Icon(
                Icons.flight_takeoff,
                size: 20,
                color: Colors.white,
              ),
            ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final colors = AppColors.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.flight_takeoff,
            size: 48,
            color: colors.textLight,
          ),
          const SizedBox(height: 16),
          Text(
            '등록된 여행이 없습니다.\n새로운 여행에 참여해 보세요!',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// profiles.avatar_url 에 저장된 값을 storage object path 로 정규화한다.
/// Legacy public URL 형식의 아바타 주소라도 스토리지 상대 경로로 파싱해 줍니다.
String? normalizeAvatarPath(String? stored) {
  if (stored == null || stored.isEmpty) return null;
  const marker = "/trip-assets/";
  final markerIndex = stored.indexOf(marker);
  if (markerIndex != -1) {
    final path = stored.substring(markerIndex + marker.length).split("?").first;
    return path.isNotEmpty ? path : null;
  }
  if (stored.startsWith("http")) {
    return null;
  }
  return stored;
}
