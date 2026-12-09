import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Google Play upload key. Point the Gradle property `panchayatUploadKeys` (e.g. in ~/.gradle/gradle.properties, never in
// this repo) at a .properties file with storeFile, storePassword, keyAlias, keyPassword: the same file the Play wrapper
// app (panchayat-mobile) uses. Without it, release builds are signed with the debug key and can't go to Play.
val uploadKeys = Properties().apply {
    val path = (findProperty("panchayatUploadKeys") as String?) ?: System.getenv("PANCHAYAT_UPLOAD_KEYS")
    if (path != null && file(path).exists()) file(path).inputStream().use { load(it) }
}
val hasUploadKey = uploadKeys.getProperty("storeFile") != null

android {
    // The Kotlin package of MainActivity; the app's identity on Play is applicationId below.
    namespace = "world.panchayat.panchayat"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // The Google Play app. Must stay world.panchayat.android, or Play treats it as a different app.
        applicationId = "world.panchayat.android"
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        // From pubspec.yaml `version:` (1.0.14+15 = after the Play wrapper's 1.0.13 / 14)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasUploadKey) {
            create("upload") {
                storeFile = file(uploadKeys.getProperty("storeFile"))
                storePassword = uploadKeys.getProperty("storePassword")
                keyAlias = uploadKeys.getProperty("keyAlias")
                keyPassword = uploadKeys.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasUploadKey) signingConfigs.getByName("upload") else signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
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

dependencies {
    // MusicMixer.kt implements flutter_webrtc's audio hook, whose interface comes from the WebRTC SDK. The SDK is
    // already in the app through the flutter_webrtc plugin (same version), so it's only needed to compile here.
    compileOnly("io.github.webrtc-sdk:android:150.7871.04")
}
