--
-- tests/test_cli_controls.lua
-- Unit tests for CLI flags (--fetch-offline, --fetch-clean, --fetch-update, etc.).
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_cli_controls")

local p = premake
local m = premake.modules.fetch

local TEST_DIR = path.join(_WORKING_DIR, ".premake", "test_cli_scratch")
local CACHE_DIR = path.join(_WORKING_DIR, ".premake", "fetch_cache")

local real_io_open = io.open
local real_os_getenv = os.getenv
local _orig_options = nil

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
    os.getenv = real_os_getenv
    _orig_options = _OPTIONS and table.deepcopy(_OPTIONS) or {}
    _OPTIONS = table.deepcopy(_orig_options)

    m.force_rmdir(TEST_DIR)
    os.mkdir(TEST_DIR)
    m.force_rmdir(CACHE_DIR)
    os.mkdir(CACHE_DIR)

    workspace "MyCliWorkspace"
        configurations { "Debug", "Release" }
        location "build"
end

function suite.teardown()
    m.reset()
    os.getenv = real_os_getenv
    _OPTIONS = _orig_options
    m.force_rmdir(TEST_DIR)
    m.force_rmdir(CACHE_DIR)
end

--
-- 1. Offline Mode: Cached Git Dependency Reused Without Network
--
function suite.offlineModeCachedGitDepReused()
    local origin_dir = path.join(TEST_DIR, "origin_cached_git")
    local sha1 = make_git_repo(origin_dir, "main")

    -- Initial fetch to populate local cache
    fetch("cached_git_dep", { git = { url = origin_dir, branch = "main" } })

    -- Delete upstream origin repo to simulate offline network unreachable
    m.force_rmdir(origin_dir)

    -- Reset fetch state and enable offline mode
    m.reset()
    p.api.reset()
    _OPTIONS["fetch-offline"] = ""
    workspace "MyCliWorkspaceOffline1"
        configurations { "Debug", "Release" }

    fetch("cached_git_dep", { git = { url = origin_dir, branch = "main" } })

    local wks = p.global.getWorkspace("MyCliWorkspaceOffline1")
    test.isnotnil(test.getproject(wks, "GitDep"))

    local clone_dir = path.join(CACHE_DIR, "cached_git_dep")
    local _, cur_sha = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(sha1, cur_sha)
end

--
-- 2. Offline Mode: Missing Git Dependency Throws Fatal Error
--
function suite.offlineModeMissingGitDepFails()
    _OPTIONS["fetch-offline"] = ""
    local ok, err = pcall(function()
        fetch("missing_git_dep", { git = { url = "https://invalid.domain.org/missing.git", branch = "main" } })
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("Offline mode active: dependency 'missing_git_dep' is not cached locally.", 1, true))
end

--
-- 3. Offline Mode: Alias --no-fetch & options.offline & m.offline
--
function suite.offlineModeAliasesAndOptions()
    -- Test --no-fetch CLI option
    _OPTIONS["fetch-offline"] = nil
    _OPTIONS["no-fetch"] = ""
    local ok1, err1 = pcall(function()
        fetch("dep_nofetch", { git = { url = "https://invalid.domain.org/missing.git" } })
    end)
    test.isfalse(ok1)
    test.isnotnil(err1:find("Offline mode active: dependency 'dep_nofetch' is not cached locally.", 1, true))

    -- Test options.offline = true
    _OPTIONS["no-fetch"] = nil
    local ok2, err2 = pcall(function()
        fetch("dep_opt_offline", { git = { url = "https://invalid.domain.org/missing.git" } }, { offline = true })
    end)
    test.isfalse(ok2)
    test.isnotnil(err2:find("Offline mode active: dependency 'dep_opt_offline' is not cached locally.", 1, true))

    -- Test m.offline = true
    m.offline = true
    local ok3, err3 = pcall(function()
        fetch("dep_m_offline", { git = { url = "https://invalid.domain.org/missing.git" } })
    end)
    test.isfalse(ok3)
    test.isnotnil(err3:find("Offline mode active: dependency 'dep_m_offline' is not cached locally.", 1, true))
    m.offline = false
end

--
-- 4. Offline Mode: Cached URL Dependency Reused
--
function suite.offlineModeCachedUrlDepReused()
    local dep_dir = path.join(CACHE_DIR, "cached_url_dep")
    os.mkdir(dep_dir)
    write_file(path.join(dep_dir, "premake5.lua"), 'project "CachedUrlPrj"\nkind "StaticLib"\nlanguage "C++"\n')
    m.write_fetch_stamp(dep_dir, {
        url = "https://example.com/cached.zip",
        sha256 = "",
        sha1 = "",
        md5 = "",
        timestamp = os.time()
    })

    _OPTIONS["fetch-offline"] = ""
    fetch("cached_url_dep", { url = "https://example.com/cached.zip" })

    local wks = p.global.getWorkspace("MyCliWorkspace")
    test.isnotnil(test.getproject(wks, "CachedUrlPrj"))
end

--
-- 5. Offline Mode: Missing URL Dependency Throws Fatal Error
--
function suite.offlineModeMissingUrlDepFails()
    _OPTIONS["fetch-offline"] = ""
    local ok, err = pcall(function()
        fetch("missing_url_dep", { url = "https://example.com/missing.zip" })
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("Offline mode active: dependency 'missing_url_dep' is not cached locally.", 1, true))
end

--
-- 6. Force Update: Global Switch --fetch-update / --fetch-force
--
function suite.globalForceUpdate()
    local origin_dir = path.join(TEST_DIR, "origin_global_ff")
    local sha1 = make_git_repo(origin_dir, "main")

    -- Initial fetch
    fetch("global_ff_dep", { git = { url = origin_dir, branch = "main" } })

    -- Add second commit to origin
    write_file(path.join(origin_dir, "premake5.lua"), 'project "GitDepV2"\nkind "StaticLib"\nlanguage "C++"\n')
    m.git_exec({"add", "."}, origin_dir)
    m.git_exec({"commit", "-m", "Second commit"}, origin_dir)
    local _, sha2 = m.git_exec({"rev-parse", "HEAD"}, origin_dir)
    test.istrue(sha1 ~= sha2)

    -- Re-fetch with --fetch-update
    m.reset()
    p.api.reset()
    _OPTIONS["fetch-update"] = ""
    workspace "MyCliWorkspaceGlobalUpdate"
        configurations { "Debug", "Release" }

    fetch("global_ff_dep", { git = { url = origin_dir, branch = "main" } })

    local clone_dir = path.join(CACHE_DIR, "global_ff_dep")
    local _, cur_sha = m.git_exec({"rev-parse", "HEAD"}, clone_dir)
    test.isequal(sha2, cur_sha)

    -- Test --fetch-force alias
    _OPTIONS["fetch-update"] = nil
    _OPTIONS["fetch-force"] = ""
    test.istrue(m.is_force_update("global_ff_dep"))
end

--
-- 7. Force Update: Targeted Switch --fetch-update=libA
--
function suite.targetedForceUpdate()
    local originA = path.join(TEST_DIR, "origin_targeted_A")
    local originB = path.join(TEST_DIR, "origin_targeted_B")
    local shaA1 = make_git_repo(originA, "main")
    local shaB1 = make_git_repo(originB, "main")

    -- Initial fetch of both
    fetch("depA", { git = { url = originA, branch = "main" } })
    fetch("depB", { git = { url = originB, branch = "main" } })

    -- Add commit to originA and originB
    write_file(path.join(originA, "premake5.lua"), 'project "DepA_V2"\nkind "StaticLib"\n')
    m.git_exec({"add", "."}, originA)
    m.git_exec({"commit", "-m", "Commit A2"}, originA)
    local _, shaA2 = m.git_exec({"rev-parse", "HEAD"}, originA)

    write_file(path.join(originB, "premake5.lua"), 'project "DepB_V2"\nkind "StaticLib"\n')
    m.git_exec({"add", "."}, originB)
    m.git_exec({"commit", "-m", "Commit B2"}, originB)
    local _, shaB2 = m.git_exec({"rev-parse", "HEAD"}, originB)

    -- Target only depA with --fetch-update=depA
    _OPTIONS["fetch-update"] = "depA"
    test.istrue(m.is_force_update("depA"))
    test.isfalse(m.is_force_update("depB"))

    -- Verify options.force and options.update also evaluate true
    test.istrue(m.is_force_update("depB", { force = true }))
    test.istrue(m.is_force_update("depB", { update = true }))
end

--
-- 8. Conflict: Offline Mode + Force Update Throws Fatal Error
--
function suite.offlineAndForceUpdateConflictThrows()
    _OPTIONS["fetch-offline"] = ""
    _OPTIONS["fetch-update"] = ""

    local ok, err = pcall(function()
        fetch("conflict_dep", { git = { url = "https://example.com/repo.git" } })
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("Conflicting fetch options: Cannot force update dependency 'conflict_dep' while offline mode is active.", 1, true))
end

--
-- 9. Cache Cleaning: clean_cache Purges Root or Specific Dep
--
function suite.cleanCachePurgesRootOrSpecific()
    local dep1_dir = path.join(CACHE_DIR, "lib1")
    local dep2_dir = path.join(CACHE_DIR, "lib2")
    os.mkdir(dep1_dir)
    os.mkdir(dep2_dir)
    write_file(path.join(dep1_dir, "file1.txt"), "content1")
    write_file(path.join(dep2_dir, "file2.txt"), "content2")

    test.istrue(os.isdir(dep1_dir))
    test.istrue(os.isdir(dep2_dir))

    -- Clean only lib1
    m.clean_cache("lib1")
    test.isfalse(os.isdir(dep1_dir))
    test.istrue(os.isdir(dep2_dir))

    -- Clean complete cache
    m.clean_cache("all")
    test.isfalse(os.isdir(dep2_dir))
    test.isfalse(os.isdir(CACHE_DIR))
end

--
-- 10. CLI Option: --fetch-clean Triggers Cache Purge
--
function suite.fetchCleanOptionPurgesCacheBeforeFetch()
    local dep_dir = path.join(CACHE_DIR, "clean_dep")
    os.mkdir(dep_dir)
    write_file(path.join(dep_dir, "old_file.txt"), "old")

    test.istrue(os.isfile(path.join(dep_dir, "old_file.txt")))

    local origin_dir = path.join(TEST_DIR, "origin_clean_dep")
    make_git_repo(origin_dir, "main")

    _OPTIONS["fetch-clean"] = "clean_dep"
    fetch("clean_dep", { git = { url = origin_dir, branch = "main" } })

    -- old_file.txt should no longer exist because directory was purged
    test.isfalse(os.isfile(path.join(dep_dir, "old_file.txt")))
    test.istrue(os.isfile(path.join(dep_dir, "premake5.lua")))
end

--
-- 11. Multi-Target Cache Cleaning: Comma-Separated & Table Formats
--
function suite.cleanCacheMultipleTargets()
    local dep1_dir = path.join(CACHE_DIR, "multi1")
    local dep2_dir = path.join(CACHE_DIR, "multi2")
    local dep3_dir = path.join(CACHE_DIR, "multi3")
    os.mkdir(dep1_dir)
    os.mkdir(dep2_dir)
    os.mkdir(dep3_dir)
    write_file(path.join(dep1_dir, "file.txt"), "1")
    write_file(path.join(dep2_dir, "file.txt"), "2")
    write_file(path.join(dep3_dir, "file.txt"), "3")

    -- Clean multi1 and multi2 via comma-separated string
    m.clean_cache("multi1, multi2")
    test.isfalse(os.isdir(dep1_dir))
    test.isfalse(os.isdir(dep2_dir))
    test.istrue(os.isdir(dep3_dir))

    -- Recreate multi1 and multi2
    os.mkdir(dep1_dir)
    os.mkdir(dep2_dir)

    -- Clean multi1 and multi3 via table
    m.clean_cache({"multi1", "multi3"})
    test.isfalse(os.isdir(dep1_dir))
    test.istrue(os.isdir(dep2_dir))
    test.isfalse(os.isdir(dep3_dir))
end

--
-- 12. Multi-Target Force Update: Comma-Separated Switch
--
function suite.multiTargetForceUpdate()
    _OPTIONS["fetch-update"] = "libA, libB; libC"
    test.istrue(m.is_force_update("libA"))
    test.istrue(m.is_force_update("libB"))
    test.istrue(m.is_force_update("libC"))
    test.isfalse(m.is_force_update("libD"))
end

--
-- 13. Multi-Target --fetch-clean in _execute_fetch
--
function suite.multiTargetFetchCleanOption()
    local dep1_dir = path.join(CACHE_DIR, "multi_clean1")
    local dep2_dir = path.join(CACHE_DIR, "multi_clean2")
    local dep3_dir = path.join(CACHE_DIR, "multi_clean3")
    os.mkdir(dep1_dir)
    os.mkdir(dep2_dir)
    os.mkdir(dep3_dir)
    write_file(path.join(dep1_dir, "old.txt"), "old1")
    write_file(path.join(dep2_dir, "old.txt"), "old2")
    write_file(path.join(dep3_dir, "old.txt"), "old3")

    local origin_dir1 = path.join(TEST_DIR, "origin_mc1")
    local origin_dir2 = path.join(TEST_DIR, "origin_mc2")
    local origin_dir3 = path.join(TEST_DIR, "origin_mc3")
    make_git_repo(origin_dir1, "main")
    make_git_repo(origin_dir2, "main")
    make_git_repo(origin_dir3, "main")

    _OPTIONS["fetch-clean"] = "multi_clean1, multi_clean2"
    fetch("multi_clean1", { git = { url = origin_dir1, branch = "main" } })
    fetch("multi_clean2", { git = { url = origin_dir2, branch = "main" } })

    -- multi_clean1 and multi_clean2 old.txt purged
    test.isfalse(os.isfile(path.join(dep1_dir, "old.txt")))
    test.isfalse(os.isfile(path.join(dep2_dir, "old.txt")))
    -- multi_clean3 old.txt still present
    test.istrue(os.isfile(path.join(dep3_dir, "old.txt")))
end

--
-- 14. Cache Directory: Default Root and Path Resolution
--
function suite.cacheDirDefaultResolution()
    local expected_root = path.getabsolute(path.join(_WORKING_DIR, ".premake", "fetch_cache"))
    test.isequal(expected_root, m.get_cache_root())
    test.isequal(expected_root, m.get_cache_dir())
    test.isequal(expected_root, m.get_cache_dir(""))
    test.isequal(expected_root, m.get_cache_dir(nil))
    test.isequal(expected_root, m.get_cache_dir("all"))
    test.isequal(expected_root, m.get_cache_dir("*"))

    local expected_dep = path.join(expected_root, "my_dep")
    test.isequal(expected_dep, m.get_cache_dir("my_dep"))

    -- Verify global fetch table exposure
    test.isequal(expected_root, fetch.get_cache_root())
    test.isequal(expected_dep, fetch.get_cache_dir("my_dep"))
end

--
-- 15. Cache Directory: Global Module Setting premake.modules.fetch.cache_dir
--
function suite.cacheDirGlobalModuleSetting()
    local custom_cache = path.join(TEST_DIR, "custom_global_cache")
    m.cache_dir = custom_cache

    local expected_root = path.getabsolute(custom_cache)
    test.isequal(expected_root, m.get_cache_root())
    test.isequal(path.join(expected_root, "lib_alpha"), m.get_cache_dir("lib_alpha"))
    test.isequal(path.join(expected_root, "lib_alpha"), fetch.get_cache_dir("lib_alpha"))

    -- Verify m.reset() clears m.cache_dir
    m.reset()
    local default_root = path.getabsolute(path.join(_WORKING_DIR, ".premake", "fetch_cache"))
    test.isequal(default_root, m.get_cache_root())
end

--
-- 16. Cache Directory: Per-Fetch options.cache_dir Override
--
function suite.cacheDirPerFetchOptionOverride()
    local custom_global = path.join(TEST_DIR, "custom_global")
    local custom_per_fetch = path.join(TEST_DIR, "custom_per_fetch")
    m.cache_dir = custom_global

    -- Per-fetch option should override global module setting
    local opts = { cache_dir = custom_per_fetch }
    local expected_root = path.getabsolute(custom_per_fetch)
    test.isequal(expected_root, m.get_cache_root(opts))
    test.isequal(path.join(expected_root, "lib_beta"), m.get_cache_dir("lib_beta", opts))

    -- Empty or non-string option fallback to global
    test.isequal(path.getabsolute(custom_global), m.get_cache_root({ cache_dir = "" }))
    test.isequal(path.getabsolute(custom_global), m.get_cache_root({ cache_dir = 123 }))
end

--
-- 17. Cache Directory: Environment Variable PREMAKE_FETCH_CACHE_DIR Override
--
function suite.cacheDirEnvVarFetchCacheDirOverride()
    local env_dir = path.join(TEST_DIR, "env_fetch_cache")
    os.getenv = function(var)
        if var == "PREMAKE_FETCH_CACHE_DIR" then
            return env_dir
        end
        return real_os_getenv(var)
    end

    local expected_root = path.getabsolute(env_dir)
    test.isequal(expected_root, m.get_cache_root())
    test.isequal(path.join(expected_root, "lib_gamma"), m.get_cache_dir("lib_gamma"))
end

--
-- 18. Cache Directory: Fallback to PREMAKE_CACHE_DIR Environment Variable
--
function suite.cacheDirEnvVarCacheDirFallback()
    local env_fallback_dir = path.join(TEST_DIR, "env_fallback_cache")
    os.getenv = function(var)
        if var == "PREMAKE_FETCH_CACHE_DIR" then
            return nil
        elseif var == "PREMAKE_CACHE_DIR" then
            return env_fallback_dir
        end
        return real_os_getenv(var)
    end

    local expected_root = path.getabsolute(env_fallback_dir)
    test.isequal(expected_root, m.get_cache_root())
    test.isequal(path.join(expected_root, "lib_delta"), m.get_cache_dir("lib_delta"))
end

--
-- 19. Cache Directory: Complete Precedence Hierarchy (Option > Module > Env > Default)
--
function suite.cacheDirPrecedenceHierarchy()
    local env_fetch = path.join(TEST_DIR, "hierarchy_env_fetch")
    local env_general = path.join(TEST_DIR, "hierarchy_env_general")
    local mod_setting = path.join(TEST_DIR, "hierarchy_module")
    local opt_override = path.join(TEST_DIR, "hierarchy_option")

    os.getenv = function(var)
        if var == "PREMAKE_FETCH_CACHE_DIR" then return env_fetch end
        if var == "PREMAKE_CACHE_DIR" then return env_general end
        return real_os_getenv(var)
    end

    m.cache_dir = mod_setting

    -- Tier 1: Per-fetch option wins over Module, Env, Default
    test.isequal(path.getabsolute(opt_override), m.get_cache_root({ cache_dir = opt_override }))

    -- Tier 2: Module setting wins over Env and Default
    test.isequal(path.getabsolute(mod_setting), m.get_cache_root())

    -- Tier 3: PREMAKE_FETCH_CACHE_DIR wins when Module setting is nil
    m.cache_dir = nil
    test.isequal(path.getabsolute(env_fetch), m.get_cache_root())

    -- Tier 3b: PREMAKE_CACHE_DIR wins when PREMAKE_FETCH_CACHE_DIR is nil
    os.getenv = function(var)
        if var == "PREMAKE_CACHE_DIR" then return env_general end
        return real_os_getenv(var)
    end
    test.isequal(path.getabsolute(env_general), m.get_cache_root())

    -- Tier 4: Default when no env vars or settings configured
    os.getenv = function(var) return nil end
    local default_root = path.getabsolute(path.join(_WORKING_DIR, ".premake", "fetch_cache"))
    test.isequal(default_root, m.get_cache_root())
end

--
-- 20. Cache Directory: Fetch Operation Uses Custom Cache Directory
--
function suite.cacheDirCustomDirectoryUsedDuringFetch()
    local custom_cache = path.join(TEST_DIR, "actual_custom_cache")
    local origin_dir = path.join(TEST_DIR, "origin_custom_cache_git")
    make_git_repo(origin_dir, "main")

    fetch("custom_cache_git_dep", { git = { url = origin_dir, branch = "main" } }, { cache_dir = custom_cache })

    local expected_dep_dir = path.join(path.getabsolute(custom_cache), "custom_cache_git_dep")
    test.istrue(os.isdir(expected_dep_dir))
    test.istrue(os.isfile(path.join(expected_dep_dir, "premake5.lua")))

    local wks = p.global.getWorkspace("MyCliWorkspace")
    test.isnotnil(test.getproject(wks, "GitDep"))
end

--
-- 21. Cache Directory: clean_cache Purges from Configured Cache Directory
--
function suite.cleanCacheWithConfiguredCacheDir()
    local custom_clean_cache = path.join(TEST_DIR, "custom_clean_cache")
    m.cache_dir = custom_clean_cache

    local dep1_dir = path.join(m.get_cache_root(), "clean_lib1")
    local dep2_dir = path.join(m.get_cache_root(), "clean_lib2")
    os.mkdir(dep1_dir)
    os.mkdir(dep2_dir)
    write_file(path.join(dep1_dir, "lib1.txt"), "data1")
    write_file(path.join(dep2_dir, "lib2.txt"), "data2")

    test.istrue(os.isdir(dep1_dir))
    test.istrue(os.isdir(dep2_dir))

    -- Clean single dependency under custom cache
    m.clean_cache("clean_lib1")
    test.isfalse(os.isdir(dep1_dir))
    test.istrue(os.isdir(dep2_dir))

    -- Clean entire custom cache root
    m.clean_cache("all")
    test.isfalse(os.isdir(dep2_dir))
    test.isfalse(os.isdir(custom_clean_cache))
end
