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
    val configureAndroid: () -> Unit = {
        val android = project.extensions.findByName("android")
        if (android != null) {
            for (method in android.javaClass.methods) {
                if (method.name in listOf("compileSdkVersion", "setCompileSdkVersion", "setCompileSdk")) {
                    if (method.parameterCount == 1 &&
                        (method.parameterTypes[0] == Int::class.javaPrimitiveType ||
                         method.parameterTypes[0] == java.lang.Integer::class.java)
                    ) {
                        try {
                            method.invoke(android, 35)
                        } catch (_: Exception) {}
                    }
                }
            }
        }
    }

    if (project.state.executed) {
        configureAndroid()
    } else {
        project.afterEvaluate {
            configureAndroid()
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
