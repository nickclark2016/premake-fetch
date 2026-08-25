--
-- tests/test_lifting_patterns.lua
-- Unit tests for workspace project lifting patterns (bare vs nested workspaces and usages).
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_lifting_patterns")

local p = premake

local function find_block_field(prj, field_name)
    for _, blk in ipairs(prj.blocks) do
        if blk[field_name] ~= nil then
            return blk[field_name]
        end
    end
    return nil
end

function suite.setup()
    p.modules.fetch.reset()
    p.api.rootContainer().workspaces = {}
    io._includedFiles = {}
    p.clearWarnings()

    workspace "HostWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        location "build"
end

function suite.workspaceWrappedProjectLifting()
    fetch({ name = "lifting_wks", path = "./fixtures/lifting_wks_lib" })

    local wks = p.global.getWorkspace("HostWorkspace")
    test.isnotnil(wks)

    -- Verify project is lifted into host workspace
    local prj = wks.projects["LiftingWksProject"]
    test.isnotnil(prj)
    test.istrue(wks == prj.workspace)
    test.istrue(prj._is_fetched)
    test.istrue(table.contains(prj.tags, "fetched"))
    test.istrue(table.contains(prj.tags, "dependency:lifting_wks"))

    -- Verify temporary workspace was removed from global registry
    local temp_wks = p.global.getWorkspace("LiftingWksLib")
    test.isnil(temp_wks)

    -- Verify workspace-inherited blocks have provenance metadata
    local found_inherited_block = false
    for _, blk in ipairs(prj.blocks) do
        if blk._inherited_from_wks then
            found_inherited_block = true
            test.istrue(blk._is_fetched)
            test.istrue(prj == blk._origin)
        end
    end
    test.istrue(found_inherited_block)
end

function suite.bareProjectLifting()
    fetch({
        name = "lifting_bare",
        path = "./fixtures/lifting_bare_lib",
        group = "ThirdParty/Bare",
        warnings = "Off"
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    test.isnotnil(wks)

    local prj = wks.projects["LiftingBareProject"]
    test.isnotnil(prj)
    test.istrue(wks == prj.workspace)
    test.istrue(prj._is_fetched)
    test.isequal("ThirdParty/Bare", prj.group)
    test.isequal("Off", find_block_field(prj, "warnings"))
    test.istrue(table.contains(prj.tags, "fetched"))
    test.istrue(table.contains(prj.tags, "dependency:lifting_bare"))
end

function suite.workspaceUsagesLifting()
    fetch({ name = "lifting_wks_usages", path = "./fixtures/lifting_wks_usages_lib" })

    local wks = p.global.getWorkspace("HostWorkspace")
    test.isnotnil(wks)
    test.isnotnil(wks.usages)

    local usg = wks.usages["WorkspaceLevelUsage"]
    test.isnotnil(usg)
    test.istrue(wks == usg.workspace)
end

function suite.workspaceUsageCollisionRetainsHost()
    local wks = p.global.getWorkspace("HostWorkspace")
    wks.usages = wks.usages or {}
    local host_usage = { name = "WorkspaceLevelUsage", is_host = true, workspace = wks }
    table.insert(wks.usages, host_usage)
    wks.usages["WorkspaceLevelUsage"] = host_usage

    fetch({ name = "lifting_wks_usages_collision", path = "./fixtures/lifting_wks_usages_lib" })

    -- Host usage must be retained in map lookup
    test.istrue(host_usage == wks.usages["WorkspaceLevelUsage"])
    test.istrue(wks.usages["WorkspaceLevelUsage"].is_host)
end

function suite.projectUsagesResolutionViaUses()
    fetch({ name = "usage_provider", path = "./fixtures/lifting_usages_lib" })

    local wks = p.global.getWorkspace("HostWorkspace")
    test.isnotnil(wks)

    -- Define consumer project in host workspace
    project "HostConsumerPrj"
        kind "ConsoleApp"
        language "C++"
        uses { "UsageProviderLib", "ExportedCustomUsage" }

    p.oven.bake()

    local prj = wks.projects["HostConsumerPrj"]
    test.isnotnil(prj)

    local cfg = test.getconfig(prj, "Debug", "x64")
    test.isnotnil(cfg)

    -- Verify defines from PUBLIC usage of UsageProviderLib and ExportedCustomUsage
    test.isnotnil(cfg.defines)
    test.istrue(table.contains(cfg.defines, "PROVIDER_PUBLIC_DEF"))
    test.istrue(table.contains(cfg.defines, "EXPORTED_CUSTOM_DEF"))

    -- Verify includedirs were applied
    test.isnotnil(cfg.includedirs)
    local has_include = false
    local has_custom_include = false
    for _, dir in ipairs(cfg.includedirs) do
        if dir:find("include", 1, true) then has_include = true end
        if dir:find("custom_include", 1, true) then has_custom_include = true end
    end
    test.istrue(has_include)
    test.istrue(has_custom_include)
end

function suite.restoresHostWorkspaceContext()
    fetch({
        name = "lifting_scope_test",
        path = "./fixtures/lifting_wks_lib"
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    test.istrue(wks == p.api.scope.current)
    test.istrue(wks == p.api.scope.workspace)
    test.isnil(p.api.scope.project)
end
