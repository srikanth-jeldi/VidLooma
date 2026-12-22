plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val uploadStoreFileVariable = "VIDLOOMA_ANDROID_UPLOAD_STORE_FILE"
val uploadStorePasswordVariable = "VIDLOOMA_ANDROID_UPLOAD_STORE_PASSWORD"
val uploadKeyAliasVariable = "VIDLOOMA_ANDROID_UPLOAD_KEY_ALIAS"
val uploadKeyPasswordVariable = "VIDLOOMA_ANDROID_UPLOAD_KEY_PASSWORD"
val uploadSigning = listOf(
    uploadStoreFileVariable,
    uploadStorePasswordVariable,
    uploadKeyAliasVariable,
    uploadKeyPasswordVariable,
).associateWith { name ->
    providers.environmentVariable(name).orNull?.takeIf { it.isNotBlank() }
}
val uploadKeystore = uploadSigning[uploadStoreFileVariable]?.let { file(it) }
val missingUploadSettings = uploadSigning.filterValues { it == null }.keys

// With neither ID configured the SDK, consent library and their manifest
// permissions are completely absent. Never put a live unit into a debug build.
val sampleApp = "ca-app-pub-3940256099942544~3347511713"
val sampleBanner = "ca-app-pub-3940256099942544/9214589741"
fun adsSetting(name: String) = providers.environmentVariable(name).orNull.orEmpty().trim()
val adsTestFlag = adsSetting("VIDLOOMA_ADMOB_TEST")
val testAds = adsTestFlag == "1"
val adsApp = adsSetting("VIDLOOMA_ADMOB_APP_ID")
val adsBanner = adsSetting("VIDLOOMA_ADMOB_WATCH_BANNER_ID")
val adsEnabled = testAds || adsApp.isNotEmpty() || adsBanner.isNotEmpty()
require(adsTestFlag in setOf("", "0", "1")) { "VIDLOOMA_ADMOB_TEST must be 0 or 1." }
if (adsEnabled && !testAds) {
    require(Regex("ca-app-pub-[0-9]{16}~[0-9]{10}").matches(adsApp) &&
        Regex("ca-app-pub-[0-9]{16}/[0-9]{10}").matches(adsBanner) &&
        adsApp.substringBefore('~') == adsBanner.substringBefore('/') &&
        adsApp.substringBefore('~') != sampleApp.substringBefore('~')) {
        "Set a matching VidLooma AdMob app ID and watch banner ID, or use VIDLOOMA_ADMOB_TEST=1 for a QA APK."
    }
}

android {
    namespace = "com.vidlooma.vidlooma"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    buildFeatures { buildConfig = true }
    if (adsEnabled) {
        sourceSets.configureEach {
            if (name in setOf("debug", "profile", "release")) manifest.srcFile("src/admob/AndroidManifest.xml")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.vidlooma.vidlooma"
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
        if (adsEnabled) manifestPlaceholders["vidloomaAdMobAppId"] = sampleApp
        buildConfigField("String", "ADS_APP_ID", if (adsEnabled) "\"$sampleApp\"" else "\"\"")
        buildConfigField("String", "WATCH_BANNER_ID", if (adsEnabled) "\"$sampleBanner\"" else "\"\"")
    }

    signingConfigs {
        create("release") {
            storeFile = uploadKeystore
            storePassword = uploadSigning[uploadStorePasswordVariable]
            keyAlias = uploadSigning[uploadKeyAliasVariable]
            keyPassword = uploadSigning[uploadKeyPasswordVariable]
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            if (adsEnabled && !testAds) {
                manifestPlaceholders["vidloomaAdMobAppId"] = adsApp
                buildConfigField("String", "ADS_APP_ID", "\"$adsApp\"")
                buildConfigField("String", "WATCH_BANNER_ID", "\"$adsBanner\"")
            }
        }
    }
}

if (testAds) {
    tasks.matching { it.name in setOf("bundleRelease", "packageReleaseBundle", "signReleaseBundle") }.configureEach {
        doFirst { throw GradleException("Test ads are for QA APKs only. Remove VIDLOOMA_ADMOB_TEST before bundling.") }
    }
}

val verifyReleaseUploadSigning = tasks.register("verifyReleaseUploadSigning") {
    doLast {
        if (missingUploadSettings.isNotEmpty()) {
            throw GradleException(
                "VidLooma release signing requires these environment variables: " +
                    missingUploadSettings.joinToString(", "),
            )
        }
        if (uploadKeystore?.let { it.isFile && it.canRead() } != true) {
            throw GradleException("$uploadStoreFileVariable must point to a readable upload keystore file.")
        }
    }
}

val releaseArtifactTasks = setOf(
    "assembleRelease",
    "bundleRelease",
    "packageRelease",
    "packageReleaseBundle",
    "signReleaseBundle",
    "validateSigningRelease",
)
tasks.matching { it.name in releaseArtifactTasks }.configureEach {
    dependsOn(verifyReleaseUploadSigning)
}

kotlin {
    sourceSets.getByName("main").kotlin.srcDir(if (adsEnabled) "src/admob/kotlin" else "src/noads/kotlin")
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    if (adsEnabled) {
        implementation("com.google.android.libraries.ads.mobile.sdk:ads-mobile-sdk:1.7.0")
        implementation("com.google.android.ump:user-messaging-platform:4.0.0")
    }
    implementation("com.android.billingclient:billing:9.2.1")
    implementation("androidx.media3:media3-transformer:1.11.1")
    implementation("androidx.webkit:webkit:1.14.0")
    testImplementation("junit:junit:4.13.2")
}
