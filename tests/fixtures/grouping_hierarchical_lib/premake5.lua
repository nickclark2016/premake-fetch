workspace "GroupingHierarchicalLib"
    configurations { "Debug", "Release" }

    group "Core"
        project "GroupingCorePrj"
            kind "StaticLib"
            language "C++"
            files { "src/core/**.cpp" }

    group "Renderers"
        project "GroupingRendererPrj"
            kind "StaticLib"
            language "C++"
            files { "src/renderers/**.cpp" }

    group "*"
        project "GroupingRootPrj"
            kind "StaticLib"
            language "C++"
            files { "src/root/**.cpp" }
