plugins {
    alias(libs.plugins.kotlin.jvm)
}

kotlin { jvmToolchain(17) }

dependencies {
    api(project(":core:score"))
    testImplementation(project(":core:input"))
    testImplementation(libs.kotlinx.serialization.json)
    testImplementation(libs.junit)
}
