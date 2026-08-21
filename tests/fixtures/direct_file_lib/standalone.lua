project "DirectFileLib"
    kind "StaticLib"
    language "C++"
    targetdir "bin/%{cfg.buildcfg}"
    files { "src/**.cpp" }
