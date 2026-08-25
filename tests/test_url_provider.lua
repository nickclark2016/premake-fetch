--
-- tests/test_url_provider.lua
-- Unit tests for the URL archive downloader and extractor provider.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_url_provider")

local p = premake
local m = premake.modules.fetch

local real_io_open = io.open

local SCRATCH_DIR = path.getabsolute(path.join(_TESTS_DIR or _WORKING_DIR, ".premake", "scratch_url"))
local FIXTURE_ZIP = path.join(SCRATCH_DIR, "mock_lib.zip")
local FIXTURE_TARGZ = path.join(SCRATCH_DIR, "mock_tar_lib.tar.gz")
local DIRECT_SCRIPT = path.join(SCRATCH_DIR, "direct_script.lua")

local _orig_download_file = nil

local function write_file(filepath, content)
    local dir = path.getdirectory(filepath)
    if dir and dir ~= "" and not os.isdir(dir) then
        os.mkdir(dir)
    end
    local f = real_io_open(filepath, "w+b")
    if f then
        f:write(content)
        f:close()
        return true
    end
    return false
end

function suite.setup()
    m.reset()
    _orig_download_file = m.download_file

    m.force_rmdir(SCRATCH_DIR)
    os.mkdir(SCRATCH_DIR)

    -- 1. Create mock zip archive with single root folder
    local inner_dir = path.join(SCRATCH_DIR, "mock_lib-1.0.0")
    os.mkdir(inner_dir)
    local src_dir = path.join(inner_dir, "src")
    os.mkdir(src_dir)

    write_file(path.join(inner_dir, "premake5.lua"), 'project "MockUrlProject"\n  kind "StaticLib"\n  language "C++"\n  files { "src/**.cpp" }\n')
    write_file(path.join(src_dir, "mock_lib.cpp"), 'int mock_function() { return 42; }\n')

    if os.ishost("windows") then
        local ps_cmd = string.format(
            'powershell -NoProfile -ExecutionPolicy Bypass -Command "Compress-Archive -Path \'%s\' -DestinationPath \'%s\' -Force"',
            path.translate(inner_dir, "\\"), path.translate(FIXTURE_ZIP, "\\")
        )
        os.execute(ps_cmd .. " > NUL 2>&1")
    else
        os.execute(string.format('cd "%s" && zip -r "%s" mock_lib-1.0.0 > /dev/null 2>&1', SCRATCH_DIR, FIXTURE_ZIP))
    end
    m.force_rmdir(inner_dir)

    -- 2. Create mock tar.gz archive with single root folder
    local inner_tar_dir = path.join(SCRATCH_DIR, "mock_tar_lib-2.0.0")
    os.mkdir(inner_tar_dir)
    write_file(path.join(inner_tar_dir, "premake5.lua"), 'project "MockTarProject"\n  kind "StaticLib"\n  language "C++"\n')

    if m.has_cli_tool("tar") then
        local tar_cmd = string.format('tar -czf "%s" -C "%s" mock_tar_lib-2.0.0', FIXTURE_TARGZ, SCRATCH_DIR)
        os.execute(tar_cmd .. (os.ishost("windows") and " > NUL 2>&1" or " > /dev/null 2>&1"))
    end
    m.force_rmdir(inner_tar_dir)

    -- 3. Create direct standalone lua script fixture
    write_file(DIRECT_SCRIPT, 'project "DirectScriptProject"\n  kind "StaticLib"\n  language "C++"\n')

    workspace "UrlWorkspace"
        configurations { "Debug", "Release" }
end

function suite.teardown()
    m.download_file = _orig_download_file
    m.force_rmdir(SCRATCH_DIR)
    m.reset()
end

function suite.extractsAndFlattensLocalArchive()
    local file_url = "file:///" .. path.translate(FIXTURE_ZIP, "/")
    fetch("url_zip_test", {
        url = file_url
    })

    local wks = p.global.getWorkspace("UrlWorkspace")
    test.isnotnil(test.getproject(wks, "MockUrlProject"))

    local target_dir = path.join(m.get_cache_dir(), "url_zip_test")
    local stamp = m.read_fetch_stamp(target_dir)
    test.isnotnil(stamp)
    test.isequal(file_url, stamp.url)
    test.istrue(os.isfile(path.join(target_dir, "premake5.lua")))
    test.istrue(os.isfile(path.join(target_dir, "src", "mock_lib.cpp")))
end

function suite.extractsAndFlattensTarGzArchive()
    if not os.isfile(FIXTURE_TARGZ) then
        return -- Skip if tar tool wasn't available to create fixture
    end

    local file_url = "file:///" .. path.translate(FIXTURE_TARGZ, "/")
    fetch("url_targz_test", {
        url = file_url
    })

    local wks = p.global.getWorkspace("UrlWorkspace")
    test.isnotnil(test.getproject(wks, "MockTarProject"))

    local target_dir = path.join(m.get_cache_dir(), "url_targz_test")
    local stamp = m.read_fetch_stamp(target_dir)
    test.isnotnil(stamp)
    test.isequal(file_url, stamp.url)
    test.istrue(os.isfile(path.join(target_dir, "premake5.lua")))
end

function suite.verifiesSha256Checksum()
    local file_url = "file:///" .. path.translate(FIXTURE_ZIP, "/")
    local real_hash = m.compute_file_hash(FIXTURE_ZIP, "sha256")
    test.isnotnil(real_hash)

    fetch("url_checksum_test", {
        url = file_url,
        sha256 = real_hash
    })

    local wks = p.global.getWorkspace("UrlWorkspace")
    test.isnotnil(test.getproject(wks, "MockUrlProject"))

    local target_dir = path.join(m.get_cache_dir(), "url_checksum_test")
    local stamp = m.read_fetch_stamp(target_dir)
    test.isnotnil(stamp)
    test.isequal(real_hash, stamp.sha256)
end

function suite.verifiesSha1AndMd5Checksums()
    local file_url = "file:///" .. path.translate(FIXTURE_ZIP, "/")
    local real_sha1 = m.compute_file_hash(FIXTURE_ZIP, "sha1")
    local real_md5 = m.compute_file_hash(FIXTURE_ZIP, "md5")

    fetch("url_sha1_md5_test", {
        url = file_url,
        sha1 = real_sha1,
        md5 = real_md5
    })

    local wks = p.global.getWorkspace("UrlWorkspace")
    test.isnotnil(test.getproject(wks, "MockUrlProject"))

    local target_dir = path.join(m.get_cache_dir(), "url_sha1_md5_test")
    local stamp = m.read_fetch_stamp(target_dir)
    test.isnotnil(stamp)
    test.isequal(real_sha1, stamp.sha1)
    test.isequal(real_md5, stamp.md5)
end

function suite.failsOnChecksumMismatch()
    local file_url = "file:///" .. path.translate(FIXTURE_ZIP, "/")
    local ok, err = pcall(function()
        fetch("url_bad_hash", {
            url = file_url,
            sha256 = "0000000000000000000000000000000000000000000000000000000000000000"
        })
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("Integrity validation failed", 1, true))
end

function suite.reusesCacheStampWithoutRedownload()
    local file_url = "file:///" .. path.translate(FIXTURE_ZIP, "/")
    local real_hash = m.compute_file_hash(FIXTURE_ZIP, "sha256")

    -- First run: downloads and extracts
    fetch("url_cache_reuse_test", {
        url = file_url,
        sha256 = real_hash
    })

    local wks = p.global.getWorkspace("UrlWorkspace")
    test.isnotnil(test.getproject(wks, "MockUrlProject"))

    -- Intercept download_file to ensure it is NOT called on subsequent runs
    local download_called = false
    m.download_file = function(...)
        download_called = true
        error("download_file should not be called when cache stamp is valid!")
    end

    -- Reset fetch session state (clearing in-memory cache, keeping disk files)
    m.reset()
    p.api.reset()
    workspace "UrlWorkspace2"
        configurations { "Debug", "Release" }

    -- Second run: should reuse disk cache stamp
    fetch("url_cache_reuse_test", {
        url = file_url,
        sha256 = real_hash
    })

    test.isfalse(download_called)
    local wks2 = p.global.getWorkspace("UrlWorkspace2")
    test.isnotnil(test.getproject(wks2, "MockUrlProject"))
end

function suite.invalidatesCacheWhenUrlChanges()
    local file_url_1 = "file:///" .. path.translate(FIXTURE_ZIP, "/")

    -- Create a second fixture zip with different content
    local inner_dir_2 = path.join(SCRATCH_DIR, "mock_lib_v2-2.0.0")
    os.mkdir(inner_dir_2)
    write_file(path.join(inner_dir_2, "premake5.lua"), 'project "MockUrlProjectV2"\n  kind "StaticLib"\n  language "C++"\n')

    local fixture_zip_2 = path.join(SCRATCH_DIR, "mock_lib_v2.zip")
    if os.ishost("windows") then
        local ps_cmd = string.format(
            'powershell -NoProfile -ExecutionPolicy Bypass -Command "Compress-Archive -Path \'%s\' -DestinationPath \'%s\' -Force"',
            path.translate(inner_dir_2, "\\"), path.translate(fixture_zip_2, "\\")
        )
        os.execute(ps_cmd .. " > NUL 2>&1")
    else
        os.execute(string.format('cd "%s" && zip -r "%s" mock_lib_v2-2.0.0 > /dev/null 2>&1', SCRATCH_DIR, fixture_zip_2))
    end
    m.force_rmdir(inner_dir_2)

    local file_url_2 = "file:///" .. path.translate(fixture_zip_2, "/")

    -- Initial fetch with URL 1
    fetch("url_invalidate_test", {
        url = file_url_1
    })

    local wks = p.global.getWorkspace("UrlWorkspace")
    test.isnotnil(test.getproject(wks, "MockUrlProject"))

    -- Reset session state
    m.reset()
    p.api.reset()
    workspace "UrlWorkspace2"
        configurations { "Debug", "Release" }

    -- Second fetch with same name but URL 2
    fetch("url_invalidate_test", {
        url = file_url_2
    })

    local wks2 = p.global.getWorkspace("UrlWorkspace2")
    test.isnotnil(test.getproject(wks2, "MockUrlProjectV2"))
    test.isnil(test.getproject(wks2, "MockUrlProject"))
end

function suite.invalidatesCacheWhenChecksumChanges()
    local file_url = "file:///" .. path.translate(FIXTURE_ZIP, "/")
    local real_hash = m.compute_file_hash(FIXTURE_ZIP, "sha256")

    -- Initial fetch with no checksum
    fetch("url_checksum_change_test", {
        url = file_url
    })

    local wks = p.global.getWorkspace("UrlWorkspace")
    test.isnotnil(test.getproject(wks, "MockUrlProject"))

    -- Reset session state
    m.reset()
    p.api.reset()
    workspace "UrlWorkspace2"
        configurations { "Debug", "Release" }

    -- Second fetch with mismatching checksum causes re-fetch and fails integrity validation
    local ok, err = pcall(function()
        fetch("url_checksum_change_test", {
            url = file_url,
            sha256 = "1111111111111111111111111111111111111111111111111111111111111111"
        })
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("Integrity validation failed", 1, true))
end

function suite.directScriptDownloadAndCaching()
    local file_url = "file:///" .. path.translate(DIRECT_SCRIPT, "/")

    fetch("url_direct_script_test", {
        url = file_url,
        script = "direct_script.lua"
    })

    local wks = p.global.getWorkspace("UrlWorkspace")
    test.isnotnil(test.getproject(wks, "DirectScriptProject"))

    local target_dir = path.join(m.get_cache_dir(), "url_direct_script_test")
    local stamp = m.read_fetch_stamp(target_dir)
    test.isnotnil(stamp)
    test.isequal(file_url, stamp.url)
    test.istrue(os.isfile(path.join(target_dir, "direct_script.lua")))
end
