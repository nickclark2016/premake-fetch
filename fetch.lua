--
-- fetch.lua
--
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

premake.modules.fetch = {}
local m = premake.modules.fetch
m._VERSION = "0.1.0"
local p = premake

if newoption then
    newoption {
        trigger = "fetch-force-latest",
        description = "Force upgrade across major version mismatches in fetch dependencies"
    }
end

-- Default version policy: 'semver' (Strict SemVer) | 'latest' | 'first' | 'error'
m.version_policy = m.version_policy or "semver"

-- Global exports registry and source tracking
m.registry = m.registry or {}
m._sources = m._sources or {}
m.graph = m.graph or {}
m._fetch_stack = m._fetch_stack or {}
m._options_stack = m._options_stack or {}
m._field_classification_cache = m._field_classification_cache or {}
m._dependency_projects = m._dependency_projects or {}

local semver = {}

local function checkPositiveInteger(number, name)
  assert(number >= 0, name .. ' must be a valid positive number')
  assert(math.floor(number) == number, name .. ' must be an integer')
end

local function present(value)
  return value and value ~= ''
end

local function splitByDot(str)
  str = str or ""
  local t, count = {}, 0
  str:gsub("([^%.]+)", function(c)
    count = count + 1
    t[count] = c
  end)
  return t
end

local function parsePrereleaseAndBuildWithSign(str)
  local prereleaseWithSign, buildWithSign = str:match("^(-[^+]+)(%+.+)$")
  if not (prereleaseWithSign and buildWithSign) then
    prereleaseWithSign = str:match("^(-.+)$")
    buildWithSign      = str:match("^(%+.+)$")
  end
  assert(prereleaseWithSign or buildWithSign, ("The parameter %q must begin with + or - to denote a prerelease or a build"):format(str))
  return prereleaseWithSign, buildWithSign
end

local function parsePrerelease(prereleaseWithSign)
  if prereleaseWithSign then
    local prerelease = prereleaseWithSign:match("^-(%w[%.%w-]*)$")
    assert(prerelease, ("The prerelease %q is not a valid prerelease"):format(prereleaseWithSign))
    return prerelease
  end
end

local function parseBuild(buildWithSign)
  if buildWithSign then
    local build = buildWithSign:match("^%+(%w[%.%w-]*)$")
    assert(build, ("The build %q is not a valid build"):format(buildWithSign))
    return build
  end
end

local function parsePrereleaseAndBuild(str)
  if not present(str) then return nil, nil end
  local prereleaseWithSign, buildWithSign = parsePrereleaseAndBuildWithSign(str)
  local prerelease = parsePrerelease(prereleaseWithSign)
  local build = parseBuild(buildWithSign)
  return prerelease, build
end

local function parseVersion(str)
  local sMajor, sMinor, sPatch, sPrereleaseAndBuild = str:match("^(%d+)%.?(%d*)%.?(%d*)(.-)$")
  assert(type(sMajor) == 'string', ("Could not extract version number(s) from %q"):format(str))
  local major, minor, patch = tonumber(sMajor), tonumber(sMinor), tonumber(sPatch)
  local prerelease, build = parsePrereleaseAndBuild(sPrereleaseAndBuild)
  return major, minor, patch, prerelease, build
end

local function compare(a,b)
  return a == b and 0 or a < b and -1 or 1
end

local function compareIds(myId, otherId)
  if myId == otherId then return  0
  elseif not myId    then return -1
  elseif not otherId then return  1
  end

  local selfNumber, otherNumber = tonumber(myId), tonumber(otherId)
  if selfNumber and otherNumber then
    return compare(selfNumber, otherNumber)
  elseif selfNumber then
    return -1
  elseif otherNumber then
    return 1
  else
    return compare(myId, otherId)
  end
end

local function smallerIdList(myIds, otherIds)
  local myLength = #myIds
  for i=1, myLength do
    local comparison = compareIds(myIds[i], otherIds[i])
    if comparison ~= 0 then
      return comparison == -1
    end
  end
  return myLength < #otherIds
end

local function smallerPrerelease(mine, other)
  if mine == other or not mine then return false
  elseif not other then return true
  end
  return smallerIdList(splitByDot(mine), splitByDot(other))
end

local semver_methods = {}

function semver_methods:nextMajor()
  return semver(self.major + 1, 0, 0)
end
function semver_methods:nextMinor()
  return semver(self.major, self.minor + 1, 0)
end
function semver_methods:nextPatch()
  return semver(self.major, self.minor, self.patch + 1)
end

local semver_mt = { __index = semver_methods }
function semver_mt:__eq(other)
  if not other or type(other) ~= "table" then return false end
  return self.major == other.major and
         self.minor == other.minor and
         self.patch == other.patch and
         self.prerelease == other.prerelease
end
function semver_mt:__lt(other)
  if not other or type(other) ~= "table" then return false end
  if self.major ~= other.major then return self.major < other.major end
  if self.minor ~= other.minor then return self.minor < other.minor end
  if self.patch ~= other.patch then return self.patch < other.patch end
  return smallerPrerelease(self.prerelease, other.prerelease)
end
function semver_mt:__le(other)
  return self == other or self < other
end
function semver_mt:__pow(other)
  if self.major == 0 then
    return self == other
  end
  return self.major == other.major and self.minor <= other.minor
end
function semver_mt:__tostring()
  local buffer = { ("%d.%d.%d"):format(self.major, self.minor, self.patch) }
  if self.prerelease then table.insert(buffer, "-" .. self.prerelease) end
  if self.build      then table.insert(buffer, "+" .. self.build) end
  return table.concat(buffer)
end

local function new_semver(major, minor, patch, prerelease, build)
  assert(major, "At least one parameter is needed")
  if type(major) == 'string' then
    major,minor,patch,prerelease,build = parseVersion(major)
  end
  patch = patch or 0
  minor = minor or 0

  checkPositiveInteger(major, "major")
  checkPositiveInteger(minor, "minor")
  checkPositiveInteger(patch, "patch")

  local result = {major=major, minor=minor, patch=patch, prerelease=prerelease, build=build}
  return setmetatable(result, semver_mt)
end

setmetatable(semver, { __call = function(_, ...) return new_semver(...) end })

local function parse_semver(tag_str)
    if type(tag_str) ~= "string" then return nil end
    local clean = tag_str:match("^[vV]?(%d+.*)$")
    if not clean or clean == "" then return nil end
    local ok, v = pcall(semver, clean)
    if ok and v then
        return v
    end
    return nil
end

local function get_effective_policy(options)
    if _OPTIONS and _OPTIONS["fetch-force-latest"] then
        return "latest"
    end
    if options and options.force_latest then
        return "latest"
    end
    if options and options.version_policy then
        return options.version_policy
    end
    return m.version_policy or "semver"
end

local function get_caller_identity(options)
    if options and options.caller then
        return options.caller
    end
    if options and options.caller_name then
        return options.caller_name
    end
    if p.api and p.api.scope and p.api.scope.current and p.api.scope.current.name then
        return p.api.scope.current.name
    end
    local info = debug.getinfo(4, "Sl") or debug.getinfo(3, "Sl")
    if info and info.short_src and info.currentline then
        return path.getname(info.short_src) .. ":" .. tostring(info.currentline)
    end
    return "root script"
end

local function format_source_summary(src)
    if not src then return "(unknown)" end
    if src.type == "git" then
        local details = {}
        if src.tag then table.insert(details, "tag = '" .. tostring(src.tag) .. "'") end
        if src.branch then table.insert(details, "branch = '" .. tostring(src.branch) .. "'") end
        if src.commit then table.insert(details, "commit = '" .. tostring(src.commit) .. "'") end
        if src.url and src.url ~= "" then table.insert(details, "url = '" .. tostring(src.url) .. "'") end
        if #details > 0 then
            return "git {" .. table.concat(details, ", ") .. "}"
        else
            return "git"
        end
    elseif src.type == "path" then
        return string.format("path '%s'", tostring(src.resolved_path or ""))
    elseif src.type == "url" then
        return string.format("url '%s'", tostring(src.url or ""))
    end
    return tostring(src.type or "unknown")
end

local function handle_source_conflict(name, existing_source, new_source, options, caller_name)
    local policy = get_effective_policy(options)
    if policy == "error" then
        error(string.format(
            "Source conflict for dependency '%s' (strict mode enabled):\n" ..
            "  - Loaded source: %s\n" ..
            "  - Requested source: %s (by '%s')",
            name, format_source_summary(existing_source), format_source_summary(new_source), caller_name or "caller"
        ), 3)
    end

    if policy == "first" then
        return m.registry[name]
    end

    p.warnOnce("fetch-source-conflict-" .. name,
        "[fetch] Source mismatch for dependency '%s' requested by '%s':\n" ..
        "  - Loaded source: %s\n" ..
        "  - Requested source: %s\n" ..
        "  -> Reusing already loaded source. Recommended: pin dependency in root workspace.",
        name, caller_name or "caller", format_source_summary(existing_source), format_source_summary(new_source))
    return m.registry[name]
end

local function resolve_semver_conflict(name, existing_source, new_source, options, caller_name)
    local policy = get_effective_policy(options)
    local v_existing = parse_semver(existing_source and existing_source.tag)
    local v_new = parse_semver(new_source and new_source.tag)

    if v_existing and v_new then
        -- Strict Error Mode (Fails on any difference)
        if policy == "error" then
            if v_existing ~= v_new then
                error(string.format(
                    "Version conflict for dependency '%s' (strict mode enabled):\n" ..
                    "  - Loaded version: %s\n" ..
                    "  - Requested version: %s (by '%s')",
                    name, tostring(v_existing), tostring(v_new), caller_name or "caller"
                ), 3)
            end
            return m.registry[name]
        end

        -- First-only mode (Silent)
        if policy == "first" then
            return m.registry[name]
        end

        -- 1. Major Version Mismatch
        if v_existing.major ~= v_new.major then
            if policy == "latest" then
                local newest = (v_new > v_existing) and v_new or v_existing
                p.warnOnce("fetch-force-latest-" .. name,
                    "[fetch] Major version mismatch for '%s' (%s vs %s requested by '%s').\n" ..
                    "  -> force_latest enabled: using newest version %s. Breaking changes may apply.",
                    name, tostring(v_existing), tostring(v_new), caller_name or "caller", tostring(newest))
                return m.registry[name]
            else
                -- Default 'semver': Hard error on major version mismatch
                error(string.format(
                    "SemVer Major Version Mismatch for dependency '%s':\n" ..
                    "  - Loaded version: %s\n" ..
                    "  - Requested version: %s (by '%s')\n" ..
                    "  -> Major versions contain breaking API/ABI changes.\n" ..
                    "  -> To override, pass options = { version_policy = 'latest' }, use CLI '--fetch-force-latest', or pin in root workspace.",
                    name, tostring(v_existing), tostring(v_new), caller_name or "caller"
                ), 3)
            end
        end

        -- 2. Compatible Minor / Patch / Pre-release Mismatch within same major
        if v_existing >= v_new then
            if p.info then
                p.info("[fetch] Dependency '%s': using %s (satisfies %s requested by '%s')",
                    name, tostring(v_existing), tostring(v_new), caller_name or "caller")
            end
            return m.registry[name]
        else
            p.warnOnce("fetch-minor-upgrade-" .. name,
                "Dependency '%s' was loaded at %s, but '%s' requested newer compatible %s.\n" ..
                "  -> Recommended: declare fetch('%s', { git = { tag = '%s' } }) in root workspace.",
                name, tostring(v_existing), caller_name or "caller", tostring(v_new), name, tostring(new_source.tag or v_new))
            return m.registry[name]
        end
    end

    -- Non-SemVer fallback (branches, commits, paths)
    return handle_source_conflict(name, existing_source, new_source, options, caller_name)
end

m.parse_semver = parse_semver
m.get_effective_policy = get_effective_policy
m.get_caller_identity = get_caller_identity
m.format_source_summary = format_source_summary
m.handle_source_conflict = handle_source_conflict
m.resolve_semver_conflict = resolve_semver_conflict

function m.get(name)
    if type(name) ~= "string" then return nil end
    return m.registry[name]
end

function m.get_graph()
    return m.graph
end

function m.reset()
    m.registry = {}
    m._sources = {}
    m.graph = {}
    m._fetch_stack = {}
    m._options_stack = {}
    m._field_classification_cache = {}
    m._dependency_projects = {}
    m.version_policy = "semver"
end

-- Procedural field classifier using Premake reflection
function m.classify_field(field_name)
    if m._field_classification_cache[field_name] ~= nil then
        return m._field_classification_cache[field_name]
    end

    local f = p.field.get(field_name)
    if not f then
        -- Block metadata fields used internally by Premake
        local is_block_metadata = (field_name:sub(1, 1) == "_")
        local info = {
            is_registered = false,
            is_block_metadata = is_block_metadata,
            can_inherit_from_workspace = is_block_metadata,
            is_workspace_only = false,
            is_path_field = false,
        }
        m._field_classification_cache[field_name] = info
        return info
    end

    local scopes = f.scopes or { f.scope }
    local can_project = p.container.classCanContain(p.project, scopes)
    local is_config = table.contains(scopes, "config")
    local is_workspace_only = not can_project

    -- A workspace block property is inherited by member projects if it is a configuration/build setting
    local can_inherit = can_project and is_config

    local info = {
        is_registered = true,
        field = f,
        is_workspace_only = is_workspace_only,
        is_config = is_config,
        can_inherit_from_workspace = can_inherit,
        is_path_field = (f.paths == true),
    }

    m._field_classification_cache[field_name] = info
    return info
end

local classify_field = m.classify_field

-- Procedural block sanitizer for inherited workspace blocks
local function sanitize_inherited_workspace_block(block, prj)
    local clean_block = {}

    for k, v in pairs(block) do
        local info = classify_field(k)

        if info.can_inherit_from_workspace then
            if type(v) == "table" then
                clean_block[k] = table.deepcopy(v)
            else
                clean_block[k] = v
            end
        end
    end

    clean_block._origin = prj
    clean_block._inherited_from_wks = true
    clean_block._is_fetched = true
    return clean_block
end

--
-- Determine the type of source. If the source is not of a known type, then it will return nil.
--
-- @param source Source table
-- @return Type of source or nil
--
local determine_source_type = function(source)
    if source.git ~= nil then
        return "git"
    elseif source.path ~= nil or source["local"] ~= nil then
        return "path"
    elseif source.url ~= nil then
        return "url"
    else
        return nil
    end
end

--
-- Safely quote command-line arguments for the host shell
--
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

--
-- Execute a git command, capturing combined output and evaluating exit status
--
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

m.git_quote_arg = git_quote_arg
m.git_exec = git_exec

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

local function is_shallow_repo(target_dir)
    return os.isfile(path.join(target_dir, ".git", "shallow"))
end

local function checkout_git_tag(target_dir, tag_name, opts, name)
    -- Check if we are already on this tag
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

    -- Attempt targeted shallow fetch for the tag
    local ok_fetch, fetch_err = git_exec({"-c", "protocol.file.allow=always", "fetch", "--depth", "1", "origin", "tag", tag_name}, target_dir, opts)
    if not ok_fetch then
        -- Fallback 1: fetch with explicit refspec
        ok_fetch, fetch_err = git_exec({"-c", "protocol.file.allow=always", "fetch", "--depth", "1", "origin", "refs/tags/" .. tag_name .. ":refs/tags/" .. tag_name}, target_dir, opts)
    end
    if not ok_fetch then
        -- Fallback 2: fetch all tags
        ok_fetch, fetch_err = git_exec({"-c", "protocol.file.allow=always", "fetch", "--tags", "origin"}, target_dir, opts)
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

local function checkout_git_commit(target_dir, commit_sha, opts, name)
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

local function sync_git_branch(name, target_dir, branch_name, remote_url, needs_clone, opts, source)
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

        if remote_sha ~= "" and (current_sha == "" or current_sha ~= remote_sha) then
            if p.info then
                p.info("[fetch] Updating '%s' (%s) to latest commit %s", name, effective_branch or "default", remote_sha:sub(1, 8))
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

local function sync_git_tag(name, target_dir, tag_name, remote_url, needs_clone, opts, source)
    if needs_clone then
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

local function sync_git_commit(name, target_dir, commit_sha, remote_url, needs_clone, opts, source)
    if needs_clone then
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

local function normalize_url(url)
    url = tostring(url or ""):match("^%s*(.-)%s*$") or ""
    url = url:gsub("\\", "/")
    url = url:gsub("/+$", "")
    if url:sub(-4):lower() == ".git" then
        url = url:sub(1, -5)
    end
    return url:lower()
end

local function force_rmdir(dir_path)
    if not dir_path or (not os.isdir(dir_path) and not os.isfile(dir_path)) then
        return true
    end

    -- Attempt 1: Standard Premake rmdir (succeeds if directory is empty or symlink)
    local ok, err = os.rmdir(dir_path)
    if ok or (not os.isdir(dir_path) and not os.isfile(dir_path)) then
        return true
    end

    -- Attempt 2: Platform-specific force removal with retries
    local is_win = os.ishost("windows")
    local win_path = is_win and path.translate(dir_path, "\\") or nil

    for attempt = 1, 5 do
        if is_win then
            -- Strip read-only, hidden, and system attributes from all files, subdirectories, and .git folders
            os.execute(string.format('attrib -r -s -h "%s\\*" /s /d > NUL 2>&1', win_path))
            os.execute(string.format('attrib -r -s -h "%s" > NUL 2>&1', win_path))
            -- Force remove directory tree
            os.execute(string.format('cmd /c rmdir /s /q "%s" > NUL 2>&1', win_path))
        else
            os.execute(string.format('rm -rf "%s" > /dev/null 2>&1', dir_path))
        end

        if not os.isdir(dir_path) and not os.isfile(dir_path) then
            return true
        end

        -- Wait briefly for filesystem pending delete-on-close to settle
        local deadline = os.clock() + 0.2
        while (os.isdir(dir_path) or os.isfile(dir_path)) and os.clock() < deadline do
        end

        if not os.isdir(dir_path) and not os.isfile(dir_path) then
            return true
        end
    end

    if os.isdir(dir_path) or os.isfile(dir_path) then
        return false, "Failed to remove locked directory: " .. dir_path
    end

    return true
end

m.force_rmdir = force_rmdir

local _git_available = nil
local _git_version_err = nil

local function check_git_available()
    if _git_available == nil then
        local git_ok, git_ver_or_err = git_exec({"--version"})
        _git_available = git_ok
        _git_version_err = git_ver_or_err
    end
    return _git_available, _git_version_err
end

local function fetch_git_source(name, source, options, target_dir)
    -- Check if git is available
    local git_ok, git_ver_or_err = check_git_available()
    if not git_ok then
        return false, "Git is not available on this system:\n" .. tostring(git_ver_or_err)
    end

    local parent_dir = path.getdirectory(target_dir)
    local cache_created, cache_create_err = os.mkdir(parent_dir)
    if not cache_created and cache_create_err then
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
        local remote_ok, cur_remote_url = git_exec({"config", "--get", "remote.origin.url"}, target_dir)
        cur_remote_url = remote_ok and cur_remote_url or ""

        if normalize_url(cur_remote_url) ~= normalize_url(remote_url) then
            -- Remote changed; clean out target directory for fresh clone
            if os.isdir(target_dir) then
                local ok, err = force_rmdir(target_dir)
                if not ok then
                    p.error("Failed to clean directory for fresh clone: " .. target_dir)
                end
            end
            needs_clone = true
        end
    else
        if os.isdir(target_dir) then
            local ok, err = force_rmdir(target_dir)
            if not ok then
                p.error("Failed to clean directory: " .. target_dir)
            end
        end
        needs_clone = true
    end

    local ok, err
    if git_info.tag ~= nil then
        ok, err = sync_git_tag(name, target_dir, git_info.tag, remote_url, needs_clone, options, source)
    elseif git_info.commit ~= nil then
        ok, err = sync_git_commit(name, target_dir, git_info.commit, remote_url, needs_clone, options, source)
    else
        ok, err = sync_git_branch(name, target_dir, git_info.branch, remote_url, needs_clone, options, source)
    end

    if not ok then
        return false, err
    end

    local sub_ok, sub_err = sync_git_submodules(target_dir, options, source)
    if not sub_ok then
        return false, sub_err
    end

    local script_name = options and options.script or "premake5.lua"
    local script_file = path.join(target_dir, script_name)
    return true, script_file
end

m.is_shallow_repo = is_shallow_repo
m.checkout_git_tag = checkout_git_tag
m.checkout_git_commit = checkout_git_commit
m.sync_git_branch = sync_git_branch
m.sync_git_tag = sync_git_tag
m.sync_git_commit = sync_git_commit
m.sync_git_submodules = sync_git_submodules
m.fetch_git_source = fetch_git_source

local function fetch_path_source(name, source, options, target_dir, caller_dir)
    local raw_path = source.path or source["local"]
    if type(raw_path) ~= "string" or raw_path:match("^%s*$") then
        return false, "Local path source for '" .. name .. "' must specify a valid path string"
    end

    -- Resolve relative path against calling script directory
    local resolved_path = raw_path
    if not path.isabsolute(resolved_path) then
        local base_dir = caller_dir or _SCRIPT_DIR or _WORKING_DIR
        resolved_path = path.getabsolute(path.join(base_dir, raw_path))
    end

    -- Verify path exists
    if not os.isdir(resolved_path) and not os.isfile(resolved_path) then
        return false, "Local path does not exist: " .. resolved_path
    end

    -- Resolve script file
    local script_file = resolved_path
    if os.isdir(resolved_path) then
        local script_name = options and options.script or "premake5.lua"
        script_file = path.join(resolved_path, script_name)
    end

    if not os.isfile(script_file) then
        return false, "Premake script not found at: " .. script_file
    end

    return true, script_file
end

local function fetch_url_source(name, source, options, target_dir)
    return false, "URL source type is not yet implemented"
end

local function fetch_sources(name, source, options, target_dir, caller_dir)
    local source_type = determine_source_type(source)

    local source_transformer = {
        ["git"] = fetch_git_source,
        ["path"] = fetch_path_source,
        ["url"] = fetch_url_source
    }

    local fetch_function = source_transformer[source_type]
    if fetch_function == nil then
        return false, "Unsupported source type for fetch: " .. tostring(source_type)
    end

    return fetch_function(name, source, options, target_dir, caller_dir)
end

local function run_script_in_env(script_path, env)
    if not os.isfile(script_path) then
        return nil, "File not found: " .. script_path
    end

    local chunk, err
    if _VERSION == "Lua 5.1" or setfenv then
        chunk, err = loadfile(script_path)
        if not chunk then return nil, err end
        setfenv(chunk, env)
    else
        -- Lua 5.2+ / 5.3+
        chunk, err = loadfile(script_path, "bt", env)
        if not chunk then return nil, err end
    end

    local returns = { pcall(chunk) }
    local success = table.remove(returns, 1)
    if not success then
        return nil, returns[1]
    end

    -- Workaround for Premake's chunk_wrapper stack behavior when env is passed:
    -- In some Premake builds, chunk_wrapper leaves the compiled function on the stack.
    local result
    if #returns > 1 and type(returns[1]) == "function" then
        result = returns[2]
    elseif #returns == 1 and type(returns[1]) == "function" and (returns[1] == chunk or (debug and debug.getinfo and debug.getinfo(returns[1], "S") and debug.getinfo(returns[1], "S").source:find(path.getname(script_path), 1, true))) then
        result = nil
    else
        result = returns[1]
    end

    return result, nil
end

local function normalize_source(source, options, caller_dir)
    local src_type = determine_source_type(source)
    if src_type == "path" then
        local raw_path = source.path or source["local"]
        local resolved_path = raw_path
        if type(resolved_path) == "string" and not path.isabsolute(resolved_path) then
            local base_dir = caller_dir or _SCRIPT_DIR or _WORKING_DIR
            resolved_path = path.getabsolute(path.join(base_dir, raw_path))
        end
        local script_name = options and options.script or "premake5.lua"
        return {
            type = "path",
            resolved_path = resolved_path,
            script = script_name
        }
    elseif src_type == "git" then
        local git_info = source.git
        if type(git_info) == "string" then
            git_info = { url = git_info }
        end
        local url = normalize_url(git_info.url)
        local script_name = options and options.script or "premake5.lua"
        local submodules_enabled = is_submodules_enabled(options, source)
        return {
            type = "git",
            url = url,
            branch = git_info.branch,
            tag = git_info.tag,
            commit = git_info.commit,
            script = script_name,
            submodules = submodules_enabled
        }
    elseif src_type == "url" then
        return {
            type = "url",
            url = source.url
        }
    end
    return { type = "unknown" }
end

local function sources_equal(s1, s2)
    if not s1 or not s2 or s1.type ~= s2.type then
        return false
    end
    if s1.type == "path" then
        return s1.resolved_path == s2.resolved_path and s1.script == s2.script
    elseif s1.type == "git" then
        return s1.url == s2.url and
               s1.branch == s2.branch and
               s1.tag == s2.tag and
               s1.commit == s2.commit and
               s1.script == s2.script and
               s1.submodules == s2.submodules
    elseif s1.type == "url" then
        return s1.url == s2.url
    end
    return false
end

-- Finalize and merge exports after script execution
local function finalize_exports(dep_name, exports, script_return_val)
    local final_exports = exports or {}

    if type(script_return_val) == "table" then
        for k, v in pairs(script_return_val) do
            final_exports[k] = v
        end
    end

    -- Store in registry for cross-dependency lookup
    m.registry[dep_name] = final_exports

    return final_exports
end

local function create_sandbox_env(dep_name, dep_dir, script_file, options, host_workspace)
    local env = {}
    local exports = {}

    local fetch_opts = {}
    if type(options) == "table" then
        for k, v in pairs(options) do
            fetch_opts[k] = v
        end
    end

    env.exports = exports
    env.fetch_options = fetch_opts
    env._SCRIPT_DIR = dep_dir
    env._SCRIPT = script_file or path.join(dep_dir, "premake5.lua")
    env._G = env

    -- Sandboxed include wrapper
    env.include = function(file)
        local target = file
        if not path.isabsolute(target) then
            target = path.join(env._SCRIPT_DIR, file)
        end

        if os.isdir(target) then
            target = path.join(target, "premake5.lua")
        elseif path.getextension(target) == "" then
            target = target .. ".lua"
        end

        local prev_dir = env._SCRIPT_DIR
        local prev_script = env._SCRIPT
        local prev_global_dir = _G._SCRIPT_DIR
        local prev_global_script = _G._SCRIPT

        env._SCRIPT = target
        env._SCRIPT_DIR = path.getdirectory(target)
        _G._SCRIPT = target
        _G._SCRIPT_DIR = path.getdirectory(target)

        local result, err = run_script_in_env(target, env)

        env._SCRIPT_DIR = prev_dir
        env._SCRIPT = prev_script
        _G._SCRIPT_DIR = prev_global_dir
        _G._SCRIPT = prev_global_script

        if err then
            error("Error including '" .. file .. "' in sandbox: " .. tostring(err), 2)
        end
        return result
    end

    setmetatable(env, {
        __index = _G,
        __newindex = function(t, k, v)
            rawset(t, k, v)
        end
    })

    return env, exports
end

local function lift_workspace_usages(source_wks, target_wks)
    if not source_wks.usages then return end
    target_wks.usages = target_wks.usages or {}

    for _, usg in ipairs(source_wks.usages) do
        table.insert(target_wks.usages, usg)
        if target_wks.usages[usg.name] ~= nil then
            p.warnOnce("fetch-usage-collision-" .. usg.name, "Workspace usage '%s' from '%s' collided with existing usage; host usage retained", usg.name, source_wks.name)
        else
            target_wks.usages[usg.name] = usg
        end
        usg.workspace = target_wks
    end
end

local function normalize_group_path(...)
    local parts = {}
    local n = select("#", ...)
    for i = 1, n do
        local part = select(i, ...)
        if type(part) == "string" and part:match("%S") and part ~= "*" then
            local cleaned = part:match("^%s*/*(.-)/*%s*$")
            if cleaned and cleaned ~= "" and cleaned ~= "*" then
                local subparts = {}
                for subpart in cleaned:gmatch("[^/]+") do
                    local trimmed = subpart:match("^%s*(.-)%s*$")
                    if trimmed and trimmed ~= "" and trimmed ~= "*" then
                        table.insert(subparts, trimmed)
                    end
                end
                if #subparts > 0 then
                    table.insert(parts, table.concat(subparts, "/"))
                end
            end
        end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, "/")
end

local function apply_project_group(prj, options, ambient_host_group)
    local override_group = options and options.group
    local internal_group = prj._internal_group or prj.group

    if override_group == false then
        -- Explicitly opt-out of grouping
        prj.group = internal_group or ""
        return
    end

    local composed_group = normalize_group_path(ambient_host_group, override_group, internal_group)
    prj.group = composed_group or ""
end

local function remap_filter_string(expr, map_table, prefix)
    if not map_table or type(expr) ~= "string" then
        return expr
    end

    local words = expr:explode(" or ")
    local remapped_words = {}
    local active_prefix = nil

    for _, raw_word in ipairs(words) do
        local word = raw_word
        local not_prefix = ""
        if word:startswith("not ") then
            not_prefix = "not "
            word = word:sub(5)
        end

        local colon_idx = word:find(":", 1, true)
        local current_prefix = active_prefix
        local value = word

        if colon_idx then
            current_prefix = word:sub(1, colon_idx - 1)
            value = word:sub(colon_idx + 1)
            active_prefix = current_prefix
        end

        if current_prefix and current_prefix:lower() == prefix:lower() then
            local value_not = ""
            if value:startswith("not ") then
                value_not = "not "
                value = value:sub(5)
            end

            local mapped_value = value
            for host_val, dep_vals in pairs(map_table) do
                local dep_list = (type(dep_vals) == "table") and dep_vals or { dep_vals }
                local matched = false
                for _, dep_val in ipairs(dep_list) do
                    if type(dep_val) == "string" and dep_val:lower() == value:lower() then
                        mapped_value = host_val
                        matched = true
                        break
                    end
                end
                if matched then
                    break
                end
            end

            if colon_idx then
                table.insert(remapped_words, not_prefix .. current_prefix .. ":" .. value_not .. mapped_value)
            else
                table.insert(remapped_words, not_prefix .. value_not .. mapped_value)
            end
        else
            table.insert(remapped_words, raw_word)
        end
    end

    return table.concat(remapped_words, " or ")
end

local function remap_block_filters(block, config_map, platform_map)
    if not block then return block end
    if not config_map and not platform_map then return block end

    local filter_list = block._filters or (block._criteria and block._criteria.terms)
    if not filter_list or #filter_list == 0 then
        return block
    end

    local new_filters = {}
    local changed = false

    for _, filter_expr in ipairs(filter_list) do
        local expr = filter_expr
        if config_map then
            expr = remap_filter_string(expr, config_map, "configurations")
        end
        if platform_map then
            expr = remap_filter_string(expr, platform_map, "platforms")
        end
        if expr ~= filter_expr then
            changed = true
        end
        table.insert(new_filters, expr)
    end

    if changed or block._filters ~= nil then
        block._filters = new_filters
        local crit, err = p.criteria.new(new_filters)
        if crit then
            block._criteria = crit
        end
    end

    return block
end

local function apply_matrix_mapping(prj, options)
    local config_map = options and options.config_map
    local platform_map = options and options.platform_map

    if not config_map and not platform_map then
        return
    end

    local blocks = prj.blocks or {}
    for _, block in ipairs(blocks) do
        remap_block_filters(block, config_map, platform_map)
    end
end

m.remap_filter_string = remap_filter_string
m.remap_block_filters = remap_block_filters
m.apply_matrix_mapping = apply_matrix_mapping

local function apply_project_overrides(prj, options, dep_name, host_workspace, ambient_group)
    -- 0. Mark project as fetched
    prj._is_fetched = true
    prj._fetch_options = options
    prj._noinherit = true

    -- Preserve original internal group before overriding
    if prj._internal_group == nil then
        prj._internal_group = (prj.group ~= "" and prj.group ~= nil) and prj.group or nil
    end

    -- 1. Tag project
    local current_tags = prj.tags or {}
    local tags_list = {}
    for _, tag in ipairs(current_tags) do
        table.insert(tags_list, tag)
    end
    if not table.contains(tags_list, "fetched") then
        table.insert(tags_list, "fetched")
    end
    local dep_tag = "dependency:" .. dep_name
    if not table.contains(tags_list, dep_tag) then
        table.insert(tags_list, dep_tag)
    end
    prj.tags = tags_list

    -- 2. Apply Solution Folder / Group
    apply_project_group(prj, options, ambient_group)

    -- 3. Apply Declarative Warnings
    if options and options.warnings then
        p.api.scope.current = prj
        warnings(options.warnings)
    end

    -- 4. Apply Configuration and Platform Remapping
    apply_matrix_mapping(prj, options)

    -- 5. Execute Custom Config Callback
    if options and type(options.config) == "function" then
        p.api.scope.current = prj
        options.config(prj)
    end

    -- Restore host workspace scope
    p.api._setContainer(host_workspace.class, host_workspace.name)
end

local function matches_pattern_list(str, pattern_list)
    if not pattern_list or not str then return false end
    if type(pattern_list) ~= "table" then
        pattern_list = { pattern_list }
    end

    local lower_str = str:lower()

    for _, pat in ipairs(pattern_list) do
        if type(pat) == "string" and pat ~= "" then
            local lower_pat = pat:lower()

            if lower_str == lower_pat then
                return true
            end

            -- Convert glob (* and ?) into Lua pattern
            local lua_pattern = lower_pat:gsub("([%(%)%.%%%+%-%[%^%$])", "%%%1")
            lua_pattern = lua_pattern:gsub("%?", "."):gsub("%*", ".*")
            lua_pattern = "^" .. lua_pattern .. "$"

            if lower_str:match(lua_pattern) then
                return true
            end
        end
    end

    return false
end

local function should_lift_project(prj_name, options)
    if not options then return true end

    -- 1. Check blacklist (exclude)
    if options.exclude and matches_pattern_list(prj_name, options.exclude) then
        return false
    end

    -- 2. Check whitelist (targets)
    if options.targets then
        return matches_pattern_list(prj_name, options.targets)
    end

    return true
end

local function check_unmatched_targets(dep_name, all_project_names, options)
    if not options or not options.targets then return end
    local target_list = options.targets
    if type(target_list) ~= "table" then
        target_list = { target_list }
    end

    for _, pat in ipairs(target_list) do
        if type(pat) == "string" and pat ~= "" then
            local matched = false
            for _, prj_name in ipairs(all_project_names) do
                if matches_pattern_list(prj_name, pat) then
                    matched = true
                    break
                end
            end
            if not matched then
                p.warnOnce("fetch-unmatched-target-" .. dep_name .. "-" .. pat,
                    "[fetch] Target pattern '%s' did not match any project in dependency '%s'", pat, dep_name)
            end
        end
    end
end

local function prune_excluded_project_links(surviving_projects, excluded_names)
    if not excluded_names or not next(excluded_names) then return end

    for _, prj in ipairs(surviving_projects) do
        if prj.blocks then
            for _, block in ipairs(prj.blocks) do
                -- Prune links
                if block.links and type(block.links) == "table" then
                    block._pruned_links = block._pruned_links or {}
                    for i = #block.links, 1, -1 do
                        local link_target = block.links[i]
                        local target_name = (type(link_target) == "string" and link_target) or (type(link_target) == "table" and link_target.name)
                        if target_name and excluded_names[target_name] then
                            p.warnOnce("fetch-pruned-link-" .. prj.name .. "-" .. target_name,
                                "[fetch] Pruned link '%s' from project '%s' (target was excluded by fetch target filtering)",
                                target_name, prj.name)
                            block._pruned_links[target_name] = true
                            table.remove(block.links, i)
                            block.links[target_name] = nil
                        end
                    end
                end

                -- Prune dependson
                if block.dependson and type(block.dependson) == "table" then
                    block._pruned_dependson = block._pruned_dependson or {}
                    for i = #block.dependson, 1, -1 do
                        local dep_target = block.dependson[i]
                        local target_name = (type(dep_target) == "string" and dep_target) or (type(dep_target) == "table" and dep_target.name)
                        if target_name and excluded_names[target_name] then
                            block._pruned_dependson[target_name] = true
                            table.remove(block.dependson, i)
                            block.dependson[target_name] = nil
                        end
                    end
                end

                -- Prune uses
                if block.uses and type(block.uses) == "table" then
                    block._pruned_uses = block._pruned_uses or {}
                    for i = #block.uses, 1, -1 do
                        local use_target = block.uses[i]
                        local target_name = (type(use_target) == "string" and use_target) or (type(use_target) == "table" and use_target.name)
                        if target_name and excluded_names[target_name] then
                            block._pruned_uses[target_name] = true
                            table.remove(block.uses, i)
                            block.uses[target_name] = nil
                        end
                    end
                end
            end
        end
    end
end

local function restore_lifted_project_links(surviving_projects, newly_lifted_names)
    if not newly_lifted_names or not next(newly_lifted_names) then return end

    for _, prj in ipairs(surviving_projects) do
        if prj.blocks then
            for _, block in ipairs(prj.blocks) do
                -- Restore links
                if block._pruned_links then
                    for name in pairs(newly_lifted_names) do
                        if block._pruned_links[name] then
                            block.links = block.links or {}
                            if not table.contains(block.links, name) then
                                table.insert(block.links, name)
                                block.links[name] = name
                            end
                            block._pruned_links[name] = nil
                        end
                    end
                end

                -- Restore dependson
                if block._pruned_dependson then
                    for name in pairs(newly_lifted_names) do
                        if block._pruned_dependson[name] then
                            block.dependson = block.dependson or {}
                            if not table.contains(block.dependson, name) then
                                table.insert(block.dependson, name)
                                block.dependson[name] = name
                            end
                            block._pruned_dependson[name] = nil
                        end
                    end
                end

                -- Restore uses
                if block._pruned_uses then
                    for name in pairs(newly_lifted_names) do
                        if block._pruned_uses[name] then
                            block.uses = block.uses or {}
                            if not table.contains(block.uses, name) then
                                table.insert(block.uses, name)
                                block.uses[name] = name
                            end
                            block._pruned_uses[name] = nil
                        end
                    end
                end
            end
        end
    end
end

local function apply_additive_targets(name, options)
    local dep_state = m._dependency_projects and m._dependency_projects[name]
    if not dep_state or not options then return end

    local newly_lifted_projects = {}
    local newly_lifted_names = {}

    -- Check for unmatched target patterns in secondary fetch
    check_unmatched_targets(name, dep_state.all_project_names, options)

    for _, item in ipairs(dep_state.candidate_projects) do
        local prj = item.prj
        -- If project was not previously lifted, check if the new options want to lift it
        if not dep_state.lifted_names[prj.name] then
            if should_lift_project(prj.name, options) then
                local host_workspace = dep_state.host_workspace
                local projects = host_workspace.projects
                table.insert(projects, prj)
                projects[prj.name] = prj

                if not item.is_bare then
                    local translated_blocks = {}
                    for _, block in ipairs(item.workspace_blocks) do
                        local clean_block = sanitize_inherited_workspace_block(block, prj)
                        table.insert(translated_blocks, clean_block)
                    end
                    prj.blocks = table.join(translated_blocks, prj.blocks)
                    prj.workspace = host_workspace
                end

                apply_project_overrides(prj, options, name, host_workspace, dep_state.ambient_group)

                table.insert(dep_state.lifted_projects, prj)
                dep_state.lifted_names[prj.name] = true
                dep_state.excluded_names[prj.name] = nil

                table.insert(newly_lifted_projects, prj)
                newly_lifted_names[prj.name] = true

                verbosef("Additively lifted project '%s' for dependency '%s'", prj.name, name)
            end
        end
    end

    if #newly_lifted_projects > 0 then
        -- 1. Restore links/dependson/uses pointing to newly lifted projects across ALL lifted projects
        restore_lifted_project_links(dep_state.lifted_projects, newly_lifted_names)

        -- 2. Prune links from the newly lifted projects to any STILL excluded projects
        prune_excluded_project_links(newly_lifted_projects, dep_state.excluded_names)

        -- 3. Update m.graph
        if m.graph and m.graph[name] then
            m.graph[name].lifted_projects = {}
            for _, prj in ipairs(dep_state.lifted_projects) do
                table.insert(m.graph[name].lifted_projects, prj.name)
            end
        end
    end
end

local function sandboxed_include(name, script_file, dep_dir, options, host_workspace)
    -- Capture ambient host group before sandbox execution
    local ambient_group_obj = p.api.scope.group
    local ambient_group = (ambient_group_obj and ambient_group_obj.name) or (type(ambient_group_obj) == "string" and ambient_group_obj) or nil

    -- Determine what the existing workspaces, projects, and usages are
    local existing_workspaces = {}
    for wks in p.global.eachWorkspace() do
        existing_workspaces[wks.name] = wks
    end

    local existing_projects = {}
    for _, prj in ipairs(host_workspace.projects) do
        existing_projects[prj.name] = prj
    end

    local existing_usages = {}
    if host_workspace.usages then
        for _, usg in ipairs(host_workspace.usages) do
            existing_usages[usg.name] = usg
        end
    end

    local env, exports = create_sandbox_env(name, dep_dir, script_file, options, host_workspace)

    local prev_global_dir = _G._SCRIPT_DIR
    local prev_global_script = _G._SCRIPT
    _G._SCRIPT = script_file
    _G._SCRIPT_DIR = dep_dir

    -- Temporarily clear active group scope during sandbox execution so dependency projects only capture explicitly declared internal groups
    p.api.scope.group = nil

    local result, err = run_script_in_env(script_file, env)

    _G._SCRIPT_DIR = prev_global_dir
    _G._SCRIPT = prev_global_script

    if err then
        p.api.scope.group = ambient_group_obj
        error("Error executing dependency script '" .. script_file .. "': " .. tostring(err), 2)
    end

    -- If the current workspace is now different than host_workspace, then we know it was created by the included file.
    -- The projects in these workspaces need to be moved to the host_workspace, and the workspace itself can be removed.
    -- If the current workspace is the same as the host_workspace, then we know the included file just added projects to the existing workspace, and no further action is necessary.
    local new_workspaces = {}
    for wks in p.global.eachWorkspace() do
        if existing_workspaces[wks.name] == nil then
            new_workspaces[wks.name] = wks
        end
    end

    local candidate_projects = {}
    local all_project_names = {}
    local lifted_projects = {}
    local excluded_project_names = {}

    -- Step 1: Discover all projects from newly created workspaces
    for _, wks in pairs(new_workspaces) do
        verbosef("Lifting projects from workspace " .. wks.name .. " into workspace " .. host_workspace.name)
        lift_workspace_usages(wks, host_workspace)

        local workspace_blocks = wks.blocks
        for _, prj in ipairs(wks.projects) do
            table.insert(candidate_projects, {
                prj = prj,
                workspace_blocks = workspace_blocks,
                is_bare = false
            })
            table.insert(all_project_names, prj.name)
        end
    end

    -- Step 2: Also discover bare projects added directly to host_workspace
    for i = #host_workspace.projects, 1, -1 do
        local prj = host_workspace.projects[i]
        if existing_projects[prj.name] == nil and not prj._is_fetched then
            local is_wks_prj = false
            for _, c in ipairs(candidate_projects) do
                if c.prj == prj then is_wks_prj = true; break end
            end
            if not is_wks_prj then
                table.insert(candidate_projects, {
                    prj = prj,
                    workspace_blocks = {},
                    is_bare = true
                })
                table.insert(all_project_names, prj.name)
            end
        end
    end

    -- Check for unmatched target patterns
    check_unmatched_targets(name, all_project_names, options)

    -- Step 3: Evaluate target filtering and lift matching projects
    for _, item in ipairs(candidate_projects) do
        local prj = item.prj
        if should_lift_project(prj.name, options) then
            if not item.is_bare then
                local projects = host_workspace.projects
                table.insert(projects, prj)
                projects[prj.name] = prj

                local translated_blocks = {}
                for _, block in ipairs(item.workspace_blocks) do
                    local clean_block = sanitize_inherited_workspace_block(block, prj)
                    table.insert(translated_blocks, clean_block)
                end
                prj.blocks = table.join(translated_blocks, prj.blocks)
                prj.workspace = host_workspace
            end

            table.insert(lifted_projects, prj)
        else
            excluded_project_names[prj.name] = true
            verbosef("Excluding project '%s' from dependency '%s' based on target filtering", prj.name, name)
            if item.is_bare then
                local idx = table.indexof(host_workspace.projects, prj)
                if idx then
                    table.remove(host_workspace.projects, idx)
                end
                host_workspace.projects[prj.name] = nil
            end
        end
    end

    -- Step 4: Apply overrides to all lifted projects
    for _, prj in ipairs(lifted_projects) do
        apply_project_overrides(prj, options, name, host_workspace, ambient_group)
    end

    -- Step 5: Prune links/dependson/uses to excluded projects from surviving projects
    prune_excluded_project_links(lifted_projects, excluded_project_names)

    -- Step 6: Remove the new workspace(s) from the global list of workspaces
    local root = p.api.rootContainer()
    local global_workspaces = root.workspaces
    for _, wks in pairs(new_workspaces) do
        verbosef("Removing workspace " .. wks.name .. " from global list of workspaces")
        local idx = table.indexof(global_workspaces, wks)
        if idx then
            table.remove(global_workspaces, idx)
        end
        global_workspaces[wks.name] = nil
    end

    -- Step 7: Reactivate the original container and restore host group scope
    p.api._setContainer(host_workspace.class, host_workspace.name)
    p.api.scope.group = ambient_group_obj

    local script_exports = env.exports or exports
    local final_exports = finalize_exports(name, script_exports, result)

    local lifted_names = {}
    for _, prj in ipairs(lifted_projects) do
        lifted_names[prj.name] = true
    end

    -- Cache dependency project state for additive union
    m._dependency_projects[name] = {
        candidate_projects = candidate_projects,
        all_project_names = all_project_names,
        lifted_projects = lifted_projects,
        lifted_names = lifted_names,
        excluded_names = excluded_project_names,
        host_workspace = host_workspace,
        dep_dir = dep_dir,
        ambient_group = ambient_group,
        options = options
    }

    if m.graph and m.graph[name] then
        m.graph[name].lifted_projects = {}
        for _, prj in ipairs(lifted_projects) do
            table.insert(m.graph[name].lifted_projects, prj.name)
        end
        m.graph[name].exports = final_exports
    end

    return final_exports
end

local function cascade_parent_options(child_options)
    local parent_options = m._options_stack[#m._options_stack]
    if not parent_options then
        return child_options or {}
    end

    local cascaded = {}
    -- Copy parent cascaded fields
    if parent_options.warnings ~= nil then
        cascaded.warnings = parent_options.warnings
    end
    if parent_options.version_policy ~= nil then
        cascaded.version_policy = parent_options.version_policy
    end
    if parent_options.inherit ~= nil then
        if type(parent_options.inherit) == "table" then
            cascaded.inherit = table.deepcopy(parent_options.inherit)
        else
            cascaded.inherit = parent_options.inherit
        end
    end

    -- Solution group inheritance / composition
    if parent_options.group ~= nil then
        if child_options and child_options.group == false then
            cascaded.group = false
        elseif child_options and child_options.group then
            cascaded.group = normalize_group_path(parent_options.group, child_options.group)
        else
            cascaded.group = parent_options.group
        end
    end

    -- Apply explicit child overrides
    if child_options then
        for k, v in pairs(child_options) do
            if k == "inherit" and type(cascaded.inherit) == "table" and type(v) == "table" then
                for inh_k, inh_v in pairs(v) do
                    cascaded.inherit[inh_k] = inh_v
                end
            elseif k == "group" then
                if not parent_options.group then
                    cascaded.group = v
                end
            else
                cascaded[k] = v
            end
        end
    end

    return cascaded
end

local function push_fetch_stack(name, effective_options)
    local idx = table.indexof(m._fetch_stack, name)
    if idx then
        local cycle = {}
        for i = idx, #m._fetch_stack do
            table.insert(cycle, m._fetch_stack[i])
        end
        table.insert(cycle, name)
        error("Cyclic dependency detected in fetch():\n  " .. table.concat(cycle, " -> "), 0)
    end
    table.insert(m._fetch_stack, name)
    table.insert(m._options_stack, effective_options or {})
end

local function pop_fetch_stack()
    table.remove(m._fetch_stack)
    table.remove(m._options_stack)
end

local function record_graph_node(name, norm_source, caller_name)
    if not m.graph[name] then
        m.graph[name] = {
            name = name,
            source = norm_source,
            requested_by = {},
            dependencies = {},
            exports = {},
            lifted_projects = {}
        }
    else
        if norm_source and not m.graph[name].source then
            m.graph[name].source = norm_source
        end
    end

    local node = m.graph[name]
    if caller_name and not table.contains(node.requested_by, caller_name) then
        table.insert(node.requested_by, caller_name)
    end

    local parent = m._fetch_stack[#m._fetch_stack]
    if parent and parent ~= name and m.graph[parent] then
        if not table.contains(m.graph[parent].dependencies, name) then
            table.insert(m.graph[parent].dependencies, name)
        end
    end

    return node
end

m.matches_pattern_list = matches_pattern_list
m.should_lift_project = should_lift_project
m.prune_excluded_project_links = prune_excluded_project_links
m.restore_lifted_project_links = restore_lifted_project_links
m.apply_additive_targets = apply_additive_targets
m.cascade_parent_options = cascade_parent_options
m.push_fetch_stack = push_fetch_stack
m.pop_fetch_stack = pop_fetch_stack
m.record_graph_node = record_graph_node

function m._execute_fetch(name, source, options, caller_dir)
    local caller_name = (options and options._caller_name) or (#m._fetch_stack > 0 and m._fetch_stack[#m._fetch_stack]) or "host"
    local effective_options = cascade_parent_options(options)

    local CACHE_DIR = path.join(_WORKING_DIR, ".premake", "fetch_cache")
    local target_dir = path.join(CACHE_DIR, name)
    local effective_caller_dir = effective_options.caller_dir or caller_dir or _WORKING_DIR

    local norm_source = normalize_source(source, effective_options, effective_caller_dir)
    record_graph_node(name, norm_source, caller_name)

    if m._sources[name] ~= nil then
        if sources_equal(m._sources[name], norm_source) then
            p.warnOnce("fetch-duplicate-" .. name, "Dependency '%s' has already been fetched; reusing cached exports", name)
            apply_additive_targets(name, effective_options)
            return m.registry[name]
        else
            local res = resolve_semver_conflict(name, m._sources[name], norm_source, effective_options, caller_name)
            apply_additive_targets(name, effective_options)
            return res
        end
    end

    push_fetch_stack(name, effective_options)

    local success, exports_or_err = pcall(function()
        local fetched, script_file_or_err = fetch_sources(name, source, effective_options, target_dir, effective_caller_dir)
        if not fetched then
            error("Failed to fetch source: " .. name .. ": " .. script_file_or_err, 0)
        end

        local dependency_file = script_file_or_err
        if dependency_file and os.isfile(dependency_file) then
            local dep_dir = path.getdirectory(dependency_file)
            local exports = sandboxed_include(name, dependency_file, dep_dir, effective_options, p.api.scope.current)
            m._sources[name] = norm_source

            if m.graph[name] then
                m.graph[name].exports = exports
            end

            return exports
        end
    end)

    pop_fetch_stack()

    if not success then
        error(exports_or_err, 0)
    end

    return exports_or_err
end

local function fetch_fn(name_or_args, source, options)
    local caller_dir = _SCRIPT_DIR

    local in_workspace = p.api.scope.current and p.api.scope.current.class == p.workspace
    if not in_workspace then
        error("fetch() can only be called from a workspace context", 2)
    end

    local dep_name
    local dep_source
    local dep_options

    if type(name_or_args) == "table" then
        local args = name_or_args
        dep_name = args.name
        if type(dep_name) ~= "string" or dep_name:match("^%s*$") then
            error("fetch({ ... }) requires a valid 'name' string field", 2)
        end

        dep_source = {}
        dep_options = {}

        for k, v in pairs(args) do
            if k == "git" or k == "path" or k == "local" or k == "url" then
                dep_source[k] = v
            elseif k ~= "name" then
                dep_options[k] = v
            end
        end

        if type(source) == "table" then
            for k, v in pairs(source) do
                dep_options[k] = v
            end
        end
    elseif type(name_or_args) == "string" then
        dep_name = name_or_args
        if dep_name:match("^%s*$") then
            error("fetch() name cannot be empty", 2)
        end

        if type(source) ~= "table" then
            error("fetch('" .. dep_name .. "') requires a source table as second argument", 2)
        end

        dep_source = source
        dep_options = options or {}
        if type(dep_options) ~= "table" then
            error("fetch('" .. dep_name .. "') options must be a table if provided", 2)
        end
    else
        error("fetch() first argument must be a string (dependency name) or a configuration table", 2)
    end

    return m._execute_fetch(dep_name, dep_source, dep_options, caller_dir)
end

_G.fetch = setmetatable({
    get = m.get,
    graph = m.get_graph,
    registry = m.registry
}, {
    __call = function(self, ...)
        return fetch_fn(...)
    end
})

-- Hook Premake's oven filterBlocks using procedural reflection
p.oven = p.oven or {}

if not p.oven.filterBlocks then
    p.oven.filterBlocks = function(container, context)
        local blocks = {}
        local filter = (context and context.terms) or context or {}

        if container.parent then
            local parent_blocks = p.oven.filterBlocks(container.parent, context)
            for _, blk in ipairs(parent_blocks) do
                table.insert(blocks, blk)
            end
        end

        local cblocks = container.blocks or {}
        local abspath = filter.files
        local basedir

        for _, block in ipairs(cblocks) do
            if abspath and block._basedir and block._basedir ~= basedir then
                basedir = block._basedir
                filter.files = path.getrelative(basedir, abspath)
            end

            if not filter or not block._criteria or p.criteria.matches(block._criteria, filter) then
                table.insert(blocks, block)
            end
        end

        filter.files = abspath
        return blocks
    end
end

p.override(p.configset, "compile", function(base, cset, filter)
    if cset and cset.class and p.oven and p.oven.filterBlocks then
        local result = p.configset.new()
        result.blocks = p.oven.filterBlocks(cset, filter)
        result.compiled = true
        return result
    end
    return base(cset, filter)
end)

p.override(p.configset, "_fetchDirect", function(base, cset, field, filter, ctx, origin)
    if cset and (cset._noinherit or cset.noinherit or cset._is_fetched) then
        local old_parent = cset.parent
        cset.parent = nil
        local val = base(cset, field, filter, ctx, origin)
        cset.parent = old_parent
        return val
    end
    return base(cset, field, filter, ctx, origin)
end)

p.override(p.configset, "_fetchMerged", function(base, cset, field, filter, ctx, origin)
    if cset and (cset._noinherit or cset.noinherit or cset._is_fetched) then
        local old_parent = cset.parent
        cset.parent = nil
        local val = base(cset, field, filter, ctx, origin)
        cset.parent = old_parent
        return val
    end
    return base(cset, field, filter, ctx, origin)
end)

p.override(p.oven, "filterBlocks", function(base, container, context)
    local blocks = base(container, context)

    if not container or not container._is_fetched then
        return blocks
    end

    local raw_inherit = container._fetch_options and container._fetch_options.inherit
    local inherit_all = (raw_inherit == true)
    local inherit_opts = {}

    if type(raw_inherit) == "table" then
        for k, v in pairs(raw_inherit) do
            if type(k) == "number" and type(v) == "string" then
                inherit_opts[v] = true
            else
                inherit_opts[k] = (v == true)
            end
        end
    end

    local isolated_blocks = {}

    local function is_project_block(blk)
        if blk._origin == container then
            return true
        end
        if container._cfgset and blk._origin == container._cfgset then
            return true
        end
        if container.project and blk._origin == container.project then
            return true
        end
        if blk._origin and type(blk._origin) == "table" and blk._origin.name and container.name and blk._origin.name == container.name then
            return true
        end
        return false
    end

    local function is_global_block(blk)
        local root = p.api and p.api.rootContainer and p.api.rootContainer()
        if root and (blk._origin == root or blk._origin == p.api.scope.global) then
            return true
        end
        return false
    end

    for _, blk in ipairs(blocks) do
        -- If the block originated from the project itself, inherited from the dependency workspace, or is a Premake global system block, keep it
        if is_project_block(blk) or blk._inherited_from_wks or is_global_block(blk) then
            table.insert(isolated_blocks, blk)
        else
            -- Block originated from host workspace: filter out build settings via reflection unless opted in
            local sanitized_host_blk = {}
            local has_content = false

            for k, v in pairs(blk) do
                if k:sub(1, 1) == "_" then
                    if k == "_removes" and type(v) == "table" then
                        local sanitized_removes = {}
                        local has_removes = false
                        for rk, rv in pairs(v) do
                            local rf = p.field.get(rk)
                            local is_rem_build_setting = rf and rf.scopes and table.contains(rf.scopes, "config")
                            local should_strip_rem = is_rem_build_setting and not inherit_all and (inherit_opts[rk] ~= true)
                            if not should_strip_rem then
                                sanitized_removes[rk] = rv
                                has_removes = true
                            end
                        end
                        if has_removes then
                            sanitized_host_blk._removes = sanitized_removes
                            has_content = true
                        end
                    else
                        sanitized_host_blk[k] = v
                    end
                else
                    local f = p.field.get(k)
                    local is_build_setting = f and f.scopes and table.contains(f.scopes, "config")

                    local should_strip = is_build_setting
                    if should_strip and (inherit_all or inherit_opts[k] == true) then
                        should_strip = false
                    end

                    if not should_strip then
                        sanitized_host_blk[k] = v
                        has_content = true
                    end
                end
            end

            if has_content then
                table.insert(isolated_blocks, sanitized_host_blk)
            end
        end
    end

    return isolated_blocks
end)

return m