plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.kotlin.android) apply false
    alias(libs.plugins.kotlin.jvm) apply false
    alias(libs.plugins.kotlin.compose) apply false
    alias(libs.plugins.ktlint) apply false
}

// Shared fixtures live at the repository root; JVM tests read them from disk.
val fixturesDir = rootProject.file("../../fixtures").absolutePath

subprojects {
    // Kotlin format gate for our own code (rules in .editorconfig); CI runs ktlintCheck.
    apply(plugin = "org.jlleitschuh.gradle.ktlint")
    extensions.configure<org.jlleitschuh.gradle.ktlint.KtlintExtension> {
        version.set(rootProject.extensions.getByType<VersionCatalogsExtension>().named("libs").findVersion("ktlint").get().requiredVersion)
        filter { exclude { it.file.path.contains("${File.separator}build${File.separator}") } }
    }
    tasks.withType<Test>().configureEach {
        systemProperty("fixtures.dir", fixturesDir)
        testLogging {
            events("failed")
            exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
        }
    }
}
