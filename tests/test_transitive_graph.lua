--
-- tests/test_transitive_graph.lua
-- Unit tests for transitive dependency DAG tracking, cycle detection, and option cascading.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_transitive_graph")

local p = premake
local m = premake.modules.fetch

function suite.setup()
    m.reset()
    io._includedFiles = {}
    if _OPTIONS then
        _OPTIONS["fetch-force-latest"] = nil
    end

    workspace "TransitiveGraphWorkspace"
        configurations { "Debug", "Release" }
        location "build"
end

function suite.teardown()
    m.reset()
    if _OPTIONS then
        _OPTIONS["fetch-force-latest"] = nil
    end
end

-- ============================================================================
-- 1. Active Fetch Stack & Cycle Detection Tests
-- ============================================================================

function suite.detectsDirectSelfCycle()
    local ok, err = pcall(function()
        fetch({ name = "transitive_cycle_self", path = "./fixtures/transitive_cycle_self" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "Cyclic dependency detected in fetch():", 1, true))
    test.isnotnil(string.find(err, "transitive_cycle_self -> transitive_cycle_self", 1, true))
end

function suite.detectsTwoNodeCycle()
    local ok, err = pcall(function()
        fetch({ name = "transitive_cycle_a", path = "./fixtures/transitive_cycle_a" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "Cyclic dependency detected in fetch():", 1, true))
    test.isnotnil(string.find(err, "transitive_cycle_a -> transitive_cycle_b -> transitive_cycle_a", 1, true))
end

function suite.detectsThreeNodeCycle()
    local ok, err = pcall(function()
        fetch({ name = "transitive_cycle3_a", path = "./fixtures/transitive_cycle3_a" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "Cyclic dependency detected in fetch():", 1, true))
    test.isnotnil(string.find(err, "transitive_cycle3_a -> transitive_cycle3_b -> transitive_cycle3_c -> transitive_cycle3_a", 1, true))
end

function suite.detectsSubcycleInChain()
    -- Directly test push_fetch_stack cycle logic with sub-chain
    m._fetch_stack = { "Root", "A", "B", "C" }
    m._options_stack = { {}, {}, {}, {} }

    local ok, err = pcall(function()
        m.push_fetch_stack("B", {})
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "Cyclic dependency detected in fetch():\n  B -> C -> B", 1, true))
end

function suite.unwindsStackAfterCycleError()
    local ok, err = pcall(function()
        fetch({ name = "transitive_cycle_a", path = "./fixtures/transitive_cycle_a" })
    end)
    test.isfalse(ok)
    test.isequal(0, #m._fetch_stack)
    test.isequal(0, #m._options_stack)
end

function suite.unwindsStackAfterGeneralFetchError()
    local ok, err = pcall(function()
        fetch({ name = "sandbox_error", path = "./fixtures/sandbox_error_lib" })
    end)
    test.isfalse(ok)
    test.isequal(0, #m._fetch_stack)
    test.isequal(0, #m._options_stack)
end

-- ============================================================================
-- 2. Option Cascading Logic
-- ============================================================================

function suite.cascadesParentOptionsUnit()
    m._options_stack = {
        {
            warnings = "Off",
            version_policy = "latest",
            group = "Vendor",
            inherit = { configs = true }
        }
    }

    local child_opts = {
        inherit = { links = true }
    }

    local cascaded = m.cascade_parent_options(child_opts)
    test.isequal("Off", cascaded.warnings)
    test.isequal("latest", cascaded.version_policy)
    test.isequal("Vendor", cascaded.group)
    test.istrue(cascaded.inherit.configs)
    test.istrue(cascaded.inherit.links)

    -- Test child override of scalar options
    local child_override = {
        warnings = "Extra",
        version_policy = "error",
        group = "SubVendor"
    }
    local cascaded_override = m.cascade_parent_options(child_override)
    test.isequal("Extra", cascaded_override.warnings)
    test.isequal("error", cascaded_override.version_policy)
    test.isequal("Vendor/SubVendor", cascaded_override.group)

    -- Test child group = false opt out
    local child_optout = {
        group = false
    }
    local cascaded_optout = m.cascade_parent_options(child_optout)
    test.isfalse(cascaded_optout.group)
end

function suite.cascadesAndComposesGroupHierarchy()
    fetch("transitive_opt_parent", { path = "./fixtures/transitive_opt_parent" }, { group = "Vendor" })

    local wks = p.global.getWorkspace("TransitiveGraphWorkspace")
    local prj_parent = test.getproject(wks, "OptParentProj")
    local prj_child = test.getproject(wks, "OptChildProj")
    local prj_grandchild = test.getproject(wks, "OptGrandchildProj")

    test.isnotnil(prj_parent)
    test.isnotnil(prj_child)
    test.isnotnil(prj_grandchild)

    test.isequal("Vendor", prj_parent.group)
    test.isequal("Vendor/ChildGroup", prj_child.group)
    test.isequal("Vendor/ChildGroup", prj_grandchild.group)
end

function suite.childOptsOutOfGroupCascading()
    fetch("transitive_opt_optout", { path = "./fixtures/transitive_opt_optout" }, { group = "Vendor" })

    local wks = p.global.getWorkspace("TransitiveGraphWorkspace")
    local prj_optout = test.getproject(wks, "OptOptoutProj")
    local prj_child = test.getproject(wks, "OptGrandchildProj")

    test.isnotnil(prj_optout)
    test.isnotnil(prj_child)

    test.isequal("Vendor", prj_optout.group)
    test.isequal("", prj_child.group)
end

-- ============================================================================
-- 3. Structured Graph Table & Global Visibility
-- ============================================================================

function suite.recordsTransitiveGraphChain()
    local res = fetch("transitive_chain_a", { path = "./fixtures/transitive_chain_a" })
    test.isnotnil(res)

    local graph = fetch.graph()
    test.isnotnil(graph)
    test.isequal(graph, m.get_graph())

    -- Verify Node A
    local node_a = graph["transitive_chain_a"]
    test.isnotnil(node_a)
    test.isequal("transitive_chain_a", node_a.name)
    test.istrue(table.contains(node_a.requested_by, "host"))
    test.istrue(table.contains(node_a.dependencies, "transitive_chain_b"))
    test.istrue(table.contains(node_a.lifted_projects, "ChainAProj"))
    test.isequal("from_a", node_a.exports.msg_a)

    -- Verify Node B
    local node_b = graph["transitive_chain_b"]
    test.isnotnil(node_b)
    test.isequal("transitive_chain_b", node_b.name)
    test.istrue(table.contains(node_b.requested_by, "transitive_chain_a"))
    test.istrue(table.contains(node_b.dependencies, "transitive_chain_c"))
    test.istrue(table.contains(node_b.lifted_projects, "ChainBProj"))
    test.isequal("from_b", node_b.exports.msg_b)

    -- Verify Node C
    local node_c = graph["transitive_chain_c"]
    test.isnotnil(node_c)
    test.isequal("transitive_chain_c", node_c.name)
    test.istrue(table.contains(node_c.requested_by, "transitive_chain_b"))
    test.isequal(0, #node_c.dependencies)
    test.istrue(table.contains(node_c.lifted_projects, "ChainCProj"))
    test.isequal("from_c", node_c.exports.msg_c)
    test.isequal("3.1.4", node_c.exports.math_utils.version)
end

function suite.recordsDiamondDependenciesInGraph()
    fetch("transitive_diamond_a", { path = "./fixtures/transitive_diamond_a" })
    fetch("transitive_diamond_b", { path = "./fixtures/transitive_diamond_b" })

    local graph = fetch.graph()
    test.isnotnil(graph)

    local shared_node = graph["transitive_diamond_shared"]
    test.isnotnil(shared_node)
    test.istrue(table.contains(shared_node.requested_by, "transitive_diamond_a"))
    test.istrue(table.contains(shared_node.requested_by, "transitive_diamond_b"))

    local node_a = graph["transitive_diamond_a"]
    test.isnotnil(node_a)
    test.istrue(table.contains(node_a.dependencies, "transitive_diamond_shared"))

    local node_b = graph["transitive_diamond_b"]
    test.isnotnil(node_b)
    test.istrue(table.contains(node_b.dependencies, "transitive_diamond_shared"))
end

function suite.globalExportVisibility()
    fetch("transitive_chain_a", { path = "./fixtures/transitive_chain_a" })

    -- Directly access transitively fetched packages anywhere in workspace
    local c_exp = fetch.get("transitive_chain_c")
    test.isnotnil(c_exp)
    test.isequal("from_c", c_exp.msg_c)
    test.isequal("3.1.4", c_exp.math_utils.version)

    local b_exp = fetch.get("transitive_chain_b")
    test.isnotnil(b_exp)
    test.isequal("from_b", b_exp.msg_b)

    test.isequal(c_exp, m.registry["transitive_chain_c"])
    test.isequal(b_exp, m.registry["transitive_chain_b"])
end

function suite.resetClearsGraphAndStacks()
    fetch("transitive_chain_a", { path = "./fixtures/transitive_chain_a" })
    test.isnotnil(fetch.graph()["transitive_chain_a"])

    m.reset()

    test.isequal(0, #m._fetch_stack)
    test.isequal(0, #m._options_stack)
    test.isnil(fetch.graph()["transitive_chain_a"])
    test.isnil(fetch.get("transitive_chain_a"))
end
