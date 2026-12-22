// The ONNX plugin declares API 33. Its AndroidX dependencies require a newer SDK.
project(":onnxruntime") {
    pluginManager.withPlugin("com.android.library") {
        extensions.configure<com.android.build.api.variant.LibraryAndroidComponentsExtension> {
            finalizeDsl {
                it.compileSdk = 36
                // Use Microsoft's Android AAR for 16 KiB devices and x86_64 emulators.
                // The Dart plugin ships older, ARM-only shared objects.
                it.sourceSets.getByName("main").jniLibs.setSrcDirs(emptyList<File>())
            }
        }
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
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
