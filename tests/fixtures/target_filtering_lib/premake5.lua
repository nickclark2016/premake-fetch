workspace "TargetFilteringLib"
    configurations { "Debug", "Release" }
    platforms { "x64" }

    project "FilterCore"
        kind "StaticLib"
        language "C++"
        links { "FilterInternal", "FilterCoreTests", "m" }
        dependson { "FilterShaderCompiler" }

    project "FilterInternal"
        kind "StaticLib"
        language "C++"

    project "FilterOpenGLRenderer"
        kind "StaticLib"
        language "C++"
        links { "FilterCore", "FilterInternal", "FilterSampleApp" }
        dependson { "FilterShaderCompiler" }

    project "FilterVulkanRenderer"
        kind "StaticLib"
        language "C++"
        links { "FilterCore" }
        uses { "FilterUsage", "FilterCoreTests" }

        usage "FilterUsage"
            defines { "FILTER_USAGE_ACTIVE=1" }

    project "FilterShaderCompiler"
        kind "Utility"

    project "FilterCoreTests"
        kind "ConsoleApp"
        language "C++"
        links { "FilterCore" }

    project "FilterSampleApp"
        kind "WindowedApp"
        language "C++"
        links { "FilterOpenGLRenderer" }

    project "FilterBenchmark"
        kind "ConsoleApp"
        language "C++"
        links { "FilterCore" }

return {
    version = "1.0.0"
}
