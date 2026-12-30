plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.vakildesk.vakildesk"
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.vakildesk.vakildesk"
        val flutterTarget = providers.gradleProperty("target").orNull
            ?.replace('\\', '/').orEmpty()
        val runnerTargets = listOf(
            "lib/ecourts/cache/judicial_credit_test_runner.dart",
            "lib/ecourts/cache/full_database_migration_test_runner.dart",
        )
        val isRunnerTarget = runnerTargets.any {
            flutterTarget == it || flutterTarget.endsWith("/$it")
        }
        if (isRunnerTarget) {
            require(providers.gradleProperty("vakilDeskCreditRunner").orNull == "true") {
                "Synthetic runner builds require -PvakilDeskCreditRunner=true."
            }
            applicationIdSuffix = ".creditrunner"
        }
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
    }

    flavorDimensions += "mode"
    productFlavors {
        create("production") {
            dimension = "mode"
            manifestPlaceholders["appLabel"] = "vakildesk"
            manifestPlaceholders["appIcon"] = "@mipmap/ic_launcher"
        }
        create("evaluation") {
            dimension = "mode"
            applicationId = "com.vakildesk.vakildesk.evaluation"
            manifestPlaceholders["appLabel"] = "VakilDesk Test"
            manifestPlaceholders["appIcon"] = "@drawable/ic_launcher_evaluation"
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("com.google.mlkit:text-recognition-devanagari:16.0.1")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
