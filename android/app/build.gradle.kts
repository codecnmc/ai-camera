plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.smartphoto.smart_photo_camera"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    androidResources { ignoreAssetsPattern = "zh14" }
    // APK 压缩原生库，由 Android 安装时解压，保留离线识别和相机能力。
    packaging.jniLibs.useLegacyPackaging = true
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.smartphoto.smart_photo_camera"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // 公开测试签名仅用于复现构建和测试升级，不用于正式发行。
    val testStore = file("keys/yingka-test.jks")
    signingConfigs.create("publicTest") {
        storeFile = testStore
        storePassword = "yingka-test"
        keyAlias = "yingka-test"
        keyPassword = "yingka-test"
    }
    val releaseStore = System.getenv("YINGKA_KEYSTORE")
    if (!releaseStore.isNullOrBlank()) {
        signingConfigs.create("distribution") {
            storeFile = file(releaseStore)
            storePassword = System.getenv("YINGKA_STORE_PASSWORD")
            keyAlias = System.getenv("YINGKA_KEY_ALIAS")
            keyPassword = System.getenv("YINGKA_KEY_PASSWORD")
        }
    }
    buildTypes {
        release {
            // 本机 Release 包压缩后 WorkManager 无法实例化 Room 数据库。
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = signingConfigs.findByName("distribution") ?: signingConfigs.getByName("publicTest")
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
    implementation(files("libs/sherpa-onnx-1.12.39.aar"))
    // 与 camera_android_camerax 0.6.30 的原生版本保持一致。
    implementation("androidx.camera:camera-camera2:1.5.3")
    implementation("com.google.guava:guava:33.5.0-android")
}
