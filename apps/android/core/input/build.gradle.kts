plugins {
    alias(libs.plugins.kotlin.jvm)
}

kotlin { jvmToolchain(17) }

dependencies {
    testImplementation(libs.kotlinx.serialization.json)
    testImplementation(libs.junit)
}
