plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.drape.mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications (scheduled reminders) needs java.time
        // on older Android.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // Store identity, rooted in the owned domain zoura.style. The
        // namespace/Kotlin package stay app.drape.mobile (internal only).
        applicationId = "style.zoura.mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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

dependencies {
    // On-device body detection for the shape finder's photo path
    // (PoseDetectorChannel). Keep in step with the iOS pod in ios/Podfile.
    implementation("com.google.mediapipe:tasks-vision:0.10.35")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
