import java.net.URI

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
}

// Verovio (LGPL-3.0) is built from its pinned source release into its own libverovio.so.
val verovioVersion = "6.4.1"
val verovioRoot = rootProject.layout.projectDirectory.dir(".verovio")
val verovioSrc = verovioRoot.dir("verovio-version-$verovioVersion")

val fetchVerovio by tasks.registering {
    description = "Downloads and unpacks the Verovio $verovioVersion source release."
    val marker = verovioSrc.file("cmake/CMakeLists.txt").asFile
    outputs.file(marker)
    onlyIf { !marker.exists() }
    doLast {
        val archive = verovioRoot.file("verovio-$verovioVersion.tar.gz").asFile
        archive.parentFile.mkdirs()
        URI("https://github.com/rism-digital/verovio/archive/refs/tags/version-$verovioVersion.tar.gz")
            .toURL().openStream().use { input -> archive.outputStream().use { input.copyTo(it) } }
        project.copy {
            from(project.tarTree(project.resources.gzip(archive)))
            into(verovioRoot)
            exclude("*/bindings/**", "*/emscripten/**", "*/doc/**", "*/fonts/**", "*/test-suite/**")
        }
    }
}

val generatedAssets = layout.buildDirectory.dir("generated/pianocoach-assets")

// Bundles the shared example scores and the Verovio resource data as assets.
val syncAssets by tasks.registering(Sync::class) {
    dependsOn(fetchVerovio)
    from(rootProject.file("../../fixtures/scores")) {
        include("*.musicxml")
        into("scores")
    }
    from(verovioSrc.dir("data")) {
        include("**/*.xml", "**/*.svg", "**/*.css", "**/*.json")
        into("verovio")
    }
    into(generatedAssets)
}

android {
    namespace = "io.github.lingshf.pianocoach"
    compileSdk = 35
    ndkVersion = "27.2.12479018"

    defaultConfig {
        applicationId = "io.github.lingshf.pianocoach"
        minSdk = 29
        targetSdk = 35
        versionCode = 1
        versionName = "0.1.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
        externalNativeBuild {
            cmake {
                arguments += listOf(
                    "-DANDROID_STL=c++_shared",
                    "-DVEROVIO_SRC=${verovioSrc.asFile.absolutePath.replace('\\', '/')}",
                )
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    sourceSets["main"].assets.srcDir(generatedAssets)

    buildFeatures {
        compose = true
        prefab = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
    }

    packaging {
        jniLibs { useLegacyPackaging = false }
    }
}

kotlin { jvmToolchain(17) }

tasks.named("preBuild") { dependsOn(syncAssets) }
tasks.configureEach {
    if (name.startsWith("configureCMake") || name.startsWith("buildCMake")) dependsOn(fetchVerovio)
}

dependencies {
    implementation(project(":core:score"))
    implementation(project(":core:input"))
    implementation(project(":core:practice"))
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.compose.material3)
    implementation(libs.oboe)
    implementation(libs.androidsvg)

    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.robolectric)
    testImplementation(libs.androidx.test.junit)
    testImplementation(platform(libs.compose.bom))
    testImplementation(libs.compose.ui.test.junit4)
    debugImplementation(libs.compose.ui.test.manifest)
}
