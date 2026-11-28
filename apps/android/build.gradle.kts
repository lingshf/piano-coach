plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.kotlin.android) apply false
    alias(libs.plugins.kotlin.jvm) apply false
    alias(libs.plugins.kotlin.compose) apply false
}

// Shared fixtures live at the repository root; JVM tests read them from disk.
val fixturesDir = rootProject.file("../../fixtures").absolutePath

subprojects {
    tasks.withType<Test>().configureEach {
        systemProperty("fixtures.dir", fixturesDir)
        testLogging {
            events("failed")
            exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
        }
    }
}
