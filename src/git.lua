--
-- src/git.lua
-- Git execution, argument quoting, shallow checkout & synchronization engine.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Safely quote command-line arguments for the host platform shell (cmd.exe or POSIX sh).
--
-- @param arg string: Raw argument string.
-- @return string: Escaped and safely quoted argument.
---
local function git_quote_arg(arg)
    if type(arg) ~= "string" then
        arg = tostring(arg)
    end

    if arg == "" then
        return '""'
    end

    -- If no special characters or spaces, return as-is
    if not arg:find('[%s"\'`$&|<>;()^%%]') then
        return arg
    end

    if os.ishost("windows") then
        -- Escape internal double quotes and wrap in quotes
        local escaped = arg:gsub('(\\*)"', '%1%1\\"')
        escaped = escaped:gsub('(\\+)$', '%1%1')
        return '"' .. escaped .. '"'
    else
        -- POSIX single quote wrapping
        local escaped = arg:gsub("'", "'\\''")
        return "'" .. escaped .. "'"
    end
end

---
-- Execute a Git command, capturing combined stdout/stderr and evaluating exit status.
--
-- @param args table: Array of argument strings passed to Git.
-- @param cwd string|nil: Working directory for Git execution.
-- @param opts table|nil: Execution options (e.g. verbose).
-- @return boolean, string, string: Success status, error/output string, clean output string.
---
local function git_exec(args, cwd, opts)
    opts = opts or {}
    local quoted_args = {}
    for _, a in ipairs(args) do
        table.insert(quoted_args, git_quote_arg(a))
    end

    local cmd_str = "git " .. table.concat(quoted_args, " ")
    if cwd and cwd ~= "" then
        cmd_str = "git -C " .. git_quote_arg(cwd) .. " " .. table.concat(quoted_args, " ")
    end

    local is_verbose = (_OPTIONS and _OPTIONS["verbose"]) or opts.verbose

    if is_verbose then
        if p.info then
            p.info("[git] %s", cmd_str)
        else
            print("[git] " .. cmd_str)
        end
    end

    -- Single-pass execution capturing stdout + stderr with sentinel status check
    local exec_cmd = "(" .. cmd_str .. ") 2>&1 && echo __PREMAKE_GIT_SUCCESS__ || echo __PREMAKE_GIT_FAIL__"

    local pipe = io.popen(exec_cmd)
    local raw_output = ""
    if pipe then
        raw_output = pipe:read("*a") or ""
        pipe:close()
    end

    local success = raw_output:find("__PREMAKE_GIT_SUCCESS__", 1, true) ~= nil

    -- Clean out sentinel and normalize output
    local clean_output = raw_output
    clean_output = clean_output:gsub("\r\n__PREMAKE_GIT_SUCCESS__%s*$", "")
    clean_output = clean_output:gsub("\n__PREMAKE_GIT_SUCCESS__%s*$", "")
    clean_output = clean_output:gsub("__PREMAKE_GIT_SUCCESS__%s*$", "")
    clean_output = clean_output:gsub("\r\n__PREMAKE_GIT_FAIL__%s*$", "")
    clean_output = clean_output:gsub("\n__PREMAKE_GIT_FAIL__%s*$", "")
    clean_output = clean_output:gsub("__PREMAKE_GIT_FAIL__%s*$", "")
    clean_output = clean_output:match("^%s*(.-)%s*$") or ""

    if is_verbose and clean_output ~= "" then
        if p.info then
            p.info("%s", clean_output)
        else
            print(clean_output)
        end
    end

    if not success then
        local err_msg = string.format("Git command failed:\n  Command: %s\n  Output:\n%s", cmd_str, clean_output ~= "" and clean_output or "(no output)")
        return false, err_msg, clean_output
    end

    return true, clean_output, clean_output
end

local _git_available = nil
local _git_version_err = nil

---
-- Check if Git CLI binary is available on the current system.
--
-- @return boolean, string|nil: True if available, or false and version error.
---
local function check_git_available()
    if _git_available == nil then
        local git_ok, git_ver_or_err = git_exec({"--version"})
        _git_available = git_ok
        _git_version_err = git_ver_or_err
    end
    return _git_available, _git_version_err
end

---
-- Determine whether git submodule synchronization is enabled for this source.
--
-- @param options table|nil: Fetch options.
-- @param source table|nil: Dependency source descriptor.
-- @return boolean: True if submodules should be cloned and updated.
---
local function is_submodules_enabled(options, source)
    if options and options.submodules ~= nil then
        return options.submodules ~= false
    end
    if source and source.git and type(source.git) == "table" and source.git.submodules ~= nil then
        return source.git.submodules ~= false
    end
    if source and source.submodules ~= nil then
        return source.submodules ~= false
    end
    return true
end

---
-- Synchronize git submodules recursively within a cloned repository.
--
-- @param target_dir string: Cloned repository root path.
-- @param options table: Fetch options.
-- @param source table: Dependency source descriptor.
-- @return boolean, string|nil: Success status, or false and error message.
---
local function sync_git_submodules(target_dir, options, source)
    -- Check if submodules are disabled by user
    if not is_submodules_enabled(options, source) then
        return true, nil
    end

    -- Check if repository contains .gitmodules
    local gitmodules_file = path.join(target_dir, ".gitmodules")
    if not os.isfile(gitmodules_file) then
        return true, nil
    end

    -- Run shallow recursive submodule update
    local ok, err_msg = git_exec({
        "-c", "protocol.file.allow=always",
        "submodule", "update",
        "--init",
        "--recursive",
        "--depth", "1"
    }, target_dir, options)

    if not ok then
        -- Fallback without --depth if remote server doesn't support shallow submodule fetch
        local fallback_ok, fallback_err = git_exec({
            "-c", "protocol.file.allow=always",
            "submodule", "update",
            "--init",
            "--recursive"
        }, target_dir, options)

        if not fallback_ok then
            return false, "Failed to synchronize git submodules in " .. target_dir .. ":\n" .. fallback_err
        end
    end

    return true, nil
end

---
-- Check if a cloned repository is shallow.
--
-- @param target_dir string: Repository directory.
-- @return boolean: True if repository contains .git/shallow.
---
local function is_shallow_repo(target_dir)
    return os.isfile(path.join(target_dir, ".git", "shallow"))
end

---
-- Checkout a Git tag in an existing repository, fetching if necessary.
--
-- @param target_dir string: Target repository path.
-- @param tag_name string: Tag identifier.
-- @param opts table: Synchronization options.
-- @param name string: Dependency name.
-- @return boolean, string|nil: True if successfully checked out, or false and error message.
---
local function checkout_git_tag(target_dir, tag_name, opts, name)
    if opts and opts.is_offline then
        local ok_tag, tag_sha = git_exec({"rev-parse", "--verify", "refs/tags/" .. tag_name .. "^{commit}"}, target_dir, opts)
        if not ok_tag then
            ok_tag, tag_sha = git_exec({"rev-parse", "--verify", tag_name .. "^{commit}"}, target_dir, opts)
        end
        if ok_tag and tag_sha ~= "" then
            local ok_checkout, checkout_err = git_exec({"checkout", "tags/" .. tag_name}, target_dir, opts)
            if not ok_checkout then
                ok_checkout, checkout_err = git_exec({"checkout", tag_name}, target_dir, opts)
            end
            if ok_checkout then
                return true, nil
            end
        end
        return false, string.format("Offline mode active: dependency '%s' is not cached locally.", name or target_dir)
    end

    -- Check if we are already on this tag (skip check if force update)
    if not (opts and opts.is_force) then
        local ok_cur, cur_sha = git_exec({"rev-parse", "HEAD"}, target_dir, opts)
        local ok_tag, tag_sha = git_exec({"rev-parse", "--verify", "refs/tags/" .. tag_name .. "^{commit}"}, target_dir, opts)
        if not ok_tag then
            ok_tag, tag_sha = git_exec({"rev-parse", "--verify", tag_name .. "^{commit}"}, target_dir, opts)
        end

        cur_sha = ok_cur and cur_sha or ""
        tag_sha = ok_tag and tag_sha or ""

        if ok_cur and ok_tag and cur_sha == tag_sha and cur_sha ~= "" then
            return true, nil -- Already on correct tag
        end
    end

    -- Attempt targeted shallow fetch for the tag
    local ok_fetch, fetch_err = git_exec({"-c", "protocol.file.allow=always", "fetch", "--depth", "1", "origin", "tag", tag_name}, target_dir, opts)
    if not ok_fetch or (opts and opts.is_force) then
        -- Fallback 1: fetch with explicit refspec
        local fetch_args = {"-c", "protocol.file.allow=always", "fetch"}
        if opts and opts.is_force then table.insert(fetch_args, "--force") end
        table.insert(fetch_args, "--depth")
        table.insert(fetch_args, "1")
        table.insert(fetch_args, "origin")
        table.insert(fetch_args, "refs/tags/" .. tag_name .. ":refs/tags/" .. tag_name)
        ok_fetch, fetch_err = git_exec(fetch_args, target_dir, opts)
    end
    if not ok_fetch or (opts and opts.is_force) then
        -- Fallback 2: fetch all tags
        local fetch_args = {"-c", "protocol.file.allow=always", "fetch", "--tags"}
        if opts and opts.is_force then table.insert(fetch_args, "--force") end
        table.insert(fetch_args, "origin")
        ok_fetch, fetch_err = git_exec(fetch_args, target_dir, opts)
    end
    if not ok_fetch and is_shallow_repo(target_dir) then
        -- Fallback 3: unshallow repository
        if p.info then
            p.info("[fetch] Unshallowing repository for tag '%s'...", tag_name)
        end
        git_exec({"-c", "protocol.file.allow=always", "fetch", "--unshallow", "origin"}, target_dir, opts)
    end

    -- Checkout the tag
    local ok_checkout, checkout_err = git_exec({"checkout", "tags/" .. tag_name}, target_dir, opts)
    if not ok_checkout then
        -- Try direct ref checkout
        ok_checkout, checkout_err = git_exec({"checkout", tag_name}, target_dir, opts)
    end

    if not ok_checkout then
        return false, "Failed to checkout tag '" .. tag_name .. "'" .. (name and (" for '" .. name .. "'") or "") .. ":\n" .. checkout_err
    end

    return true, nil
end

---
-- Checkout a specific Git commit SHA in a repository, fetching shallowly if needed.
--
-- @param target_dir string: Repository directory.
-- @param commit_sha string: 40-character commit hash or prefix.
-- @param opts table: Synchronization options.
-- @param name string: Dependency name.
-- @return boolean, string|nil: Success status, or false and error message.
---
local function checkout_git_commit(target_dir, commit_sha, opts, name)
    if opts and opts.is_offline then
        local cat_ok, _ = git_exec({"cat-file", "-e", commit_sha .. "^{commit}"}, target_dir, opts)
        if not cat_ok then
            cat_ok, _ = git_exec({"rev-parse", "--verify", commit_sha .. "^{commit}"}, target_dir, opts)
        end
        if cat_ok then
            local ok_co, co_err = git_exec({"checkout", commit_sha}, target_dir, opts)
            if ok_co then
                return true, nil
            end
        end
        return false, string.format("Offline mode active: dependency '%s' is not cached locally.", name or target_dir)
    end

    local ok_cur, cur_sha = git_exec({"rev-parse", "HEAD"}, target_dir, opts)
    cur_sha = ok_cur and cur_sha or ""
    if ok_cur and cur_sha ~= "" and (cur_sha == commit_sha or cur_sha:startswith(commit_sha)) then
        return true, nil -- Already on correct commit
    end

    -- Check if commit exists locally
    local cat_ok, _ = git_exec({"cat-file", "-e", commit_sha .. "^{commit}"}, target_dir, opts)
    if not cat_ok then
        cat_ok, _ = git_exec({"rev-parse", "--verify", commit_sha .. "^{commit}"}, target_dir, opts)
    end

    if cat_ok then
        local ok_co, co_err = git_exec({"checkout", commit_sha}, target_dir, opts)
        if ok_co then
            return true, nil
        end
    end

    -- Attempt targeted shallow fetch for specific commit
    local ok_fetch, fetch_err = git_exec({"-c", "protocol.file.allow=always", "fetch", "--depth", "1", "origin", commit_sha}, target_dir, opts)

    if not ok_fetch then
        -- Fallback: standard fetch
        ok_fetch, fetch_err = git_exec({"-c", "protocol.file.allow=always", "fetch", "origin", commit_sha}, target_dir, opts)
    end

    if not ok_fetch and is_shallow_repo(target_dir) then
        if p.info then
            p.info("[fetch] Unshallowing repository to fetch commit %s...", commit_sha:sub(1, 8))
        end
        git_exec({"-c", "protocol.file.allow=always", "fetch", "--unshallow", "origin"}, target_dir, opts)
    end

    local ok_checkout, checkout_err = git_exec({"checkout", commit_sha}, target_dir, opts)
    if not ok_checkout then
        return false, "Failed to checkout commit '" .. commit_sha .. "'" .. (name and (" for '" .. name .. "'") or "") .. ":\n" .. checkout_err
    end

    return true, nil
end

---
-- Synchronize a Git repository branch, shallow cloning if needed or updating to remote HEAD.
--
-- @param name string: Dependency name.
-- @param target_dir string: Local repository cache path.
-- @param branch_name string|nil: Target branch name.
-- @param remote_url string: Remote repository URL.
-- @param needs_clone boolean: True if directory needs fresh clone.
-- @param opts table: Synchronization options.
-- @param source table: Dependency source descriptor.
-- @return boolean, string|nil: Success status, or false and error message.
---
local function sync_git_branch(name, target_dir, branch_name, remote_url, needs_clone, opts, source)
    if opts and opts.is_offline then
        if needs_clone then
            return false, string.format("Offline mode active: dependency '%s' is not cached locally.", name)
        end
        local cur_ok, current_sha = git_exec({"rev-parse", "HEAD"}, target_dir, opts)
        if not cur_ok or current_sha == "" then
            return false, string.format("Offline mode active: dependency '%s' is not cached locally.", name)
        end
        if branch_name and branch_name ~= "HEAD" then
            local cur_ref_ok, cur_ref = git_exec({"rev-parse", "--abbrev-ref", "HEAD"}, target_dir, opts)
            if cur_ref_ok and cur_ref ~= branch_name then
                local ok_sw, _ = git_exec({"checkout", branch_name}, target_dir, opts)
                if not ok_sw then
                    return false, string.format("Offline mode active: branch '%s' for '%s' is not cached locally.", branch_name, name)
                end
            end
        end
        return true, nil
    end

    if needs_clone then
        local sub_enabled = is_submodules_enabled(opts, source)
        local clone_args = {"-c", "protocol.file.allow=always", "clone", "-c", "protocol.file.allow=always", "--no-local", "--depth", "1"}
        if branch_name then
            table.insert(clone_args, "--branch")
            table.insert(clone_args, branch_name)
        end
        table.insert(clone_args, remote_url)
        table.insert(clone_args, target_dir)
        if sub_enabled then
            table.insert(clone_args, "--recursive")
        end
        local clone_ok, clone_err = git_exec(clone_args, nil, opts)
        if not clone_ok then
            return false, "Failed to clone git repository '" .. name .. "':\n" .. clone_err
        end
        return true, nil
    end

    -- Existing checkout: determine effective branch
    local effective_branch = branch_name
    if not effective_branch then
        local ok_br, cur_br = git_exec({"rev-parse", "--abbrev-ref", "HEAD"}, target_dir, opts)
        if ok_br and cur_br ~= "" and cur_br ~= "HEAD" then
            effective_branch = cur_br
        end
    end

    -- 1. Get current local commit SHA
    local cur_ok, current_sha = git_exec({"rev-parse", "HEAD"}, target_dir, opts)
    current_sha = cur_ok and current_sha or ""

    -- 2. Fetch the latest commit for this branch from origin
    local fetch_args = {"-c", "protocol.file.allow=always", "fetch", "--depth", "1", "origin"}
    if effective_branch then
        table.insert(fetch_args, effective_branch)
    end

    local fetch_ok, fetch_err = git_exec(fetch_args, target_dir, opts)

    if fetch_ok then
        -- Get the newly fetched remote commit SHA
        local rem_ok, remote_sha = git_exec({"rev-parse", "FETCH_HEAD"}, target_dir, opts)
        remote_sha = rem_ok and remote_sha or ""

        if (remote_sha ~= "" and (current_sha == "" or current_sha ~= remote_sha)) or (opts and opts.is_force) then
            if p.info then
                p.info("[fetch] Updating '%s' (%s) to latest commit %s", name, effective_branch or "default", remote_sha ~= "" and remote_sha:sub(1, 8) or "HEAD")
            end

            -- Checkout and reset branch to FETCH_HEAD
            local checkout_args
            if effective_branch and effective_branch ~= "HEAD" then
                checkout_args = {"checkout", "-B", effective_branch, "FETCH_HEAD"}
            else
                checkout_args = {"checkout", "FETCH_HEAD"}
            end

            local checkout_ok, checkout_err = git_exec(checkout_args, target_dir, opts)
            if not checkout_ok then
                return false, "Failed to checkout branch " .. tostring(effective_branch or "FETCH_HEAD") .. " for '" .. name .. "':\n" .. checkout_err
            end
        else
            -- Check if we are on the expected branch
            if effective_branch and effective_branch ~= "HEAD" then
                local cur_ref_ok, cur_ref = git_exec({"rev-parse", "--abbrev-ref", "HEAD"}, target_dir, opts)
                if cur_ref_ok and cur_ref ~= effective_branch then
                    local checkout_ok, checkout_err = git_exec({"checkout", "-B", effective_branch, "FETCH_HEAD"}, target_dir, opts)
                    if not checkout_ok then
                        checkout_ok, checkout_err = git_exec({"checkout", effective_branch}, target_dir, opts)
                    end
                    if not checkout_ok then
                        return false, "Failed to switch to branch '" .. effective_branch .. "' for '" .. name .. "':\n" .. checkout_err
                    end
                end
            end
        end

        return true, nil
    else
        -- Network / fetch failed: fallback to cached local checkout if valid
        if current_sha ~= "" then
            p.warnOnce("fetch-offline-" .. name,
                "Unable to reach remote origin for dependency '%s' (branch '%s'). Using cached local commit (%s).\nDetails: %s",
                name, effective_branch or "default", current_sha:sub(1, 8), fetch_err)
            return true, nil
        else
            return false, "Failed to fetch remote branch for dependency '" .. name .. "' and no valid local checkout exists:\n" .. fetch_err
        end
    end
end

---
-- Synchronize a Git tag, shallow cloning if needed or checking out existing tag.
--
-- @param name string: Dependency name.
-- @param target_dir string: Local repository cache path.
-- @param tag_name string: Git tag name.
-- @param remote_url string: Remote repository URL.
-- @param needs_clone boolean: True if fresh clone is needed.
-- @param opts table: Synchronization options.
-- @param source table: Dependency source descriptor.
-- @return boolean, string|nil: Success status, or false and error message.
---
local function sync_git_tag(name, target_dir, tag_name, remote_url, needs_clone, opts, source)
    if needs_clone then
        if opts and opts.is_offline then
            return false, string.format("Offline mode active: dependency '%s' is not cached locally.", name)
        end
        local sub_enabled = is_submodules_enabled(opts, source)
        local clone_args = {"-c", "protocol.file.allow=always", "clone", "-c", "protocol.file.allow=always", "--no-local", "--depth", "1", "--branch", tag_name, remote_url, target_dir}
        if sub_enabled then
            table.insert(clone_args, "--recursive")
        end
        local clone_ok, clone_err = git_exec(clone_args, nil, opts)
        if not clone_ok then
            return false, "Failed to clone git tag '" .. tag_name .. "' for '" .. name .. "':\n" .. clone_err
        end
        return true, nil
    end

    return checkout_git_tag(target_dir, tag_name, opts, name)
end

---
-- Synchronize a specific Git commit SHA.
--
-- @param name string: Dependency name.
-- @param target_dir string: Local repository cache path.
-- @param commit_sha string: Commit SHA hash.
-- @param remote_url string: Remote repository URL.
-- @param needs_clone boolean: True if fresh clone is needed.
-- @param opts table: Synchronization options.
-- @param source table: Dependency source descriptor.
-- @return boolean, string|nil: Success status, or false and error message.
---
local function sync_git_commit(name, target_dir, commit_sha, remote_url, needs_clone, opts, source)
    if needs_clone then
        if opts and opts.is_offline then
            return false, string.format("Offline mode active: dependency '%s' is not cached locally.", name)
        end
        local sub_enabled = is_submodules_enabled(opts, source)
        local clone_args = {"-c", "protocol.file.allow=always", "clone", "-c", "protocol.file.allow=always", remote_url, target_dir}
        if sub_enabled then
            table.insert(clone_args, "--recursive")
        end
        local clone_ok, clone_err = git_exec(clone_args, nil, opts)
        if not clone_ok then
            return false, "Failed to clone repository for commit pinning '" .. name .. "':\n" .. clone_err
        end
        return checkout_git_commit(target_dir, commit_sha, opts, name)
    end

    return checkout_git_commit(target_dir, commit_sha, opts, name)
end

m.git_quote_arg = git_quote_arg
m.git_exec = git_exec
m.check_git_available = check_git_available
m.is_submodules_enabled = is_submodules_enabled
m.is_shallow_repo = is_shallow_repo
m.checkout_git_tag = checkout_git_tag
m.checkout_git_commit = checkout_git_commit
m.sync_git_branch = sync_git_branch
m.sync_git_tag = sync_git_tag
m.sync_git_commit = sync_git_commit
m.sync_git_submodules = sync_git_submodules
