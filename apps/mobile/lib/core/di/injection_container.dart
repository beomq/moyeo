import 'package:get_it/get_it.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/data/repositories/receipt_download_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';

// 서비스 로케이터 인스턴스 정의
final sl = GetIt.instance;

Future<void> initDI() async {
  // 1. Supabase Client 의존성 주입
  // Supabase.instance.client를 싱글톤으로 등록합니다.
  sl.registerLazySingleton<SupabaseClient>(() => Supabase.instance.client);

  // 2. Repository 의존성 주입
  // AuthRepository와 TripRepository를 싱글톤으로 등록합니다.
  sl.registerLazySingleton<AuthRepository>(() => AuthRepository());
  sl.registerLazySingleton<TripRepository>(() => TripRepository());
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
