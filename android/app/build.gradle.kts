import java.io.File

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

fun resolveBaseVersionName(project: org.gradle.api.Project): String {
    val defaultVersion = "1.2.0"
    val raw = (project.findProperty("appVersionName") as? String)
        ?: System.getenv("APP_VERSION_NAME")
        ?: defaultVersion
    val cleaned = raw.trim().removePrefix("v").removePrefix("V")
    return if (cleaned.matches(Regex("^\\d+\\.\\d+\\.\\d+$"))) cleaned else defaultVersion
}

fun resolveVersionCode(project: org.gradle.api.Project): Int {
    val defaultCode = 3
    val raw = (project.findProperty("appVersionCode") as? String)
        ?: System.getenv("APP_VERSION_CODE")
        ?: return defaultCode
    return raw.trim().toIntOrNull()?.takeIf { it > 0 } ?: defaultCode
}

fun resolveGitCommitHash(project: org.gradle.api.Project, projectDir: File): String {
    val rawExplicit = (project.findProperty("gitCommitHash") as? String)
        ?: System.getenv("APP_GIT_HASH")
        ?: System.getenv("GITHUB_SHA")
    if (!rawExplicit.isNullOrBlank()) {
        val candidate = rawExplicit.trim().take(7)
        if (candidate.matches(Regex("^[0-9a-fA-F]{7,12}$"))) {
            return candidate.lowercase()
        }
    }
    return try {
        val proc = ProcessBuilder("git", "rev-parse", "--short=7", "HEAD")
            .directory(projectDir)
            .redirectErrorStream(true)
            .start()
        val hash = proc.inputStream.bufferedReader().readText().trim()
        if (proc.waitFor() == 0 && hash.matches(Regex("^[0-9a-fA-F]{7,12}$"))) hash else "local"
    } catch (_: Throwable) {
        "local"
    }
}

val appBaseVersionName = resolveBaseVersionName(project)
val appResolvedVersionCode = resolveVersionCode(project)
val gitCommitHash = resolveGitCommitHash(project, rootProject.projectDir)
val appVersionDisplay = "v$appBaseVersionName (build $gitCommitHash)"

android {
    namespace = "top.pengyg.antiproxy"
    compileSdk = 37
    buildToolsVersion = "36.0.0"

    defaultConfig {
        applicationId = "top.pengyg.antiproxy"
        minSdk = 26
        targetSdk = 36
        versionCode = appResolvedVersionCode
        versionName = "$appBaseVersionName (build $gitCommitHash)"
        buildConfigField("String", "BASE_VERSION_NAME", "\"$appBaseVersionName\"")
        buildConfigField("String", "GIT_COMMIT_HASH", "\"$gitCommitHash\"")
        buildConfigField("String", "VERSION_DISPLAY", "\"$appVersionDisplay\"")

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    splits {
        abi {
            isEnable = true
            reset()
            include("arm64-v8a", "x86_64")
            isUniversalApk = true
        }
    }

    val storeFilePath = System.getenv("RELEASE_STORE_FILE").orEmpty().trim()
    val storePassword = System.getenv("RELEASE_STORE_PASSWORD").orEmpty()
    val keyAlias = System.getenv("RELEASE_KEY_ALIAS").orEmpty()
    val keyPassword = System.getenv("RELEASE_KEY_PASSWORD").orEmpty()
    val hasCustomReleaseSigning = storeFilePath.isNotEmpty() &&
        File(storeFilePath).isFile &&
        storePassword.isNotEmpty() &&
        keyAlias.isNotEmpty() &&
        keyPassword.isNotEmpty()

    if (hasCustomReleaseSigning) {
        signingConfigs {
            create("release") {
                storeFile = File(storeFilePath)
                this.storePassword = storePassword
                this.keyAlias = keyAlias
                this.keyPassword = keyPassword
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            signingConfig = if (hasCustomReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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
            // 仅保留项目中实际维护的 64 位架构（arm64-v8a / x86_64），裁剪第三方 AAR 中未适配的 32 位库
            excludes += listOf("**/armeabi-v7a/**", "**/x86/**")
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
