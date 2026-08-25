--
-- tests/test_overrides.lua
-- Unit tests for configuration callbacks, warning overrides, and project tagging.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_overrides")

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
    workspace "HostWorkspace"
        configurations { "Debug", "Release" }
        location "build"
end

function suite.declarativeWarningsOverride()
    fetch({ name = "override_warn_off", path = "./fixtures/override_wks_lib", warnings = "Off" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideWksProject"]
    test.isnotnil(prj)
    test.isequal("Off", find_block_field(prj, "warnings"))
end

function suite.declarativeWarningsOverrideBareProject()
    fetch({ name = "override_warn_extra", path = "./fixtures/override_bare_lib", warnings = "Extra" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideBareProject"]
    test.isnotnil(prj)
    test.isequal("Extra", find_block_field(prj, "warnings"))
end

function suite.customConfigCallback()
    local callback_called = false
    local callback_prj = nil

    fetch({
        name = "override_config",
        path = "./fixtures/override_wks_lib",
        config = function(prj)
            callback_called = true
            callback_prj = prj
            defines { "INJECTED_MACRO=1", "ANOTHER_MACRO" }
            includedirs { "include" }
        end
    })

    test.istrue(callback_called)
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideWksProject"]
    test.isnotnil(prj)
    test.istrue(prj == callback_prj)

    local defs = find_block_field(prj, "defines")
    test.isnotnil(defs)
    test.istrue(table.contains(defs, "INJECTED_MACRO=1"))
    test.istrue(table.contains(defs, "ANOTHER_MACRO"))

    local incs = find_block_field(prj, "includedirs")
    test.isnotnil(incs)
end

function suite.multiArgWithOptions()
    fetch("override_multi_arg", { path = "./fixtures/override_wks_lib" }, {
        warnings = "Off",
        group = "ThirdParty/Libs",
        config = function(prj)
            defines { "MULTI_ARG_DEF=1" }
        end
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideWksProject"]
    test.isnotnil(prj)
    test.isequal("Off", find_block_field(prj, "warnings"))
    test.isequal("ThirdParty/Libs", prj.group)
    test.istrue(table.contains(prj.tags, "fetched"))
    test.istrue(table.contains(prj.tags, "dependency:override_multi_arg"))

    local defs = find_block_field(prj, "defines")
    test.isnotnil(defs)
    test.istrue(table.contains(defs, "MULTI_ARG_DEF=1"))
end

function suite.solutionFolderGrouping()
    fetch({ name = "override_group", path = "./fixtures/override_wks_lib", group = "Vendor/ThirdParty" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideWksProject"]
    test.isnotnil(prj)
    test.isequal("Vendor/ThirdParty", prj.group)
end

function suite.solutionFolderGroupingBareProject()
    fetch({ name = "override_group_bare", path = "./fixtures/override_bare_lib", group = "Vendor" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideBareProject"]
    test.isnotnil(prj)
    test.isequal("Vendor", prj.group)
end

function suite.projectTagging()
    fetch({ name = "override_tags", path = "./fixtures/override_wks_lib" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideWksProject"]
    test.isnotnil(prj)
    test.isnotnil(prj.tags)
    test.istrue(table.contains(prj.tags, "fetched"))
    test.istrue(table.contains(prj.tags, "dependency:override_tags"))
end

function suite.projectTaggingBareProject()
    fetch({ name = "override_tags_bare", path = "./fixtures/override_bare_lib" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideBareProject"]
    test.isnotnil(prj)
    test.isnotnil(prj.tags)
    test.istrue(table.contains(prj.tags, "fetched"))
    test.istrue(table.contains(prj.tags, "dependency:override_tags_bare"))
end

function suite.tagDeduplication()
    fetch({
        name = "override_tags_dup",
        path = "./fixtures/override_wks_lib",
        config = function(prj)
            -- Add existing tag before overrides
            table.insert(prj.tags, "fetched")
            table.insert(prj.tags, "custom_tag")
        end
    })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideWksProject"]
    test.isnotnil(prj)

    local fetched_count = 0
    for _, tag in ipairs(prj.tags) do
        if tag == "fetched" then
            fetched_count = fetched_count + 1
        end
    end
    test.isequal(1, fetched_count)
    test.istrue(table.contains(prj.tags, "dependency:override_tags_dup"))
end

function suite.workspaceFieldsFilteredFromLiftedBlocks()
    fetch({ name = "override_filtered", path = "./fixtures/override_wks_lib" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideWksProject"]
    test.isnotnil(prj)

    local workspace_only_fields = {
        "location", "startproject",
        "defaultplatform", "configurations", "platforms"
    }

    -- Verify that none of the translated blocks (lifted from workspace) contain workspace-only fields
    for _, blk in ipairs(prj.blocks) do
        if blk._origin == prj then
            for _, field in ipairs(workspace_only_fields) do
                test.isnil(blk[field], "Lifted block should not contain workspace-only field: " .. field)
            end
        end
    end
end

function suite.restoresHostWorkspaceContext()
    fetch({
        name = "override_scope",
        path = "./fixtures/override_wks_lib",
        warnings = "Off",
        config = function(prj)
            defines { "TEST_DEF" }
        end
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    test.istrue(wks == p.api.scope.current)
    test.istrue(wks == p.api.scope.workspace)
    test.isnil(p.api.scope.project)
end
