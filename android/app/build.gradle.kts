import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing from android/key.properties (never committed; CI writes it
// from secrets). Falls back to debug signing locally.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "ee.ut.cs.nlp.neurokone"
    // Flutter 3.44 defaults to 36 (Android 16), which Google Play requires for
    // updates since 2026-08-31. Never let these fall below 36.
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.0.12077973"
    aaptOptions {
        noCompress("tflite")
    }

    // nknorm (native/): Estonian text normalisation for the TTS engine, a C++
    // port of tts_preprocess_et on Vabamorf. Built from source for every ABI;
    // its lexicons ship as assets and are copied out on first use (NkNorm.java).
    externalNativeBuild {
        cmake {
            // AGP's default CMake (3.22.1) matches cmake_minimum_required.
            path = file("../../native/CMakeLists.txt")
        }
    }
    sourceSets {
        getByName("main") {
            assets.srcDir("../../native/vabamorf/dct")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ee.ut.cs.nlp.neurokone"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        externalNativeBuild {
            cmake {
                targets("nknorm")
                arguments("-DANDROID_STL=c++_static")
            }
        }
        ndk {
            abiFilters.addAll(
            setOf(
                "armeabi-v7a",
                "arm64-v8a",
                "x86",
                "x86_64"
            )
            )
        }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                // Debug keys so `flutter run --release` works locally.
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.google.android.material:material:1.5.0")
    // LiteRT (TensorFlow Lite's successor; same org.tensorflow.lite packages) —
    // matches the runtime bundled by the tflite_flutter plugin, and the
    // re-exported models use builtin ops only, so the huge select-tf-ops
    // (Flex) dependency is gone (models re-exported by tools/models/).
    implementation("com.google.ai.edge.litert:litert:1.4.0")
    implementation("com.google.ai.edge.litert:litert-support:1.4.0")
}