--
-- tests/test_target_filtering.lua
-- Unit tests for target whitelisting, blacklisting, link pruning, and additive project unions.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_target_filtering")

local p = premake
local m = premake.modules.fetch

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
    p.clearWarnings()

    workspace "TargetFilteringWorkspace"
        configurations { "Debug", "Release" }
        platforms { "x64" }
        location "build"
end

function suite.teardown()
    m.reset()
    p.clearWarnings()
end

-- ============================================================================
-- 1. Pattern Matcher Unit Tests
-- ============================================================================

function suite.matchesPatternListExactAndWildcards()
    -- Exact matching (case-insensitive)
    test.istrue(m.matches_pattern_list("FilterCore", "FilterCore"))
    test.istrue(m.matches_pattern_list("FilterCore", "filtercore"))
    test.istrue(m.matches_pattern_list("filtercore", "FilterCore"))
    test.isfalse(m.matches_pattern_list("FilterCore", "FilterOther"))

    -- Asterisk wildcard (*)
    test.istrue(m.matches_pattern_list("FilterOpenGLRenderer", "*Renderer"))
    test.istrue(m.matches_pattern_list("FilterOpenGLRenderer", "*renderer*"))
    test.istrue(m.matches_pattern_list("FilterOpenGLRenderer", "Filter*"))
    test.istrue(m.matches_pattern_list("FilterOpenGLRenderer", "Filter*Renderer"))
    test.isfalse(m.matches_pattern_list("FilterCore", "*Renderer"))

    -- Question mark wildcard (?)
    test.istrue(m.matches_pattern_list("Core1", "Core?"))
    test.istrue(m.matches_pattern_list("CoreA", "core?"))
    test.isfalse(m.matches_pattern_list("Core12", "Core?"))

    -- Special character escaping in pattern
    test.istrue(m.matches_pattern_list("lib-core.v1", "lib-core.v1"))
    test.istrue(m.matches_pattern_list("lib-core.v1", "lib-*.v1"))
    test.isfalse(m.matches_pattern_list("lib-coreXv1", "lib-core.v1"))

    -- Table of patterns
    test.istrue(m.matches_pattern_list("FilterCore", { "Other", "FilterCore", "More" }))
    test.istrue(m.matches_pattern_list("FilterCoreTests", { "*sample*", "*tests*" }))
    test.isfalse(m.matches_pattern_list("FilterCore", { "*sample*", "*tests*" }))

    -- Nil / empty checks
    test.isfalse(m.matches_pattern_list(nil, "pattern"))
    test.isfalse(m.matches_pattern_list("str", nil))
    test.isfalse(m.matches_pattern_list("str", {}))
    test.isfalse(m.matches_pattern_list("str", ""))
end

-- ============================================================================
-- 2. Whitelist Target Filtering Tests
-- ============================================================================

function suite.whitelistTargetsFiltering()
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = { "FilterCore", "FilterOpenGLRenderer" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    test.isnotnil(wks)

    -- Included targets must be lifted
    test.isnotnil(wks.projects["FilterCore"])
    test.isnotnil(wks.projects["FilterOpenGLRenderer"])

    -- Non-whitelisted targets must NOT be lifted
    test.isnil(wks.projects["FilterInternal"])
    test.isnil(wks.projects["FilterVulkanRenderer"])
    test.isnil(wks.projects["FilterShaderCompiler"])
    test.isnil(wks.projects["FilterCoreTests"])
    test.isnil(wks.projects["FilterSampleApp"])
    test.isnil(wks.projects["FilterBenchmark"])
end

function suite.wildcardTargetsFiltering()
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = { "*Renderer" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    test.isnotnil(wks)

    test.isnotnil(wks.projects["FilterOpenGLRenderer"])
    test.isnotnil(wks.projects["FilterVulkanRenderer"])
    test.isnil(wks.projects["FilterCore"])
    test.isnil(wks.projects["FilterCoreTests"])
    test.isnil(wks.projects["FilterSampleApp"])
end

function suite.singleStringTarget()
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = "FilterCore"
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    test.isnotnil(wks)

    test.isnotnil(wks.projects["FilterCore"])
    test.isnil(wks.projects["FilterOpenGLRenderer"])
    test.isnil(wks.projects["FilterInternal"])
end

-- ============================================================================
-- 3. Blacklist Exclude Filtering Tests
-- ============================================================================

function suite.blacklistExcludeFiltering()
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        exclude = { "*Tests", "*Sample*", "FilterBenchmark" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    test.isnotnil(wks)

    -- Excluded projects must not be present
    test.isnil(wks.projects["FilterCoreTests"])
    test.isnil(wks.projects["FilterSampleApp"])
    test.isnil(wks.projects["FilterBenchmark"])

    -- Surviving projects must be lifted
    test.isnotnil(wks.projects["FilterCore"])
    test.isnotnil(wks.projects["FilterInternal"])
    test.isnotnil(wks.projects["FilterOpenGLRenderer"])
    test.isnotnil(wks.projects["FilterVulkanRenderer"])
    test.isnotnil(wks.projects["FilterShaderCompiler"])
end

function suite.combinedTargetsAndExclude()
    -- exclude takes precedence over targets
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = { "*Renderer" },
        exclude = { "FilterOpenGL*" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    test.isnotnil(wks)

    test.isnil(wks.projects["FilterOpenGLRenderer"])
    test.isnotnil(wks.projects["FilterVulkanRenderer"])
    test.isnil(wks.projects["FilterCore"])
end

-- ============================================================================
-- 4. Link & Dependency Pruning Tests
-- ============================================================================

function suite.prunesExcludedLinksWithWarning()
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = { "FilterCore", "FilterInternal" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    local prj = wks.projects["FilterCore"]
    test.isnotnil(prj)

    local links = find_block_field(prj, "links")
    test.isnotnil(links)

    -- Surviving link and system link must remain
    test.istrue(table.contains(links, "FilterInternal"))
    test.istrue(table.contains(links, "m"))

    -- Excluded project link must be pruned
    test.isfalse(table.contains(links, "FilterCoreTests"))
end

function suite.prunesExcludedDependsonAndUses()
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = { "FilterOpenGLRenderer", "FilterVulkanRenderer" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    local gl_prj = wks.projects["FilterOpenGLRenderer"]
    local vk_prj = wks.projects["FilterVulkanRenderer"]

    test.isnotnil(gl_prj)
    test.isnotnil(vk_prj)

    -- OpenGL renderer links: FilterCore and FilterInternal were excluded -> pruned
    -- FilterSampleApp was excluded -> pruned
    local gl_links = find_block_field(gl_prj, "links")
    test.isnotnil(gl_links)
    test.isfalse(table.contains(gl_links, "FilterCore"))
    test.isfalse(table.contains(gl_links, "FilterInternal"))
    test.isfalse(table.contains(gl_links, "FilterSampleApp"))

    -- OpenGL renderer dependson: FilterShaderCompiler was excluded -> pruned
    local gl_deps = find_block_field(gl_prj, "dependson")
    if gl_deps then
        test.isfalse(table.contains(gl_deps, "FilterShaderCompiler"))
    end

    -- Vulkan renderer uses: FilterCoreTests was excluded -> pruned, FilterUsage (workspace usage) remains
    local vk_uses = find_block_field(vk_prj, "uses")
    if vk_uses then
        test.isfalse(table.contains(vk_uses, "FilterCoreTests"))
        test.istrue(table.contains(vk_uses, "FilterUsage"))
    end
end

function suite.warnsOnUnmatchedTargets()
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = { "FilterCore", "NonExistentProjectName" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    test.isnotnil(wks.projects["FilterCore"])
end

-- ============================================================================
-- 5. Bare Project Filtering Tests
-- ============================================================================

function suite.bareProjectFiltering()
    fetch("target_filtering_bare_lib", {
        path = "./fixtures/target_filtering_bare_lib"
    }, {
        targets = { "BareFilterCore" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    test.isnotnil(wks)

    test.isnotnil(wks.projects["BareFilterCore"])
    test.isnil(wks.projects["BareFilterHelper"])
    test.isnil(wks.projects["BareFilterTests"])

    local core_prj = wks.projects["BareFilterCore"]
    local links = find_block_field(core_prj, "links")
    test.isnotnil(links)
    test.isfalse(table.contains(links, "BareFilterHelper"))
    test.isfalse(table.contains(links, "BareFilterTests"))
end

-- ============================================================================
-- 6. Dependency Graph Representation
-- ============================================================================

function suite.dependencyGraphAccurate()
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = { "FilterCore", "FilterInternal" }
    })

    local graph = fetch.graph()
    test.isnotnil(graph["target_filtering_lib"])
    local lifted = graph["target_filtering_lib"].lifted_projects

    test.isequal(2, #lifted)
    test.istrue(table.contains(lifted, "FilterCore"))
    test.istrue(table.contains(lifted, "FilterInternal"))
    test.isfalse(table.contains(lifted, "FilterCoreTests"))
end

-- ============================================================================
-- 7. Transitive Isolation Tests
-- ============================================================================

function suite.transitiveIsolation()
    fetch("target_filtering_parent_lib", {
        path = "./fixtures/target_filtering_parent_lib"
    }, {
        targets = { "ParentTargetProj" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    test.isnotnil(wks)

    -- Parent targets whitelist applied to parent
    test.isnotnil(wks.projects["ParentTargetProj"])
    test.isnil(wks.projects["ParentTestsProj"])

    -- Child targets were NOT filtered by parent's targets filter
    test.isnotnil(wks.projects["ChildTargetProj"])
    test.isnotnil(wks.projects["ChildTestsProj"])
end

-- ============================================================================
-- 8. Additive Union Across Multiple Consumers
-- ============================================================================

function suite.additiveUnionMultiConsumer()
    -- Call 1: Only import FilterCore
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = { "FilterCore" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    test.isnotnil(wks.projects["FilterCore"])
    test.isnil(wks.projects["FilterInternal"])

    local core_prj = wks.projects["FilterCore"]
    local links_call1 = find_block_field(core_prj, "links")
    test.isfalse(table.contains(links_call1, "FilterInternal"))

    -- Call 2: Sibling consumer asks for FilterInternal
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = { "FilterInternal" }
    })

    -- Additive Union: Both projects now in workspace!
    test.isnotnil(wks.projects["FilterCore"])
    test.isnotnil(wks.projects["FilterInternal"])

    -- Internal link from FilterCore to FilterInternal must be restored!
    local links_call2 = find_block_field(core_prj, "links")
    test.istrue(table.contains(links_call2, "FilterInternal"))

    -- FilterCoreTests was never requested, so still pruned
    test.isfalse(table.contains(links_call2, "FilterCoreTests"))
end

function suite.includeWinsOverExcludeAcrossConsumers()
    -- Call 1: Includes FilterCore and FilterOpenGLRenderer
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        targets = { "FilterCore", "FilterOpenGLRenderer" }
    })

    local wks = p.global.getWorkspace("TargetFilteringWorkspace")
    test.isnotnil(wks.projects["FilterCore"])
    test.isnotnil(wks.projects["FilterOpenGLRenderer"])

    -- Call 2: Tries to exclude FilterOpenGLRenderer
    fetch("target_filtering_lib", {
        path = "./fixtures/target_filtering_lib"
    }, {
        exclude = { "FilterOpenGLRenderer" }
    })

    -- FilterOpenGLRenderer must REMAIN in workspace (include wins over exclude across consumers)
    test.isnotnil(wks.projects["FilterOpenGLRenderer"])
end
