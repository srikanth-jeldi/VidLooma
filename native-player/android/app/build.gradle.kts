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

android {
    namespace = "com.vidlooma.vidlooma"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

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
        }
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
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.android.billingclient:billing:9.2.1")
    implementation("androidx.media3:media3-transformer:1.11.1")
    implementation("androidx.webkit:webkit:1.14.0")
    testImplementation("junit:junit:4.13.2")
}
