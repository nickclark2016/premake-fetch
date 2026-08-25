--
-- tests/test_git_provider.lua
-- Unit tests for the Git source provider SPI implementation.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_git_provider")

local p = premake
local m = premake.modules.fetch

local SCRATCH_DIR = path.getabsolute(path.join(_TESTS_DIR or _WORKING_DIR, ".premake", "scratch_git"))
local UPSTREAM_DIR = path.join(SCRATCH_DIR, "upstream")
local SUBMODULE_DIR = path.join(SCRATCH_DIR, "submodule")

local real_io_open = io.open

local function write_file(filepath, content)
    local dir = path.getdirectory(filepath)
    os.mkdir(dir)
    local f = real_io_open(filepath, "w+b")
    if f then
        f:write(content)
        f:close()
        return true
    end
    return false
end

local function append_file(filepath, content)
    local f = real_io_open(filepath, "a+b")
    if f then
        f:write(content)
        f:close()
        return true
    end
    return false
end

local function run_cmd(cmd_args, cwd)
    return m.git_exec(cmd_args, cwd)
end

function suite.setup()
    p.modules.fetch.reset()
    io._includedFiles = {}

    -- Clean scratch and cache directory using robust force removal
    m.force_rmdir(SCRATCH_DIR)
    local cache_dir = path.join(_WORKING_DIR, ".premake", "fetch_cache")
    m.force_rmdir(path.join(cache_dir, "git_prov_branch_test"))
    m.force_rmdir(path.join(cache_dir, "git_prov_ff_test"))
    m.force_rmdir(path.join(cache_dir, "git_prov_tag_test"))
    m.force_rmdir(path.join(cache_dir, "git_prov_sub_test"))
    m.force_rmdir(path.join(cache_dir, "git_prov_sub_optout"))
    m.force_rmdir(path.join(cache_dir, "git_prov_invalid"))

    os.mkdir(SCRATCH_DIR)
    os.mkdir(UPSTREAM_DIR)
    os.mkdir(SUBMODULE_DIR)

    -- Initialize Submodule Repo
    run_cmd({"init", "-b", "main"}, SUBMODULE_DIR)
    run_cmd({"config", "user.name", "PremakeTest"}, SUBMODULE_DIR)
    run_cmd({"config", "user.email", "test@premake.org"}, SUBMODULE_DIR)

    write_file(path.join(SUBMODULE_DIR, "sub.txt"), "submodule v1")

    run_cmd({"add", "."}, SUBMODULE_DIR)
    run_cmd({"commit", "-m", "submodule commit 1"}, SUBMODULE_DIR)

    -- Initialize Upstream Repo
    run_cmd({"init", "-b", "main"}, UPSTREAM_DIR)
    run_cmd({"config", "user.name", "PremakeTest"}, UPSTREAM_DIR)
    run_cmd({"config", "user.email", "test@premake.org"}, UPSTREAM_DIR)

    write_file(path.join(UPSTREAM_DIR, "premake5.lua"), 'project "GitMockProject"\n  kind "StaticLib"\n  language "C++"\n')

    run_cmd({"add", "."}, UPSTREAM_DIR)
    run_cmd({"commit", "-m", "initial commit"}, UPSTREAM_DIR)
    run_cmd({"tag", "-f", "v1.0"}, UPSTREAM_DIR)

    -- Add submodule to upstream
    run_cmd({"-c", "protocol.file.allow=always", "submodule", "add", SUBMODULE_DIR, "sub_dep"}, UPSTREAM_DIR)
    run_cmd({"add", "."}, UPSTREAM_DIR)
    run_cmd({"commit", "-m", "add submodule"}, UPSTREAM_DIR)
    run_cmd({"tag", "-f", "v2.0"}, UPSTREAM_DIR)

    workspace "GitWorkspace"
        configurations { "Debug", "Release" }
        location "build"
end

function suite.teardown()
    p.modules.fetch.reset()
    m.force_rmdir(SCRATCH_DIR)
    local cache_dir = path.join(_WORKING_DIR, ".premake", "fetch_cache")
    m.force_rmdir(path.join(cache_dir, "git_prov_branch_test"))
    m.force_rmdir(path.join(cache_dir, "git_prov_ff_test"))
    m.force_rmdir(path.join(cache_dir, "git_prov_tag_test"))
    m.force_rmdir(path.join(cache_dir, "git_prov_sub_test"))
    m.force_rmdir(path.join(cache_dir, "git_prov_sub_optout"))
    m.force_rmdir(path.join(cache_dir, "git_prov_invalid"))
end

function suite.clonesRemoteBranch()
    local upstream_url = path.translate(UPSTREAM_DIR, "/")
    fetch("git_prov_branch_test", {
        git = { url = upstream_url, branch = "main" }
    })

    local wks = p.global.getWorkspace("GitWorkspace")
    test.isnotnil(test.getproject(wks, "GitMockProject"))
end

function suite.fastForwardsBranchOnNewCommit()
    local upstream_url = path.translate(UPSTREAM_DIR, "/")
    fetch("git_prov_ff_test", {
        git = { url = upstream_url, branch = "main" }
    })

    -- Add a second commit to upstream
    append_file(path.join(UPSTREAM_DIR, "premake5.lua"), '  defines { "GIT_UPDATED=1" }\n')
    run_cmd({"add", "."}, UPSTREAM_DIR)
    run_cmd({"commit", "-m", "second commit"}, UPSTREAM_DIR)

    p.modules.fetch.reset()
    p.api.reset()
    workspace "GitWorkspace2"
        configurations { "Debug", "Release" }

    fetch("git_prov_ff_test", {
        git = { url = upstream_url, branch = "main" }
    })

    local wks = p.global.getWorkspace("GitWorkspace2")
    local prj = test.getproject(wks, "GitMockProject")
    test.isnotnil(prj)
end

function suite.switchesTags()
    local upstream_url = path.translate(UPSTREAM_DIR, "/")
    fetch("git_prov_tag_test", {
        git = { url = upstream_url, tag = "v1.0" }
    })

    -- Switch to tag v2.0 (which has submodule)
    p.modules.fetch.reset()
    p.api.reset()
    workspace "GitWorkspaceTag"
        configurations { "Debug", "Release" }

    fetch("git_prov_tag_test", {
        git = { url = upstream_url, tag = "v2.0" }
    })

    local wks = p.global.getWorkspace("GitWorkspaceTag")
    test.isnotnil(test.getproject(wks, "GitMockProject"))
end

function suite.synchronizesSubmodules()
    local upstream_url = path.translate(UPSTREAM_DIR, "/")
    fetch("git_prov_sub_test", {
        git = { url = upstream_url, tag = "v2.0" }
    })

    local cache_dir = path.join(_WORKING_DIR, ".premake", "fetch_cache", "git_prov_sub_test")
    test.istrue(os.isfile(path.join(cache_dir, "sub_dep", "sub.txt")))
end

function suite.submoduleOptOut()
    local upstream_url = path.translate(UPSTREAM_DIR, "/")
    fetch("git_prov_sub_optout", {
        git = { url = upstream_url, tag = "v2.0", submodules = false }
    })

    local cache_dir = path.join(_WORKING_DIR, ".premake", "fetch_cache", "git_prov_sub_optout")
    test.isfalse(os.isfile(path.join(cache_dir, "sub_dep", "sub.txt")))
end

function suite.surfacesActionableErrorOnInvalidRepo()
    local ok, err = pcall(function()
        fetch("git_prov_invalid", {
            git = { url = "https://invalid.domain.local/nonexistent.git" }
        })
    end)
    test.isfalse(ok)
    test.isnotnil(err:find("Git command failed", 1, true) or err:find("Failed to clone", 1, true))
end
