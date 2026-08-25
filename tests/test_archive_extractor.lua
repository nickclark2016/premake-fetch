--
-- tests/test_archive_extractor.lua
-- Unit tests for archive format detection, zip extraction, and tar extraction fallbacks.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_archive_extractor")

local p = premake
local m = premake.modules.fetch

local _orig_zip = nil
local _orig_execute = nil
local _orig_isfile = nil
local _orig_isdir = nil
local _orig_mkdir = nil
local _orig_matchdirs = nil
local _orig_matchfiles = nil
local _orig_rename = nil
local _orig_remove = nil
local _orig_ishost = nil
local _orig_has_cli_tool = nil
local _orig_force_rmdir = nil
local _orig_download_file = nil
local _orig_verify_file_checksum = nil

function suite.setup()
    m.reset()
    _orig_zip = p.zip
    _orig_execute = os.execute
    _orig_isfile = os.isfile
    _orig_isdir = os.isdir
    _orig_mkdir = os.mkdir
    _orig_matchdirs = os.matchdirs
    _orig_matchfiles = os.matchfiles
    _orig_rename = os.rename
    _orig_remove = os.remove
    _orig_ishost = os.ishost
    _orig_has_cli_tool = m.has_cli_tool
    _orig_force_rmdir = m.force_rmdir
    _orig_download_file = m.download_file
    _orig_verify_file_checksum = m.verify_file_checksum
end

function suite.teardown()
    p.zip = _orig_zip
    os.execute = _orig_execute
    os.isfile = _orig_isfile
    os.isdir = _orig_isdir
    os.mkdir = _orig_mkdir
    os.matchdirs = _orig_matchdirs
    os.matchfiles = _orig_matchfiles
    os.rename = _orig_rename
    os.remove = _orig_remove
    os.ishost = _orig_ishost
    m.has_cli_tool = _orig_has_cli_tool
    m.force_rmdir = _orig_force_rmdir
    m.download_file = _orig_download_file
    m.verify_file_checksum = _orig_verify_file_checksum
    m.reset()
end

--
-- 1. Format Detection Tests
--
function suite.isArchiveFormatSupportedExtensions()
    test.istrue(m.is_archive("library.zip"))
    test.istrue(m.is_archive("LIBRARY.ZIP"))
    test.istrue(m.is_archive("pkg.tar.gz"))
    test.istrue(m.is_archive("pkg.tgz"))
    test.istrue(m.is_archive("pkg.tar.bz2"))
    test.istrue(m.is_archive("pkg.tbz2"))
    test.istrue(m.is_archive("pkg.tar.xz"))
    test.istrue(m.is_archive("pkg.txz"))
    test.istrue(m.is_archive("pkg.tar"))
    test.istrue(m.is_archive("path/to/some/archive-1.2.3.tar.gz"))
end

function suite.isArchiveFormatUnsupportedExtensions()
    test.isfalse(m.is_archive("script.lua"))
    test.isfalse(m.is_archive("readme.txt"))
    test.isfalse(m.is_archive("repo.git"))
    test.isfalse(m.is_archive("archive.rar"))
    test.isfalse(m.is_archive("archive.7z"))
    test.isfalse(m.is_archive(nil))
    test.isfalse(m.is_archive(""))
    test.isfalse(m.is_archive(12345))
end

--
-- 2. ZIP Archive Extraction Tests
--
function suite.extractZipUsesBuiltinPremakeZipWhenAvailable()
    local called_archive, called_dest
    p.zip = {
        extract = function(archive, dest)
            called_archive = archive
            called_dest = dest
            return true
        end
    }
    os.isdir = function() return true end

    local ok, err = m.extract_archive("cache/glfw.zip", "cache/glfw")
    test.istrue(ok)
    test.isnil(err)
    test.isequal("cache/glfw.zip", called_archive)
    test.isequal("cache/glfw", called_dest)
end

function suite.extractZipFallsBackToTarWhenBuiltinFails()
    p.zip = {
        extract = function()
            error("Built-in zip extraction failed")
        end
    }
    os.isdir = function() return true end
    m.has_cli_tool = function(tool) return tool == "tar" end

    local executed_cmds = {}
    os.execute = function(cmd)
        table.insert(executed_cmds, cmd)
        return 0
    end

    local ok, err = m.extract_archive("cache/archive.zip", "cache/archive")
    test.istrue(ok)
    test.isnil(err)
    test.isequal(1, #executed_cmds)
    test.isnotnil(executed_cmds[1]:find('tar -xf "cache/archive.zip" -C "cache/archive"', 1, true))
end


function suite.extractZipWindowsFallsBackToPowershellWhenNoTar()
    p.zip = nil
    os.isdir = function() return true end
    os.ishost = function(h) return h == "windows" end
    m.has_cli_tool = function(tool) return false end -- No tar

    local executed_cmds = {}
    os.execute = function(cmd)
        table.insert(executed_cmds, cmd)
        return 0
    end

    local ok, err = m.extract_archive("cache/lib.zip", "cache/lib")
    test.istrue(ok)
    test.isnil(err)
    test.isequal(1, #executed_cmds)
    local cmd = executed_cmds[1]
    test.isnotnil(cmd:find("powershell", 1, true))
    test.isnotnil(cmd:find("Expand-Archive", 1, true))
    test.isnotnil(cmd:find("cache\\lib.zip", 1, true))
    test.isnotnil(cmd:find("cache\\lib", 1, true))
end

function suite.extractZipPosixFallsBackToUnzipWhenNoTar()
    p.zip = nil
    os.isdir = function() return true end
    os.ishost = function(h) return h ~= "windows" end
    m.has_cli_tool = function(tool) return tool == "unzip" end

    local executed_cmds = {}
    os.execute = function(cmd)
        table.insert(executed_cmds, cmd)
        return 0
    end

    local ok, err = m.extract_archive("cache/lib.zip", "cache/lib")
    test.istrue(ok)
    test.isnil(err)
    test.isequal(1, #executed_cmds)
    test.isnotnil(executed_cmds[1]:find('unzip -q "cache/lib.zip" -d "cache/lib"', 1, true))
end

function suite.extractZipErrorsWhenNoExtractorAvailable()
    p.zip = nil
    os.isdir = function() return true end
    os.ishost = function(h) return h == "windows" end
    m.has_cli_tool = function(tool) return false end
    os.execute = function() return 1 end -- PowerShell failed

    local ok, err = pcall(function()
        m.extract_archive("cache/lib.zip", "cache/lib")
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("Unable to extract .zip archive", 1, true))
end

--
-- 3. TAR Archive Extraction Tests
--
function suite.extractTarGzUsesTar()
    os.isdir = function() return true end
    m.has_cli_tool = function(tool) return tool == "tar" end

    local executed_cmds = {}
    os.execute = function(cmd)
        table.insert(executed_cmds, cmd)
        return 0
    end

    local ok, err = m.extract_archive("cache/lib.tar.gz", "cache/lib")
    test.istrue(ok)
    test.isnil(err)
    test.isequal(1, #executed_cmds)
    test.isnotnil(executed_cmds[1]:find('tar -xf "cache/lib.tar.gz" -C "cache/lib"', 1, true))
end

function suite.extractTarXzUsesTar()
    os.isdir = function() return true end
    m.has_cli_tool = function(tool) return tool == "tar" end

    local executed_cmds = {}
    os.execute = function(cmd)
        table.insert(executed_cmds, cmd)
        return 0
    end

    local ok, err = m.extract_archive("cache/lib.tar.xz", "cache/lib")
    test.istrue(ok)
    test.isnil(err)
    test.isequal(1, #executed_cmds)
    test.isnotnil(executed_cmds[1]:find('tar -xf "cache/lib.tar.xz" -C "cache/lib"', 1, true))
end

function suite.extractTarErrorsWhenTarNotFound()
    os.isdir = function() return true end
    m.has_cli_tool = function(tool) return false end

    local ok, err = pcall(function()
        m.extract_archive("cache/lib.tar.gz", "cache/lib")
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("'tar' utility is required", 1, true))
end

function suite.extractUnsupportedArchiveReturnsError()
    os.isdir = function() return true end
    local ok, err = m.extract_archive("cache/lib.unknown", "cache/lib")
    test.isfalse(ok)
    test.isnotnil(err:find("Unsupported archive format", 1, true))
end

--
-- 4. Single-Root Flattening Tests
--
function suite.flattenSingleRootPromotesFilesAndRemovesDirectory()
    local target_dir = "cache/glfw"
    local enclosing = "cache/glfw/glfw-3.3.8"

    os.matchdirs = function(pattern)
        if pattern == path.join(target_dir, "*") then
            return { enclosing }
        end
        return {}
    end

    os.matchfiles = function(pattern)
        if pattern == path.join(target_dir, "*") then
            return {} -- 0 files in root
        elseif pattern == path.join(enclosing, "**/*") then
            return {
                "cache/glfw/glfw-3.3.8/premake5.lua",
                "cache/glfw/glfw-3.3.8/src/context.c",
                "cache/glfw/glfw-3.3.8/include/GLFW/glfw3.h"
            }
        end
        return {}
    end

    local renamed = {}
    os.rename = function(src, dst)
        table.insert(renamed, { src = src, dst = dst })
        return true
    end

    local removed_dirs = {}
    m.force_rmdir = function(dir)
        table.insert(removed_dirs, dir)
        return true
    end

    os.isdir = function() return true end
    os.mkdir = function() return true end

    m.flatten_single_root_directory(target_dir)

    test.isequal(3, #renamed)
    test.isequal("cache/glfw/glfw-3.3.8/premake5.lua", renamed[1].src)
    test.isequal("cache/glfw/premake5.lua", renamed[1].dst)
    test.isequal("cache/glfw/glfw-3.3.8/src/context.c", renamed[2].src)
    test.isequal("cache/glfw/src/context.c", renamed[2].dst)
    test.isequal("cache/glfw/glfw-3.3.8/include/GLFW/glfw3.h", renamed[3].src)
    test.isequal("cache/glfw/include/GLFW/glfw3.h", renamed[3].dst)

    test.isequal(1, #removed_dirs)
    test.isequal(enclosing, removed_dirs[1])
end

function suite.flattenSingleRootDoesNotFlattenWhenMultipleDirectories()
    local target_dir = "cache/multi"
    os.matchdirs = function(pattern)
        if pattern == path.join(target_dir, "*") then
            return { "cache/multi/dir1", "cache/multi/dir2" }
        end
        return {}
    end
    os.matchfiles = function(pattern)
        return {}
    end

    local rename_called = false
    os.rename = function() rename_called = true; return true end

    m.flatten_single_root_directory(target_dir)
    test.isfalse(rename_called)
end

function suite.flattenSingleRootDoesNotFlattenWhenSiblingFilesPresent()
    local target_dir = "cache/siblings"
    os.matchdirs = function(pattern)
        if pattern == path.join(target_dir, "*") then
            return { "cache/siblings/dir1" }
        end
        return {}
    end
    os.matchfiles = function(pattern)
        if pattern == path.join(target_dir, "*") then
            return { "cache/siblings/LICENSE.txt" }
        end
        return {}
    end

    local rename_called = false
    os.rename = function() rename_called = true; return true end

    m.flatten_single_root_directory(target_dir)
    test.isfalse(rename_called)
end

function suite.flattenSingleRootHonorsStripComponentsZeroOptOut()
    local target_dir = "cache/glfw"
    os.matchdirs = function(pattern)
        return { "cache/glfw/glfw-3.3.8" }
    end
    os.matchfiles = function(pattern)
        return {}
    end

    local rename_called = false
    os.rename = function() rename_called = true; return true end

    m.flatten_single_root_directory(target_dir, { strip_components = 0 })
    test.isfalse(rename_called)
end

--
-- 5. End-to-End fetch_url_source Integration Tests
--
function suite.fetchUrlSourceExtractsFlattensAndCleansArchive()
    local target_dir = "cache/pkg_test"
    local archive_download = path.join(target_dir, "pkg.zip")

    m.download_file = function(url, dest, opts)
        test.isequal("https://example.com/pkg.zip", url)
        test.isequal(archive_download, dest)
        return true, nil
    end

    m.verify_file_checksum = function() return true, nil end

    local extracted_archive = nil
    p.zip = {
        extract = function(arch, dest)
            extracted_archive = arch
            return true
        end
    }

    local removed_files = {}
    os.remove = function(f)
        table.insert(removed_files, f)
        return true
    end

    os.matchdirs = function(pattern)
        if pattern == path.join(target_dir, "*") then
            return { path.join(target_dir, "pkg-1.0") }
        end
        return {}
    end

    os.matchfiles = function(pattern)
        if pattern == path.join(target_dir, "*") then
            return {}
        elseif pattern == path.join(target_dir, "pkg-1.0", "**/*") then
            return { path.join(target_dir, "pkg-1.0", "premake5.lua") }
        end
        return {}
    end

    os.rename = function(src, dst) return true end
    m.force_rmdir = function() return true end
    os.isdir = function() return true end
    os.isfile = function(f)
        return f == path.join(target_dir, "premake5.lua")
    end

    local ok, script_res = m.fetch_url_source("pkg", { url = "https://example.com/pkg.zip" }, {}, target_dir)

    test.istrue(ok)
    test.isequal(archive_download, extracted_archive)
    -- Verify downloaded archive was cleaned up
    test.isequal(1, #removed_files)
    test.isequal(archive_download, removed_files[1])
    -- Verify script resolution
    test.isequal(path.join(target_dir, "premake5.lua"), script_res)
end

function suite.fetchUrlSourceReturnsTargetDirWhenNoScriptInArchive()
    local target_dir = "cache/header_only"

    m.download_file = function() return true, nil end
    m.verify_file_checksum = function() return true, nil end
    p.zip = { extract = function() return true end }
    os.remove = function() return true end
    os.matchdirs = function() return {} end
    os.matchfiles = function() return {} end
    os.isdir = function() return true end
    os.isfile = function() return false end -- No premake5.lua

    local ok, res = m.fetch_url_source("headers", { url = "https://example.com/headers.zip" }, {}, target_dir)
    test.istrue(ok)
    test.isequal(target_dir, res)
end
