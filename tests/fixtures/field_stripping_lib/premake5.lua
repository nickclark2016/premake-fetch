workspace "FieldStrippingWorkspace"
    configurations { "Debug", "Release" }
    platforms { "x64" }
    defaultplatform "x64"
    location "build_field_stripping"
    filename "FieldStrippingCustomFilename"
    startproject "FieldStrippingProject"

    defines { "WKS_GLOBAL_DEF=1", "SHARED_FEATURE" }
    toolset "clang"
    includedirs { "include/common" }
    warnings "Extra"
    cppdialect "C++17"

    filter "configurations:Debug"
        defines { "WKS_DEBUG_ONLY" }

project "FieldStrippingProject"
    kind "StaticLib"
    language "C++"
    files { "src/**.cpp" }
    defines { "PRJ_DEF=1" }

    filter "configurations:Release"
        defines { "PRJ_RELEASE_ONLY" }

return { version = "2.0" }
