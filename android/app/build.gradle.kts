import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 本次构建目标 ABI（flutter build apk --target-platform ... 会传 -Ptarget-platform=...）
val targetPlatforms: List<String> = (project.findProperty("target-platform") as String?)
    ?.split(",")
    ?.map { it.trim() }
    ?.filter { it.isNotEmpty() }
    ?: emptyList()
val targetAbis: List<String> = targetPlatforms.mapNotNull {
    when (it) {
        "android-arm" -> "armeabi-v7a"
        "android-arm64" -> "arm64-v8a"
        "android-x64" -> "x86_64"
        "android-x86" -> "x86"
        else -> null
    }
}

// 正式签名配置：android/key.properties（已在 android/.gitignore 忽略，不入库）存在时启用 release 签名；
// 缺失时回退 debug 签名（仅本地自用，分发/上架前必须提供正式 keystore）。
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "io.github.mylife.my_life"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        multiDexEnabled = true
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.github.mylife.my_life"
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
        // 只打包本次构建目标 ABI 的原生库：flutter_onnxruntime 等插件 AAR 自带 x86_64/arm64-v8a/armeabi-v7a 三套
        // libonnxruntime.so，按目标 ABI 过滤可显著减小 APK（arm64 release 预计减少约 25–35MB）。
        if (targetAbis.isNotEmpty()) {
            ndk {
                abiFilters.addAll(targetAbis)
            }
        }
    }

    packaging {
        jniLibs {
            // 仅保留本次构建目标 ABI 的原生库（插件 AAR 自带多 ABI 库时生效）
            val allAbis = listOf("armeabi-v7a", "arm64-v8a", "x86_64", "x86")
            if (targetAbis.isNotEmpty()) {
                for (abi in allAbis) {
                    if (!targetAbis.contains(abi)) {
                        excludes += "lib/$abi/**"
                    }
                }
            }
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // 有 android/key.properties 时使用正式签名；否则回退 debug 签名（仅本地自用）
            signingConfig = if (hasReleaseKeystore) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
            // ONNX Runtime 的 JNI 桥按类名反射；R8 混淆会导致 BGE 推理在 release 崩溃（java_class == null）
            proguardFiles("proguard-rules.pro")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")
}
