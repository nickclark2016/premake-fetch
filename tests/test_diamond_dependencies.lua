--
-- tests/test_diamond_dependencies.lua
-- Unit tests for diamond dependency deduplication and SemVer conflict resolution.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_diamond_dependencies")

local p = premake
local m = premake.modules.fetch

function suite.setup()
    m.reset()
    io._includedFiles = {}
    if _OPTIONS then
        _OPTIONS["fetch-force-latest"] = nil
    end

    workspace "DiamondWorkspace"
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
-- 1. SemVer Parsing & Precedence Tests
-- ============================================================================

function suite.parsesSemVerStringsCorrectly()
    local v1 = m.parse_semver("v1.2.3")
    test.isnotnil(v1)
    test.isequal(1, v1.major)
    test.isequal(2, v1.minor)
    test.isequal(3, v1.patch)

    local v2 = m.parse_semver("V2.0.0-rc.1")
    test.isnotnil(v2)
    test.isequal(2, v2.major)
    test.isequal(0, v2.minor)
    test.isequal(0, v2.patch)
    test.isequal("rc.1", v2.prerelease)

    local v3 = m.parse_semver("1.4")
    test.isnotnil(v3)
    test.isequal(1, v3.major)
    test.isequal(4, v3.minor)
    test.isequal(0, v3.patch)

    test.isnil(m.parse_semver("main"))
    test.isnil(m.parse_semver("develop"))
    test.isnil(m.parse_semver("feature/xyz"))
    test.isnil(m.parse_semver(nil))
    test.isnil(m.parse_semver(123))
end

function suite.semverPreReleasePrecedence()
    local v_stable = m.parse_semver("1.2.0")
    local v_rc2 = m.parse_semver("1.2.0-rc.2")
    local v_rc1 = m.parse_semver("1.2.0-rc.1")
    local v_beta = m.parse_semver("1.2.0-beta.1")
    local v_alpha = m.parse_semver("1.2.0-alpha")

    test.istrue(v_stable > v_rc2)
    test.istrue(v_rc2 > v_rc1)
    test.istrue(v_rc1 > v_beta)
    test.istrue(v_beta > v_alpha)
end

-- ============================================================================
-- 2. Minor & Patch Compatibility in Default 'semver' Mode
-- ============================================================================

function suite.minorPatchMismatchSatisfiesWhenLoadedIsHigher()
    -- Simulate existing loaded source at v1.4.1
    m._sources["example_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.4.1"
    }
    m.registry["example_dep"] = { version = "1.4.1", lib_path = "lib/example_dep.lib" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.0"
    }

    local res = m.resolve_semver_conflict("example_dep", m._sources["example_dep"], requested_source, {}, "Engine")
    test.isnotnil(res)
    test.isequal("1.4.1", res.version)
end

function suite.minorPatchMismatchEmitsUpgradeNoticeWhenLoadedIsLower()
    -- Simulate existing loaded source at v1.2.0
    m._sources["example_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.0"
    }
    m.registry["example_dep"] = { version = "1.2.0", lib_path = "lib/example_dep.lib" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.4.1"
    }

    local res = m.resolve_semver_conflict("example_dep", m._sources["example_dep"], requested_source, {}, "Renderer")
    test.isnotnil(res)
    test.isequal("1.2.0", res.version)
end

function suite.stableVersionSatisfiesPreRelease()
    -- Stable v1.2.0 loaded first
    m._sources["my_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.0"
    }
    m.registry["my_dep"] = { version = "1.2.0" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.0-beta.1"
    }

    local res = m.resolve_semver_conflict("my_dep", m._sources["my_dep"], requested_source, {}, "Subsystem")
    test.isnotnil(res)
    test.isequal("1.2.0", res.version)
end

-- ============================================================================
-- 3. Major Version Mismatch Fatal Error in Default 'semver' Mode
-- ============================================================================

function suite.majorMismatchThrowsFatalErrorByDefault()
    m._sources["example_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.11"
    }
    m.registry["example_dep"] = { version = "1.2.11" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v2.0.1"
    }

    local ok, err = pcall(function()
        m.resolve_semver_conflict("example_dep", m._sources["example_dep"], requested_source, {}, "RendererModule")
    end)

    test.isfalse(ok)
    test.isnotnil(string.find(err, "SemVer Major Version Mismatch for dependency 'example_dep'", 1, true))
    test.isnotnil(string.find(err, "Loaded version: 1.2.11", 1, true))
    test.isnotnil(string.find(err, "Requested version: 2.0.1 (by 'RendererModule')", 1, true))
    test.isnotnil(string.find(err, "Major versions contain breaking API/ABI changes.", 1, true))
    test.isnotnil(string.find(err, "--fetch-force-latest", 1, true))
end

-- ============================================================================
-- 4. Permissive Opt-Out Modes ('latest' / force_latest / CLI flag)
-- ============================================================================

function suite.majorMismatchAllowedWithForceLatestOption()
    m._sources["example_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.11"
    }
    m.registry["example_dep"] = { version = "1.2.11" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v2.0.1"
    }

    local ok, res = pcall(function()
        return m.resolve_semver_conflict("example_dep", m._sources["example_dep"], requested_source, { force_latest = true }, "RendererModule")
    end)

    test.istrue(ok)
    test.isnotnil(res)
    test.isequal("1.2.11", res.version)
end

function suite.majorMismatchAllowedWithVersionPolicyLatest()
    m._sources["example_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.11"
    }
    m.registry["example_dep"] = { version = "1.2.11" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v2.0.1"
    }

    local ok, res = pcall(function()
        return m.resolve_semver_conflict("example_dep", m._sources["example_dep"], requested_source, { version_policy = "latest" }, "RendererModule")
    end)

    test.istrue(ok)
    test.isnotnil(res)
    test.isequal("1.2.11", res.version)
end

function suite.majorMismatchAllowedWithCLIFetchForceLatestFlag()
    _OPTIONS["fetch-force-latest"] = true

    m._sources["example_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.11"
    }
    m.registry["example_dep"] = { version = "1.2.11" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v2.0.1"
    }

    local ok, res = pcall(function()
        return m.resolve_semver_conflict("example_dep", m._sources["example_dep"], requested_source, {}, "RendererModule")
    end)

    test.istrue(ok)
    test.isnotnil(res)
    test.isequal("1.2.11", res.version)
end

-- ============================================================================
-- 5. Strict Error Policy Mode ('error')
-- ============================================================================

function suite.strictModeFailsOnPatchDifference()
    m._sources["example_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.0"
    }
    m.registry["example_dep"] = { version = "1.2.0" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.1"
    }

    local ok, err = pcall(function()
        m.resolve_semver_conflict("example_dep", m._sources["example_dep"], requested_source, { version_policy = "error" }, "StrictCaller")
    end)

    test.isfalse(ok)
    test.isnotnil(string.find(err, "Version conflict for dependency 'example_dep' (strict mode enabled)", 1, true))
    test.isnotnil(string.find(err, "Loaded version: 1.2.0", 1, true))
    test.isnotnil(string.find(err, "Requested version: 1.2.1 (by 'StrictCaller')", 1, true))
end

function suite.strictModePassesOnIdenticalSemVer()
    m._sources["example_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.0"
    }
    m.registry["example_dep"] = { version = "1.2.0" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "1.2.0"
    }

    local ok, res = pcall(function()
        return m.resolve_semver_conflict("example_dep", m._sources["example_dep"], requested_source, { version_policy = "error" }, "StrictCaller")
    end)

    test.istrue(ok)
    test.isnotnil(res)
    test.isequal("1.2.0", res.version)
end

-- ============================================================================
-- 6. First-Only Mode ('first')
-- ============================================================================

function suite.firstModeSilentlyReusesLoadedAcrossMajorMismatch()
    m._sources["example_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.0.0"
    }
    m.registry["example_dep"] = { version = "1.0.0" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v3.0.0"
    }

    local ok, res = pcall(function()
        return m.resolve_semver_conflict("example_dep", m._sources["example_dep"], requested_source, { version_policy = "first" }, "Caller")
    end)

    test.istrue(ok)
    test.isnotnil(res)
    test.isequal("1.0.0", res.version)
end

-- ============================================================================
-- 7. Non-SemVer Conflicts (Branches, Commits, Path vs Git)
-- ============================================================================

function suite.nonSemVerBranchMismatchWarnsAndReusesLoadedByDefault()
    m._sources["git_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        branch = "main"
    }
    m.registry["git_dep"] = { branch = "main" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        branch = "develop"
    }

    local ok, res = pcall(function()
        return m.resolve_semver_conflict("git_dep", m._sources["git_dep"], requested_source, {}, "FeatureBranchCaller")
    end)

    test.istrue(ok)
    test.isnotnil(res)
    test.isequal("main", res.branch)
end

function suite.nonSemVerBranchMismatchFailsInStrictMode()
    m._sources["git_dep"] = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        branch = "main"
    }
    m.registry["git_dep"] = { branch = "main" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        branch = "develop"
    }

    local ok, err = pcall(function()
        m.resolve_semver_conflict("git_dep", m._sources["git_dep"], requested_source, { version_policy = "error" }, "FeatureBranchCaller")
    end)

    test.isfalse(ok)
    test.isnotnil(string.find(err, "Source conflict for dependency 'git_dep' (strict mode enabled)", 1, true))
end

function suite.heterogeneousSourceMismatchWarnsAndReusesByDefault()
    m._sources["mixed_dep"] = {
        type = "path",
        resolved_path = "d:/libs/local_mixed"
    }
    m.registry["mixed_dep"] = { origin = "local" }

    local requested_source = {
        type = "git",
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.0.0"
    }

    local ok, res = pcall(function()
        return m.resolve_semver_conflict("mixed_dep", m._sources["mixed_dep"], requested_source, {}, "RemoteCaller")
    end)

    test.istrue(ok)
    test.isnotnil(res)
    test.isequal("local", res.origin)
end


-- ============================================================================
-- 8. Diamond Dependency Resolution in Integrated Workspace
-- ============================================================================

function suite.diamondDependencyResolutionWithLocalPathFixtures()
    -- Fetch first dependency
    local res1 = fetch({ name = "diamond_common", path = "./fixtures/mock_lib" })
    test.isnotnil(res1)

    -- Fetch second dependency referring to the same library with compatible options
    local res2 = fetch({ name = "diamond_common", path = "./fixtures/mock_lib" })
    test.isnotnil(res2)
    test.isequal(res1, res2)

    local wks = p.global.getWorkspace("DiamondWorkspace")
    test.isnotnil(test.getproject(wks, "mock_lib"))
end
