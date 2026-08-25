--
-- tests/test_path_provider.lua
-- Unit tests for the local Path / directory source provider.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_path_provider")

local p = premake

function suite.setup()
    p.modules.fetch.reset()
    io._includedFiles = {}
    workspace "MyWorkspace"
        configurations { "Debug", "Release" }
        location "build"
end

function suite.fetchesDirectoryWithPremake5()
    fetch("mock_lib", { path = "./fixtures/mock_lib" })
    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "mock_lib"))
end

function suite.fetchesWithLocalAlias()
    fetch("mock_lib_local", { ["local"] = "./fixtures/mock_lib" })
    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "mock_lib"))
end

function suite.fetchesWithCustomScript()
    fetch("custom_lib", { path = "./fixtures/custom_lib" }, { script = "custom_build.lua" })
    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "CustomLib"))
end

function suite.fetchesDirectFile()
    fetch("direct_file", { path = "./fixtures/direct_file_lib/standalone.lua" })
    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "DirectFileLib"))
end

function suite.directFileIgnoresScriptOption()
    fetch("direct_file_with_opt", { path = "./fixtures/direct_file_lib/standalone.lua" }, { script = "ignored.lua" })
    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "DirectFileLib"))
end

function suite.fetchesAbsolutePath()
    local abs_mock_path = path.getabsolute(path.join(_TESTS_DIR, "fixtures/mock_lib"))
    fetch("abs_mock_lib", { path = abs_mock_path })
    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "mock_lib"))
end

function suite.failsOutsideWorkspace()
    p.api.reset()
    local ok, err = pcall(function()
        fetch("test_no_workspace", { path = "./fixtures/mock_lib" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "fetch() can only be called from a workspace context", 1, true))
end

function suite.failsOnNonExistentPath()
    local ok, err = pcall(function()
        fetch("missing_dir", { path = "./fixtures/nonexistent_directory" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "Local path does not exist", 1, true))
end

function suite.failsOnMissingPremakeScript()
    local ok, err = pcall(function()
        fetch("empty_dir", { path = "./fixtures/empty_dir" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "Premake script not found at", 1, true))
end

function suite.failsOnMissingCustomScript()
    local ok, err = pcall(function()
        fetch("custom_missing", { path = "./fixtures/mock_lib" }, { script = "nonexistent.lua" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "Premake script not found at", 1, true))
end

function suite.failsOnEmptyPath()
    local ok, err = pcall(function()
        fetch("empty_path", { path = "" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "must specify a valid path string", 1, true))
end

function suite.failsOnWhitespacePath()
    local ok, err = pcall(function()
        fetch("ws_path", { path = "   " })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "must specify a valid path string", 1, true))
end

function suite.failsOnNonStringPath()
    local ok, err = pcall(function()
        fetch("num_path", { path = 12345 })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "must specify a valid path string", 1, true))
end
