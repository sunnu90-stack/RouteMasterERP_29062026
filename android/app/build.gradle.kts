import java.io.FileInputStream
import java.security.KeyStore
import java.security.MessageDigest
import java.util.Properties

plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

val keyProperties = Properties()
val keyPropertiesFile = rootProject.file("key.properties")
if (keyPropertiesFile.exists()) {
    keyProperties.load(FileInputStream(keyPropertiesFile))
}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.exists()) {
    localProperties.load(FileInputStream(localPropertiesFile))
}

val googleMapsApiKey = (project.findProperty("GOOGLE_MAPS_API_KEY") as String?)
    ?: localProperties.getProperty("GOOGLE_MAPS_API_KEY")
    ?: ""

android {
    namespace = "com.liquid_logistics"
    compileSdk = 36
    ndkVersion = "28.2.13676358"
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
    defaultConfig {
        applicationId = "com.liquid_logistics"
        minSdk = 24
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["googleMapsApiKey"] = googleMapsApiKey
    }
    signingConfigs {
        create("release") {
            if (keyPropertiesFile.exists()) {
                keyAlias = keyProperties["keyAlias"] as String
                keyPassword = keyProperties["keyPassword"] as String
                storeFile = file(keyProperties["storeFile"] as String)
                storePassword = keyProperties["storePassword"] as String
            }
        }
    }
    buildTypes {
        // Test builds (flutter run, VS Code "Run") are signed with the SAME
        // key as the release APK and Shorebird releases. Firebase phone OTP
        // checks the signing key, so every copy of NavGati has one
        // fingerprint (checked at the bottom of this file).
        debug {
            manifestPlaceholders["firebaseAppCheckDebugToken"] = "debug_token"
            if (keyPropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
        release {
            if (keyPropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}
flutter {
    source = "../.."
}

// ── ONE SIGNING KEY, FOREVER ───────────────────────────────────────
// Firebase phone OTP only works for copies of NavGati signed with a key
// whose fingerprint is saved in Firebase (Project settings → Android app
// com.liquid_logistics). Every build (flutter run, VS Code Run, flutter
// build, shorebird release) uses this one release key, and this check stops
// any build that would be signed with a different key, so OTP can't break
// again. Shorebird patches never change the key (they only replace code).
val navgatiReleaseSha256 =
    "8D:6B:08:52:C5:60:5F:35:DB:AF:1E:A9:2B:11:0F:52:93:82:3A:D4:1C:8E:20:18:82:64:9D:4C:B5:60:B5:44"

gradle.taskGraph.whenReady {
    // SHA-256 of the key in key.properties, or "" if it can't be read.
    fun navgatiKeySha256(): String {
        val path = keyProperties["storeFile"] as String? ?: return ""
        val alias = keyProperties["keyAlias"] as String? ?: return ""
        val pass = (keyProperties["storePassword"] as String? ?: return "").toCharArray()
        val store = rootProject.file("app").resolve(path)
        if (!store.exists()) return ""
        for (type in listOf("PKCS12", "JKS")) {
            try {
                val ks = KeyStore.getInstance(type)
                FileInputStream(store).use { ks.load(it, pass) }
                val cert = ks.getCertificate(alias) ?: continue
                return MessageDigest.getInstance("SHA-256")
                    .digest(cert.encoded)
                    .joinToString(":") { "%02X".format(it) }
            } catch (e: Exception) {
                // try the other keystore type
            }
        }
        return ""
    }

    val buildsApp = allTasks.any {
        it.project.path == project.path &&
            (it.name.startsWith("assemble") || it.name.startsWith("bundle") ||
                it.name.startsWith("package"))
    }
    if (buildsApp) {
        if (!keyPropertiesFile.exists()) {
            throw GradleException(
                "NavGati: android/key.properties is missing, so this build would not use " +
                    "the NavGati release key and phone OTP would fail. Put key.properties " +
                    "and the keystore file back, then build again.")
        }
        val actual = navgatiKeySha256()
        if (actual.isEmpty()) {
            logger.warn("NavGati: couldn't read the keystore to check its fingerprint; " +
                "building with the key in key.properties.")
        } else if (actual != navgatiReleaseSha256) {
            throw GradleException(
                "NavGati: key.properties points to a DIFFERENT signing key (SHA-256 $actual). " +
                    "NavGati must be signed with the key whose SHA-256 is $navgatiReleaseSha256 " +
                    "(saved in Firebase). Another key breaks phone OTP. Restore the original " +
                    "keystore and key.properties.")
        } else {
            logger.lifecycle("NavGati signing key OK (SHA-256 ${actual.take(11)}…${actual.takeLast(5)}).")
        }
    }
}
dependencies {
    implementation(platform("com.google.firebase:firebase-bom:34.12.0"))
    implementation("com.google.firebase:firebase-auth")
    implementation("androidx.core:core-ktx:1.12.0")
}