plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

fun resolveGitCommitHash(projectDir: java.io.File): String = try {
    val proc = ProcessBuilder("git", "rev-parse", "--short=7", "HEAD")
        .directory(projectDir)
        .redirectErrorStream(true)
        .start()
    val hash = proc.inputStream.bufferedReader().readText().trim()
    if (proc.waitFor() == 0 && hash.matches(Regex("^[0-9a-fA-F]{7,12}$"))) hash else "local"
} catch (_: Throwable) {
    "local"
}

val appBaseVersionName = "1.2.0"
val gitCommitHash = resolveGitCommitHash(rootProject.projectDir)
val appVersionDisplay = "v$appBaseVersionName (build $gitCommitHash)"

android {
    namespace = "top.pengyg.antiproxy"
    compileSdk = 37
    buildToolsVersion = "36.0.0"

    defaultConfig {
        applicationId = "top.pengyg.antiproxy"
        minSdk = 26
        targetSdk = 36
        versionCode = 3
        versionName = "$appBaseVersionName (build $gitCommitHash)"
        buildConfigField("String", "BASE_VERSION_NAME", "\"$appBaseVersionName\"")
        buildConfigField("String", "GIT_COMMIT_HASH", "\"$gitCommitHash\"")
        buildConfigField("String", "VERSION_DISPLAY", "\"$appVersionDisplay\"")

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        ndk {
            abiFilters += listOf("arm64-v8a", "x86_64")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    packaging {
        // 确保 Android 10+ 仍将 jniLibs/<abi>/libxraydaemon.so 解压至 nativeLibraryDir 供可执行启动
        jniLibs {
            useLegacyPackaging = true
        }
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.19.1")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.11.1")
    implementation("androidx.webkit:webkit:1.18.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.apache.commons:commons-compress:1.27.1")
    implementation(files("libs/sherpa-onnx-static-link-onnxruntime-1.13.8.aar"))

    val composeBom = platform("androidx.compose:compose-bom:2026.09.00")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("io.github.kyant0:backdrop:1.0.6")
    implementation("io.github.kyant0:shapes:1.2.0")

    debugImplementation("androidx.compose.ui:ui-tooling")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
}
