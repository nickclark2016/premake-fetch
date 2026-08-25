--
-- tests/test_grouping.lua
-- Unit tests for hierarchical solution folder grouping.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_grouping")

local p = premake

function suite.setup()
    p.modules.fetch.reset()
    p.api.rootContainer().workspaces = {}
    p.api.scope.group = nil
    io._includedFiles = {}
    workspace "HostWorkspace"
        configurations { "Debug", "Release" }
        location "build"
end

function suite.flatGrouping()
    fetch({ name = "flat_lib", path = "./fixtures/override_bare_lib", group = "Vendor" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideBareProject"]
    test.isnotnil(prj)
    test.isequal("Vendor", prj.group)
end

function suite.hierarchicalPreservation()
    fetch({ name = "hierarchical_lib", path = "./fixtures/grouping_hierarchical_lib", group = "ThirdParty/Tempest" })
    local wks = p.global.getWorkspace("HostWorkspace")
    local core = wks.projects["GroupingCorePrj"]
    local renderer = wks.projects["GroupingRendererPrj"]
    local root = wks.projects["GroupingRootPrj"]

    test.isnotnil(core)
    test.isnotnil(renderer)
    test.isnotnil(root)

    test.isequal("ThirdParty/Tempest/Core", core.group)
    test.isequal("ThirdParty/Tempest/Renderers", renderer.group)
    test.isequal("ThirdParty/Tempest", root.group)
end

function suite.ambientComposition()
    group "Dependencies"
        fetch({ name = "ambient_lib", path = "./fixtures/grouping_hierarchical_lib", group = "Vendor" })

    local wks = p.global.getWorkspace("HostWorkspace")
    local core = wks.projects["GroupingCorePrj"]
    local renderer = wks.projects["GroupingRendererPrj"]
    local root = wks.projects["GroupingRootPrj"]

    test.isnotnil(core)
    test.isnotnil(renderer)
    test.isnotnil(root)

    test.isequal("Dependencies/Vendor/Core", core.group)
    test.isequal("Dependencies/Vendor/Renderers", renderer.group)
    test.isequal("Dependencies/Vendor", root.group)
end

function suite.ambientWithoutOptions()
    group "Dependencies"
        fetch({ name = "ambient_no_opts", path = "./fixtures/grouping_hierarchical_lib" })

    local wks = p.global.getWorkspace("HostWorkspace")
    local core = wks.projects["GroupingCorePrj"]
    local renderer = wks.projects["GroupingRendererPrj"]
    local root = wks.projects["GroupingRootPrj"]

    test.isnotnil(core)
    test.isnotnil(renderer)
    test.isnotnil(root)

    test.isequal("Dependencies/Core", core.group)
    test.isequal("Dependencies/Renderers", renderer.group)
    test.isequal("Dependencies", root.group)
end

function suite.optOutGroupFalse()
    group "Dependencies"
        fetch({ name = "opt_out_lib", path = "./fixtures/grouping_hierarchical_lib", group = false })

    local wks = p.global.getWorkspace("HostWorkspace")
    local core = wks.projects["GroupingCorePrj"]
    local renderer = wks.projects["GroupingRendererPrj"]
    local root = wks.projects["GroupingRootPrj"]

    test.isnotnil(core)
    test.isnotnil(renderer)
    test.isnotnil(root)

    test.isequal("Core", core.group)
    test.isequal("Renderers", renderer.group)
    test.isequal("", root.group)
end

function suite.slashNormalization()
    group "///Ambient///"
        fetch({ name = "slash_norm_lib", path = "./fixtures/grouping_hierarchical_lib", group = "/Vendor//Tempest/" })

    local wks = p.global.getWorkspace("HostWorkspace")
    local core = wks.projects["GroupingCorePrj"]
    local renderer = wks.projects["GroupingRendererPrj"]
    local root = wks.projects["GroupingRootPrj"]

    test.isnotnil(core)
    test.isnotnil(renderer)
    test.isnotnil(root)

    test.isequal("Ambient/Vendor/Tempest/Core", core.group)
    test.isequal("Ambient/Vendor/Tempest/Renderers", renderer.group)
    test.isequal("Ambient/Vendor/Tempest", root.group)
end

function suite.groupStackRestoration()
    group "Dependencies"
        fetch({ name = "stack_restore_lib", path = "./fixtures/grouping_hierarchical_lib", group = "Vendor" })

    local wks = p.global.getWorkspace("HostWorkspace")
    test.istrue(wks == p.api.scope.current)
    test.istrue(wks == p.api.scope.workspace)
    test.isnotnil(p.api.scope.group)
    test.isequal("Dependencies", p.api.scope.group.name)
end

function suite.emptyStringGroupBypassesOverride()
    group "Dependencies"
        fetch({ name = "empty_group_lib", path = "./fixtures/grouping_hierarchical_lib", group = "" })

    local wks = p.global.getWorkspace("HostWorkspace")
    local core = wks.projects["GroupingCorePrj"]
    local renderer = wks.projects["GroupingRendererPrj"]
    local root = wks.projects["GroupingRootPrj"]

    test.isequal("Dependencies/Core", core.group)
    test.isequal("Dependencies/Renderers", renderer.group)
    test.isequal("Dependencies", root.group)
end

function suite.bareProjectAmbientComposition()
    group "External"
        fetch({ name = "bare_ambient", path = "./fixtures/override_bare_lib", group = "Libs" })

    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideBareProject"]
    test.isnotnil(prj)
    test.isequal("External/Libs", prj.group)
end

function suite.bareProjectOptOutGroupFalse()
    group "External"
        fetch({ name = "bare_opt_out", path = "./fixtures/override_bare_lib", group = false })

    local wks = p.global.getWorkspace("HostWorkspace")
    local prj = wks.projects["OverrideBareProject"]
    test.isnotnil(prj)
    test.isequal("", prj.group)
end

