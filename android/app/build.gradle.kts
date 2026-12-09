
import java.io.File
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val legalAndroidApplicationId =
    providers.gradleProperty("legalAndroidApplicationId").orNull?.trim()
        ?.takeIf { it.isNotEmpty() } ?: "com.samaha.legal"

// HTTPS Android App Link used only for web-dashboard lawyer invitations.
// Native email confirmation / password recovery uses the separate
// legalserviceapp://auth-callback intent-filter in AndroidManifest.xml; never
// force the iOS com.samaha.legal:// scheme onto Android release builds.
val authCallbackScheme =
    providers.gradleProperty("authCallbackScheme").orNull?.trim()
        ?.takeIf { it.isNotEmpty() } ?: "https"
val authCallbackHost =
    providers.gradleProperty("authCallbackHost").orNull?.trim()
        ?.takeIf { it.isNotEmpty() } ?: "legal-dashboard-1.web.app"
val authCallbackPath =
    providers.gradleProperty("authCallbackPath").orNull?.trim()
        ?.takeIf { it.isNotEmpty() } ?: "/auth/callback"

// Upload signing material comes from EITHER:
//   1. CI environment: SAMAHA_UPLOAD_STORE_FILE, SAMAHA_UPLOAD_STORE_PASSWORD,
//      SAMAHA_UPLOAD_KEY_ALIAS, SAMAHA_UPLOAD_KEY_PASSWORD (all four together);
//   2. -PkeystorePropertiesFile=<path> (default: android/key.properties, git-ignored)
//      with storeFile, storePassword, keyAlias, keyPassword. Relative storeFile
//      paths resolve against the properties file's directory.
// Generate/inspect an operator-controlled key with:
//   legal_app/tool/prepare_android_release.sh --generate-upload-keystore ...
data class UploadSigningMaterial(
    val storeFile: File,
    val storePassword: String,
    val keyAlias: String,
    val keyPassword: String,
)

fun envSecret(name: String): String? =
    providers.environmentVariable(name).orNull?.takeIf { it.isNotEmpty() }

fun loadUploadSigningMaterial(): UploadSigningMaterial? {
    val envStoreFile =
        envSecret("SAMAHA_UPLOAD_STORE_FILE")?.trim()?.takeIf { it.isNotEmpty() }
    val envStorePassword = envSecret("SAMAHA_UPLOAD_STORE_PASSWORD")
    val envKeyAlias =
        envSecret("SAMAHA_UPLOAD_KEY_ALIAS")?.trim()?.takeIf { it.isNotEmpty() }
    val envKeyPassword = envSecret("SAMAHA_UPLOAD_KEY_PASSWORD")

    val anyEnv =
        listOf(envStoreFile, envStorePassword, envKeyAlias, envKeyPassword)
            .any { it != null }

    if (anyEnv) {
        check(
            envStoreFile != null &&
                    envStorePassword != null &&
                    envKeyAlias != null &&
                    envKeyPassword != null
        ) {
            "Incomplete SAMAHA_UPLOAD_* environment: set SAMAHA_UPLOAD_STORE_FILE, " +
                    "SAMAHA_UPLOAD_STORE_PASSWORD, SAMAHA_UPLOAD_KEY_ALIAS, and " +
                    "SAMAHA_UPLOAD_KEY_PASSWORD together (never a debug keystore)."
        }

        return UploadSigningMaterial(
            file(envStoreFile),
            envStorePassword,
            envKeyAlias,
            envKeyPassword,
        )
    }

    val propertiesPath =
        providers.gradleProperty("keystorePropertiesFile").orNull?.trim()
            ?.takeIf { it.isNotEmpty() }

    val propertiesFile =
        propertiesPath?.let { file(it) } ?: rootProject.file("key.properties")

    if (!propertiesFile.isFile) return null

    val props = Properties()
    propertiesFile.inputStream().use { props.load(it) }

    val rawStoreFile = props.getProperty("storeFile")?.trim().orEmpty()
    val storePassword =
        props.getProperty("storePassword")?.takeIf { it.isNotEmpty() }
    val keyAlias =
        props.getProperty("keyAlias")?.trim()?.takeIf { it.isNotEmpty() }
    val keyPassword =
        props.getProperty("keyPassword")?.takeIf { it.isNotEmpty() }

    check(
        rawStoreFile.isNotEmpty() &&
                storePassword != null &&
                keyAlias != null &&
                keyPassword != null
    ) {
        "${propertiesFile.name} must define non-empty storeFile, storePassword, keyAlias, and keyPassword."
    }

    val storeCandidate = File(rawStoreFile)

    val resolvedStore =
        if (storeCandidate.isAbsolute) {
            storeCandidate
        } else {
            File(propertiesFile.absoluteFile.parentFile, rawStoreFile)
        }

    return UploadSigningMaterial(
        resolvedStore,
        storePassword,
        keyAlias,
        keyPassword,
    )
}

fun isDebugKeystore(candidate: File): Boolean {
    val canonical = candidate.canonicalPath.replace('\\', '/')

    return candidate.name == "debug.keystore" ||
            canonical.endsWith("/.android/debug.keystore") ||
            canonical.contains("/.android/")
}

val uploadSigning = loadUploadSigningMaterial()

if (uploadSigning != null) {
    check(!isDebugKeystore(uploadSigning.storeFile)) {
        "Refusing Android debug keystore for Samaha upload signing: ${uploadSigning.storeFile}"
    }

    check(
        uploadSigning.storePassword.length >= 12 &&
                uploadSigning.keyPassword.length >= 12
    ) {
        "Upload keystore and key passwords must be at least 12 characters."
    }

    check(
        listOf(uploadSigning.storePassword, uploadSigning.keyPassword).none {
            it.contains('\n') || it.contains('\r')
        }
    ) {
        "Upload signing passwords must not contain CR/LF."
    }
}

fun hasPlaceholderSecret(value: String): Boolean =
    value.startsWith("__REPLACE_WITH_") && value.endsWith("__")

fun validateReleaseSigningInputs() {
    check(legalAndroidApplicationId == "com.samaha.legal") {
        "Set -PlegalAndroidApplicationId to the operator-approved Android application ID."
    }

    check(
        authCallbackScheme == "https" &&
                Regex("^[a-z0-9.-]+\\.[a-z]{2,}$").matches(authCallbackHost) &&
                authCallbackPath == "/auth/callback"
    ) {
        "Release App Link must use -PauthCallbackScheme=https, a valid verified " +
                "-PauthCallbackHost (default legal-dashboard-1.web.app), and -PauthCallbackPath=/auth/callback."
    }

    val releaseSigning = checkNotNull(uploadSigning) {
        "Release builds never fall back to debug or unsigned signing. Provide " +
                "android/key.properties (see key.properties.template or " +
                "legal_app/tool/prepare_android_release.sh), -PkeystorePropertiesFile=<path>, " +
                "or all four SAMAHA_UPLOAD_* variables for the operator-approved upload key."
    }

    check(
        !hasPlaceholderSecret(releaseSigning.storePassword) &&
                !hasPlaceholderSecret(releaseSigning.keyPassword)
    ) {
        "Replace __REPLACE_WITH_*__ template placeholders before any release build."
    }

    check(releaseSigning.storeFile.isFile) {
        "Upload keystore not found: ${releaseSigning.storeFile.absolutePath}"
    }
}

// Eager fail-fast when a *release* task is named directly on the command line.
if (gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }) {
    validateReleaseSigningInputs()
}

android {
    namespace = legalAndroidApplicationId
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
        manifestPlaceholders["authCallbackPath"] = authCallbackPath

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
        if (uploadSigning != null) {
            create("upload") {
                storeFile = uploadSigning.storeFile
                storePassword = uploadSigning.storePassword
                keyAlias = uploadSigning.keyAlias
                keyPassword = uploadSigning.keyPassword
            }
        }
    }

    buildTypes {
        release {
            // Fail-closed: never sign release with debug keys. Any *Release*
            // task without upload material fails in the guard above; an IDE
            // sync without keys leaves release unsigned rather than debug-signed.
            if (uploadSigning != null) {
                signingConfig = signingConfigs.getByName("upload")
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

// Covers aggregate entry points such as `gradlew build`, `assemble`, or `bundle`
// whose startParameter.taskNames do not contain "release" but whose execution
// graph includes *Release* tasks. Runs before signing/packaging can proceed.
tasks.configureEach {
    if (name.contains("release", ignoreCase = true)) {
        doFirst {
            validateReleaseSigningInputs()
        }
    }
}
