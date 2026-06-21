import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';

Future<void> bootstrapApp() async {
  WidgetsFlutterBinding.ensureInitialized();

  await dotenv.load(fileName: '.env');
  Config.validate();

  await Supabase.initialize(
    url: Config.supabaseUrl,
    publishableKey: Config.supabaseAnonKey,
  );

  try {
    await Firebase.initializeApp();
    await PushNotificationHelper.initialize();
  } catch (error) {
    debugPrint('Firebase/FCM initialization skipped or failed: $error');
  }

  await initDI();

  if (Config.kakaoNativeAppKey.isNotEmpty &&
      Config.kakaoNativeAppKey != 'YOUR_KAKAO_NATIVE_APP_KEY') {
    KakaoSdk.init(nativeAppKey: Config.kakaoNativeAppKey);
  }
}
