--
-- tests/test_git_sync.lua
-- Unit tests for git shallow syncing, branches, tags, submodules, and commits.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_git_sync")

local p = premake
local m = premake.modules.fetch

local TEST_DIR = path.join(_WORKING_DIR, ".premake", "test_git_sync_scratch")
local CACHE_DIR = path.join(_WORKING_DIR, ".premake", "fetch_cache")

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

local function make_git_repo(repo_dir, branch_name)
    m.force_rmdir(repo_dir)
    os.mkdir(repo_dir)
    m.git_exec({"init", "-b", branch_name or "main"}, repo_dir)
    m.git_exec({"config", "user.name", "Test Runner"}, repo_dir)
    m.git_exec({"config", "user.email", "test@example.com"}, repo_dir)
    write_file(path.join(repo_dir, "premake5.lua"), 'project "GitDep"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, repo_dir)
    m.git_exec({"commit", "-m", "Initial commit"}, repo_dir)
    local _, sha = m.git_exec({"rev-parse", "HEAD"}, repo_dir)
    return sha:match("^%s*(.-)%s*$")
end

function suite.setup()
    m.reset()
    io._includedFiles = {}
    m.force_rmdir(TEST_DIR)
    os.mkdir(TEST_DIR)
    m.force_rmdir(CACHE_DIR)
    os.mkdir(CACHE_DIR)

    workspace "MyWorkspace"
        configurations { "Debug", "Release" }
        location "build"
end

function suite.teardown()
    m.reset()
    m.force_rmdir(TEST_DIR)
    m.force_rmdir(CACHE_DIR)
end

function suite.freshCloneBranch()
    local origin_dir = path.join(TEST_DIR, "origin_branch")
    local init_sha = make_git_repo(origin_dir, "main")

    fetch("git_branch_dep", { git = { url = origin_dir, branch = "main" } })

    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "GitDep"))

    local clone_dir = path.join(CACHE_DIR, "git_branch_dep")
    local cur_ok, cur_sha = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.istrue(cur_ok)
    test.isequal(init_sha, cur_sha)

    local br_ok, cur_br = m.git_exec({"rev-parse", "--abbrev-ref", "HEAD"}, clone_dir)
    test.istrue(br_ok)
    test.isequal("main", cur_br)
end

function suite.branchFastForwardOnUpstreamUpdate()
    local origin_dir = path.join(TEST_DIR, "origin_ff")
    local sha1 = make_git_repo(origin_dir, "main")

    -- 1. Initial fetch
    fetch("git_ff_dep", { git = { url = origin_dir, branch = "main" } })

    local clone_dir = path.join(CACHE_DIR, "git_ff_dep")
    local _, cur_sha1 = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(sha1, cur_sha1)

    -- 2. Add second commit to origin
    write_file(path.join(origin_dir, "premake5.lua"), 'project "GitDepV2"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Second commit"}, origin_dir)
    local _, sha2 = m.git_exec({"rev-parse", "HEAD"}, origin_dir)
    test.istrue(sha1 ~= sha2)

    -- 3. Reset in-memory fetch registry and fetch again into a new workspace
    m.reset()
    p.api.reset()
    workspace "MyWorkspace2"
        configurations { "Debug", "Release" }

    fetch("git_ff_dep", { git = { url = origin_dir, branch = "main" } })

    local wks2 = p.global.getWorkspace("MyWorkspace2")
    test.isnotnil(test.getproject(wks2, "GitDepV2"))

    local _, cur_sha2 = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(sha2, cur_sha2)

    local _, cur_br = m.git_exec({"rev-parse", "--abbrev-ref", "HEAD"}, clone_dir)
    test.isequal("main", cur_br)
end

function suite.branchOfflineFallbackWithCachedRepo()
    local origin_dir = path.join(TEST_DIR, "origin_offline")
    local init_sha = make_git_repo(origin_dir, "main")

    -- 1. Initial fetch
    fetch("git_offline_dep", { git = { url = origin_dir, branch = "main" } })

    -- 2. Remove origin directory to simulate offline / network unreachable
    m.force_rmdir(origin_dir)

    -- 3. Reset in-memory fetch registry and fetch again
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceOffline"
        configurations { "Debug", "Release" }

    local warned = false
    local old_warnOnce = p.warnOnce
    p.warnOnce = function(key, msg, ...)
        if key:find("fetch-offline", 1, true) then
            warned = true
        end
        return old_warnOnce(key, msg, ...)
    end

    fetch("git_offline_dep", { git = { url = origin_dir, branch = "main" } })
    p.warnOnce = old_warnOnce

    test.istrue(warned)
    local wks = p.global.getWorkspace("MyWorkspaceOffline")
    test.isnotnil(test.getproject(wks, "GitDep"))

    local clone_dir = path.join(CACHE_DIR, "git_offline_dep")
    local _, cur_sha = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(init_sha, cur_sha)
end

function suite.branchOfflineFailsWhenNoLocalRepo()
    local invalid_remote = path.join(TEST_DIR, "nonexistent_remote_dir_no_cache")
    local ok, err = pcall(function()
        fetch("git_no_cache", { git = { url = invalid_remote, branch = "main" } })
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("Failed to clone git repository", 1, true) or err:find("Failed to fetch", 1, true))
end

function suite.tagPinningReusesLocalTagWithoutNetwork()
    local origin_dir = path.join(TEST_DIR, "origin_tag")
    local init_sha = make_git_repo(origin_dir, "main")
    m.git_exec({"tag", "v1.0.0"}, origin_dir)

    -- 1. Initial fetch with tag
    fetch("git_tag_dep", { git = { url = origin_dir, tag = "v1.0.0" } })

    local clone_dir = path.join(CACHE_DIR, "git_tag_dep")
    local _, cur_sha = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(init_sha, cur_sha)

    -- 2. Remove origin directory to simulate offline / network unreachable
    m.force_rmdir(origin_dir)

    -- 3. Reset in-memory fetch registry and fetch again with local tag
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceTag"
        configurations { "Debug", "Release" }

    fetch("git_tag_dep", { git = { url = origin_dir, tag = "v1.0.0" } })

    local wks = p.global.getWorkspace("MyWorkspaceTag")
    test.isnotnil(test.getproject(wks, "GitDep"))
end

function suite.commitPinningReusesLocalCommitWithoutNetwork()
    local origin_dir = path.join(TEST_DIR, "origin_commit")
    local init_sha = make_git_repo(origin_dir, "main")

    -- 1. Initial fetch with commit SHA
    fetch("git_commit_dep", { git = { url = origin_dir, commit = init_sha } })

    local clone_dir = path.join(CACHE_DIR, "git_commit_dep")
    local _, cur_sha = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(init_sha, cur_sha)

    -- 2. Remove origin directory to simulate offline / network unreachable
    m.force_rmdir(origin_dir)

    -- 3. Reset in-memory fetch registry and fetch again with local commit
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceCommit"
        configurations { "Debug", "Release" }

    fetch("git_commit_dep", { git = { url = origin_dir, commit = init_sha } })

    local wks = p.global.getWorkspace("MyWorkspaceCommit")
    test.isnotnil(test.getproject(wks, "GitDep"))
end

function suite.defaultBranchTracking()
    local origin_dir = path.join(TEST_DIR, "origin_default")
    local sha1 = make_git_repo(origin_dir, "main")

    -- Fetch without specifying branch/tag/commit (string or table with only url)
    fetch("git_default_dep", { git = origin_dir })

    local clone_dir = path.join(CACHE_DIR, "git_default_dep")
    local _, cur_sha1 = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(sha1, cur_sha1)

    -- Push second commit to default branch
    write_file(path.join(origin_dir, "premake5.lua"), 'project "GitDefaultDepV2"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Second default commit"}, origin_dir)
    local _, sha2 = m.git_exec({"rev-parse", "HEAD"}, origin_dir)

    m.reset()
    p.api.reset()
    workspace "MyWorkspaceDefault2"
        configurations { "Debug", "Release" }

    fetch("git_default_dep", { git = origin_dir })

    local wks2 = p.global.getWorkspace("MyWorkspaceDefault2")
    test.isnotnil(test.getproject(wks2, "GitDefaultDepV2"))

    local _, cur_sha2 = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(sha2, cur_sha2)
end

function suite.submoduleUpdateOnBranchSync()
    local sub_dir = path.join(TEST_DIR, "origin_sub")
    make_git_repo(sub_dir, "main")
    write_file(path.join(sub_dir, "sub_file.txt"), "submodule content v1")
    m.git_exec({"add", "."}, sub_dir)
    m.git_exec({"commit", "-m", "Submodule initial"}, sub_dir)

    local main_dir = path.join(TEST_DIR, "origin_main_with_sub")
    make_git_repo(main_dir, "main")
    m.git_exec({"-c", "protocol.file.allow=always", "submodule", "add", sub_dir, "sub_module"}, main_dir)
    m.git_exec({"add", "."}, main_dir)
    m.git_exec({"commit", "-m", "Add submodule"}, main_dir)

    -- 1. Initial fetch
    fetch("git_sub_dep", { git = { url = main_dir, branch = "main" } })

    local clone_dir = path.join(CACHE_DIR, "git_sub_dep")
    test.istrue(os.isfile(path.join(clone_dir, "sub_module", "sub_file.txt")))

    -- 2. Update submodule upstream and commit in main
    write_file(path.join(sub_dir, "sub_file.txt"), "submodule content v2")
    m.git_exec({"add", "."}, sub_dir)
    m.git_exec({"commit", "-m", "Submodule v2"}, sub_dir)

    m.git_exec({"-c", "protocol.file.allow=always", "submodule", "update", "--remote"}, main_dir)
    m.git_exec({"add", "."}, main_dir)
    m.git_exec({"commit", "-m", "Bump submodule"}, main_dir)

    -- 3. Fetch again and verify submodule updated to v2
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceSub2"
        configurations { "Debug", "Release" }

    fetch("git_sub_dep", { git = { url = main_dir, branch = "main" } })

    local sub_file = path.join(clone_dir, "sub_module", "sub_file.txt")
    local f = real_io_open(sub_file, "rb")
    local content = f and f:read("*a") or ""
    if f then f:close() end
    test.isequal("submodule content v2", content)
end

function suite.submoduleUpdateOnTagSwitch()
    local sub_dir = path.join(TEST_DIR, "origin_sub_tag")
    make_git_repo(sub_dir, "main")
    write_file(path.join(sub_dir, "sub_file.txt"), "submodule tag v1")
    m.git_exec({"add", "."}, sub_dir)
    m.git_exec({"commit", "-m", "Sub initial"}, sub_dir)

    local main_dir = path.join(TEST_DIR, "origin_main_tag")
    make_git_repo(main_dir, "main")
    m.git_exec({"-c", "protocol.file.allow=always", "submodule", "add", sub_dir, "sub_module"}, main_dir)
    m.git_exec({"add", "."}, main_dir)
    m.git_exec({"commit", "-m", "Add submodule for v1"}, main_dir)
    m.git_exec({"tag", "v1.0.0"}, main_dir)

    -- Update submodule and create tag v2.0.0
    write_file(path.join(sub_dir, "sub_file.txt"), "submodule tag v2")
    m.git_exec({"add", "."}, sub_dir)
    m.git_exec({"commit", "-m", "Sub v2"}, sub_dir)

    m.git_exec({"-c", "protocol.file.allow=always", "submodule", "update", "--remote"}, main_dir)
    m.git_exec({"add", "."}, main_dir)
    m.git_exec({"commit", "-m", "Bump submodule for v2"}, main_dir)
    m.git_exec({"tag", "v2.0.0"}, main_dir)

    -- 1. Fetch v1.0.0
    fetch("git_tag_sub_dep", { git = { url = main_dir, tag = "v1.0.0" } })
    local clone_dir = path.join(CACHE_DIR, "git_tag_sub_dep")
    local sub_file = path.join(clone_dir, "sub_module", "sub_file.txt")

    local f1 = real_io_open(sub_file, "rb")
    local c1 = f1 and f1:read("*a") or ""
    if f1 then f1:close() end
    test.isequal("submodule tag v1", c1)

    -- 2. Switch to v2.0.0
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceTag2"
        configurations { "Debug", "Release" }

    fetch("git_tag_sub_dep", { git = { url = main_dir, tag = "v2.0.0" } })

    local f2 = real_io_open(sub_file, "rb")
    local c2 = f2 and f2:read("*a") or ""
    if f2 then f2:close() end
    test.isequal("submodule tag v2", c2)
end

function suite.submoduleUpdateOnCommitSwitch()
    local sub_dir = path.join(TEST_DIR, "origin_sub_commit")
    make_git_repo(sub_dir, "main")
    write_file(path.join(sub_dir, "sub_file.txt"), "submodule commit v1")
    m.git_exec({"add", "."}, sub_dir)
    m.git_exec({"commit", "-m", "Sub initial"}, sub_dir)

    local main_dir = path.join(TEST_DIR, "origin_main_commit")
    make_git_repo(main_dir, "main")
    m.git_exec({"-c", "protocol.file.allow=always", "submodule", "add", sub_dir, "sub_module"}, main_dir)
    m.git_exec({"add", "."}, main_dir)
    m.git_exec({"commit", "-m", "Add submodule for commit 1"}, main_dir)
    local _, sha1 = m.git_exec({"rev-parse", "HEAD"}, main_dir)
    sha1 = sha1:match("^%s*(.-)%s*$")

    -- Update submodule and commit 2
    write_file(path.join(sub_dir, "sub_file.txt"), "submodule commit v2")
    m.git_exec({"add", "."}, sub_dir)
    m.git_exec({"commit", "-m", "Sub v2"}, sub_dir)

    m.git_exec({"-c", "protocol.file.allow=always", "submodule", "update", "--remote"}, main_dir)
    m.git_exec({"add", "."}, main_dir)
    m.git_exec({"commit", "-m", "Bump submodule for commit 2"}, main_dir)
    local _, sha2 = m.git_exec({"rev-parse", "HEAD"}, main_dir)
    sha2 = sha2:match("^%s*(.-)%s*$")

    -- 1. Fetch sha1
    fetch("git_commit_sub_dep", { git = { url = main_dir, commit = sha1 } })
    local clone_dir = path.join(CACHE_DIR, "git_commit_sub_dep")
    local sub_file = path.join(clone_dir, "sub_module", "sub_file.txt")

    local f1 = real_io_open(sub_file, "rb")
    local c1 = f1 and f1:read("*a") or ""
    if f1 then f1:close() end
    test.isequal("submodule commit v1", c1)

    -- 2. Switch to sha2
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceCommit2"
        configurations { "Debug", "Release" }

    fetch("git_commit_sub_dep", { git = { url = main_dir, commit = sha2 } })

    local f2 = real_io_open(sub_file, "rb")
    local c2 = f2 and f2:read("*a") or ""
    if f2 then f2:close() end
    test.isequal("submodule commit v2", c2)
end

function suite.submoduleOptOutViaOptions()
    local sub_dir = path.join(TEST_DIR, "origin_sub_opt1")
    make_git_repo(sub_dir, "main")
    write_file(path.join(sub_dir, "sub_file.txt"), "submodule content")
    m.git_exec({"add", "."}, sub_dir)
    m.git_exec({"commit", "-m", "Sub initial"}, sub_dir)

    local main_dir = path.join(TEST_DIR, "origin_main_opt1")
    make_git_repo(main_dir, "main")
    m.git_exec({"-c", "protocol.file.allow=always", "submodule", "add", sub_dir, "sub_module"}, main_dir)
    m.git_exec({"add", "."}, main_dir)
    m.git_exec({"commit", "-m", "Add submodule"}, main_dir)

    fetch("git_optout_opts", { git = { url = main_dir, branch = "main" } }, { submodules = false })

    local clone_dir = path.join(CACHE_DIR, "git_optout_opts")
    test.isfalse(os.isfile(path.join(clone_dir, "sub_module", "sub_file.txt")))
end

function suite.submoduleOptOutViaSourceGit()
    local sub_dir = path.join(TEST_DIR, "origin_sub_opt2")
    make_git_repo(sub_dir, "main")
    write_file(path.join(sub_dir, "sub_file.txt"), "submodule content")
    m.git_exec({"add", "."}, sub_dir)
    m.git_exec({"commit", "-m", "Sub initial"}, sub_dir)

    local main_dir = path.join(TEST_DIR, "origin_main_opt2")
    make_git_repo(main_dir, "main")
    m.git_exec({"-c", "protocol.file.allow=always", "submodule", "add", sub_dir, "sub_module"}, main_dir)
    m.git_exec({"add", "."}, main_dir)
    m.git_exec({"commit", "-m", "Add submodule"}, main_dir)

    fetch("git_optout_src_git", { git = { url = main_dir, branch = "main", submodules = false } })

    local clone_dir = path.join(CACHE_DIR, "git_optout_src_git")
    test.isfalse(os.isfile(path.join(clone_dir, "sub_module", "sub_file.txt")))
end

function suite.submoduleOptOutViaSourceRoot()
    local sub_dir = path.join(TEST_DIR, "origin_sub_opt3")
    make_git_repo(sub_dir, "main")
    write_file(path.join(sub_dir, "sub_file.txt"), "submodule content")
    m.git_exec({"add", "."}, sub_dir)
    m.git_exec({"commit", "-m", "Sub initial"}, sub_dir)

    local main_dir = path.join(TEST_DIR, "origin_main_opt3")
    make_git_repo(main_dir, "main")
    m.git_exec({"-c", "protocol.file.allow=always", "submodule", "add", sub_dir, "sub_module"}, main_dir)
    m.git_exec({"add", "."}, main_dir)
    m.git_exec({"commit", "-m", "Add submodule"}, main_dir)

    fetch("git_optout_src_root", { git = main_dir, submodules = false })

    local clone_dir = path.join(CACHE_DIR, "git_optout_src_root")
    test.isfalse(os.isfile(path.join(clone_dir, "sub_module", "sub_file.txt")))
end

function suite.noGitmodulesRepoZeroOverhead()
    local origin_dir = path.join(TEST_DIR, "origin_no_gitmodules")
    make_git_repo(origin_dir, "main")

    fetch("git_no_submodules", { git = origin_dir })

    local clone_dir = path.join(CACHE_DIR, "git_no_submodules")
    test.isfalse(os.isfile(path.join(clone_dir, ".gitmodules")))
    local ok, err = m.sync_git_submodules(clone_dir, {}, { git = origin_dir })
    test.istrue(ok)
    test.isnil(err)
end

function suite.submoduleMismatchThrowsError()
    local origin_dir = path.join(TEST_DIR, "origin_mismatch")
    make_git_repo(origin_dir, "main")

    fetch("git_mismatch_dep", { git = origin_dir, submodules = false })

    local ok, err = pcall(function()
        fetch("git_mismatch_dep", { git = origin_dir, submodules = true }, { version_policy = "error" })
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("conflict for dependency 'git_mismatch_dep'", 1, true))
end

function suite.isShallowRepoDetection()
    local origin_dir = path.join(TEST_DIR, "origin_shallow_detect")
    make_git_repo(origin_dir, "main")
    write_file(path.join(origin_dir, "file2.txt"), "hello")
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Second commit"}, origin_dir)

    -- Full repo is not shallow
    test.isfalse(m.is_shallow_repo(origin_dir))

    -- Fetching branch creates a shallow clone
    fetch("git_shallow_dep", { git = { url = origin_dir, branch = "main" } })
    local clone_dir = path.join(CACHE_DIR, "git_shallow_dep")
    test.istrue(m.is_shallow_repo(clone_dir))
end

function suite.tagToTagSwitchingShallow()
    local origin_dir = path.join(TEST_DIR, "origin_tag_switch")
    local sha1 = make_git_repo(origin_dir, "main")
    write_file(path.join(origin_dir, "premake5.lua"), 'project "TagV1"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Release v1.0.0"}, origin_dir)
    local _, tag1_sha = m.git_exec({"rev-parse", "HEAD"}, origin_dir)
    tag1_sha = tag1_sha:match("^%s*(.-)%s*$")
    m.git_exec({"tag", "v1.0.0"}, origin_dir)

    write_file(path.join(origin_dir, "premake5.lua"), 'project "TagV2"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Release v2.0.0"}, origin_dir)
    local _, tag2_sha = m.git_exec({"rev-parse", "HEAD"}, origin_dir)
    tag2_sha = tag2_sha:match("^%s*(.-)%s*$")
    m.git_exec({"tag", "v2.0.0"}, origin_dir)

    -- 1. Initial fetch of tag v1.0.0
    fetch("git_tag_switch_dep", { git = { url = origin_dir, tag = "v1.0.0" } })

    local clone_dir = path.join(CACHE_DIR, "git_tag_switch_dep")
    test.istrue(m.is_shallow_repo(clone_dir))
    local _, cur_sha1 = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(tag1_sha, cur_sha1)

    local wks1 = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks1, "TagV1"))

    -- 2. Switch to tag v2.0.0
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceTag2"
        configurations { "Debug", "Release" }

    fetch("git_tag_switch_dep", { git = { url = origin_dir, tag = "v2.0.0" } })

    local _, cur_sha2 = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(tag2_sha, cur_sha2)

    local wks2 = p.global.getWorkspace("MyWorkspaceTag2")
    test.isnotnil(test.getproject(wks2, "TagV2"))
    test.isnil(test.getproject(wks2, "TagV1"))
end

function suite.commitSwitchingShallow()
    local origin_dir = path.join(TEST_DIR, "origin_commit_switch")
    make_git_repo(origin_dir, "main")
    write_file(path.join(origin_dir, "premake5.lua"), 'project "CommitPrj1"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Commit 1"}, origin_dir)
    local _, sha1 = m.git_exec({"rev-parse", "HEAD"}, origin_dir)
    sha1 = sha1:match("^%s*(.-)%s*$")

    write_file(path.join(origin_dir, "premake5.lua"), 'project "CommitPrj2"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Commit 2"}, origin_dir)
    local _, sha2 = m.git_exec({"rev-parse", "HEAD"}, origin_dir)
    sha2 = sha2:match("^%s*(.-)%s*$")

    -- 1. Initial shallow fetch of main branch (which is on sha2)
    fetch("git_commit_switch_dep", { git = { url = origin_dir, branch = "main" } })

    local clone_dir = path.join(CACHE_DIR, "git_commit_switch_dep")
    test.istrue(m.is_shallow_repo(clone_dir))

    -- 2. Switch to sha1 (commit pinning on existing shallow clone)
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceCommitSwitch"
        configurations { "Debug", "Release" }

    fetch("git_commit_switch_dep", { git = { url = origin_dir, commit = sha1 } })

    local _, cur_sha1 = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(sha1, cur_sha1)

    local wks = p.global.getWorkspace("MyWorkspaceCommitSwitch")
    test.isnotnil(test.getproject(wks, "CommitPrj1"))
    test.isnil(test.getproject(wks, "CommitPrj2"))
end

function suite.branchToTagTransition()
    local origin_dir = path.join(TEST_DIR, "origin_branch_to_tag")
    make_git_repo(origin_dir, "main")
    write_file(path.join(origin_dir, "premake5.lua"), 'project "BranchPrj"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Branch commit"}, origin_dir)

    -- 1. Initial shallow clone on branch
    fetch("git_b2t_dep", { git = { url = origin_dir, branch = "main" } })
    local clone_dir = path.join(CACHE_DIR, "git_b2t_dep")
    test.istrue(m.is_shallow_repo(clone_dir))

    -- 2. Add tag on origin
    write_file(path.join(origin_dir, "premake5.lua"), 'project "TaggedPrj"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Tag commit"}, origin_dir)
    local _, tag_sha = m.git_exec({"rev-parse", "HEAD"}, origin_dir)
    tag_sha = tag_sha:match("^%s*(.-)%s*$")
    m.git_exec({"tag", "v3.0.0"}, origin_dir)

    -- 3. Switch dependency config to tag
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceB2T"
        configurations { "Debug", "Release" }

    fetch("git_b2t_dep", { git = { url = origin_dir, tag = "v3.0.0" } })

    local _, cur_sha = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(tag_sha, cur_sha)

    local wks = p.global.getWorkspace("MyWorkspaceB2T")
    test.isnotnil(test.getproject(wks, "TaggedPrj"))
    test.isnil(test.getproject(wks, "BranchPrj"))
end

function suite.tagToBranchTransition()
    local origin_dir = path.join(TEST_DIR, "origin_tag_to_branch")
    make_git_repo(origin_dir, "main")
    write_file(path.join(origin_dir, "premake5.lua"), 'project "TagPrj"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Tag commit"}, origin_dir)
    m.git_exec({"tag", "v1.0.0"}, origin_dir)

    -- 1. Initial shallow clone on tag
    fetch("git_t2b_dep", { git = { url = origin_dir, tag = "v1.0.0" } })
    local clone_dir = path.join(CACHE_DIR, "git_t2b_dep")
    test.istrue(m.is_shallow_repo(clone_dir))

    -- 2. Add new commit to main branch on origin
    write_file(path.join(origin_dir, "premake5.lua"), 'project "MainPrj"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Main new commit"}, origin_dir)
    local _, main_sha = m.git_exec({"rev-parse", "HEAD"}, origin_dir)
    main_sha = main_sha:match("^%s*(.-)%s*$")

    -- 3. Switch dependency config to branch main
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceT2B"
        configurations { "Debug", "Release" }

    fetch("git_t2b_dep", { git = { url = origin_dir, branch = "main" } })

    local _, cur_sha = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(main_sha, cur_sha)

    local _, cur_br = m.git_exec({"rev-parse", "--abbrev-ref", "HEAD"}, clone_dir)
    test.isequal("main", cur_br)

    local wks = p.global.getWorkspace("MyWorkspaceT2B")
    test.isnotnil(test.getproject(wks, "MainPrj"))
    test.isnil(test.getproject(wks, "TagPrj"))
end

function suite.commitToBranchTransition()
    local origin_dir = path.join(TEST_DIR, "origin_commit_to_branch")
    make_git_repo(origin_dir, "main")
    write_file(path.join(origin_dir, "premake5.lua"), 'project "CommitOldPrj"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Old commit"}, origin_dir)
    local _, old_sha = m.git_exec({"rev-parse", "HEAD"}, origin_dir)
    old_sha = old_sha:match("^%s*(.-)%s*$")

    -- 1. Initial clone with commit pinning
    fetch("git_c2b_dep", { git = { url = origin_dir, commit = old_sha } })
    local clone_dir = path.join(CACHE_DIR, "git_c2b_dep")

    -- 2. Add new commit to main branch on origin
    write_file(path.join(origin_dir, "premake5.lua"), 'project "MainNewPrj"\nkind "StaticLib"\nlanguage "C++"\nfiles { "src/**.cpp" }\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Main latest commit"}, origin_dir)
    local _, main_sha = m.git_exec({"rev-parse", "HEAD"}, origin_dir)
    main_sha = main_sha:match("^%s*(.-)%s*$")

    -- 3. Switch dependency config to branch main
    m.reset()
    p.api.reset()
    workspace "MyWorkspaceC2B"
        configurations { "Debug", "Release" }

    fetch("git_c2b_dep", { git = { url = origin_dir, branch = "main" } })

    local _, cur_sha = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(main_sha, cur_sha)

    local _, cur_br = m.git_exec({"rev-parse", "--abbrev-ref", "HEAD"}, clone_dir)
    test.isequal("main", cur_br)

    local wks = p.global.getWorkspace("MyWorkspaceC2B")
    test.isnotnil(test.getproject(wks, "MainNewPrj"))
    test.isnil(test.getproject(wks, "CommitOldPrj"))
end

