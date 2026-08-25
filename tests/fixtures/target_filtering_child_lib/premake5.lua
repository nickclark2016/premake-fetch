workspace "TargetFilteringChildLib"
    configurations { "Debug", "Release" }

    project "ChildTargetProj"
        kind "StaticLib"
        language "C++"

    project "ChildTestsProj"
        kind "ConsoleApp"
        language "C++"

return {
    name = "child_lib"
}
