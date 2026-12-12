plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Push notifications: Firebase config (one file for all 3 apps). Without it the apps build without push.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

android {
    buildFeatures { resValues = true }
    namespace = "uk.co.londoni.clean.londoni_clean_apps"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // One code base, three apps. Package IDs match the older PWA apps,
    // so assetlinks on clean.londoni.co.uk keeps working once the new SHA is added.
    flavorDimensions += "app"
    productFlavors {
        create("manager") {
            dimension = "app"
            applicationId = "uk.co.londoni.clean.manager"
            resValue("string", "app_name", "Londoni Clean Office")
        }
        create("cleaner") {
            dimension = "app"
            applicationId = "uk.co.londoni.clean.cleaner"
            resValue("string", "app_name", "Londoni Clean Pro")
        }
        create("book") {
            dimension = "app"
            applicationId = "uk.co.londoni.clean.book"
            resValue("string", "app_name", "Londoni Clean")
        }
    }

    signingConfigs {
        create("release") {
            val ks = System.getenv("LC_KEYSTORE")
            if (ks != null && file(ks).exists()) {
                storeFile = file(ks)
                storePassword = System.getenv("LC_KEY_PASS")
                keyAlias = "londoniclean"
                keyPassword = System.getenv("LC_KEY_PASS")
            }
        }
    }
    buildTypes {
        release {
            val ks = System.getenv("LC_KEYSTORE")
            signingConfig = if (ks != null && file(ks).exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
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
