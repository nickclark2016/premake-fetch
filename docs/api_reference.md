# API Reference

This document provides a comprehensive reference for the Premake Fetch DSL, functions, configuration options, and command-line flags.

---

## 1. Public DSL Functions

### `fetch(name, source, [options])` / `fetch(config_table)`

Fetches, sandboxes, isolates, and lifts a dependency into the currently active workspace.

#### Signatures

```lua
-- Signature 1: Positional Arguments
local exports = fetch(name, source, options)

-- Signature 2: Single Configuration Table
local exports = fetch({
    name = "dependency_name",
    git = "https://github.com/example-org/example-repo.git", -- or path = "...", url = "..."
    tag = "v1.0.0",
    group = "Vendor",
    -- other options
})
```

#### Parameters

- **`name`** `(string)`: Unique dependency identifier across the workspace DAG.
- **`source`** `(table)`: Source descriptor specifying where to obtain the dependency.
- **`options`** `(table, optional)`: Build configuration, filtering, solution grouping, and isolation options.

#### Return Value

- **`exports`** `(table)`: The symbol/module table exported by the dependency (either via `exports.foo = ...` or the script's `return { ... }`).

---

## 2. Source Descriptors (`source`)

### Git Source

```lua
-- Option A: Table with url, branch, tag, or commit
fetch("graphics_lib", {
    git = {
        url = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.0",        -- Git tag name
        -- branch = "main",    -- Git branch name (defaults to default remote branch)
        -- commit = "abc1234", -- Specific git commit SHA (forces exact checkout)
        -- submodules = false  -- Set false to disable recursive submodule sync
    }
})

-- Option B: Flat string or flat keys
fetch("graphics_lib", {
    git = "https://github.com/example-org/example-repo.git",
    tag = "v1.2.0"
})
```

### URL / Archive Source

```lua
fetch("compression_lib", {
    url = "https://example.com/example/path/archive.zip",
    sha256 = "6b81a8ab45e347963d3c8c2fa8ab558e8ee08c49e29a99787e2b17f54c9c7bf5", -- optional integrity checksum
    -- sha1 = "...",
    -- md5 = "...",
    -- headers = { ["Authorization"] = "Bearer token" }
})
```


### Local Path Source

```lua
fetch("core_utils", {
    path = "../shared/core_utils" -- Relative to calling script, or absolute
})
```

---

## 3. Options Table (`options`)

| Option | Type | Description | Default |
| :--- | :--- | :--- | :--- |
| `group` | `string \| false` | Solution folder group path (e.g. `"ThirdParty/Graphics"`). Pass `false` to opt out of parent groups. | Inherits parent group |
| `targets` | `string \| table` | Whitelist of project names or glob patterns (`*`, `?`) to lift into the workspace. | All projects |
| `exclude` | `string \| table` | Blacklist of project names or glob patterns (`*`, `?`) to exclude from lifting. | None |
| `inherit` | `boolean \| table` | Configuration inheritance mask. Set `true` to inherit all host settings, or specify a list of field names `{"defines", "includedirs"}`. | `false` (isolated) |
| `config` | `function(prj)` | Custom callback executed with the lifted project active in scope for project-specific customization. | `nil` |
| `config_map` | `table` | Map host configurations to dependency configurations (e.g. `{ ["Debug-x64"] = "Debug" }`). | `nil` |
| `platform_map` | `table` | Map host platforms to dependency platforms (e.g. `{ ["Win64"] = "x64" }`). | `nil` |
| `warnings` | `string` | Declarative compiler warning level override (`"Off"`, `"Extra"`, `"Default"`, etc.). | `nil` |
| `script` | `string` | Custom Premake script filename within the dependency directory. | `"premake5.lua"` |
| `cache_dir` | `string` | Custom cache directory for this dependency or tree. | `".premake/fetch_cache"` |
| `version_policy` | `string` | SemVer diamond resolution policy (`"semver"`, `"first"`, `"latest"`, `"exact"`). | `"semver"` |
| `strip_components` | `number` | Number of root folder levels to strip when extracting archives. | `1` (auto-flatten) |
| `offline` | `boolean` | Require dependencies to already be present in cache; prevent network access. | `false` |
| `force` / `update` | `boolean` | Bypass cache checks and force redownloading/updating the dependency. | `false` |

---

## 4. Helper API Functions

### `fetch.get(name)`
Retrieves the exports table of a previously fetched dependency.
```lua
local graphics = fetch.get("graphics_lib")
```

### `fetch.graph()`
Returns the global DAG graph table mapping dependency names to node metadata (`requested_by`, `dependencies`, `exports`, `lifted_projects`).
```lua
local dag = fetch.graph()
for name, node in pairs(dag) do
    print(name, "lifted projects:", table.concat(node.lifted_projects, ", "))
end
```

### `fetch.clean_cache([target], [options])`
Purges cached dependencies from disk.
```lua
fetch.clean_cache("graphics_lib") -- Purge single dependency
fetch.clean_cache()               -- Purge entire root fetch cache
```

### `fetch.get_cache_dir([name], [options])`
Returns the absolute path to a dependency's cache folder.
```lua
local dir = fetch.get_cache_dir("graphics_lib")
```

### `fetch.get_cache_root([options])`
Returns the absolute path to the root fetch cache directory.
```lua
local root = fetch.get_cache_root()
```

### `fetch.is_offline([options])`
Returns `true` if offline mode is active via CLI options or options table.

### `fetch.is_force_update(name, [options])`
Returns `true` if force update is enabled for the specified dependency.

---

## 5. Command-Line Options

| Flag | Argument | Description | Example |
| :--- | :--- | :--- | :--- |
| `--fetch-offline` | *(flag)* | Disables all network access; requires dependencies to be cached locally. | `premake5 vs2022 --fetch-offline` |
| `--no-fetch` | *(flag)* | Alias for `--fetch-offline`. | `premake5 vs2022 --no-fetch` |
| `--fetch-update` | `[all \| name]` | Force updates all or specific dependencies from remotes. | `premake5 gmake2 --fetch-update=graphics_lib` |
| `--fetch-force` | `[all \| name]` | Alias for `--fetch-update`. | `premake5 gmake2 --fetch-force` |
| `--fetch-clean` | `[all \| name]` | Purges cache folders before executing dependency resolution. | `premake5 vs2022 --fetch-clean=all` |
| `--fetch-cache-dir` | `<path>` | Customizes root dependency cache directory. | `premake5 vs2022 --fetch-cache-dir=D:/shared_cache` |

