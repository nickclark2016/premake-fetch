workspace "ConfigMappingUsagesWks"
    configurations { "Debug", "Release" }
    platforms { "Win64" }

    local wks = premake.api.scope.workspace
    wks.usages = wks.usages or {}
    local ws_usage = {
        name = "dep_ws_usage",
        workspace = wks,
        blocks = {
            {
                _filters = { "configurations:Release" },
                _criteria = premake.criteria.new({ "configurations:Release" }),
                defines = { "WS_REL_USAGE=1" }
            }
        }
    }
    table.insert(wks.usages, ws_usage)
    wks.usages["dep_ws_usage"] = ws_usage

    project "ConfigMappingUsageDep"
        kind "StaticLib"
        language "C++"
        files { "src/**.cpp" }

        usage "INTERFACE"
            filter { "configurations:Release" }
                defines { "DEP_REL_USAGE=1" }
            filter { "platforms:Win64" }
                defines { "DEP_WIN64_USAGE=1" }
            filter {}

        usage "dep_named_usage"
            filter { "configurations:Release" }
                defines { "DEP_NAMED_REL_USAGE=1" }
            filter {}
