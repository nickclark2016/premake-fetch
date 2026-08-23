workspace "LiftingWksLib"
    configurations { "Debug", "Release" }
    platforms { "x64" }
    defines { "LIFTING_WKS_MACRO=1" }

    project "LiftingWksProject"
        kind "StaticLib"
        language "C++"
        defines { "LIFTING_PRJ_MACRO=1" }

        usage "LiftingWksProjectUsage"
            defines { "LIFTING_WKS_PRJ_USAGE=1" }
