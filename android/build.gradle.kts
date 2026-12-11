import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.tasks.KotlinJvmCompile

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// Flutter 3.44's Gradle plugin applies kotlin-android to every plugin module
// that doesn't apply it itself. tflite_flutter 0.12.1 (Java 11, a stray .kt
// file, no Kotlin config) then compiles Kotlin at the JDK's default target and
// fails Kotlin's JVM-target check. Compile each module's Kotlin at the target
// of its own javac task, which is exactly what that check compares against.
subprojects {
    tasks.withType<KotlinJvmCompile>().configureEach {
        val javac = project.tasks.findByName(name.replace("Kotlin", "JavaWithJavac"))
        if (javac is JavaCompile) {
            compilerOptions.jvmTarget.set(JvmTarget.fromTarget(javac.targetCompatibility))
        }
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
