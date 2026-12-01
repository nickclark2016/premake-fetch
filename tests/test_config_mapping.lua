--
-- tests/test_config_mapping.lua
-- Unit tests for configuration and platform matrix remapping.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_config_mapping")

local p = premake
local m = premake.modules.fetch

function suite.setup()
    m.reset()
    p.api.rootContainer().workspaces = {}
    io._includedFiles = {}
    workspace "HostWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build"
end

local function get_baked_project_config(wks_name, prj_name, buildcfg, platform)
    local wks = p.global.getWorkspace(wks_name)
    test.isnotnil(wks, "Workspace '" .. wks_name .. "' not found")
    local baked_wks = p.oven.bakeWorkspace(wks)
    local prj = baked_wks.projects[prj_name]
    test.isnotnil(prj, "Project '" .. prj_name .. "' not found in baked workspace")
    local cfg = p.project.getconfig(prj, buildcfg or "Debug", platform or "x64")
    test.isnotnil(cfg, "Configuration not found for project '" .. prj_name .. "' (" .. tostring(buildcfg) .. "/" .. tostring(platform) .. ")")
    return cfg, prj, baked_wks
end

-- Test 1: Unit tests on remap_filter_string helper
function suite.remapFilterStringUnitTests()
    local config_map = { ["Release"] = "RelWithDebInfo", ["Dist"] = "Master" }
    local platform_map = { ["x64"] = "x86_64", ["Win32"] = "x86" }

    -- Simple config remapping
    test.isequal("configurations:Release", m.remap_filter_string("configurations:RelWithDebInfo", config_map, "configurations"))
    test.isequal("configurations:Dist", m.remap_filter_string("configurations:Master", config_map, "configurations"))

    -- Composite "or" remapping
    test.isequal("configurations:Debug or Release", m.remap_filter_string("configurations:Debug or RelWithDebInfo", config_map, "configurations"))
    test.isequal("configurations:Release or Debug", m.remap_filter_string("configurations:RelWithDebInfo or Debug", config_map, "configurations"))

    -- Negated filters
    test.isequal("configurations:not Release", m.remap_filter_string("configurations:not RelWithDebInfo", config_map, "configurations"))
    test.isequal("not configurations:Release", m.remap_filter_string("not configurations:RelWithDebInfo", config_map, "configurations"))

    -- Simple platform remapping
    test.isequal("platforms:x64", m.remap_filter_string("platforms:x86_64", platform_map, "platforms"))
    test.isequal("platforms:Win32", m.remap_filter_string("platforms:x86", platform_map, "platforms"))

    -- Composite platform remapping
    test.isequal("platforms:x64 or ARM64", m.remap_filter_string("platforms:x86_64 or ARM64", platform_map, "platforms"))

    -- Case-insensitive matching
    local lower_map = { ["Release"] = "relwithdebinfo" }
    test.isequal("configurations:Release", m.remap_filter_string("configurations:RelWithDebInfo", lower_map, "configurations"))

    -- List / multi-value mapping
    local multi_map = { ["Release"] = { "RelWithDebInfo", "MinSizeRel" } }
    test.isequal("configurations:Release", m.remap_filter_string("configurations:RelWithDebInfo", multi_map, "configurations"))
    test.isequal("configurations:Release", m.remap_filter_string("configurations:MinSizeRel", multi_map, "configurations"))

    -- Unmapped filters preserved untouched
    test.isequal("system:windows", m.remap_filter_string("system:windows", config_map, "configurations"))
    test.isequal("configurations:Debug", m.remap_filter_string("configurations:Debug", config_map, "configurations"))
    test.isequal("kind:StaticLib", m.remap_filter_string("kind:StaticLib", platform_map, "platforms"))
end

-- Test 2: Simple Configuration Remapping
function suite.simpleConfigRemap()
    fetch("config_mapping_lib", {
        path = "./fixtures/config_mapping_lib"
    }, {
        config_map = {
            ["Release"] = "RelWithDebInfo"
        }
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["ConfigMappingProject"]
    test.isnotnil(prj)

    local found_remapped_block = false
    for _, blk in ipairs(prj.blocks) do
        local filters = blk._filters or (blk._criteria and blk._criteria.terms)
        if filters then
            for _, f in ipairs(filters) do
                if f == "configurations:Release" then
                    found_remapped_block = true
                end
                test.isfalse(f == "configurations:RelWithDebInfo", "Unmapped RelWithDebInfo filter should not exist")
            end
        end
    end
    test.istrue(found_remapped_block, "Remapped configurations:Release block should exist")
end

-- Test 3: Composite Filter Remapping
function suite.compositeFilterRemap()
    fetch("config_mapping_lib", {
        path = "./fixtures/config_mapping_lib"
    }, {
        config_map = {
            ["Release"] = "RelWithDebInfo"
        }
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["ConfigMappingProject"]
    test.isnotnil(prj)

    local found_composite_remapped = false
    for _, blk in ipairs(prj.blocks) do
        local filters = blk._filters or (blk._criteria and blk._criteria.terms)
        if filters then
            for _, f in ipairs(filters) do
                if f:find("configurations:Debug or Release", 1, true) or f:find("configurations:debug or release", 1, true) then
                    found_composite_remapped = true
                end
                test.isfalse(f:find("RelWithDebInfo", 1, true) ~= nil, "Filter should no longer contain RelWithDebInfo")
            end
        end
    end
    test.istrue(found_composite_remapped, "Composite filter should be remapped to 'configurations:Debug or Release'")
end

-- Test 4: Platform Remapping
function suite.platformRemap()
    fetch("config_mapping_lib", {
        path = "./fixtures/config_mapping_lib"
    }, {
        platform_map = {
            ["x64"] = "x86_64"
        }
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["ConfigMappingProject"]
    test.isnotnil(prj)

    local found_remapped_platform = false
    for _, blk in ipairs(prj.blocks) do
        local filters = blk._filters or (blk._criteria and blk._criteria.terms)
        if filters then
            for _, f in ipairs(filters) do
                if f == "platforms:x64" or f == "platforms:x64" then
                    found_remapped_platform = true
                end
                test.isfalse(f == "platforms:x86_64", "Filter should no longer contain platforms:x86_64")
            end
        end
    end
    test.istrue(found_remapped_platform, "Remapped platforms:x64 block should exist")
end

-- Test 5: Combined Config and Platform Remapping
function suite.combinedConfigAndPlatformRemap()
    fetch("config_mapping_lib", {
        path = "./fixtures/config_mapping_lib"
    }, {
        config_map = {
            ["Release"] = "RelWithDebInfo"
        },
        platform_map = {
            ["x64"] = "x86_64"
        }
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["ConfigMappingProject"]
    test.isnotnil(prj)

    local found_release = false
    local found_x64 = false

    for _, blk in ipairs(prj.blocks) do
        local filters = blk._filters or (blk._criteria and blk._criteria.terms)
        if filters then
            for _, f in ipairs(filters) do
                if f:find("configurations:Release", 1, true) then
                    found_release = true
                end
                if f:find("platforms:x64", 1, true) then
                    found_x64 = true
                end
            end
        end
    end

    test.istrue(found_release, "configurations:Release filter should exist")
    test.istrue(found_x64, "platforms:x64 filter should exist")
end

-- Test 6: Preserves Unmapped Filters
function suite.preservesUnmappedFilters()
    fetch("config_mapping_lib", {
        path = "./fixtures/config_mapping_lib"
    }, {
        config_map = {
            ["Release"] = "RelWithDebInfo"
        }
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["ConfigMappingProject"]
    test.isnotnil(prj)

    local found_debug = false
    local found_windows = false

    for _, blk in ipairs(prj.blocks) do
        local filters = blk._filters or (blk._criteria and blk._criteria.terms)
        if filters then
            for _, f in ipairs(filters) do
                if f == "configurations:Debug" or f == "configurations:debug" then
                    found_debug = true
                end
                if f == "system:windows" or f == "system:windows" then
                    found_windows = true
                end
            end
        end
    end

    test.istrue(found_debug, "Unmapped configurations:Debug should be preserved")
    test.istrue(found_windows, "Unmapped system:windows should be preserved")
end

-- Test 7: Table Signature With Config and Platform Map
function suite.tableSignatureWithMapping()
    fetch({
        name = "config_mapping_lib",
        path = "./fixtures/config_mapping_lib",
        config_map = {
            ["Release"] = "RelWithDebInfo"
        },
        platform_map = {
            ["x64"] = "x86_64"
        }
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["ConfigMappingProject"]
    test.isnotnil(prj)

    local found_release = false
    for _, blk in ipairs(prj.blocks) do
        local filters = blk._filters or (blk._criteria and blk._criteria.terms)
        if filters then
            for _, f in ipairs(filters) do
                if f:find("configurations:Release", 1, true) then
                    found_release = true
                end
            end
        end
    end
    test.istrue(found_release, "Single-table signature should correctly apply config_map")
end

-- Test 8: Bake Verification (Release and Debug configs)
function suite.bakeVerification()
    workspace "BakeMatrixWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_bake_matrix"

        fetch("config_mapping_lib", {
            path = "./fixtures/config_mapping_lib"
        }, {
            config_map = {
                ["Release"] = "RelWithDebInfo"
            },
            platform_map = {
                ["x64"] = "x86_64"
            }
        })

    local rel_cfg = get_baked_project_config("BakeMatrixWorkspace", "ConfigMappingProject", "Release", "x64")
    local dbg_cfg = get_baked_project_config("BakeMatrixWorkspace", "ConfigMappingProject", "Debug", "x64")

    -- In Release / x64 configuration:
    -- 1. Project global defines are present
    test.istrue(table.contains(rel_cfg.defines, "MAPPING_PRJ_GLOBAL=1"))

    -- 2. Remapped dependency RelWithDebInfo project blocks are active
    test.istrue(table.contains(rel_cfg.defines, "PRJ_RELWITHDEBINFO=1"), "PRJ_RELWITHDEBINFO should be active in Release")
    test.istrue(table.contains(rel_cfg.defines, "OPTIMIZATION_LEVEL=2"), "OPTIMIZATION_LEVEL should be active in Release")
    test.isequal("On", rel_cfg.optimize, "optimize On should be active in Release")

    -- 3. Remapped composite filter (Debug or RelWithDebInfo) is active in Release
    test.istrue(table.contains(rel_cfg.defines, "PRJ_DEBUG_OR_RELWITHDEBINFO=1"), "PRJ_DEBUG_OR_RELWITHDEBINFO should be active in Release")

    -- 4. Remapped inherited workspace RelWithDebInfo block is active in Release
    test.istrue(table.contains(rel_cfg.defines, "WKS_RELWITHDEBINFO=1"), "WKS_RELWITHDEBINFO should be active in Release")

    -- 5. Remapped platform x86_64 -> x64 block is active
    test.istrue(table.contains(rel_cfg.defines, "PRJ_X86_64=1"), "PRJ_X86_64 should be active on x64 platform")
    test.istrue(table.contains(rel_cfg.defines, "WKS_X86_64=1"), "WKS_X86_64 should be active on x64 platform")

    -- 6. Debug-only defines are NOT active in Release
    test.isfalse(table.contains(rel_cfg.defines or {}, "PRJ_DEBUG_ONLY=1"), "PRJ_DEBUG_ONLY should not be active in Release")

    -- In Debug / x64 configuration:
    -- 1. Project global defines are present
    test.istrue(table.contains(dbg_cfg.defines, "MAPPING_PRJ_GLOBAL=1"))

    -- 2. Debug defines are active
    test.istrue(table.contains(dbg_cfg.defines, "PRJ_DEBUG_ONLY=1"), "PRJ_DEBUG_ONLY should be active in Debug")
    test.istrue(table.contains(dbg_cfg.defines, "PRJ_DEBUG_OR_RELWITHDEBINFO=1"), "PRJ_DEBUG_OR_RELWITHDEBINFO should be active in Debug")

    -- 3. RelWithDebInfo defines are NOT active in Debug
    test.isfalse(table.contains(dbg_cfg.defines or {}, "PRJ_RELWITHDEBINFO=1"), "PRJ_RELWITHDEBINFO should not be active in Debug")
    test.isfalse(table.contains(dbg_cfg.defines or {}, "WKS_RELWITHDEBINFO=1"), "WKS_RELWITHDEBINFO should not be active in Debug")

    -- 4. Platform defines are active in Debug on x64
    test.istrue(table.contains(dbg_cfg.defines, "PRJ_X86_64=1"), "PRJ_X86_64 should be active in Debug on x64 platform")
end

-- Test 9: Project usage blocks are remapped with config_map and platform_map
function suite.projectUsageRemap()
    workspace "UsageMappingHostWks"
        configurations { "Debug", "RelWithDebugInfo" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_usage_mapping"

        fetch("config_mapping_usages_lib", {
            path = "./fixtures/config_mapping_usages_lib"
        }, {
            config_map = {
                ["RelWithDebugInfo"] = "Release"
            },
            platform_map = {
                ["x64"] = "Win64"
            }
        })

        project "UsageConsumerApp"
            kind "ConsoleApp"
            language "C++"
            uses { "ConfigMappingUsageDep", "dep_named_usage" }

    p.oven.bake()
    local wks = p.global.getWorkspace("UsageMappingHostWks")
    local prj = wks.projects["UsageConsumerApp"]
    test.isnotnil(prj)
    local rel_cfg = p.project.getconfig(prj, "RelWithDebugInfo", "x64")
    local dbg_cfg = p.project.getconfig(prj, "Debug", "x64")

    test.istrue(table.contains(rel_cfg.defines, "DEP_REL_USAGE=1"), "DEP_REL_USAGE should be active in RelWithDebugInfo|x64")
    test.istrue(table.contains(rel_cfg.defines, "DEP_WIN64_USAGE=1"), "DEP_WIN64_USAGE should be active in RelWithDebugInfo|x64")
    test.istrue(table.contains(rel_cfg.defines, "DEP_NAMED_REL_USAGE=1"), "DEP_NAMED_REL_USAGE should be active in RelWithDebugInfo|x64")

    test.isfalse(table.contains(dbg_cfg.defines or {}, "DEP_REL_USAGE=1"), "DEP_REL_USAGE should not be active in Debug|x64")
    test.isfalse(table.contains(dbg_cfg.defines or {}, "DEP_NAMED_REL_USAGE=1"), "DEP_NAMED_REL_USAGE should not be active in Debug|x64")
    test.istrue(table.contains(dbg_cfg.defines, "DEP_WIN64_USAGE=1"), "DEP_WIN64_USAGE should be active in Debug|x64")
end

-- Test 10: Workspace-level usage blocks are remapped with config_map (and host collisions are not mutated)
function suite.workspaceUsageRemap()
    workspace "WksUsageMappingHostWks"
        configurations { "Debug", "RelWithDebugInfo" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_wks_usage_mapping"

        fetch("config_mapping_usages_lib", {
            path = "./fixtures/config_mapping_usages_lib"
        }, {
            config_map = {
                ["RelWithDebugInfo"] = "Release"
            }
        })

    local wks = p.global.getWorkspace("WksUsageMappingHostWks")
    test.isnotnil(wks)
    test.isnotnil(wks.usages)

    local ws_usg = wks.usages["dep_ws_usage"]
    test.isnotnil(ws_usg, "Lifted workspace usage 'dep_ws_usage' should exist")
    test.isnotnil(ws_usg.blocks and ws_usg.blocks[1], "Lifted workspace usage should have a block")

    local filters = ws_usg.blocks[1]._filters or (ws_usg.blocks[1]._criteria and ws_usg.blocks[1]._criteria.terms)
    test.isnotnil(filters)
    test.istrue(table.contains(filters, "configurations:RelWithDebugInfo"), "Workspace usage filter should be remapped to configurations:RelWithDebugInfo")
    test.isfalse(table.contains(filters, "configurations:Release"), "Workspace usage filter should no longer contain configurations:Release")
end
