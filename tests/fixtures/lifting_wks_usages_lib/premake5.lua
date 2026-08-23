workspace "LiftingWksUsagesLib"
    configurations { "Debug", "Release" }
    platforms { "x64" }

    local wks = premake.api.scope.workspace
    wks.usages = wks.usages or {}
    local custom_usage = { name = "WorkspaceLevelUsage", is_custom = true, workspace = wks }
    table.insert(wks.usages, custom_usage)
    wks.usages["WorkspaceLevelUsage"] = custom_usage

    project "WksUsageProject"
        kind "StaticLib"
        language "C++"
