# premake-fetch

`premake-fetch` is a module for [Premake](https://premake.github.io/) that enables build scripts to dynamically declare and fetch external dependencies during the project generation phase.

Instead of requiring developers to manually vendor third-party libraries in-tree or manage complex Git submodules, `premake-fetch` automatically retrieves external sources and incorporates their Premake project definitions directly into your workspace.

> [!NOTE]
> This repository serves as a **proof of concept (PoC)** to validate API design, user experience, and dependency resolution behavior before proposing this functionality for integration directly into [premake/premake-core](https://github.com/premake/premake-core).

---

## Progress Checklist

- [x] **Git Repositories**
  - [x] Cloning remote Git repositories
  - [x] Branch tracking (`branch`)
  - [x] Tag tracking (`tag`)
  - [x] Commit SHA pinning (`commit`)
- [x] **Local File System**
  - [x] Local directory path references (`path` / `local`)
  - [x] Direct Lua script file targeting
  - [x] Custom script selection (`script = "custom.lua"`)
- [ ] **HTTP(S) Archives**
  - [ ] Downloading `.zip` archives over HTTP(S)
  - [ ] Extracting archive files into dependency cache
- [x] **Premake Workspace Integration & Shielding**
  - [x] Sandboxed inclusion of fetched `premake5.lua`
  - [x] Global namespace isolation (traps accidental global variable leaks)
  - [x] Reflection-based workspace field stripping & sanitization
  - [x] Procedural host workspace build setting shielding (prevents host flags/defines from leaking into vendor projects)
  - [x] Granular workspace setting inheritance (`inherit`)
  - [x] Workspace usage rule and requirements lifting (`usages`)
  - [x] Dependency caching (`.premake/fetch_cache/`)
  - [x] Deduplication of identical dependencies across projects
- [x] **Exports & Registry System**
  - [x] Dependency `exports` table and script return values
  - [x] Global registry lookup via `fetch.get(name)` / `premake.modules.fetch.get(name)`
  - [x] Cross-dependency export consumption
  - [x] Host option pass-through (`fetch_options`)
- [x] **Configuration Overrides & Matrix Mapping**
  - [x] Solution folder / group assignment & hierarchical composition (`group`)
  - [x] Declarative compiler warning overrides (`warnings`)
  - [x] Configuration matrix remapping (`config_map`)
  - [x] Platform matrix remapping (`platform_map`)
  - [x] Custom project configuration callbacks (`config = function(prj) ... end`)
  - [x] Automatic project tagging (`fetched`, `dependency:<name>`)
- [x] **Test & Validation Suite**
  - [x] Unit test suite (`premake5 test`)
  - [x] End-to-end build & execution validation (`premake5 validate-build`)

---

## Key Goals & Motivation

* **Automated Dependency Management**: Declare external dependencies directly within Premake build scripts.
* **No In-Tree Vendoring**: Keep repository sizes lean without committing third-party source trees into your main project repository.
* **Submodule Alternative**: Avoid git submodule friction, detached HEAD states, and recursive sync headaches across different developer environments.
* **Seamless Workspace Integration**: Fetched dependencies containing a `premake5.lua` script have their project definitions automatically lifted into the active host workspace.
* **Host Workspace Shielding**: Host workspace build settings (defines, flags, warnings, toolsets, includedirs) do not accidentally leak into third-party dependencies, preventing vendor compilation breaks.
* **Granular Inheritance Control**: Dependencies can selectively opt-in to inherit specific host settings (or all) via `inherit = { ... }` or `inherit = true`.
* **Matrix Remapping**: Map mismatched dependency configurations (e.g. `RelWithDebInfo`, `Development`) and platforms (e.g. `Win64`, `x86_64`) into host configurations without altering upstream scripts.
* **Hierarchical Grouping**: Intelligently compose ambient host solution folders, override groups, and internal dependency groups into clean IDE folder hierarchies.
* **Usage Rule Lifting**: Automatically lift dependency workspace usage rules into the host workspace for seamless consumption via `uses`.
* **Sandboxed & Safe**: Dependencies execute within an isolated environment, preventing accidental global variable pollution while preserving options and API registrations.

---

## Target Support

`premake-fetch` targets clean, lightweight support for the primary methods developers use to distribute C/C++ source dependencies:

* **Git Repositories**: Fetch repositories via HTTP(S) or SSH, with support for tracking specific branches, release tags, or exact commit hashes.
* **Local File System**: Reference local paths, sibling directories, or specific `.lua` scripts for rapid local development and offline workflows.
* **HTTP(S) Archives** *(Planned)*: Download and extract archived source distributions (`.zip`, etc.) over secure HTTPS connections.

---

## Non-Goals

To maintain a clean scope and lightweight core, `premake-fetch` intentionally excludes:

* **Non-Premake Build Systems**: `premake-fetch` will not attempt to wrap, convert, or build external projects using CMake, Meson, MSBuild, Autotools, or arbitrary custom build systems. External dependencies must provide a Premake script (`premake5.lua` or custom) to be integrated automatically into the workspace.
* **Universal Package Management**: It is not a replacement for full-fledged system package managers (such as `vcpkg`, `conan`, `apt`, or `brew`). It does not intend to support every possible artifact host, binary registry, or proprietary source distribution protocol.

---

## Installation & Setup

Include or require the module in your root `premake5.lua`:

```lua
-- When vendored or included directly:
include "path/to/premake-fetch/fetch"

-- Or when installed as a Premake module:
require "fetch"
```

---

## Quickstart Example

Call `fetch()` inside a `workspace` scope to pull in dependencies and consume their exported metadata and lifted project targets:

```lua
include "path/to/premake-fetch/fetch"

workspace "MyApplication"
    configurations { "Debug", "Release" }
    platforms { "x64" }
    defaultplatform "x64"
    architecture "x86_64"

    -- Host build settings (shielded from dependencies by default)
    defines { "APP_STRICT_MODE=1" }
    fatalwarnings { "All" }
    warnings "Extra"

    -- Fetch a dependency from Git with options
    local example_lib = fetch("example_lib", {
            git = {
                url = "https://github.com/example/example-lib.git",
                tag = "v1.2.0"
            }
        }, {
            group = "Vendor",     -- Place in IDE folder "Vendor"
            warnings = "Off",     -- Suppress compiler warnings in vendor code
            config_map = {        -- Map upstream configuration names to host configurations
                ["Release"] = "RelWithDebInfo"
            }
        })

    project "MyApp"
        kind "ConsoleApp"
        language "C++"
        cppdialect "C++20"
        files { "src/**.cpp" }
        
        -- Use exported include directory and link against the lifted project
        includedirs { example_lib.include_dir }
        links { "example_lib" }
```

---

## API & Usage Syntax

`premake-fetch` supports two flexible calling conventions:

### 1. Multi-Argument Syntax (`name`, `source`, `[options]`)

```lua
local dep = fetch("my-lib", {
        git = { url = "https://github.com/example/my-lib.git", branch = "main" }
    }, {
        group = "Vendor",
        warnings = "Off",
        inherit = { "defines" }
    })
```

### 2. Single-Table Configuration Syntax

```lua
local dep = fetch({
        name = "my-lib",
        git = {
            url = "https://github.com/example/my-lib.git",
            branch = "main"
        },
        group = "Vendor",
        warnings = "Off",
        inherit = { "defines" }
    })
```

---

## Dependency Sources

### 1. Git Repositories

Fetch from a remote Git repository by branch, tag, or specific commit:

```lua
-- Track a specific branch
fetch("lib_branch", {
        git = {
            url = "https://github.com/example/my-project.git",
            branch = "main"
        }
    })

-- Pin to a release tag
fetch("lib_tag", {
        git = {
            url = "https://github.com/example/my-project.git",
            tag = "v1.2.0"
        }
    })

-- Pin to an exact commit SHA
fetch("lib_commit", {
        git = {
            url = "https://github.com/example/my-project.git",
            commit = "a1b2c3d4e5f678901234567890abcdef12345678"
        }
    })
```

### 2. Local File System

Reference a local dependency on disk (ideal for monorepos, sibling directories, or offline development):

```lua
-- Directory containing premake5.lua (relative to calling script)
fetch("my_local_lib", {
        path = "../my_local_lib"
    })

-- Using 'local' key alias
fetch("my_local_lib", {
        ["local"] = "../my_local_lib"
    })

-- Targeting a custom Premake script inside the directory
fetch("custom_script_lib", {
        path = "../my_local_lib"
    }, {
        script = "custom_build.lua"
    })

-- Directly referencing a standalone script file
fetch("direct_file_lib", {
        path = "../scripts/standalone_project.lua"
    })
```

### 3. HTTP(S) Archives *(Planned)*

```lua
fetch("my-project", {
        url = "https://example.com/releases/my-project-1.0.0.zip"
    })
```

---

## Configuration Overrides & Options

`premake-fetch` provides deep control over how fetched projects are organized, configured, and shielded within the host workspace:

| Option | Type | Description |
| :--- | :--- | :--- |
| `group` | `string` \| `false` | Sets or composes the IDE solution folder/group (e.g. `"Vendor"`). Supports hierarchical composition. Set to `false` to opt out of grouping. |
| `warnings` | `string` | Sets compiler warning level for the fetched projects (e.g. `"Off"`, `"Extra"`, `"Default"`). |
| `inherit` | `boolean` \| `table` | Controls host workspace build setting inheritance. Defaults to `false` (shielded). Pass `true` to inherit all host settings, or a list/table to inherit specific fields. |
| `config_map` | `table` | Remaps upstream dependency configuration names to host configurations (e.g. `{ ["Release"] = "RelWithDebInfo" }`). |
| `platform_map` | `table` | Remaps upstream dependency platform names to host platforms (e.g. `{ ["x64"] = "x86_64", ["Win32"] = "x86" }`). |
| `script` | `string` | Specifies an alternate build script filename (defaults to `"premake5.lua"`). |
| `config` | `function(prj)` | Custom callback executed with the project active in scope, allowing arbitrary Premake API calls. |

---

### 1. Host Workspace Shielding & Setting Inheritance (`inherit`)

By default, Premake propagates all build settings defined at the `workspace` level (such as `defines`, `warnings`, `fatalwarnings`, `buildoptions`, and `toolset`) to every project in the workspace. For external third-party dependencies, this often causes build failures (e.g. when the host enables strict `/WX` warnings or host-specific preprocessor macros).

`premake-fetch` automatically **shields** lifted dependency projects by intercepting Premake's oven baking model using reflection. Host workspace build settings are filtered out of fetched projects by default, while settings defined within the dependency itself and Premake global system blocks are fully preserved.

#### Granular Opt-In Inheritance

If a dependency needs specific host workspace settings, you can opt-in selectively:

```lua
workspace "MyWorkspace"
    configurations { "Debug", "Release" }
    defines { "SHARED_API_VERSION=2", "HOST_STRICT_DEF=1" }
    includedirs { "host/shared_includes" }
    toolset "clang"
    warnings "Extra"
    fatalwarnings { "All" }

    -- 1. Default (Fully Shielded): Does not inherit any host build settings
    fetch("mock_lib", { path = "./vendor/mock_lib" })

    -- 2. Granular Inheritance (Array Syntax): Only inherits 'defines' and 'includedirs'
    fetch("shared_lib", {
            path = "./vendor/shared_lib"
        }, {
            inherit = { "defines", "includedirs" }
        })

    -- 3. Granular Inheritance (Dictionary Syntax): Selective boolean flags
    fetch("another_lib", {
            path = "./vendor/another_lib"
        }, {
            inherit = {
                defines = true,
                toolset = true,
                warnings = false,
                fatalwarnings = false
            }
        })

    -- 4. Inherit All: Inherit all host workspace build settings
    fetch("in_tree_module", {
            path = "./modules/in_tree_module"
        }, {
            inherit = true
        })
```

---

### 2. Solution Folders & Hierarchical Grouping (`group`)

`premake-fetch` intelligently handles IDE solution folders across three distinct layers:
1. **Ambient Host Group**: An active `group` block in the host script enclosing the `fetch()` call.
2. **Override Group**: The `group` option supplied in `fetch(..., { group = "..." })`.
3. **Internal Dependency Group**: Groups declared inside the dependency's own `premake5.lua`.

These layers compose hierarchically with automatic slash normalization:

```lua
workspace "MyWorkspace"
    -- Ambient group in host script
    group "Dependencies"
        -- Composes: "Dependencies" + "Vendor" -> "Dependencies/Vendor"
        -- (Internal projects like "Core" become "Dependencies/Vendor/Core")
        fetch("tempest", {
                path = "./vendor/tempest"
            }, {
                group = "Vendor"
            })

        -- Opt-out: leaves dependency's internal groups untouched without ambient prefix
        fetch("legacy_lib", {
                path = "./vendor/legacy_lib"
            }, {
                group = false
            })
    group "" -- Reset host group
```

The host workspace's active group scope is isolated during dependency execution and seamlessly restored afterwards.

---

### 3. Configuration & Platform Matrix Remapping (`config_map`, `platform_map`)

External libraries frequently use different configuration names (e.g. `RelWithDebInfo`, `MinSizeRel`, `Development`, `Shipping`) or platform names (e.g. `Win64`, `x86_64`, `x86`, `ARM`) than your host workspace (`Debug`, `Release`, `x64`).

`config_map` and `platform_map` automatically rewrite filter criteria across all project blocks, supporting simple filters, composite `or` expressions, negated filters (`not ...`), and multi-value lists:

```lua
fetch("engine_dep", {
        path = "./vendor/engine_dep"
    }, {
        config_map = {
            -- Map host 'Release' to upstream 'RelWithDebInfo' or 'MinSizeRel'
            ["Release"] = { "RelWithDebInfo", "MinSizeRel" },
            -- Map host 'Debug' to upstream 'Development'
            ["Debug"] = "Development"
        },
        platform_map = {
            -- Map host 'x64' to upstream 'Win64' or 'x86_64'
            ["x64"] = { "Win64", "x86_64" },
            -- Map host 'x86' to upstream 'Win32'
            ["x86"] = "Win32"
        }
    })
```

When baked, filter blocks matching `configurations:RelWithDebInfo` or `platforms:Win64` seamlessly bind to your host workspace's `Release` and `x64` configurations.

---

### 4. Declarative Compiler Warnings (`warnings`)

Suppress or enforce compiler warnings for third-party dependencies without modifying their source code:

```lua
fetch("third_party_lib", {
        path = "./vendor/third_party_lib"
    }, {
        warnings = "Off"  -- Can be "Off", "Default", "Extra", or "High"
    })
```

---

### 5. Custom Configuration Callbacks (`config`)

Execute arbitrary Premake code scoped to each lifted project:

```lua
fetch("vendor_lib", {
        path = "./vendor/vendor_lib"
    }, {
        group = "ThirdParty/Libs",
        warnings = "Off",
        config = function(prj)
            defines { "VENDOR_CUSTOM_FLAG=1", "DISABLE_UNNEEDED_FEATURE" }
            includedirs { "custom/extra/includes" }
        end
    })
```

---

### 6. Project Tagging & Filtering

Every project lifted by `premake-fetch` is automatically assigned the following tags in `prj.tags`:
* `"fetched"`
* `"dependency:<name>"` (e.g. `"dependency:example_lib"`)

You can apply Premake filters targeting all fetched dependencies or specific ones:

```lua
filter { "tags:fetched" }
    fatalwarnings "Off"

filter { "tags:dependency:example_lib" }
    defines { "EXAMPLE_STATIC_DEFINE" }
filter {}
```

---

## Workspace Lifting & Sanitization Architecture

When `fetch()` includes a dependency:

1. **Reflection-Based Workspace Field Sanitization**:
   If the dependency script defines a `workspace`, Premake reflection inspects all declared fields. Workspace-only container properties (`location`, `filename`, `startproject`, `defaultplatform`, `configurations`, `platforms`) are stripped, while valid build settings (defines, flags, includedirs) are cleanly transferred to member projects.
2. **Workspace Usage Rule Lifting**:
   Usage requirements defined on the dependency workspace (`workspace.usages`) are automatically lifted and registered into the host workspace, enabling host projects to consume them via `uses { "UsageName" }`.
3. **Container Cleanup**:
   Temporary workspaces created during dependency execution are purged from Premake's global registry, and the active container is restored to the host workspace.

---

## Exports & Registry System

Dependencies can share include paths, compiler flags, and metadata with the host script or other dependencies.

### In the Dependency (`premake5.lua`):

A fetched script can populate the sandboxed `exports` table or return a table:

```lua
-- Method A: Assigning to exports
exports.include_dir = path.join(_SCRIPT_DIR, "include")
exports.version = "2.4.0"

-- Method B: Returning a table
return {
    include_dir = path.join(_SCRIPT_DIR, "include"),
    version = "2.4.0"
}
```

### In the Host Script / Consumers:

```lua
-- 1. Direct return from fetch()
local my_dep = fetch("my_dep", {
        path = "./vendor/my_dep"
    })
print("Fetched version: " .. my_dep.version)

project "MyApp"
    includedirs { my_dep.include_dir }

-- 2. Global registry lookup (available across any script)
local dep_exports = fetch.get("my_dep")
-- (or via premake.modules.fetch.get("my_dep"))
```

### Sandboxing & Option Pass-Through

* **Global Isolation**: Accidental global variable assignments within fetched scripts are trapped in the sandbox and will not leak into the host environment.
* **Option Access**: Custom options passed to `fetch(..., { my_flag = true })` are accessible inside the dependency script via the global table `fetch_options`.
* **API Registration**: Premake registrations such as `newoption` or custom actions defined in dependencies safely propagate to Premake's global registry.

---

## Running Tests

`premake-fetch` includes comprehensive unit tests and end-to-end compiler/linker validation suites.

### 1. Unit Tests

Run the full suite of unit tests verifying API signatures, sandboxing, overrides, shielding, grouping, and matrix mapping:

```bash
premake5 test
```

### 2. End-to-End Build Validation

Generate project files, compile test fixtures with MSBuild, and execute the resulting C and C++ test binaries:

```bash
premake5 validate-build
```

---

## Contributing & Feedback

As this project is a proof of concept targeting integration into [premake-core](https://github.com/premake/premake-core), feedback, issue reports, and design discussions are highly welcomed!

## License

This project is licensed under the BSD 3-Clause License. See [LICENSE.txt](LICENSE.txt) for details.

