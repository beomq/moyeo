import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:moyeo/core/navigation/invite_link_controller.dart';
import 'package:moyeo/core/util/push_installation.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/data/repositories/notification_repository.dart';
import 'package:moyeo/data/repositories/notification_settings_repository.dart';
import 'package:moyeo/data/datasources/apple_profile_name_writer.dart';
import 'package:moyeo/data/datasources/apple_sign_in_data_source.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:moyeo/data/repositories/personal_visit_repository.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:moyeo/data/repositories/receipt_download_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/auth/viewmodels/post_login_registrar.dart';

// 서비스 로케이터 인스턴스 정의
final sl = GetIt.instance;

Future<void> initDI() async {
  // 1. Supabase Client 의존성 주입
  // Supabase.instance.client를 싱글톤으로 등록합니다.
  sl.registerLazySingleton<SupabaseClient>(() => Supabase.instance.client);

  // 2. Repository 의존성 주입
  // AuthRepository와 TripRepository를 싱글톤으로 등록합니다.
  final preferences = await SharedPreferences.getInstance();
  sl.registerSingleton<PendingInviteStore>(
    SharedPreferencesPendingInviteStore(preferences),
  );
  sl.registerLazySingleton<InviteUriSource>(
    () => AppLinksInviteUriSource(AppLinks()),
  );
  sl.registerLazySingleton<InviteLinkController>(
    () => InviteLinkController(
      source: sl<InviteUriSource>(),
      pendingInviteStore: sl<PendingInviteStore>(),
    ),
  );
  sl.registerLazySingleton<SecureNonceGenerator>(SecureNonceGenerator.new);
  sl.registerLazySingleton<AppleCredentialGateway>(
    SignInWithAppleCredentialGateway.new,
  );
  sl.registerLazySingleton<AppleIdTokenAuthenticator>(
    () => SupabaseAppleIdTokenAuthenticator(sl<SupabaseClient>()),
  );
  sl.registerLazySingleton<AppleSignInDataSource>(
    () => AppleSignInDataSource(
      nonceGenerator: sl<SecureNonceGenerator>(),
      credentialGateway: sl<AppleCredentialGateway>(),
      idTokenAuthenticator: sl<AppleIdTokenAuthenticator>(),
    ),
  );
  sl.registerLazySingleton<AppleProfileNameStore>(
    () => SupabaseAppleProfileNameStore(sl<SupabaseClient>()),
  );
  sl.registerLazySingleton<AppleProfileNameWriter>(
    () => AppleProfileNameWriter(store: sl<AppleProfileNameStore>()),
  );
  sl.registerLazySingleton<GoogleWebAuthSession>(ASGoogleWebAuthSession.new);
  sl.registerLazySingleton<NotificationRepository>(
    () => NotificationRepository(sl<SupabaseClient>()),
  );
  sl.registerLazySingleton<NotificationSettingsRepository>(
    () => NotificationSettingsRepository(sl<SupabaseClient>()),
  );
  sl.registerLazySingleton<PushNotificationHelper>(
    () => PushNotificationHelper(
      PushSubscriptions(sl<SupabaseClient>()),
      sl.isRegistered<PushDevice>() ? sl<PushDevice>() : null,
    ),
    dispose: (helper) => helper.dispose(),
  );
  sl.registerLazySingleton<AuthRepository>(
    () => AuthRepository(
      client: sl<SupabaseClient>(),
      appleSignInDataSource: sl<AppleSignInDataSource>(),
      appleProfileNameWriter: sl<AppleProfileNameWriter>(),
      googleWebAuthSession: sl<GoogleWebAuthSession>(),
      push: sl<PushNotificationHelper>(),
      onSignedOut: () async {
        final result = await sl<PendingInviteStore>().clear();
        result.when(
          success: (_) {},
          failure: (_) => debugPrint('Pending invite logout cleanup failed'),
        );
      },
    ),
  );
  sl.registerLazySingleton<PostLoginRegistrar>(
    () => PushNotificationPostLoginRegistrar(sl<PushNotificationHelper>()),
  );
  sl.registerLazySingleton<TripRepository>(() => TripRepository());
  sl.registerLazySingleton<DestinationRepository>(
    () => DestinationRepository(client: sl<SupabaseClient>()),
  );
  sl.registerLazySingleton<ItineraryRepository>(
    () => ItineraryRepository(client: sl<SupabaseClient>()),
  );
  sl.registerLazySingleton<CurrencyRepository>(
    () => CurrencyRepository(client: sl<SupabaseClient>()),
  );
  sl.registerLazySingleton<PersonalVisitRepository>(
    () => PersonalVisitRepository(client: sl<SupabaseClient>()),
  );
  sl.registerLazySingleton<WorldGeometryRepository>(
    WorldGeometryRepository.new,
  );
  sl.registerLazySingleton<ReceiptByteClient>(
    () => SupabaseReceiptByteClient(sl<SupabaseClient>()),
  );
  sl.registerLazySingleton<ReceiptDownloadRepository>(
    () => ReceiptDownloadRepository(sl<ReceiptByteClient>()),
  );

  // 3. Service 의존성 주입
  sl.registerLazySingleton<ImagePickerService>(
    () => ImagePickerService(ImagePicker()),
  );
}
