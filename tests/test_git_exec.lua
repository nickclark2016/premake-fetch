--
-- tests/test_git_exec.lua
-- Unit tests for git CLI process execution and argument escaping.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_git_exec")

local p = premake
local m = premake.modules.fetch

function suite.setup()
    m.reset()
end

function suite.quotesEmptyString()
    local quoted = m.git_quote_arg("")
    test.isequal('""', quoted)
end

function suite.quotesSimpleStringUnchanged()
    local quoted = m.git_quote_arg("clone")
    test.isequal("clone", quoted)
    test.isequal("--depth", m.git_quote_arg("--depth"))
    test.isequal("origin", m.git_quote_arg("origin"))
    test.isequal("main", m.git_quote_arg("main"))
    test.isequal("v1.2.3", m.git_quote_arg("v1.2.3"))
end

function suite.quotesStringWithSpaces()
    local quoted = m.git_quote_arg("hello world")
    if os.ishost("windows") then
        test.isequal('"hello world"', quoted)
    else
        test.isequal("'hello world'", quoted)
    end
end

function suite.quotesStringWithDoubleQuotes()
    local quoted = m.git_quote_arg('feature "branch"')
    if os.ishost("windows") then
        test.isequal('"feature \\"branch\\""', quoted)
    else
        test.isequal("'feature \"branch\"'", quoted)
    end
end

function suite.quotesStringWithMetacharacters()
    local quoted = m.git_quote_arg("branch&name")
    if os.ishost("windows") then
        test.isequal('"branch&name"', quoted)
    else
        test.isequal("'branch&name'", quoted)
    end

    local quoted_pipe = m.git_quote_arg("a|b")
    if os.ishost("windows") then
        test.isequal('"a|b"', quoted_pipe)
    else
        test.isequal("'a|b'", quoted_pipe)
    end

    local quoted_percent = m.git_quote_arg("var%name")
    if os.ishost("windows") then
        test.isequal('"var%name"', quoted_percent)
    else
        test.isequal("'var%name'", quoted_percent)
    end
end

function suite.quotesStringWithTrailingBackslash()
    local quoted = m.git_quote_arg("path with space\\")
    if os.ishost("windows") then
        test.isequal('"path with space\\\\"', quoted)
    else
        test.isequal("'path with space\\'", quoted)
    end
end

function suite.quotesNonString()
    test.isequal("123", m.git_quote_arg(123))
    test.isequal("true", m.git_quote_arg(true))
end

function suite.gitExecRunsValidVersion()
    local ok, out, raw = m.git_exec({"--version"})
    test.istrue(ok)
    test.isnotnil(out:find("git version", 1, true))
    test.isequal(out, raw)
end

function suite.gitExecSupportsCwd()
    local ok, out = m.git_exec({"rev-parse", "--is-inside-work-tree"}, _WORKING_DIR)
    test.istrue(ok)
    test.isequal("true", out)
end

function suite.gitExecHandlesFailingSubcommand()
    local ok, err_msg, raw_out = m.git_exec({"invalid-subcommand-xyz-12345"})
    test.isfalse(ok)
    test.isnotnil(err_msg:find("Git command failed:", 1, true))
    test.isnotnil(err_msg:find("git invalid-subcommand-xyz-12345", 1, true))
    test.isnotnil(err_msg:find("Output:", 1, true))
    test.isnotnil(raw_out:find("is not a git command", 1, true) or raw_out:find("invalid", 1, true))
end

function suite.gitExecHandlesFailedClone()
    local ok, err_msg, raw_out = m.git_exec({"clone", "https://invalid.domain.nonexistent/fake_repo.git", "dummy_dest"})
    test.isfalse(ok)
    test.isnotnil(err_msg:find("Git command failed:", 1, true))
    test.isnotnil(err_msg:find("fake_repo.git", 1, true))
    test.istrue(raw_out ~= "")
end

function suite.gitExecVerboseLogging()
    local logged_messages = {}
    local old_info = p.info
    p.info = function(msg, ...)
        table.insert(logged_messages, string.format(msg, ...))
    end

    local ok, out = m.git_exec({"--version"}, nil, { verbose = true })
    p.info = old_info

    test.istrue(ok)
    test.istrue(#logged_messages >= 1)
    test.isnotnil(logged_messages[1]:find("[git] git --version", 1, true))
end
