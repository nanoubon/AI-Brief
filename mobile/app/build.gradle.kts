plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "dev.aibrief"
    compileSdk { version = release(37) { minorApiLevel = 1 } } // Compose 1.13 needs 37.1
    ndkVersion = "30.0.16248370"

    defaultConfig {
        applicationId = "dev.aibrief"
        minSdk = 26
        targetSdk = 37
        versionCode = 1
        versionName = "0.1.0"
        ndk { abiFilters += "arm64-v8a" }
    }

    buildTypes {
        debug { applicationIdSuffix = ".debug" }
    }

    buildFeatures { compose = true }
    sourceSets["main"].kotlin.directories.add(layout.buildDirectory.dir("generated/uniffi").get().asFile.path)
}

dependencies {
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.material.icons.core)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.coil.compose)
    implementation(libs.coil.network.okhttp)
    implementation(libs.androidx.activity.compose)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.jna) { artifact { type = "aar" } }
    implementation(libs.rustls.platform.verifier)
    testImplementation(libs.junit)
}

// --- Rust bridge (../bridge): .so via cargo-ndk, Kotlin bindings via uniffi-bindgen ---

val bridgeDir = rootProject.file("bridge")
val jniLibsDir = file("src/main/jniLibs")
val bridgeSo = File(jniLibsDir, "arm64-v8a/libaibrief_bridge.so")
val uniffiOut = layout.buildDirectory.dir("generated/uniffi")
val home = System.getProperty("user.home")
// Android Studio does not read ~/.zshrc; rustup here is keg-only.
val cargoPath = "$home/.cargo/bin:/opt/homebrew/opt/rustup/bin:${System.getenv("PATH")}"
val cargo = cargoPath.split(':').map { File(it, "cargo") }.firstOrNull { it.canExecute() }?.path ?: "cargo"

val lockVersion = Regex("""name = "rustls-platform-verifier-android"\s+version = "([^"]+)"""")
    .find(File(bridgeDir, "Cargo.lock").readText())?.groupValues?.get(1)
check(lockVersion == libs.versions.rustlsPlatformVerifier.get()) {
    "rustlsPlatformVerifier in libs.versions.toml must be $lockVersion (bridge/Cargo.lock)"
}

// No declared inputs: always runs, cargo's own incremental build makes the no-op fast.
val cargoNdk = tasks.register<Exec>("cargoNdk") {
    workingDir = bridgeDir
    environment("PATH", cargoPath)
    doFirst { environment("ANDROID_NDK_HOME", androidComponents.sdkComponents.ndkDirectory.get().asFile.path) }
    commandLine(cargo, "ndk", "-t", "arm64-v8a", "-o", jniLibsDir.path, "build", "--release")
}

val uniffiBindgen = tasks.register<Exec>("uniffiBindgen") {
    dependsOn(cargoNdk)
    workingDir = bridgeDir
    environment("PATH", cargoPath)
    inputs.file(bridgeSo)
    outputs.dir(uniffiOut)
    doFirst { uniffiOut.get().asFile.deleteRecursively() }
    commandLine(
        cargo, "run", "-q", "--bin", "uniffi-bindgen", "--", "generate",
        "--library", bridgeSo.path, "--language", "kotlin", "--no-format",
        "--out-dir", uniffiOut.get().asFile.path,
    )
}

tasks.named("preBuild") { dependsOn(uniffiBindgen) }
