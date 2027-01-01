import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Push alerts: Firebase's google-services.json for this app, from the Firebase console (see the README). It's kept
// out of git, because push keys belong to whoever publishes the app. Without it the app builds with alerts off.
if (file("google-services.json").exists()) apply(plugin = "com.google.gms.google-services")

// Release signing key: android/key.properties, or ~/.config/homefront/key.properties, with storeFile, storePassword,
// keyAlias and keyPassword (see the README). Never in git: every update must be signed with the same key, and
// whoever has it can publish updates. Without it, release builds are signed with the debug key.
val keyProperties = Properties().apply {
    listOf(rootProject.file("key.properties"), file("${System.getProperty("user.home")}/.config/homefront/key.properties"))
        .firstOrNull { it.exists() }
        ?.inputStream()?.use { load(it) }
}

android {
    namespace = "io.github.jpickett76.weather"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.jpickett76.weather"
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

    signingConfigs {
        if (keyProperties.isNotEmpty()) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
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
