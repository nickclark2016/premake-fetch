--
-- tests/test_sandbox.lua
-- Unit tests for sandboxed Lua execution, scope isolation, and export table handling.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_sandbox")

local p = premake

function suite.setup()
    p.modules.fetch.reset()
    io._includedFiles = {}
    workspace "MyWorkspace"
        configurations { "Debug", "Release" }
        location "build"
end

function suite.trapsImplicitGlobalWrites()
    test.isnil(_G.leak_implicit)
    fetch({ name = "sandbox_leak", path = "./fixtures/sandbox_leak_lib" })
    test.isnil(_G.leak_implicit)
end

function suite.trapsExplicit_GWrites()
    test.isnil(_G.leak_explicit)
    fetch({ name = "sandbox_leak_explicit", path = "./fixtures/sandbox_leak_lib" })
    test.isnil(_G.leak_explicit)
end

function suite.propagatesOptionRegistration()
    fetch({ name = "sandbox_leak_opt", path = "./fixtures/sandbox_leak_lib" })
    test.isnotnil(p.option.list["sandbox-opt"])
    test.isequal("sandbox-opt", p.option.list["sandbox-opt"].trigger)
end

function suite.sandboxesNestedIncludeAndPreservesScope()
    test.isnil(_G.top_level_var)
    test.isnil(_G.nested_var)

    fetch({ name = "sandbox_nested", path = "./fixtures/sandbox_nested_lib" })

    test.isnil(_G.top_level_var)
    test.isnil(_G.nested_var)

    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "SandboxTopProject"))
    test.isnotnil(test.getproject(wks, "SandboxNestedProject"))
end

function suite.returnsPopulatedExportsTable()
    local exports = fetch({ name = "sandbox_exports", path = "./fixtures/sandbox_exports_lib" })
    test.isnotnil(exports)
    test.isequal("1.2.3", exports.version)
    test.isequal("include", exports.include_dir)
end

function suite.returnsScriptReturnValueWhenExportsEmpty()
    local res = fetch({ name = "sandbox_return", path = "./fixtures/sandbox_return_lib" })
    test.isnotnil(res)
    test.isequal("table", type(res), "Expected table but got " .. tostring(type(res)) .. ": " .. tostring(res))
    test.istrue(res.configured)
    test.isequal("Nick", res.author)
end

function suite.mergesExportsAndReturnTable()
    local res = fetch({ name = "sandbox_merged", path = "./fixtures/sandbox_merged_exports_lib" })
    test.isnotnil(res)
    test.isequal("intact", res.keep)
    test.isequal("override", res.foo)
    test.isequal("2.0", res.version)

    -- Verify access via premake.modules.fetch.get and fetch.get
    local reg_res = p.modules.fetch.get("sandbox_merged")
    test.isnotnil(reg_res)
    test.isequal("intact", reg_res.keep)
    test.isequal("override", reg_res.foo)
    test.isequal("2.0", reg_res.version)

    local fetch_res = fetch.get("sandbox_merged")
    test.isnotnil(fetch_res)
    test.isequal("intact", fetch_res.keep)
    test.isequal("override", fetch_res.foo)
    test.isequal("2.0", fetch_res.version)
end

function suite.supportsCrossDependencyRegistryAccess()
    fetch({ name = "sandbox_merged", path = "./fixtures/sandbox_merged_exports_lib" })
    local consumer_res = fetch({ name = "sandbox_consumer", path = "./fixtures/sandbox_consumer_lib" })
    test.isnotnil(consumer_res)
    test.isequal("2.0", consumer_res.consumer_got_version)
    test.isequal("override", consumer_res.consumer_got_foo)
end

function suite.supportsReassignedExportsTable()
    local res = fetch({ name = "sandbox_reassign", path = "./fixtures/sandbox_reassign_exports_lib" })
    test.isnotnil(res)
    test.istrue(res.reassigned)
    test.isequal("Nick", res.author)
    test.isequal("Nick", fetch.get("sandbox_reassign").author)
end

function suite.passesOptionsIntoSandboxAsFetchOptions()
    local host_options = { flag = true, value = 42 }
    local res = fetch("sandbox_opts", { path = "./fixtures/sandbox_options_lib" }, host_options)
    test.isnotnil(res)
    test.istrue(res.received_flag)
    test.isequal(42, res.received_val)

    -- Host options must remain unaffected by sandbox mutations
    test.istrue(host_options.flag)
    test.isequal(42, host_options.value)
    test.isnil(host_options.new_field)
end

function suite.duplicateFetchSameSourceWarnsAndReturnsCached()
    local res1 = fetch({ name = "sandbox_dup_same", path = "./fixtures/sandbox_exports_lib" })
    test.isnotnil(res1)
    test.isequal("1.2.3", res1.version)

    local res2 = fetch({ name = "sandbox_dup_same", path = "./fixtures/sandbox_exports_lib" })
    test.isnotnil(res2)
    test.isequal(res1, res2)
    test.isequal("1.2.3", res2.version)
end

function suite.duplicateFetchDifferentSourceFails()
    fetch({ name = "sandbox_dup_diff", path = "./fixtures/mock_lib" })

    local ok, err = pcall(function()
        fetch({ name = "sandbox_dup_diff", path = "./fixtures/custom_lib", version_policy = "error" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "conflict for dependency 'sandbox_dup_diff'", 1, true))
end

function suite.fetchGetReturnsNilForUnknownDependency()
    test.isnil(fetch.get("non_existent_dep"))
    test.isnil(fetch.get(123))
    test.isnil(fetch.get(nil))
end

function suite.propagatesDependencyExecutionError()
    local ok, err = pcall(function()
        fetch({ name = "sandbox_error", path = "./fixtures/sandbox_error_lib" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "intentional failure inside dependency script", 1, true))
end

function suite.failsOnNestedIncludeNotFound()
    local ok, err = pcall(function()
        fetch({ name = "sandbox_bad_include", path = "./fixtures/sandbox_bad_include_lib" })
    end)
    test.isfalse(ok)
    test.isnotnil(string.find(err, "Error including 'non_existent_folder_or_file' in sandbox", 1, true))
end

function suite.supportsNestedFetchCalls()
    local res = fetch({ name = "sandbox_chained_outer", path = "./fixtures/sandbox_chained_outer" })
    test.isnotnil(res)
    test.isequal("1.2.3", res.inner_version)

    local wks = p.global.getWorkspace("MyWorkspace")
    test.isnotnil(test.getproject(wks, "SandboxChainedOuter"))
    test.isnotnil(test.getproject(wks, "SandboxExportsLib"))
end
