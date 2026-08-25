--
-- tests/test_url_downloader.lua
-- Unit tests for URL file downloading, headers, and tool fallbacks (http, curl, wget).
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_url_downloader")

local p = premake
local m = premake.modules.fetch

local _orig_http = nil
local _orig_execute = nil
local _orig_isfile = nil
local _orig_isdir = nil
local _orig_mkdir = nil
local _orig_ishost = nil
local _orig_has_cli_tool = nil

function suite.setup()
    m.reset()
    _orig_http = p.http
    _orig_execute = os.execute
    _orig_isfile = os.isfile
    _orig_isdir = os.isdir
    _orig_mkdir = os.mkdir
    _orig_ishost = os.ishost
    _orig_has_cli_tool = m.has_cli_tool
end

function suite.teardown()
    p.http = _orig_http
    os.execute = _orig_execute
    os.isfile = _orig_isfile
    os.isdir = _orig_isdir
    os.mkdir = _orig_mkdir
    os.ishost = _orig_ishost
    m.has_cli_tool = _orig_has_cli_tool
    m.reset()
end

--
-- Tool probing tests
--
function suite.hasCliToolProbesAndCaches()
    local call_count = 0
    os.execute = function(cmd)
        call_count = call_count + 1
        if cmd:find("where mock_tool") or cmd:find("which mock_tool") then
            return 0
        end
        return 1
    end

    test.istrue(m.has_cli_tool("mock_tool"))
    test.isequal(1, call_count)
    -- Second call should use cache
    test.istrue(m.has_cli_tool("mock_tool"))
    test.isequal(1, call_count)

    -- Missing tool should also cache false
    test.isfalse(m.has_cli_tool("nonexistent_tool"))
    test.isequal(2, call_count)
    test.isfalse(m.has_cli_tool("nonexistent_tool"))
    test.isequal(2, call_count)
end

function suite.hasCliToolResetClearsCache()
    os.execute = function(cmd)
        return 0
    end
    test.istrue(m.has_cli_tool("cached_tool"))
    test.istrue(m._tool_cache["cached_tool"])

    m.reset()
    test.isnil(m._tool_cache["cached_tool"])
end

function suite.hasCliToolHandlesInvalidInput()
    test.isfalse(m.has_cli_tool(nil))
    test.isfalse(m.has_cli_tool(""))
    test.isfalse(m.has_cli_tool("   "))
    test.isfalse(m.has_cli_tool(12345))
end

--
-- Header extraction and merging tests
--
function suite.extractUrlInfoStringSource()
    local url, headers = m.extract_url_info({ url = "https://example.com/file.zip" })
    test.isequal("https://example.com/file.zip", url)
    test.isequal(0, #table.keys(headers))
end

function suite.extractUrlInfoTableSource()
    local source = {
        url = {
            url = "https://example.com/archive.tar.gz",
            headers = { Authorization = "Bearer token123" }
        }
    }
    local url, headers = m.extract_url_info(source)
    test.isequal("https://example.com/archive.tar.gz", url)
    test.isequal("Bearer token123", headers["Authorization"])
end

function suite.extractUrlInfoMergesHeadersWithPrecedence()
    local source = {
        url = {
            url = "https://example.com/pkg.zip",
            headers = {
                ["Authorization"] = "Bearer from_url_table",
                ["X-Custom-1"] = "val1"
            }
        },
        headers = {
            ["Authorization"] = "Bearer from_source_headers",
            ["X-Custom-2"] = "val2"
        }
    }
    local options = {
        headers = {
            ["Authorization"] = "Bearer from_options",
            ["X-Custom-3"] = "val3"
        }
    }

    local url, headers = m.extract_url_info(source, options)
    test.isequal("https://example.com/pkg.zip", url)
    -- options.headers has highest priority
    test.isequal("Bearer from_options", headers["Authorization"])
    test.isequal("val1", headers["X-Custom-1"])
    test.isequal("val2", headers["X-Custom-2"])
    test.isequal("val3", headers["X-Custom-3"])
end

--
-- Tier 1: Built-in Premake http.download tests
--
function suite.downloadFileUsesBuiltinHttpWhenAvailable()
    local called_url, called_dest, called_opts
    p.http = {
        download = function(url, dest, opts)
            called_url = url
            called_dest = dest
            called_opts = opts
            return "OK"
        end
    }
    os.isdir = function() return true end

    local ok, err = m.download_file("https://example.com/lib.zip", "test/lib.zip", {
        headers = { ["User-Agent"] = "premake" },
        progress = true
    })

    test.istrue(ok)
    test.isnil(err)
    test.isequal("https://example.com/lib.zip", called_url)
    test.isequal("test/lib.zip", called_dest)
    test.isequal("premake", called_opts.headers["User-Agent"])
    test.istrue(called_opts.progress)
end

function suite.downloadFileCreatesDestinationParentDirectory()
    local created_dirs = {}
    os.isdir = function(d) return false end
    os.mkdir = function(d) table.insert(created_dirs, d); return true end
    p.http = {
        download = function() return "OK" end
    }

    local ok, err = m.download_file("https://example.com/lib.zip", "cache/deep/folder/lib.zip")
    test.istrue(ok)
    test.isequal("cache/deep/folder", created_dirs[1])
end

--
-- Tier 2: Windows curl fallback tests
--
function suite.downloadFileWindowsFallsBackToCurl()
    p.http = nil
    os.ishost = function(h) return h == "windows" end
    os.isdir = function() return true end
    os.isfile = function() return true end

    m.has_cli_tool = function(tool)
        return tool == "curl"
    end

    local executed_cmds = {}
    os.execute = function(cmd)
        table.insert(executed_cmds, cmd)
        return 0
    end

    local ok, err = m.download_file("https://example.com/archive.zip", "cache/archive.zip", {
        headers = { Authorization = "Bearer secret" }
    })

    test.istrue(ok)
    test.isnil(err)
    test.isequal(1, #executed_cmds)
    local cmd = executed_cmds[1]
    test.isnotnil(cmd:find("curl -fSL", 1, true))
    test.isnotnil(cmd:find('-H "Authorization: Bearer secret"', 1, true))
    test.isnotnil(cmd:find('-o "cache\\archive.zip"', 1, true) or cmd:find('-o "cache/archive.zip"', 1, true))
    test.isnotnil(cmd:find('"https://example.com/archive.zip"', 1, true))
end

function suite.downloadFileWindowsErrorsWhenNoCurl()
    p.http = nil
    os.ishost = function(h) return h == "windows" end
    os.isdir = function() return true end
    m.has_cli_tool = function(tool) return false end

    local ok, err = pcall(function()
        m.download_file("https://example.com/archive.zip", "cache/archive.zip")
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("Built-in http.download is unavailable and 'curl' was not found on Windows PATH", 1, true))
end

--
-- Tier 2: POSIX wget and curl fallback tests
--
function suite.downloadFilePosixPrefersWgetForHttp()
    p.http = nil
    os.ishost = function(h) return h ~= "windows" end
    os.isdir = function() return true end
    os.isfile = function() return true end

    m.has_cli_tool = function(tool)
        return tool == "wget" or tool == "curl"
    end

    local executed_cmds = {}
    os.execute = function(cmd)
        table.insert(executed_cmds, cmd)
        return 0
    end

    local ok, err = m.download_file("https://example.com/pkg.tar.gz", "cache/pkg.tar.gz", {
        headers = { Authorization = "Bearer posix_token" }
    })

    test.istrue(ok)
    test.isnil(err)
    test.isequal(1, #executed_cmds)
    local cmd = executed_cmds[1]
    test.isnotnil(cmd:find("wget -q", 1, true))
    test.isnotnil(cmd:find('--header="Authorization: Bearer posix_token"', 1, true))
    test.isnotnil(cmd:find('-O "cache/pkg.tar.gz"', 1, true))
    test.isnotnil(cmd:find('"https://example.com/pkg.tar.gz"', 1, true))
end

function suite.downloadFilePosixFallsBackToCurlWhenNoWget()
    p.http = nil
    os.ishost = function(h) return h ~= "windows" end
    os.isdir = function() return true end
    os.isfile = function() return true end

    m.has_cli_tool = function(tool)
        return tool == "curl" -- wget is missing
    end

    local executed_cmds = {}
    os.execute = function(cmd)
        table.insert(executed_cmds, cmd)
        return 0
    end

    local ok, err = m.download_file("https://example.com/pkg.tar.gz", "cache/pkg.tar.gz", {
        headers = { ["Custom-Header"] = "value" }
    })

    test.istrue(ok)
    test.isnil(err)
    test.isequal(1, #executed_cmds)
    local cmd = executed_cmds[1]
    test.isnotnil(cmd:find("curl -fSL", 1, true))
    test.isnotnil(cmd:find('-H "Custom-Header: value"', 1, true))
    test.isnotnil(cmd:find('-o "cache/pkg.tar.gz"', 1, true))
end

function suite.downloadFilePosixErrorsWhenNeitherWgetNorCurl()
    p.http = nil
    os.ishost = function(h) return h ~= "windows" end
    os.isdir = function() return true end
    m.has_cli_tool = function(tool) return false end

    local ok, err = pcall(function()
        m.download_file("https://example.com/pkg.tar.gz", "cache/pkg.tar.gz")
    end)

    test.isfalse(ok)
    test.isnotnil(err:find("Neither 'wget' nor 'curl' was found on POSIX PATH", 1, true))
end

--
-- URL Provider registration tests (match, normalize, equal, fetch)
--
function suite.providerMatchesUrlSource()
    test.istrue(m.determine_source_type({ url = "https://example.com/repo.zip" }) == "url")
    test.istrue(m.determine_source_type({ url = { url = "https://example.com/repo.zip" } }) == "url")
    test.isfalse(m.determine_source_type({ git = "https://example.com/repo.git" }) == "url")
    test.isfalse(m.determine_source_type({ path = "./fixtures/lib" }) == "url")
end

function suite.providerNormalizeSource()
    local norm = m.normalize_source({
        url = "https://EXAMPLE.COM/Path/archive.zip",
        headers = { ["Auth"] = "secret" }
    }, { script = "custom.lua" })

    test.isequal("url", norm.type)
    test.isequal("https://example.com/path/archive.zip", norm.url)
    test.isequal("custom.lua", norm.script)
    test.isequal("secret", norm.headers["Auth"])
end

function suite.providerSourcesEqual()
    local s1 = m.normalize_source({ url = "https://example.com/a.zip", headers = { a = "1" } })
    local s2 = m.normalize_source({ url = "https://example.com/a.zip", headers = { a = "1" } })
    local s3 = m.normalize_source({ url = "https://example.com/a.zip", headers = { a = "2" } })
    local s4 = m.normalize_source({ url = "https://example.com/b.zip", headers = { a = "1" } })

    test.istrue(m.sources_equal(s1, s2))
    test.isfalse(m.sources_equal(s1, s3))
    test.isfalse(m.sources_equal(s1, s4))
end

function suite.fetchUrlSourceFailsOnEmptyUrl()
    local ok, err = m.fetch_url_source("empty_test", { url = "" }, {}, "build/empty_test")
    test.isfalse(ok)
    test.isnotnil(err:find("must specify a valid URL string", 1, true))
end

function suite.fetchUrlSourceDownloadsDirectScript()
    p.http = {
        download = function(url, dest, opts)
            return "OK"
        end
    }
    os.isdir = function() return true end
    os.isfile = function(f)
        return f:find("premake5.lua", 1, true) ~= nil
    end

    local ok, res = m.fetch_url_source("script_dep", { url = "https://example.com/scripts/premake5.lua" }, {}, "build/script_dep")
    test.istrue(ok)
    test.isnotnil(res:find("premake5.lua", 1, true))
end
