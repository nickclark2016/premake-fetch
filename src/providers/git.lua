--
-- src/providers/git.lua
-- Git source provider implementation.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Fetch, clone, and synchronize a Git repository source.
--
-- @param name string: Dependency name.
-- @param source table: Git source descriptor.
-- @param options table: Fetch options.
-- @param target_dir string: Destination cache directory.
-- @return boolean, string: Success status and script file path or error message.
---
local function fetch_git_source(name, source, options, target_dir)
    -- Check if git is available
    local git_ok, git_ver_or_err = m.check_git_available()
    if not git_ok then
        return false, "Git is not available on this system:\n" .. tostring(git_ver_or_err)
    end

    local is_offline = m.is_offline(options)
    local is_force = m.is_force_update(name, options)

    local parent_dir = path.getdirectory(target_dir)
    local cache_created, cache_create_err = os.mkdir(parent_dir)
    if not cache_created and cache_create_err and not os.isdir(parent_dir) then
        return false, "Failed to create fetch cache directory: " .. cache_create_err
    end

    local git_info = source.git
    if type(git_info) == "string" then
        git_info = { url = git_info }
    end
    local remote_url = git_info.url or ""

    -- Check if the target directory already exists and has a .git directory
    local has_git_repo = os.isdir(target_dir) and os.isdir(path.join(target_dir, ".git"))
    local needs_clone = false

    if has_git_repo then
        -- Check if it's the desired repository by checking the remote URL
        local remote_ok, cur_remote_url = m.git_exec({"config", "--get", "remote.origin.url"}, target_dir)
        cur_remote_url = remote_ok and cur_remote_url or ""

        if m.normalize_url(cur_remote_url) ~= m.normalize_url(remote_url) then
            if is_offline then
                return false, string.format("Offline mode active: dependency '%s' is not cached locally.", name)
            end
            -- Remote changed; clean out target directory for fresh clone
            if os.isdir(target_dir) then
                local ok, err = m.force_rmdir(target_dir)
                if not ok then
                    return false, "Failed to clean directory for fresh clone: " .. target_dir .. (err and (" (" .. err .. ")") or "")
                end
            end
            needs_clone = true
        end
    else
        if is_offline then
            return false, string.format("Offline mode active: dependency '%s' is not cached locally.", name)
        end
        if os.isdir(target_dir) then
            local ok, err = m.force_rmdir(target_dir)
            if not ok then
                return false, "Failed to clean directory: " .. target_dir .. (err and (" (" .. err .. ")") or "")
            end
        end
        needs_clone = true
    end

    local opts_with_flags = {}
    if options then
        for k, v in pairs(options) do opts_with_flags[k] = v end
    end
    opts_with_flags.is_offline = is_offline
    opts_with_flags.is_force = is_force

    local ok, err
    if git_info.tag ~= nil then
        ok, err = m.sync_git_tag(name, target_dir, git_info.tag, remote_url, needs_clone, opts_with_flags, source)
    elseif git_info.commit ~= nil then
        ok, err = m.sync_git_commit(name, target_dir, git_info.commit, remote_url, needs_clone, opts_with_flags, source)
    else
        ok, err = m.sync_git_branch(name, target_dir, git_info.branch, remote_url, needs_clone, opts_with_flags, source)
    end

    if not ok then
        return false, err
    end

    if not is_offline then
        local sub_ok, sub_err = m.sync_git_submodules(target_dir, opts_with_flags, source)
        if not sub_ok then
            return false, sub_err
        end
    end

    local script_name = options and options.script or "premake5.lua"
    local script_file = path.join(target_dir, script_name)
    return true, script_file
end

m.fetch_git_source = fetch_git_source

m.register_provider("git", {
    match = function(source)
        return source.git ~= nil
    end,
    normalize = function(source, options, caller_dir)
        local git_info = source.git
        if type(git_info) == "string" then
            git_info = { url = git_info }
        end
        local url = m.normalize_url(git_info.url)
        local script_name = options and options.script or "premake5.lua"
        local submodules_enabled = m.is_submodules_enabled(options, source)
        return {
            type = "git",
            url = url,
            branch = git_info.branch,
            tag = git_info.tag,
            commit = git_info.commit,
            script = script_name,
            submodules = submodules_enabled
        }
    end,
    equal = function(s1, s2)
        return s1.url == s2.url and
               s1.branch == s2.branch and
               s1.tag == s2.tag and
               s1.commit == s2.commit and
               s1.script == s2.script and
               s1.submodules == s2.submodules
    end,
    fetch = function(name, source, options, target_dir, caller_dir)
        return fetch_git_source(name, source, options, target_dir)
    end
})
