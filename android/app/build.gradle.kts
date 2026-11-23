import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val legalAndroidApplicationId =
    providers.gradleProperty("legalAndroidApplicationId").orNull?.trim()
        ?.takeIf { it.isNotEmpty() } ?: "com.example.legal_app"
val authCallbackScheme =
    providers.gradleProperty("authCallbackScheme").orNull?.trim()
        ?.takeIf { it.isNotEmpty() } ?: "unconfigured"
val authCallbackHost =
    providers.gradleProperty("authCallbackHost").orNull?.trim()
        ?.takeIf { it.isNotEmpty() } ?: "unconfigured"

// Release signing material. `android/key.properties` is git-ignored and is
// supplied by the release engineer or by CI secrets; it must never be
// committed. When it is absent release builds are strictly rejected.
// Local builds may keep signing secrets outside the project.
// CI (Codemagic) continues using android/key.properties by default.
val localSigningPropertiesPath =
    System.getenv("LEGAL_ANDROID_KEY_PROPERTIES")?.trim()?.takeIf { it.isNotEmpty() }
val keystorePropertiesFile = localSigningPropertiesPath
    ?.let { rootProject.file(it) }
    ?: rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.isFile) {
    keystoreProperties.load(keystorePropertiesFile.inputStream())
}
val hasReleaseSigningConfig = keystorePropertiesFile.isFile

val storeFileVal = keystoreProperties["storeFile"]?.toString()?.trim()
val storePasswordVal = keystoreProperties["storePassword"]?.toString()
val keyAliasVal = keystoreProperties["keyAlias"]?.toString()?.trim()
val keyPasswordVal = keystoreProperties["keyPassword"]?.toString()

gradle.taskGraph.whenReady {
    val hasReleaseTask = allTasks.any { task ->
        task.name.contains("release", ignoreCase = true)
    }
    if (hasReleaseTask) {
        check(legalAndroidApplicationId == "com.samaha.legal") {
            "Release builds require legalAndroidApplicationId to be exactly 'com.samaha.legal' (found: '$legalAndroidApplicationId')."
        }
        check(authCallbackScheme != "unconfigured" && authCallbackHost != "unconfigured") {
            "Set -PauthCallbackScheme and -PauthCallbackHost to the approved callback URI components."
        }
        check(keystorePropertiesFile.isFile) {
            "ERROR: android/key.properties was not found or is not a file. Release builds require release signing configuration."
        }

        check(!storeFileVal.isNullOrEmpty() && !storePasswordVal.isNullOrBlank() && !keyAliasVal.isNullOrEmpty() && !keyPasswordVal.isNullOrBlank()) {
            "ERROR: key.properties is missing one or more required properties: storeFile, storePassword, keyAlias, keyPassword."
        }
        // storeFileVal is confirmed non-null/non-empty by the check above.
        val resolvedStoreFile = rootProject.file(storeFileVal!!)
        check(resolvedStoreFile.isFile) {
            "ERROR: The keystore file specified in storeFile does not exist or is not a file: $resolvedStoreFile"
        }
    }
}

android {
    namespace = "com.example.legal_app"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Keep the placeholder out of release by requiring the approved ID above.
        applicationId = legalAndroidApplicationId
        manifestPlaceholders["authCallbackScheme"] = authCallbackScheme
        manifestPlaceholders["authCallbackHost"] = authCallbackHost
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
        if (hasReleaseSigningConfig) {
            create("release") {
                storeFile = rootProject.file(storeFileVal ?: "")
                storePassword = storePasswordVal
                keyAlias = keyAliasVal
                keyPassword = keyPasswordVal
            }
        }
    }

    buildTypes {
        release {
            if (hasReleaseSigningConfig) {
                signingConfig = signingConfigs.getByName("release")
            }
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
