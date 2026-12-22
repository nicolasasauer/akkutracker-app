import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Signierung: lokal aus app/android/key.properties, in GitHub Actions aus
// Umgebungsvariablen (ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD,
// ANDROID_KEY_ALIAS, optional ANDROID_KEY_PASSWORD), die der Workflow aus den
// Repo-Secrets setzt. Ohne eins von beiden bricht ein Release-Bau ab, statt
// stillschweigend mit dem Debug-Schluessel zu signieren.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { stream ->
        keystoreProperties.load(stream)
    }
} else if (System.getenv("ANDROID_KEYSTORE_PATH") != null) {
    val passwort = System.getenv("ANDROID_KEYSTORE_PASSWORD")
    keystoreProperties["storeFile"] = System.getenv("ANDROID_KEYSTORE_PATH")
    keystoreProperties["storePassword"] = passwort
    keystoreProperties["keyAlias"] = System.getenv("ANDROID_KEY_ALIAS")
    // Ohne eigenes Schluessel-Passwort gilt das Keystore-Passwort. Ein nicht
    // angelegtes Secret kommt in GitHub Actions als leerer Text an, nicht als
    // fehlende Variable -- deshalb zaehlt leer wie nicht gesetzt.
    keystoreProperties["keyPassword"] =
        System.getenv("ANDROID_KEY_PASSWORD")?.takeIf { it.isNotEmpty() } ?: passwort
}
val hasKeystoreProperties = keystoreProperties.containsKey("storeFile")
val isReleaseBuild = gradle.startParameter.taskNames.any {
    it.contains("Release", ignoreCase = true)
}

if (isReleaseBuild && !hasKeystoreProperties) {
    throw GradleException(
        "Release build requires app/android/key.properties or the " +
            "ANDROID_KEYSTORE_* environment variables.",
    )
}

android {
    namespace = "de.nico.akku_auswertung"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "de.nico.akku_auswertung"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasKeystoreProperties) {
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
            if (hasKeystoreProperties) {
                signingConfig = signingConfigs.getByName("release")
            }

            // R8: verkleinern, optimieren, umbenennen.
            //
            // Google Play verlangt ab Februar 2027 mindestens 25 % Abdeckung
            // ueber Optimierung, Shrinking und Obfuskation. Ohne diese Zeilen
            // laeuft R8 gar nicht, die Abdeckung waere null.
            //
            // Bewusst **ohne** eigene proguard-rules: Das Flutter-Gradle-Plugin
            // bringt die Regeln fuer Engine und Plugins selbst mit, und die
            // eigenen Komponenten stehen im Manifest, das R8 ohnehin auswertet.
            // Jede zusaetzliche keep-Regel senkt die Abdeckung, ohne etwas zu
            // gewinnen -- sie kommt erst dazu, wenn etwas nachweislich bricht.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Fuer die Unit-Tests des CSV-Schreibers. Die Formatierung muss exakt zum
    // bestehenden Dateiformat passen, sonst kann die Auswertung die selbst
    // geschriebenen Dateien nicht mehr lesen — das gehoert getestet.
    testImplementation("junit:junit:4.13.2")

    // Fuer den Ladeort: FusedLocationProviderClient liefert Positionen mit
    // deutlich weniger Akkuverbrauch als ein direkter GPS-Zugriff, weil er
    // je nach Anforderung auch auf Netzwerk-/WLAN-Ortung ausweichen kann.
    // Braucht auf dem Testgeraet/Emulator ein Google-Play-Services-Image.
    implementation("com.google.android.gms:play-services-location:21.3.0")
}

flutter {
    source = "../.."
}
