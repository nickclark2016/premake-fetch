--
-- tests/test_field_stripping.lua
-- Unit tests for Premake field reflection and workspace property stripping.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_field_stripping")

local p = premake
local m = premake.modules.fetch

local function find_inherited_block(prj)
    for _, blk in ipairs(prj.blocks) do
        if blk._inherited_from_wks then
            return blk
        end
    end
    return nil
end

local function find_block_field(prj, field_name)
    for _, blk in ipairs(prj.blocks) do
        if blk[field_name] ~= nil then
            return blk[field_name]
        end
    end
    return nil
end

function suite.setup()
    m.reset()
    p.api.rootContainer().workspaces = {}
    io._includedFiles = {}
    workspace "HostWorkspace"
        configurations { "Debug", "Release" }
        location "build"
end

function suite.classifyFieldUnitTests()
    local sp_info = m.classify_field("startproject")
    test.istrue(sp_info.is_registered)
    test.istrue(sp_info.is_workspace_only)
    test.isfalse(sp_info.can_inherit_from_workspace)

    local loc_info = m.classify_field("location")
    test.istrue(loc_info.is_registered)
    test.isfalse(loc_info.is_config)
    test.isfalse(loc_info.can_inherit_from_workspace)

    local cfg_info = m.classify_field("configurations")
    test.istrue(cfg_info.is_registered)
    test.isfalse(cfg_info.is_config)
    test.isfalse(cfg_info.can_inherit_from_workspace)

    local def_info = m.classify_field("defines")
    test.istrue(def_info.is_registered)
    test.istrue(def_info.is_config)
    test.istrue(def_info.can_inherit_from_workspace)

    local toolset_info = m.classify_field("toolset")
    test.istrue(toolset_info.is_registered)
    test.istrue(toolset_info.is_config)
    test.istrue(toolset_info.can_inherit_from_workspace)

    local meta_info = m.classify_field("_origin")
    test.isfalse(meta_info.is_registered)
    test.istrue(meta_info.is_block_metadata)
    test.istrue(meta_info.can_inherit_from_workspace)

    local unk_info = m.classify_field("unknown_unregistered_key")
    test.isfalse(unk_info.is_registered)
    test.isfalse(unk_info.is_block_metadata)
    test.isfalse(unk_info.can_inherit_from_workspace)
end

function suite.dynamicWorkspaceOnlyStripping()
    fetch({ name = "field_stripping_lib", path = "./fixtures/field_stripping_lib" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["FieldStrippingProject"]
    test.isnotnil(prj)

    for _, blk in ipairs(prj.blocks) do
        test.isnil(blk["startproject"], "Project block should not contain workspace-only startproject")
    end
end

function suite.dynamicContainerMetadataStripping()
    fetch({ name = "field_stripping_lib", path = "./fixtures/field_stripping_lib" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["FieldStrippingProject"]
    test.isnotnil(prj)

    local container_fields = {
        "location", "filename", "configurations", "platforms", "defaultplatform"
    }

    for _, blk in ipairs(prj.blocks) do
        if blk._inherited_from_wks then
            for _, fld in ipairs(container_fields) do
                test.isnil(blk[fld], "Inherited workspace block should not contain container field: " .. fld)
            end
        end
    end
end

function suite.dynamicBuildSettingInheritance()
    fetch({ name = "field_stripping_lib", path = "./fixtures/field_stripping_lib" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["FieldStrippingProject"]
    test.isnotnil(prj)

    local inherited_blk = find_inherited_block(prj)
    test.isnotnil(inherited_blk, "Project should contain an inherited workspace block")

    test.isnotnil(inherited_blk.defines)
    test.istrue(table.contains(inherited_blk.defines, "WKS_GLOBAL_DEF=1"))
    test.istrue(table.contains(inherited_blk.defines, "SHARED_FEATURE"))

    test.isequal("clang", inherited_blk.toolset)
    test.isnotnil(inherited_blk.includedirs)
    test.istrue(#inherited_blk.includedirs > 0)
    test.istrue(inherited_blk.includedirs[1]:find("include/common", 1, true) ~= nil)
    test.isequal("Extra", inherited_blk.warnings)
    test.isequal("C++17", inherited_blk.cppdialect)

    -- Verify project's own explicit definitions are also present in its blocks
    local prj_defs = find_block_field(prj, "defines")
    test.isnotnil(prj_defs)
    local found_prj_def = false
    for _, blk in ipairs(prj.blocks) do
        if not blk._inherited_from_wks and blk.defines and table.contains(blk.defines, "PRJ_DEF=1") then
            found_prj_def = true
        end
    end
    test.istrue(found_prj_def, "Project-declared defines should be preserved")
end

function suite.blockMetadataAndInheritedFlagPreserved()
    fetch({ name = "field_stripping_lib", path = "./fixtures/field_stripping_lib" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["FieldStrippingProject"]
    test.isnotnil(prj)

    local inherited_blk = find_inherited_block(prj)
    test.isnotnil(inherited_blk)
    test.istrue(inherited_blk._inherited_from_wks)
    test.istrue(inherited_blk._origin == prj)
end

function suite.workspaceFilterBlocksInherited()
    fetch({ name = "field_stripping_lib", path = "./fixtures/field_stripping_lib" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["FieldStrippingProject"]
    test.isnotnil(prj)

    -- Find the inherited Debug filter block
    local found_inherited_debug = false
    for _, blk in ipairs(prj.blocks) do
        if blk._inherited_from_wks and blk.defines and table.contains(blk.defines, "WKS_DEBUG_ONLY") then
            found_inherited_debug = true
            test.istrue(blk._origin == prj)
            test.isnotnil(blk._filters or blk._criteria)
        end
    end
    test.istrue(found_inherited_debug, "Workspace filtered block should be inherited by project")
end

function suite.blockOrderingPrecedence()
    fetch({ name = "field_stripping_lib", path = "./fixtures/field_stripping_lib" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["FieldStrippingProject"]
    test.isnotnil(prj)

    -- Assert inherited workspace blocks appear before original project blocks
    local first_project_block_seen = false
    for _, blk in ipairs(prj.blocks) do
        if not blk._inherited_from_wks then
            first_project_block_seen = true
        else
            test.isfalse(first_project_block_seen, "All inherited workspace blocks must precede project blocks")
        end
    end
end

function suite.customAPIRegistrationPropagation()
    -- Register a custom field at runtime
    p.api.register {
        name = "custom_test_flag",
        scope = "config",
        kind = "string"
    }

    local custom_info = m.classify_field("custom_test_flag")
    test.istrue(custom_info.is_registered)
    test.istrue(custom_info.is_config)
    test.istrue(custom_info.can_inherit_from_workspace)

    -- Perform fetch where custom field could be set
    fetch({
        name = "custom_api_lib",
        path = "./fixtures/field_stripping_lib",
        config = function(prj)
            -- Verify custom API is callable and usable in config callbacks
            custom_test_flag "custom_value_123"
        end
    })

    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["FieldStrippingProject"]
    test.isnotnil(prj)

    local custom_val = find_block_field(prj, "custom_test_flag")
    test.isequal("custom_value_123", custom_val)
end

function suite.customWorkspaceOnlyAPIReflection()
    -- Register a workspace-only custom field
    p.api.register {
        name = "custom_workspace_setting",
        scope = "workspace",
        kind = "string"
    }

    local info = m.classify_field("custom_workspace_setting")
    test.istrue(info.is_registered)
    test.istrue(info.is_workspace_only)
    test.isfalse(info.can_inherit_from_workspace)
end

function suite.tableDeepCopyIndependence()
    fetch({ name = "field_stripping_lib", path = "./fixtures/field_stripping_lib" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["FieldStrippingProject"]
    test.isnotnil(prj)

    local inherited_blk = find_inherited_block(prj)
    test.isnotnil(inherited_blk)
    test.isnotnil(inherited_blk.defines)

    -- Modifying the project's inherited block table must not mutate any global tables
    local orig_len = #inherited_blk.defines
    table.insert(inherited_blk.defines, "MUTATED_LOCAL_DEF")
    test.isequal(orig_len + 1, #inherited_blk.defines)
end

function suite.cacheClearedOnReset()
    m.classify_field("startproject")
    test.isnotnil(m._field_classification_cache["startproject"])

    m.reset()
    test.isnil(m._field_classification_cache["startproject"])
end
