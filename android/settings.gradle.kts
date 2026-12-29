pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    // CI 优先官方源；本机优先国内镜像（与 android/build.gradle.kts 保持一致）。
    val onCi = System.getenv("CI") != null

    repositories {
        if (onCi) {
            google()
            mavenCentral()
            gradlePluginPortal()
            maven { url = uri("https://maven.aliyun.com/repository/google") }
            maven { url = uri("https://storage.googleapis.com/download.flutter.io") }
            maven { url = uri("https://maven.aliyun.com/repository/central") }
            maven { url = uri("https://mirrors.cloud.tencent.com/nexus/repository/maven-public") }
            maven { url = uri("https://mirrors.cloud.tencent.com/nexus/repository/gradle-plugins") }
        } else {
            maven { url = uri("https://maven.aliyun.com/repository/google") }
            maven { url = uri("https://storage.googleapis.com/download.flutter.io") }
            maven { url = uri("https://maven.aliyun.com/repository/central") }
            maven { url = uri("https://mirrors.cloud.tencent.com/nexus/repository/maven-public") }
            maven { url = uri("https://mirrors.cloud.tencent.com/nexus/repository/gradle-plugins") }
            google()
            mavenCentral()
            gradlePluginPortal()
        }
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.5.3" apply false
    id("org.jetbrains.kotlin.android") version "2.5.0" apply false
}

include(":app")
