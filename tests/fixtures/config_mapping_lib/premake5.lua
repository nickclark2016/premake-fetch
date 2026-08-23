workspace "ConfigMappingWks"
    configurations { "Debug", "RelWithDebInfo", "Release", "Dist" }
    platforms { "x86_64", "Win32" }

    filter "configurations:RelWithDebInfo"
        defines { "WKS_RELWITHDEBINFO=1" }

    filter "configurations:Dist"
        defines { "WKS_DIST=1" }

    filter "platforms:x86_64"
        defines { "WKS_X86_64=1" }

    filter {}

    project "ConfigMappingProject"
        kind "StaticLib"
        language "C++"
        files { "src/**.cpp" }
        defines { "MAPPING_PRJ_GLOBAL=1" }

        filter "configurations:RelWithDebInfo"
            defines { "PRJ_RELWITHDEBINFO=1", "OPTIMIZATION_LEVEL=2" }
            optimize "On"

        filter "configurations:Debug or RelWithDebInfo"
            defines { "PRJ_DEBUG_OR_RELWITHDEBINFO=1" }

        filter "platforms:x86_64"
            defines { "PRJ_X86_64=1" }

        filter "configurations:Debug"
            defines { "PRJ_DEBUG_ONLY=1" }

        filter "system:windows"
            defines { "PRJ_WINDOWS_ONLY=1" }

        filter {}
