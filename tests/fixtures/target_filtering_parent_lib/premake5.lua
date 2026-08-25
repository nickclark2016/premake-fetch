local child = fetch("target_filtering_child_lib", {
    path = "../target_filtering_child_lib"
})

workspace "TargetFilteringParentLib"
    configurations { "Debug", "Release" }

    project "ParentTargetProj"
        kind "StaticLib"
        language "C++"

    project "ParentTestsProj"
        kind "ConsoleApp"
        language "C++"

return {
    child = child
}
