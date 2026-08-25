--
-- src/semver.lua
-- Semantic Versioning (SemVer 2.0.0) parser, comparator & conflict resolution engine.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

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
    for i = 1, myLength do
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

---
-- Parse a Git tag or version string into a SemVer object.
-- Strips leading 'v' or 'V' prefixes if present.
--
-- @param tag_str string: The version string or Git tag.
-- @return table|nil: Parsed SemVer object, or nil if invalid.
---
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

---
-- Determine the effective version resolution policy for a fetch request.
-- CLI flags take precedence over per-call options and global configuration.
--
-- @param options table: Fetch options passed by caller.
-- @return string: "semver" | "latest" | "first" | "error"
---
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

---
-- Retrieve caller script or workspace identity for diagnostic logging.
--
-- @param options table: Fetch options passed by caller.
-- @return string: Caller identifier (e.g. project name or script:line).
---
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

---
-- Format a human-readable summary of a normalized source descriptor.
--
-- @param src table: Normalized source table.
-- @return string: Formatted summary string.
---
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

---
-- Handle non-SemVer source conflicts (different branches, commits, or providers).
--
-- @param name string: Dependency name.
-- @param existing_source table: Currently loaded normalized source.
-- @param new_source table: Newly requested normalized source.
-- @param options table: Fetch options.
-- @param caller_name string: Identity of caller requesting new source.
-- @return table: Existing registered exports.
---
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

---
-- Resolve SemVer version conflicts between existing loaded and newly requested sources.
-- Applies major version boundary checking, minor/patch upgrades, and policy overrides.
--
-- @param name string: Dependency name.
-- @param existing_source table: Currently loaded source.
-- @param new_source table: Newly requested source.
-- @param options table: Fetch options.
-- @param caller_name string: Identity of caller requesting dependency.
-- @return table: Registered exports table for resolved dependency.
---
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

m.semver = semver
m.parse_semver = parse_semver
m.get_effective_policy = get_effective_policy
m.get_caller_identity = get_caller_identity
m.format_source_summary = format_source_summary
m.handle_source_conflict = handle_source_conflict
m.resolve_semver_conflict = resolve_semver_conflict
