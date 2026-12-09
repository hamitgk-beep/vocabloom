plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.hamit.kelime_okur"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.hamit.kelime_okur"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Phones only: the offline voice engine ships native code per ABI.
        // Not with --split-per-abi (one APK per processor type): there ABI
        // filters and ABI splits cannot be set together.
        if (project.findProperty("split-per-abi")?.toString() != "true") {
            ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") }
        }
    }

    // Native libraries (ONNX Runtime, ML Kit, the Flutter engine ...) are
    // stored compressed in the APK and unpacked once at install. Stored
    // uncompressed they made up 250 of the APK's 310 MB; compressed they are
    // well under half of that, so every download and update is smaller.
    packaging {
        jniLibs { useLegacyPackaging = true }
    }

    // A fixed release key (from CI secrets) lets new versions install over old
    // ones and keep the user's books. Without it, debug keys are used.
    val ksFile = System.getenv("STORILEX_KEYSTORE")?.let { file(it) }
    val ksPass = System.getenv("STORILEX_KEY_PASSWORD")
    if (ksFile != null && ksFile.exists() && ksPass != null) {
        signingConfigs.create("release") {
            storeFile = ksFile
            storePassword = ksPass
            // The alias inside the existing signing key: it cannot change without a new key.
            keyAlias = "vocabloom"
            keyPassword = ksPass
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            // R8 shrinking strips classes ML Kit loads by reflection (crashes OCR at runtime).
            isMinifyEnabled = false
            isShrinkResources = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
