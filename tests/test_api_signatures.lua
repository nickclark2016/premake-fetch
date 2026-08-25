--
-- tests/test_api_signatures.lua
-- Unit tests for Premake fetch() DSL API signatures and parameter validation.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_api_signatures")

local p = premake

function suite.setup()
    p.modules.fetch.reset()
    io._includedFiles = {}
    workspace "MyWorkspace"
        configurations { "Debug", "Release" }
        location "build"
end

function suite.singleTablePathSource()
    fetch({ name = "mock_lib", path = "./fixtures/mock_lib" })
    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "mock_lib"))
end

function suite.singleTableLocalAliasAndOptions()
    fetch({ name = "custom_lib", ["local"] = "./fixtures/custom_lib", script = "custom_build.lua" })
    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "CustomLib"))
end

function suite.multiArgTwoParams()
    fetch("mock_lib_multi", { path = "./fixtures/mock_lib" })
    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "mock_lib"))
end

function suite.multiArgWithOptions()
    fetch("custom_lib_multi", { path = "./fixtures/custom_lib" }, { script = "custom_build.lua" })
    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "CustomLib"))
end

function suite.failsSingleTableMissingName()
    local ok, err = pcall(function()
        fetch({ path = "./fixtures/mock_lib" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "requires a valid 'name' string field", 1, true))
end

function suite.failsSingleTableEmptyName()
    local ok, err = pcall(function()
        fetch({ name = "", path = "./fixtures/mock_lib" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "requires a valid 'name' string field", 1, true))
end

function suite.failsSingleTableWhitespaceName()
    local ok, err = pcall(function()
        fetch({ name = "   ", path = "./fixtures/mock_lib" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "requires a valid 'name' string field", 1, true))
end

function suite.failsSingleTableNonStringName()
    local ok, err = pcall(function()
        fetch({ name = 123, path = "./fixtures/mock_lib" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "requires a valid 'name' string field", 1, true))
end

function suite.failsMultiArgEmptyName()
    local ok, err = pcall(function()
        fetch("", { path = "./fixtures/mock_lib" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "fetch() name cannot be empty", 1, true))
end

function suite.failsMultiArgWhitespaceName()
    local ok, err = pcall(function()
        fetch("   ", { path = "./fixtures/mock_lib" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "fetch() name cannot be empty", 1, true))
end

function suite.failsMultiArgMissingOrNonTableSource()
    local ok, err = pcall(function()
        fetch("test_pkg", nil)
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "requires a source table as second argument", 1, true))

    local ok2, err2 = pcall(function()
        fetch("test_pkg", "invalid_source")
    end)
    test.isfalse(ok2)
    test.isnotnil(string.find(err2, "requires a source table as second argument", 1, true))
end

function suite.failsMultiArgNonTableOptions()
    local ok, err = pcall(function()
        fetch("test_pkg", { path = "./fixtures/mock_lib" }, "invalid_options")
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "options must be a table if provided", 1, true))
end

function suite.failsInvalidFirstArgument()
    local ok, err = pcall(function()
        fetch(12345)
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "first argument must be a string (dependency name) or a configuration table", 1, true))
end

function suite.failsSingleTableOutsideWorkspace()
    p.api.reset()
    local ok, err = pcall(function()
        fetch({ name = "test_no_workspace", path = "./fixtures/mock_lib" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "fetch() can only be called from a workspace context", 1, true))
end
