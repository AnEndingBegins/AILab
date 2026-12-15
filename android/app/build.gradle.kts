plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val stagedModelAssets = layout.buildDirectory.dir("generated/modelAssets")
val stageOfflineModels = tasks.register<Sync>("stageOfflineModels") {
    val deployment = rootProject.file("../work/models-int8/deployment")
    from(deployment)
    into(stagedModelAssets.map { it.dir("models") })
    doFirst {
        require(deployment.resolve("manifest.json").isFile) {
            "Offline INT8 bundle missing at ${deployment.absolutePath}; run tools/quantize_models_int8.py first."
        }
    }
}

android {
    sourceSets.getByName("main").assets.srcDir(stagedModelAssets)
    namespace = "com.example.onnx_mobile_demo"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"
    externalNativeBuild {
        cmake {
            path = file("../../native/ailab_mnn/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    androidResources {
        // Keep large inference files uncompressed so first-launch extraction is faster.
        noCompress += listOf("mnn", "weight", "data", "onnx", "mtok", "model", "moc3")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    packaging {
        jniLibs {
            excludes += setOf("**/armeabi-v7a/**", "**/x86/**", "**/x86_64/**")
        }
    }
    defaultConfig {
        externalNativeBuild {
            cmake {
                targets += "ailab_native"
                abiFilters += "arm64-v8a"
            }
        }
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.onnx_mobile_demo"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        ndk {
            abiFilters += listOf("arm64-v8a")
        }
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        configureEach {
            ndk.abiFilters.clear()
            ndk.abiFilters += "arm64-v8a"
        }
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.20.0")
}

// Ensure the generated model asset tree exists before Android packages app assets.
tasks.configureEach {
    if (name.startsWith("merge") && name.endsWith("Assets")) {
        dependsOn(stageOfflineModels)
    }
}
