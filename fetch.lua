--
-- fetch.lua
-- Premake fetch module entry point & orchestrator.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

premake.modules.fetch = premake.modules.fetch or {}
local m = premake.modules.fetch
m._VERSION = "0.1.0"
local p = premake

if newoption then
    newoption {
        trigger = "fetch-force-latest",
        description = "Force upgrade across major version mismatches in fetch dependencies"
    }

    newoption {
        trigger = "fetch-offline",
        description = "Disable all network operations; fail if dependencies are not cached locally"
    }

    newoption {
        trigger = "no-fetch",
        description = "Alias for --fetch-offline"
    }

    newoption {
        trigger = "fetch-update",
        value = "NAME[,NAME...]",
        description = "Force update remote dependencies (all, or comma-separated dependency names)"
    }

    newoption {
        trigger = "fetch-force",
        value = "NAME[,NAME...]",
        description = "Alias for --fetch-update"
    }

    newoption {
        trigger = "fetch-clean",
        value = "NAME[,NAME...]",
        description = "Purge fetch cache (all, or comma-separated dependency names)"
    }

    newoption {
        trigger = "test-all",
        description = "Run all unit tests, including slower network and I/O"
    }

    newoption {
        trigger = "test-only",
        value = "suite[.test]",
        description = "When testing, run only the specified suite or test"
    }
end

if newaction then
    newaction {
        trigger = "fetch-clean",
        description = "Purge premake-fetch cache directories",
        execute = function()
            local target = _OPTIONS and _OPTIONS["fetch-clean"]
            m.clean_cache(target)
        end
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

-- Load submodules via manifest
local manifest = include("src/_manifest.lua")
for _, file in ipairs(manifest) do
    include("src/" .. file)
end

return m