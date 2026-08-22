local suite = test.declare("fetch_sandbox")
local p = premake

function suite.setup()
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
