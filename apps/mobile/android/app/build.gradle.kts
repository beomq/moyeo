plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing is fail-closed and driven by the environment contract in
// config/release-signing.schema.json. CI materializes the keystore via
// scripts/ci/materialize_signing.dart; locally, export the same variables
// (e.g. `source ~/.keystores/moyeo-android.env`). Debug/profile builds and
// non-release tasks are unaffected.
val productionApplicationId = "com.beomseok.moyeo"
val releaseRequested = gradle.startParameter.taskNames.any { taskName ->
    taskName.contains("release", ignoreCase = true)
}
val releaseSigningEnvironmentNames = listOf(
    "MOYEO_ANDROID_KEYSTORE_B64",
    "MOYEO_ANDROID_KEYSTORE_PASSWORD",
    "MOYEO_ANDROID_KEY_ALIAS",
    "MOYEO_ANDROID_KEY_PASSWORD",
    "MOYEO_ANDROID_CERT_SHA256",
    "MOYEO_ANDROID_APPLICATION_ID",
    "MOYEO_ANDROID_KEYSTORE_PATH",
)
val releaseSigning = mutableMapOf<String, String>()
if (releaseRequested) {
    releaseSigningEnvironmentNames.forEach { name ->
        val value = System.getenv(name)
        if (value.isNullOrEmpty()) {
            throw GradleException("missing release signing configuration: $name")
        }
        releaseSigning[name] = value
    }
    if (releaseSigning.getValue("MOYEO_ANDROID_APPLICATION_ID") != productionApplicationId) {
        throw GradleException("invalid release signing configuration: MOYEO_ANDROID_APPLICATION_ID")
    }
    if (!Regex("(?i)([0-9a-f]{2}:?){32}").matches(releaseSigning.getValue("MOYEO_ANDROID_CERT_SHA256"))) {
        throw GradleException("invalid release signing configuration: MOYEO_ANDROID_CERT_SHA256")
    }
    val releaseKeystore = file(releaseSigning.getValue("MOYEO_ANDROID_KEYSTORE_PATH"))
    if (!releaseKeystore.isFile || !releaseKeystore.canRead()) {
        throw GradleException("invalid release signing configuration: MOYEO_ANDROID_KEYSTORE_PATH")
    }
}

android {
    namespace = "com.beomseok.moyeo"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    signingConfigs {
        if (releaseRequested) {
            create("release") {
                storeFile = file(releaseSigning.getValue("MOYEO_ANDROID_KEYSTORE_PATH"))
                storePassword = releaseSigning.getValue("MOYEO_ANDROID_KEYSTORE_PASSWORD")
                keyAlias = releaseSigning.getValue("MOYEO_ANDROID_KEY_ALIAS")
                keyPassword = releaseSigning.getValue("MOYEO_ANDROID_KEY_PASSWORD")
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.beomseok.moyeo"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Fail-closed: release builds only run when the signing environment
            // above validated successfully; otherwise configuration already threw.
            if (releaseRequested) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
