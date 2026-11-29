--
-- tests/test_block_shielding.lua
-- Unit tests for configuration isolation and block shielding of fetched projects.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_block_shielding")

local p = premake
local m = premake.modules.fetch

function suite.setup()
    m.reset()
    p.api.rootContainer().workspaces = {}
    io._includedFiles = {}
end

local function get_baked_project_config(wks_name, prj_name, buildcfg, platform)
    local wks = p.global.getWorkspace(wks_name)
    test.isnotnil(wks, "Workspace '" .. wks_name .. "' not found")
    local baked_wks = p.oven.bakeWorkspace(wks)
    local prj = baked_wks.projects[prj_name]
    test.isnotnil(prj, "Project '" .. prj_name .. "' not found in baked workspace")
    local cfg = p.project.getconfig(prj, buildcfg or "Debug", platform or "x64")
    test.isnotnil(cfg, "Configuration not found for project '" .. prj_name .. "'")
    return cfg, prj, baked_wks
end

-- Test 1: Procedural Build Setting Shielding (Default behavior)
function suite.proceduralBuildSettingShielding()
    workspace "ShieldHostWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_shield_test"

        -- Strict host build settings
        defines { "HOST_STRICT_DEF=1", "HOST_MACRO=1" }
        fatalwarnings { "All" }
        warnings "Extra"
        buildoptions { "-Wall", "-Werror" }
        toolset "clang"
        includedirs { "host/include/strict" }

        local mock = fetch("mock_lib", {
            path = "./fixtures/mock_lib"
        })

        project "HostApp"
            kind "ConsoleApp"
            language "C++"
            files { "src/main.cpp" }

    local host_cfg = get_baked_project_config("ShieldHostWorkspace", "HostApp", "Debug", "x64")
    local mock_cfg = get_baked_project_config("ShieldHostWorkspace", "mock_lib", "Debug", "x64")

    -- Verify host project inherits all host settings
    test.istrue(table.contains(host_cfg.defines, "HOST_STRICT_DEF=1"))
    test.istrue(table.contains(host_cfg.defines, "HOST_MACRO=1"))
    test.istrue(table.contains(host_cfg.fatalwarnings, "All"))
    test.isequal("Extra", host_cfg.warnings)
    test.istrue(table.contains(host_cfg.buildoptions, "-Wall"))
    test.isequal("clang", host_cfg.toolset)
    test.istrue(#host_cfg.includedirs > 0)

    -- Verify fetched dependency has host settings shielded
    test.isfalse(table.contains(mock_cfg.defines or {}, "HOST_STRICT_DEF=1"))
    test.isfalse(table.contains(mock_cfg.defines or {}, "HOST_MACRO=1"))
    test.isfalse(table.contains(mock_cfg.fatalwarnings or {}, "All"))
    test.isfalse(table.contains(mock_cfg.buildoptions or {}, "-Wall"))
    test.isfalse(table.contains(mock_cfg.buildoptions or {}, "-Werror"))
    for _, dir in ipairs(mock_cfg.includedirs or {}) do
        test.isfalse(dir:find("host/include/strict", 1, true) ~= nil)
    end
end

-- Test 2: Structural Matrix Context Preservation
function suite.structuralMatrixPreservation()
    workspace "MatrixWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64", "x86" }
        defaultplatform "x64"
        location "build_matrix_test"

        filter "configurations:Debug"
            defines { "HOST_DEBUG_GLOBAL=1" }

        filter "configurations:Release"
            defines { "HOST_RELEASE_GLOBAL=1" }

        filter {}

        fetch("field_stripping_lib", {
            path = "./fixtures/field_stripping_lib"
        })

    local wks = p.global.getWorkspace("MatrixWorkspace")
    local baked_wks = p.oven.bakeWorkspace(wks)
    local prj = baked_wks.projects["FieldStrippingProject"]
    test.isnotnil(prj)

    -- Assert project compiles across the full configuration/platform matrix
    local debug_x64 = p.project.getconfig(prj, "Debug", "x64")
    local debug_x86 = p.project.getconfig(prj, "Debug", "x86")
    local release_x64 = p.project.getconfig(prj, "Release", "x64")
    local release_x86 = p.project.getconfig(prj, "Release", "x86")

    test.isnotnil(debug_x64)
    test.isnotnil(debug_x86)
    test.isnotnil(release_x64)
    test.isnotnil(release_x86)

    -- Project's own filter blocks work properly
    test.istrue(table.contains(debug_x64.defines, "PRJ_DEF=1"))
    test.istrue(table.contains(debug_x64.defines, "WKS_DEBUG_ONLY"))
    test.isfalse(table.contains(debug_x64.defines, "PRJ_RELEASE_ONLY"))
    test.isfalse(table.contains(debug_x64.defines, "HOST_DEBUG_GLOBAL=1"))

    test.istrue(table.contains(release_x64.defines, "PRJ_DEF=1"))
    test.istrue(table.contains(release_x64.defines, "PRJ_RELEASE_ONLY"))
    test.isfalse(table.contains(release_x64.defines, "WKS_DEBUG_ONLY"))
    test.isfalse(table.contains(release_x64.defines, "HOST_RELEASE_GLOBAL=1"))
end

-- Test 3: Custom Plugin API Shielding
function suite.customPluginAPIShielding()
    p.api.register {
        name = "custom_shielded_plugin_flag",
        scope = "config",
        kind = "string"
    }

    workspace "PluginShieldWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_plugin_shield"

        custom_shielded_plugin_flag "StrictSecurityLevel3"

        fetch("mock_lib", {
            path = "./fixtures/mock_lib"
        })

        project "PluginHostApp"
            kind "ConsoleApp"
            language "C++"
            files { "src/main.cpp" }

    local host_cfg = get_baked_project_config("PluginShieldWorkspace", "PluginHostApp", "Debug", "x64")
    local mock_cfg = get_baked_project_config("PluginShieldWorkspace", "mock_lib", "Debug", "x64")

    test.isequal("StrictSecurityLevel3", host_cfg.custom_shielded_plugin_flag)
    test.isnil(mock_cfg.custom_shielded_plugin_flag)
end

-- Test 4: Granular Explicit Opt-In (Dictionary syntax)
function suite.granularExplicitOptInDictionary()
    workspace "OptInDictWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_opt_in_dict"

        defines { "HOST_OPT_IN_DEF=1" }
        toolset "clang"
        warnings "Extra"
        buildoptions { "-O3" }

        fetch("mock_lib", {
            path = "./fixtures/mock_lib"
        }, {
            inherit = {
                defines = true,
                toolset = true,
                warnings = false,
                buildoptions = false
            }
        })

    local mock_cfg = get_baked_project_config("OptInDictWorkspace", "mock_lib", "Debug", "x64")

    test.istrue(table.contains(mock_cfg.defines, "HOST_OPT_IN_DEF=1"))
    test.isequal("clang", mock_cfg.toolset)
    test.isfalse(table.contains(mock_cfg.buildoptions or {}, "-O3"))
end

-- Test 5: Granular Explicit Opt-In (Array list syntax)
function suite.granularExplicitOptInArrayList()
    workspace "OptInListWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_opt_in_list"

        defines { "HOST_LIST_DEF=1" }
        includedirs { "host/shared_includes" }
        buildoptions { "-march=native" }

        fetch("mock_lib", {
            path = "./fixtures/mock_lib"
        }, {
            inherit = { "defines", "includedirs" }
        })

    local mock_cfg = get_baked_project_config("OptInListWorkspace", "mock_lib", "Debug", "x64")

    test.istrue(table.contains(mock_cfg.defines, "HOST_LIST_DEF=1"))
    test.isfalse(table.contains(mock_cfg.buildoptions or {}, "-march=native"))

    local found_inc = false
    for _, dir in ipairs(mock_cfg.includedirs or {}) do
        if dir:find("host/shared_includes", 1, true) then
            found_inc = true
            break
        end
    end
    test.istrue(found_inc, "Opted-in includedirs should be present")
end

-- Test 6: Boolean Opt-In (Inherit All)
function suite.booleanOptInInheritAll()
    workspace "OptInAllWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_opt_in_all"

        defines { "HOST_ALL_DEF=1" }
        warnings "Extra"
        fatalwarnings { "All" }

        fetch("mock_lib", {
            path = "./fixtures/mock_lib"
        }, {
            inherit = true
        })

    local mock_cfg = get_baked_project_config("OptInAllWorkspace", "mock_lib", "Debug", "x64")

    test.istrue(table.contains(mock_cfg.defines, "HOST_ALL_DEF=1"))
    test.isequal("Extra", mock_cfg.warnings)
    test.istrue(table.contains(mock_cfg.fatalwarnings, "All"))
end

-- Test 7: Host Removal Rules Shielding
function suite.hostRemovesShielding()
    workspace "RemovesShieldWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_removes_shield"

        removedefines { "VENDOR_CUSTOM_FLAG=1" }

        fetch("mock_lib", {
            path = "./fixtures/mock_lib"
        }, {
            config = function(prj)
                defines { "VENDOR_CUSTOM_FLAG=1" }
            end
        })

    local mock_cfg = get_baked_project_config("RemovesShieldWorkspace", "mock_lib", "Debug", "x64")
    test.istrue(table.contains(mock_cfg.defines, "VENDOR_CUSTOM_FLAG=1"), "Host removedefines should not remove dependency definitions when shielded")
end

-- Test 8: Dependency Workspace Settings Preserved
function suite.dependencyWorkspaceBlocksPreserved()
    workspace "DepWksPreserveWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_dep_wks_preserve"

        defines { "HOST_WKS_ONLY_DEF=1" }
        toolset "msc-v143"

        fetch("field_stripping_lib", {
            path = "./fixtures/field_stripping_lib"
        })

    local prj_cfg = get_baked_project_config("DepWksPreserveWorkspace", "FieldStrippingProject", "Debug", "x64")

    -- Dep's own workspace settings are preserved
    test.istrue(table.contains(prj_cfg.defines, "WKS_GLOBAL_DEF=1"))
    test.istrue(table.contains(prj_cfg.defines, "SHARED_FEATURE"))
    test.isequal("clang", prj_cfg.toolset)
    test.isequal("C++17", prj_cfg.cppdialect)

    -- Host workspace settings are shielded
    test.isfalse(table.contains(prj_cfg.defines, "HOST_WKS_ONLY_DEF=1"))
end

-- Test 9: Multiple Dependencies With Independent Policies
function suite.multipleDependenciesWithIndependentPolicies()
    workspace "MultiDepWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_multi_dep"

        defines { "SHARED_HOST_DEF=1" }
        toolset "gcc"

        fetch("mock_lib", {
            path = "./fixtures/mock_lib"
        }, {
            inherit = { defines = true }
        })

        fetch("mock_c_lib", {
            path = "./fixtures/mock_c_lib"
        }, {
            inherit = { toolset = true }
        })

    local mock_cfg = get_baked_project_config("MultiDepWorkspace", "mock_lib", "Debug", "x64")
    local mock_c_cfg = get_baked_project_config("MultiDepWorkspace", "mock_c_lib", "Debug", "x64")

    -- mock_lib gets defines, but not host workspace toolset
    test.istrue(table.contains(mock_cfg.defines, "SHARED_HOST_DEF=1"))
    test.isfalse(mock_cfg.toolset == "gcc")

    -- mock_c_lib gets toolset, but not defines
    test.isequal("gcc", mock_c_cfg.toolset)
    test.isfalse(table.contains(mock_c_cfg.defines or {}, "SHARED_HOST_DEF=1"))
end

local function get_baked_project_config_with_usages(wks_name, prj_name, buildcfg, platform)
    p.oven.bake()
    local wks = p.global.getWorkspace(wks_name)
    test.isnotnil(wks, "Workspace '" .. wks_name .. "' not found")
    local prj = wks.projects[prj_name]
    test.isnotnil(prj, "Project '" .. prj_name .. "' not found in baked workspace")
    local cfg = p.project.getconfig(prj, buildcfg or "Debug", platform or "x64")
    test.isnotnil(cfg, "Configuration not found for project '" .. prj_name .. "'")
    return cfg, prj, wks
end

-- Test 10: Host usage() + filter('kind:...') isolation
function suite.hostUsageKindFilterIsolation()
    workspace "HostUsageKindWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_host_usage_kind"

        fetch("mock_lib", {
            path = "./fixtures/mock_lib"
        })

        project "HostStaticProvider"
            kind "StaticLib"
            language "C++"
            defines { "PROVIDER_PRIVATE_DEF=1" }
            files { "src/main.cpp" }

            usage "INTERFACE"
                defines { "INTERFACE_COMMON_DEF=1" }

                filter "kind:StaticLib"
                    links { "extra_static_dep" }
                    defines { "STATIC_ONLY_DEF=1" }

                filter {}

        project "HostConsoleConsumer"
            kind "ConsoleApp"
            language "C++"
            files { "src/main.cpp" }
            uses { "HostStaticProvider" }

    local consumer_cfg, _, wks = get_baked_project_config_with_usages("HostUsageKindWorkspace", "HostConsoleConsumer", "Debug", "x64")
    local usg = p.project.findusage(wks.projects["HostStaticProvider"], "INTERFACE")
    local usg_cfg = usg and usg.configs and usg.configs["Debugx64"]

    test.isnil(usg_cfg and usg_cfg.kind, "usage('INTERFACE') must not inherit parent project's kind")
    test.istrue(table.contains(consumer_cfg.defines or {}, "INTERFACE_COMMON_DEF=1"))
    test.isfalse(table.contains(consumer_cfg.defines or {}, "PROVIDER_PRIVATE_DEF=1"), "usage('INTERFACE') must not leak parent project's private defines")
    test.isfalse(table.contains(consumer_cfg.defines or {}, "STATIC_ONLY_DEF=1"), "Host usage filter('kind:StaticLib') must not leak into usage blocks")
    test.isfalse(table.contains(consumer_cfg.links or {}, "extra_static_dep"), "Host usage filter('kind:StaticLib') links must not leak to ConsoleApp consumer")
end

-- Test 11: Host project filename/uuid scoping (no out-of-scope warnings)
function suite.hostProjectFilenameUuidScoping()
    workspace "HostScopingWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_host_scoping"

        fetch("mock_lib", {
            path = "./fixtures/mock_lib"
        })

        group "Engine/Core"
            project "HostSubProjectA"
                kind "StaticLib"
                language "C++"
                filename "HostSubProjectA_Custom"
                uuid "11111111-2222-3333-4444-555555555555"
                files { "src/main.cpp" }

            project "HostSubProjectB"
                kind "ConsoleApp"
                language "C++"
                filename "HostSubProjectB_Custom"
                uuid "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
                files { "src/main.cpp" }
        group ""

    local wks = p.global.getWorkspace("HostScopingWorkspace")
    test.isnotnil(wks)

    local captured_warnings = {}
    local orig_warnOnce = p.warnOnce
    p.warnOnce = function(key, msg, ...)
        local formatted = string.format(msg, ...)
        table.insert(captured_warnings, formatted)
    end

    local ok, err = pcall(function()
        p.oven.bakeWorkspace(wks)
    end)

    p.warnOnce = orig_warnOnce
    test.istrue(ok, "bakeWorkspace failed: " .. tostring(err))

    for _, w in ipairs(captured_warnings) do
        test.isfalse(w:find("differs from project", 1, true) ~= nil, "Unexpected out-of-scope warning: " .. w)
    end
end

-- Test 12: Fetched project with usage + filter blocks
function suite.fetchedProjectUsageWithFilter()
    workspace "FetchedUsageFilterWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        defaultplatform "x64"
        location "build_fetched_usage_filter"

        fetch("usage_filter_lib", {
            path = "./fixtures/usage_filter_lib"
        })

        project "HostApp"
            kind "ConsoleApp"
            language "C++"
            files { "src/main.cpp" }
            uses { "UsageFilterDep" }

    local debug_cfg = get_baked_project_config_with_usages("FetchedUsageFilterWorkspace", "HostApp", "Debug", "x64")
    local wks = p.global.getWorkspace("FetchedUsageFilterWorkspace")
    local release_cfg = p.project.getconfig(wks.projects["HostApp"], "Release", "x64")

    test.istrue(table.contains(debug_cfg.defines or {}, "DEP_INTERFACE_BASE=1"))
    test.istrue(table.contains(debug_cfg.defines or {}, "DEP_INTERFACE_DEBUG=1"))
    test.isfalse(table.contains(debug_cfg.defines or {}, "DEP_INTERFACE_STATIC_ONLY=1"), "Fetched project's kind:StaticLib must not leak into its usage('INTERFACE')")

    test.istrue(table.contains(release_cfg.defines or {}, "DEP_INTERFACE_BASE=1"))
    test.isfalse(table.contains(release_cfg.defines or {}, "DEP_INTERFACE_DEBUG=1"))
    test.isfalse(table.contains(release_cfg.defines or {}, "DEP_INTERFACE_STATIC_ONLY=1"))
end
