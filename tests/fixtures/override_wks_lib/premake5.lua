workspace "OverrideWksLib"
    configurations { "Debug", "Release" }
    location "build_override"
    startproject "OverrideWksProject"

project "OverrideWksProject"
    kind "StaticLib"
    language "C++"
    group "InternalGroup"
    files { "src/**.cpp" }

return { version = "1.0" }
