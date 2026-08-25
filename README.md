# premake-fetch

Dynamic external dependency management and workspace integration for [Premake](https://premake.github.io/).

`premake-fetch` enables Premake build scripts to dynamically declare, retrieve, and configure external dependencies during the project generation phase—eliminating manual git submodules and in-tree vendoring while seamlessly integrating third-party project definitions directly into your workspace.

> [!NOTE]
> This repository serves as a **proof of concept (PoC)** to validate API design, user experience, and dependency resolution behavior before proposing this functionality for integration directly into [premake/premake-core](https://github.com/premake/premake-core).

---

## Features

* **Automated Source Retrieval**: Fetch remote Git repositories (branches, tags, commits, submodules, shallow clones) or reference local file system directories directly.
* **Host Workspace Shielding**: Host build settings (defines, warnings, toolsets, includedirs, removal rules) do not leak into vendor dependencies by default, preventing third-party build breaks.
* **Granular Inheritance**: Opt-in selectively to inherit specific host settings using array (`{ "defines" }`), dictionary (`{ defines = true }`), or blanket (`inherit = true`) syntax.
* **Matrix Remapping**: Remap upstream configurations (e.g. `RelWithDebInfo`) and platforms (e.g. `Win64`) to host configurations without modifying upstream scripts.
* **Hierarchical IDE Grouping**: Automatically compose ambient host solution folders, override groups, and internal dependency groups (`group = false` to opt out).
* **Workspace & Usage Lifting**: Automatically lift nested project definitions and workspace usage rules (`usages`) into the host workspace for seamless consumption via `uses`.
* **Isolated Sandboxing & Exports**: Safely expose include directories and build metadata via `exports` tables while preventing global variable pollution.
* **Fast & Offline Resilient**: Uses shallow clones (`--depth 1`), fast-forwards branch updates, and gracefully falls back to local cached checkouts when working offline.

---

## Quickstart

### Installation

Include or require the module in your root `premake5.lua`:

```lua
-- When vendored or included directly:
include "path/to/premake-fetch/fetch"

-- Or when installed as a Premake module:
require "fetch"
```

### Basic Usage

Call `fetch()` inside a `workspace` scope to retrieve external dependencies and link them to your host targets:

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

    -- 1. Fetch a remote Git dependency with options
    local example_lib = fetch("example_lib", {
            git = {
                url = "https://github.com/example/example-lib.git",
                tag = "v1.2.0",
                submodules = true  -- Automatically sync submodules (default: true)
            }
        }, {
            group = "Vendor",     -- Place projects in IDE folder "Vendor"
            warnings = "Off",     -- Suppress compiler warnings in vendor code
            config_map = {        -- Map upstream configuration names to host configurations
                ["Release"] = "RelWithDebInfo"
            }
        })

    -- 2. Fetch a local project on disk
    local local_lib = fetch("local_lib", {
            path = "../shared/local_lib"
        })

    -- 3. Define host application and consume fetched targets & exports
    project "MyApp"
        kind "ConsoleApp"
        language "C++"
        cppdialect "C++20"
        files { "src/**.cpp" }

        -- Consume exported include paths and link against lifted projects
        includedirs { example_lib.include_dir, local_lib.include_dir }
        links { "example_lib", "local_lib" }
```

### Syntax Overview

`premake-fetch` supports two flexible calling conventions:

#### Multi-Argument Syntax (`name`, `source`, `[options]`)
```lua
local dep = fetch("my-lib", {
        git = { url = "https://github.com/example/my-lib.git", tag = "v1.0.0" }
    }, {
        group = "Vendor",
        warnings = "Off",
        inherit = { "defines" }
    })
```

#### Single-Table Configuration Syntax
```lua
local dep = fetch({
        name = "my-lib",
        git = {
            url = "https://github.com/example/my-lib.git",
            tag = "v1.0.0"
        },
        group = "Vendor",
        warnings = "Off",
        inherit = { "defines" }
    })
```

### Options Reference

| Option | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `group` | `string` \| `false` | `nil` | Sets or composes the IDE solution folder/group (e.g. `"Vendor"`). Supports hierarchical composition. Pass `false` to opt out of ambient grouping. |
| `warnings` | `string` | `nil` | Overrides compiler warning level for fetched projects (e.g. `"Off"`, `"Default"`, `"Extra"`, `"High"`). |
| `inherit` | `boolean` \| `table` | `false` | Controls host workspace build setting inheritance. Defaults to `false` (shielded). Pass `true` for all, or a list/table for selective fields. |
| `config_map` | `table` | `nil` | Remaps upstream dependency configuration names to host configurations (e.g. `{ ["Release"] = "RelWithDebInfo" }`). |
| `platform_map` | `table` | `nil` | Remaps upstream dependency platform names to host platforms (e.g. `{ ["x64"] = "x86_64", ["Win32"] = "x86" }`). |
| `script` | `string` | `"premake5.lua"` | Specifies an alternate build script filename within the dependency directory. |
| `submodules` | `boolean` | `true` | Controls recursive Git submodule synchronization. Pass `false` to skip submodule updates. |
| `verbose` | `boolean` | `false` | Enables verbose command-line diagnostics and command logging for Git operations. |
| `config` | `function(prj)` | `nil` | Custom callback executed with the project active in scope, allowing arbitrary Premake API configuration. |

---

## In-Depth Guide

### 1. Dependency Sources

#### Git Repositories

Fetch from remote Git repositories via HTTP(S) or SSH, with full control over refs, submodules, and update policies:

```lua
-- Default remote branch shorthand
fetch("lib_default", {
        git = "https://github.com/example/my-project.git"
    })

-- Track a branch with automated fast-forward updates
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

-- Disable recursive Git submodule synchronization
fetch("lib_no_submodules", {
        git = {
            url = "https://github.com/example/my-project.git",
            branch = "main",
            submodules = false
        }
    })
```

##### Git Engine Highlights:
* **Shallow Clones (`--depth 1`)**: Clones with minimal history depth for rapid downloads and minimal disk overhead.
* **On-Demand Unshallowing**: Automatically unshallows the repository on demand when switching to arbitrary tags or commit SHAs.
* **Fast-Forward Branch Synchronization**: Automatically fetches latest commits from `origin` and fast-forwards `FETCH_HEAD`.
* **Submodule Synchronization**: Repositories containing `.gitmodules` automatically initialize and update submodules recursively (`--depth 1`), unless opted out via `submodules = false`.
* **Offline Resilience**: If the remote origin is unreachable, `premake-fetch` logs a single non-fatal warning and seamlessly reuses the local cached commit.
* **Remote URL Mismatch Recovery**: If a dependency's remote URL changes, `premake-fetch` safely removes the outdated local cache and performs a clean clone.

#### Local File System

Reference local dependencies on disk (ideal for monorepos, sibling directories, or offline local development):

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

Paths are automatically resolved relative to the calling script's directory (`_SCRIPT_DIR`), supporting both relative and absolute paths.

#### HTTP(S) Archives *(Planned)*

```lua
fetch("my-project", {
        url = "https://example.com/releases/my-project-1.0.0.zip"
    })
```

---

### 2. Host Workspace Shielding & Setting Inheritance (`inherit`)

By default, Premake propagates all build settings defined at the `workspace` level (such as `defines`, `warnings`, `fatalwarnings`, `buildoptions`, `toolset`, `includedirs`, and removal rules like `removedefines`) to every project in the workspace. For external third-party dependencies, this frequently leads to compilation breaks.

`premake-fetch` automatically **shields** lifted dependency projects by intercepting Premake's oven baking model using reflection. Host workspace build settings are filtered out of fetched projects by default, while settings defined within the dependency itself and Premake global system blocks remain fully intact.

#### Granular Opt-In Inheritance

If a dependency requires specific host workspace settings, you can opt-in selectively:

```lua
workspace "MyWorkspace"
    configurations { "Debug", "Release" }
    defines { "SHARED_API_VERSION=2", "HOST_STRICT_DEF=1" }
    includedirs { "host/shared_includes" }
    toolset "clang"
    warnings "Extra"
    fatalwarnings { "All" }
    removedefines { "VENDOR_CUSTOM_FLAG=1" }

    -- 1. Default (Fully Shielded): Does not inherit any host build settings or removals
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

### 3. Solution Folders & Hierarchical Grouping (`group`)

`premake-fetch` intelligently manages IDE solution folders across three distinct layers:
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

The host workspace's active group scope is isolated during dependency execution and restored cleanly afterwards.

---

### 4. Configuration & Platform Matrix Remapping (`config_map`, `platform_map`)

External libraries frequently use different configuration names (e.g. `RelWithDebInfo`, `MinSizeRel`, `Development`, `Shipping`) or platform names (e.g. `Win64`, `x86_64`, `x86`, `ARM`) than your host workspace (`Debug`, `Release`, `x64`).

`config_map` and `platform_map` rewrite filter criteria across all dependency project blocks, supporting simple filters, composite `or` expressions, negated filters (`not ...`), multi-value lists, and case-insensitive matching:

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

When baked, filter blocks matching `configurations:RelWithDebInfo` or `platforms:Win64` seamlessly bind to your host workspace's `Release` and `x64` configurations, and unmapped filter blocks (e.g. `system:windows`) are preserved untouched.

---

### 5. Declarative Compiler Warnings, Project Overrides & Tagging

#### Compiler Warnings (`warnings`)
Override compiler warnings for third-party dependencies without modifying upstream scripts:

```lua
fetch("third_party_lib", {
        path = "./vendor/third_party_lib"
    }, {
        warnings = "Off"  -- Can be "Off", "Default", "Extra", or "High"
    })
```

#### Custom Project Callbacks (`config`)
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

#### Project Tagging & Filtering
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

### 6. Workspace Lifting & Sanitization Architecture

When `fetch()` includes a dependency:

1. **Reflection-Based Workspace Field Sanitization**:
   If the dependency script defines a `workspace`, Premake reflection inspects all declared fields. Workspace-only container properties (`location`, `filename`, `startproject`, `defaultplatform`, `configurations`, `platforms`) are stripped, while valid build settings (defines, flags, includedirs) are cleanly transferred to member project blocks with provenance metadata (`_inherited_from_wks = true`).
2. **Workspace Usage Rule Lifting**:
   Usage requirements defined on the dependency workspace (`workspace.usages`) are automatically lifted and registered into the host workspace, enabling host projects to consume them via `uses { "UsageName" }`. Host usage definitions are preserved in the event of name collisions.
3. **Bare Project Lifting**:
   Projects defined directly without an enclosing `workspace` container are automatically detected, lifted into the host workspace, and configured.
4. **Container Cleanup**:
   Temporary workspaces created during dependency execution are purged from Premake's global registry (`p.api.rootContainer().workspaces`), and the active container and group scopes are restored to the host workspace.

---

### 7. Exports, Registry & Sandboxing

Dependencies can share include paths, compiler flags, and metadata with the host script or other dependencies.

#### In the Dependency (`premake5.lua`):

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

#### In the Host Script / Consumers:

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

#### Sandboxing & Option Pass-Through:
* **Global Isolation**: Accidental global variable assignments within fetched scripts are trapped in the sandbox and will not leak into the host environment (`_G`).
* **Sandboxed `include()`**: Nested `include()` calls inside fetched scripts automatically inherit the sandbox and maintain isolated `_SCRIPT_DIR` and `_SCRIPT` context.
* **Option Access**: Custom options passed to `fetch(..., { my_flag = true })` are accessible inside the dependency script via the global table `fetch_options`.
* **API Registration**: Premake registrations such as `newoption` or custom actions defined in dependencies safely propagate to Premake's global registry.
* **Deduplication & Conflict Detection**: Fetching the same dependency with identical source parameters reuses cached exports with a single warning. Fetching the same dependency name with conflicting sources throws an error.

---

### 8. Git Execution Engine & Diagnostics

`premake-fetch` features a centralized, robust Git execution subsystem (`git_exec`):

* **Cross-Platform Argument Escaping (`git_quote_arg`)**: Accurately escapes spaces, quotes, and metacharacters for both Windows (`cmd.exe`) and POSIX shells.
* **Actionable Error Diagnostics**: Captures combined `stdout` and `stderr` output with atomic exit status checks, formatting clear diagnostic reports on failed git commands.
* **Windows Lock Handling (`force_rmdir`)**: Handles Windows file-locking, read-only attributes, and hidden `.git` metadata with platform attribute reset and retry loops.
* **Verbose Diagnostics**: Run Premake with `--verbose` or set `verbose = true` to log every Git command and its output.

---

## Status & Roadmap

- [x] **Git Repositories**
  - [x] Cloning remote Git repositories
  - [x] Default branch tracking (`git = "url"` or `git = { url = "..." }`)
  - [x] Branch tracking & fast-forward synchronization (`branch`)
  - [x] Tag tracking & switching (`tag`)
  - [x] Commit SHA pinning & switching (`commit`)
  - [x] Shallow clones (`--depth 1`) with on-demand unshallowing
  - [x] Recursive Git submodule synchronization (`submodules`)
  - [x] Submodule opt-out (`submodules = false`)
  - [x] Offline fallback with cached repositories
  - [x] Remote URL mismatch recovery & clean clone
  - [x] Cross-platform argument escaping & actionable error diagnostics
- [x] **Local File System**
  - [x] Local directory path references (`path` / `local`)
  - [x] Direct Lua script file targeting
  - [x] Custom script selection (`script = "custom.lua"`)
  - [x] Relative path resolution relative to calling script (`_SCRIPT_DIR`)
- [ ] **HTTP(S) Archives**
  - [ ] Downloading `.zip` archives over HTTP(S)
  - [ ] Extracting archive files into dependency cache
- [x] **Premake Workspace Integration & Shielding**
  - [x] Sandboxed inclusion of fetched `premake5.lua`
  - [x] Global namespace isolation (traps accidental global variable leaks)
  - [x] Reflection-based workspace field stripping & sanitization
  - [x] Procedural host workspace build setting shielding (prevents host flags/defines from leaking into vendor projects)
  - [x] Granular workspace setting inheritance (`inherit`)
  - [x] Host removal rule shielding (`removedefines`, etc.)
  - [x] Workspace usage rule and requirements lifting (`usages`)
  - [x] Bare project lifting & configuration
  - [x] Dependency caching (`.premake/fetch_cache/`)
  - [x] Deduplication of identical dependencies across projects
- [x] **Exports & Registry System**
  - [x] Dependency `exports` table and script return values
  - [x] Global registry lookup via `fetch.get(name)` / `premake.modules.fetch.get(name)`
  - [x] Cross-dependency export consumption & nested `fetch()` calls
  - [x] Host option pass-through (`fetch_options`)
  - [x] Sandboxed `include()` with script directory isolation
- [x] **Configuration Overrides & Matrix Mapping**
  - [x] Solution folder / group assignment & hierarchical composition (`group`)
  - [x] Solution folder grouping opt-out (`group = false`)
  - [x] Declarative compiler warning overrides (`warnings`)
  - [x] Configuration matrix remapping (`config_map`)
  - [x] Platform matrix remapping (`platform_map`)
  - [x] Custom project configuration callbacks (`config = function(prj) ... end`)
  - [x] Automatic project tagging (`fetched`, `dependency:<name>`)
- [x] **Test & Validation Suite**
  - [x] Unit test suite (`premake5 test`)
  - [x] End-to-end build & execution validation (`premake5 validate-build`)

---

## Non-Goals

To maintain a clean scope and lightweight core, `premake-fetch` intentionally excludes:

* **Non-Premake Build Systems**: `premake-fetch` will not attempt to wrap, convert, or build external projects using CMake, Meson, MSBuild, Autotools, or arbitrary custom build systems. External dependencies must provide a Premake script (`premake5.lua` or custom) to be integrated automatically into the workspace.
* **Universal Package Management**: It is not a replacement for full-fledged binary package managers (such as `vcpkg`, `conan`, `apt`, or `brew`). It does not intend to support every possible artifact host, binary registry, or proprietary source distribution protocol.

---

## Building & Testing

`premake-fetch` includes comprehensive unit tests and end-to-end compiler/linker validation suites.

### 1. Unit Tests

Run the fast suite of unit tests verifying API signatures, git execution, sandboxing, overrides, shielding, grouping, field stripping, lifting patterns, and matrix mapping (~1-2 seconds):

```bash
premake5 test
```

To run the complete test suite including slower Git synchronization, Git provider integration, and URL/archive extraction tests:

```bash
premake5 test --test-all
```

To run a specific test suite:

```bash
premake5 --test-only=fetch_sandbox test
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
