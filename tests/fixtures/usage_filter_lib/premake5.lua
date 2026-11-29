workspace "UsageFilterDepWks"
    configurations { "Debug", "Release" }
    platforms { "x64" }

    project "UsageFilterDep"
        kind "StaticLib"
        language "C++"
        files { "src/**.cpp" }

        usage "INTERFACE"
            defines { "DEP_INTERFACE_BASE=1" }

            filter { "configurations:Debug" }
                defines { "DEP_INTERFACE_DEBUG=1" }

            filter { "kind:StaticLib" }
                defines { "DEP_INTERFACE_STATIC_ONLY=1" }

            filter {}
