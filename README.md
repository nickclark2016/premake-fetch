# premake-fetch

Dynamic external dependency management, hermetic sandboxing, and workspace lifting for [Premake](https://premake.github.io/).

`premake-fetch` enables Premake build scripts to dynamically declare, retrieve, and configure external dependencies during the project generation phase—eliminating manual git submodules, in-tree vendoring, and synchronization scripts while seamlessly integrating third-party project definitions directly into your workspace.

> [!NOTE]
> This repository serves as a **proof of concept (PoC)** to validate API design, user experience, and dependency resolution behavior before proposing this functionality for integration directly into [premake/premake-core](https://github.com/premake/premake-core).

---

## Documentation Index

Explore the design and reference guides in the [`docs/`](docs/) directory:

* [**Architecture & Mermaid Diagrams**](docs/architecture.md): System architecture, execution lifecycle sequence, sandboxing/lifting engine flow, and SemVer diamond resolution.
* [**API & CLI Reference**](docs/api_reference.md): Complete DSL specification for `fetch()`, source descriptors, options tables, helper methods, and CLI flags.
* [**Source Providers & SPI**](docs/providers.md): Git shallow synchronization, URL downloader fallbacks (`http.download` / `curl` / `wget`), multi-format archive extraction, checksum verification, and extending custom providers.
* [**Workspace Shielding & Lifting**](docs/shielding_and_lifting.md): Technical deep-dive into configuration shielding via reflection (`premake.field.get()`), usage requirement promotion, and additive target filtering.

---

## Key Features

* **Flexible Dependency Sources**: Retrieve remote Git repositories (branches, tags, commits, submodules, shallow clones), download and extract remote archives via HTTP(S) with checksum validation, or reference local filesystem directories directly.
* **Hermetic Host Workspace Shielding**: Host build settings (defines, warnings, toolsets, includedirs, removal rules) do not leak into vendor dependencies by default, preventing third-party build breaks.
* **Granular Setting Inheritance**: Selectively opt-in to inherit specific host settings using array (`{ "defines" }`), dictionary (`{ defines = true }`), or blanket (`inherit = true`) syntax.
* **Matrix Remapping**: Remap upstream configurations (e.g. `RelWithDebInfo`) and platforms (e.g. `Win64`) to host configurations without modifying upstream scripts.
* **Target Whitelisting & Filtering**: Selectively lift specific projects (`targets = { "Core", "Utils*" }`) or prune unneeded projects (`exclude = { "Tests", "Samples" }`), with automatic link pruning and additive union resolution across multiple consumers.
* **Transitive Graphs & SemVer Diamond Resolution**: Resolves nested dependency graphs, detects dependency cycles, cascades parent options, and resolves version conflicts across SemVer ranges (`^1.2.0`, `~1.0.0`, `>=2.0.0`).
* **Cryptographic Integrity Checksums**: Verify downloaded files using SHA-256, SHA-1, or MD5 checksums with automatic corrupt file cleanup.
* **Hierarchical IDE Grouping**: Automatically compose ambient host solution folders, override groups, and internal dependency groups (`group = false` to opt out).
* **Workspace & Usage Lifting**: Automatically lift nested project definitions and workspace usage rules (`usages`) into the host workspace for seamless consumption via `uses`.
* **Isolated Sandboxing & Exports**: Safely expose include directories and build metadata via `exports` tables while preventing global variable pollution.
* **Offline Resilient & Fast**: Uses shallow clones (`--depth 1`), fast-forwards branch updates, and gracefully falls back to local cached checkouts when working offline.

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
require "fetch"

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
                url = "https://github.com/example-org/example-repo.git",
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

    -- 2. Fetch a remote archive over HTTPS with integrity checksum
    local compression_lib = fetch("compression_lib", {
            url = "https://example.com/example/path/archive.tar.gz",
            sha256 = "9a93b2b7dfdac77ceba5a558a580e74667dd6fede4585b91eefb60f03b72df23"
        }, {
            group = "Vendor/Compression"
        })

    -- 3. Fetch a local project on disk
    local local_lib = fetch("local_lib", {
            path = "../shared/local_lib"
        })

    -- 4. Define host application and consume fetched targets & exports
    project "MyApp"
        kind "ConsoleApp"
        language "C++"
        cppdialect "C++20"
        files { "src/**.cpp" }

        -- Consume exported include paths and link against lifted projects
        includedirs { example_lib.include_dir, compression_lib.include_dir, local_lib.include_dir }
        links { "example_lib", "compression_lib", "local_lib" }
```

---

## Calling Conventions

`premake-fetch` supports two flexible calling conventions:

### Multi-Argument Syntax (`name`, `source`, `[options]`)
```lua
local dep = fetch("my-lib", {
        git = { url = "https://github.com/example-org/example-repo.git", tag = "v1.0.0" }
    }, {
        group = "Vendor",
        warnings = "Off",
        inherit = { "defines" }
    })
```

### Single-Table Syntax
```lua
local dep = fetch({
        name = "my-lib",
        git = {
            url = "https://github.com/example-org/example-repo.git",
            tag = "v1.0.0"
        },
        group = "Vendor",
        warnings = "Off",
        inherit = { "defines" }
    })
```

---

## Options Reference

| Option | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `group` | `string` \| `false` | `nil` | Sets or composes the IDE solution folder/group (e.g. `"Vendor"`). Supports hierarchical composition. Pass `false` to opt out of ambient grouping. |
| `warnings` | `string` | `nil` | Overrides compiler warning level for fetched projects (`"Off"`, `"Default"`, `"Extra"`, `"High"`). |
| `inherit` | `boolean` \| `table` | `false` | Controls host workspace build setting inheritance. Defaults to `false` (shielded). Pass `true` for all, or a list/dict for selective fields. |
| `config_map` | `table` | `nil` | Remaps upstream dependency configuration names to host configurations (e.g. `{ ["Release"] = "RelWithDebInfo" }`). |
| `platform_map` | `table` | `nil` | Remaps upstream dependency platform names to host platforms (e.g. `{ ["x64"] = "Win64", ["x86"] = "Win32" }`). |
| `targets` | `string` \| `table` | `nil` | Whitelist of project names or wildcard patterns to lift into workspace (e.g. `{ "core", "utils_*" }`). |
| `exclude` | `string` \| `table` | `nil` | Blacklist of project names or wildcard patterns to exclude from workspace (e.g. `{ "test_*", "sample_*" }`). |
| `script` | `string` | `"premake5.lua"` | Specifies an alternate build script filename within the dependency directory. |
| `submodules` | `boolean` | `true` | Controls recursive Git submodule synchronization. Pass `false` to skip submodule updates. |
| `sha256` | `string` | `nil` | Expected SHA-256 cryptographic checksum for URL source verification. |
| `sha1` | `string` | `nil` | Expected SHA-1 cryptographic checksum for URL source verification. |
| `md5` | `string` | `nil` | Expected MD5 cryptographic checksum for URL source verification. |
| `ignore_checksum`| `boolean` | `false` | When `true`, logs a warning on checksum calculation failure or mismatch instead of throwing an error. |
| `verbose` | `boolean` | `false` | Enables verbose command-line diagnostics and command logging for Git/URL operations. |
| `config` | `function(prj)` | `nil` | Custom callback executed with the project active in scope, allowing arbitrary Premake API configuration. |

---

## Dependency Sources

### 1. Git Repositories

Fetch from remote Git repositories via HTTP(S) or SSH, with full control over refs, submodules, and update policies:

```lua
-- Default remote branch shorthand
fetch("lib_default", {
        git = "https://github.com/example-org/example-repo.git"
    })

-- Track a branch with automated fast-forward updates
fetch("lib_branch", {
        git = {
            url = "https://github.com/example-org/example-repo.git",
            branch = "main"
        }
    })

-- Pin to a release tag
fetch("lib_tag", {
        git = {
            url = "https://github.com/example-org/example-repo.git",
            tag = "v1.2.0"
        }
    })

-- Pin to an exact commit SHA
fetch("lib_commit", {
        git = {
            url = "https://github.com/example-org/example-repo.git",
            commit = "a1b2c3d4e5f678901234567890abcdef12345678"
        }
    })

-- Disable recursive Git submodule synchronization
fetch("lib_no_submodules", {
        git = {
            url = "https://github.com/example-org/example-repo.git",
            branch = "main",
            submodules = false
        }
    })
```

#### Git Engine Highlights:
* **Shallow Clones (`--depth 1`)**: Clones with minimal history depth for rapid downloads and minimal disk overhead.
* **On-Demand Unshallowing**: Automatically unshallows the repository on demand when switching to arbitrary tags or commit SHAs.
* **Fast-Forward Branch Synchronization**: Automatically fetches latest commits from `origin` and fast-forwards `FETCH_HEAD`.
* **Submodule Synchronization**: Repositories containing `.gitmodules` automatically initialize and update submodules recursively (`--depth 1`), unless opted out via `submodules = false`.
* **Offline Resilience**: If the remote origin is unreachable, `premake-fetch` logs a warning and reuses the local cached commit.
* **Remote URL Mismatch Recovery**: If a dependency's remote URL changes, `premake-fetch` safely removes the outdated local cache and performs a clean clone.

---

### 2. HTTP(S) Remote Archives & Direct Scripts

Download standalone scripts or compressed archives over HTTP(S) with automatic extraction and checksum validation:

```lua
-- Direct remote script
fetch("remote_script", {
        url = "https://example.com/example/path/custom_dep.lua"
    })

-- Compressed archive with SHA-256 integrity verification
fetch("compression_lib", {
        url = "https://example.com/example/path/archive.zip",
        sha256 = "9a93b2b7dfdac77ceba5a558a580e74667dd6fede4585b91eefb60f03b72df23"
    })


-- Table syntax with custom HTTP headers
fetch("secure_pkg", {
        url = {
            url = "https://example.com/example/path/package.tar.gz",
            sha256 = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            headers = {
                ["Authorization"] = "Bearer SECRET_TOKEN"
            }
        }
    })

```

#### URL Engine Highlights:
* **Multi-Tier Download Engine**: Uses Premake built-in `http.download`, falling back seamlessly to system `curl` on Windows/POSIX or `wget` on POSIX.
* **Archive Format Support**: Automatically unpacks `.zip`, `.tar.gz`, `.tgz`, `.tar.bz2`, `.tbz2`, `.tar.xz`, `.txz`, and `.tar` archives using built-in `p.zip` / `zip` bindings, native `tar` CLI, system `unzip`, or Windows PowerShell.
* **Automatic Single Root Directory Flattening**: Archive contents nested inside a single root folder (e.g. `package-1.0.0/`) are automatically promoted to the cache root so `premake5.lua` is discovered immediately.

* **Cache Stamping**: Generates `.fetch_stamp` metadata to prevent redundant re-downloads unless the URL or expected checksum changes.

---

### 3. Local Filesystem

Reference local dependencies on disk (ideal for monorepos, sibling directories, or offline development):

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

---

## Core Architecture & Features

### 1. Host Workspace Shielding & Inheritance (`inherit`)

By default, Premake propagates all build settings defined at the `workspace` level (such as `defines`, `warnings`, `fatalwarnings`, `buildoptions`, `toolset`, `includedirs`, and removal rules like `removedefines`) to every project in the workspace. For third-party dependencies, this frequently causes build breaks.

`premake-fetch` automatically **shields** lifted dependency projects by intercepting Premake's oven baking model using reflection (`premake.field.get()`). Host workspace build settings are filtered out of fetched projects by default, while settings defined within the dependency itself and Premake global system blocks remain intact.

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

### 2. Target Whitelisting & Link Pruning (`targets`, `exclude`)

Control which projects from multi-project dependencies are lifted into your workspace:

```lua
-- Only lift the 'core' and 'utils' libraries from a multi-project repository
fetch("monorepo_dep", {
        path = "./vendor/monorepo"
    }, {
        targets = { "core", "utils" },
        exclude = { "*_test", "*_sample" }
    })
```

* **Wildcard Matching**: Supports exact names (`"core"`), glob wildcards (`"plugin_*"`, `"*_static"`), or single strings.
* **Link Pruning**: If lifted project A references excluded project B in `links`, `dependson`, or `uses`, `premake-fetch` safely removes the dead link with an informative warning.
* **Additive Unions Across Consumers**: If Consumer 1 requests `targets = { "A" }` and Consumer 2 requests `targets = { "B" }`, `premake-fetch` additively lifts both `A` and `B` and restores inter-project links.

---

### 3. Transitive Graph & SemVer Diamond Resolution

When dependencies fetch other dependencies, `premake-fetch` tracks the full directed graph:

* **Cycle Detection**: Detects direct cycles (`A -> A`), mutual cycles (`A -> B -> A`), and deep transitive chains (`A -> B -> C -> A`) with clear cycle paths.
* **Parent Option Cascading**: Propagates `group`, `warnings`, `inherit`, `config_map`, and `platform_map` down to nested dependencies unless child dependencies explicitly override them.
* **SemVer Diamond Resolution**: If Dependency A requests `pkg @ ^1.2.0` and Dependency B requests `pkg @ ^1.4.1`, `premake-fetch` selects the highest compatible version (`v1.4.1`) and warns if incompatible major versions are requested.

---

### 4. Configuration & Platform Matrix Remapping (`config_map`, `platform_map`)

Remap external configuration names (e.g. `RelWithDebInfo`, `Development`) and platform names (e.g. `Win64`, `x86_64`) to match your host workspace:

```lua
fetch("engine_dep", {
        path = "./vendor/engine_dep"
    }, {
        config_map = {
            ["Release"] = { "RelWithDebInfo", "MinSizeRel" },
            ["Debug"] = "Development"
        },
        platform_map = {
            ["x64"] = { "Win64", "x86_64" },
            ["x86"] = "Win32"
        }
    })
```

---

### 5. Exports, Registry & Sandboxing

Dependencies can share include paths, compiler flags, and metadata:

```lua
-- Inside dependency premake5.lua:
exports.include_dir = path.join(_SCRIPT_DIR, "include")
exports.version = "2.4.0"

-- In host script:
local my_dep = fetch("my_dep", { path = "./vendor/my_dep" })
project "MyApp"
    includedirs { my_dep.include_dir }

-- Global registry lookup anywhere:
local dep_exports = fetch.get("my_dep")
```

* **Global Namespace Isolation**: Global variable writes inside fetched scripts are trapped in the sandbox and will not leak into the host environment (`_G`).
* **Sandboxed `include()`**: Nested `include()` calls inside fetched scripts inherit the sandbox and maintain isolated `_SCRIPT_DIR` and `_SCRIPT` context.
* **Option Pass-Through**: Custom options passed to `fetch(..., { my_flag = true })` are accessible inside dependency scripts via the table `fetch_options`.

---

## Command-Line Interface (CLI)

`premake-fetch` provides intuitive CLI controls to manage network activity, updates, and caching:

| CLI Option | Description |
| :--- | :--- |
| `--fetch-offline` / `--no-fetch` | Disable network activity; uses cached dependencies or fails if uncached. |
| `--fetch-update` / `--fetch-force` | Force network updates for all dependencies, or specific ones (`--fetch-update=libA,libB`). |
| `--fetch-force-latest` | Force upgrade across major version mismatches in SemVer diamond resolution. |
| `--fetch-clean` | Purge dependency cache directories before executing action (`--fetch-clean` or `--fetch-clean=libA`). |
| `--fetch-cache-dir=PATH` | Override the root cache directory (default: `.premake/fetch_cache`). |

---

## Building & Testing

`premake-fetch` includes comprehensive unit tests and automated compiler/linker build validation suites.

### 1. Unit Tests

Run the fast unit test suite covering API signatures, sandboxing, shielding, overrides, grouping, lifting, and matrix mapping (~1-2s):

```bash
premake5 test
```

To run the complete test suite including real Git shallow synchronizations, submodule checkouts, and archive extractions:

```bash
premake5 test --test-all
```

To run a specific test suite:

```bash
premake5 --test-only=fetch_sandbox test
```

### 2. End-to-End Build Validation

Validate compiler and linker integration by generating project files, compiling test fixtures with MSBuild/make, and executing binary assertions:

```bash
# Default (Visual Studio 2022 on Windows)
premake5 validate-build

# Target a specific registered Premake generator action
premake5 validate-build --action=vs2022
premake5 validate-build --action=vs2026
```

### 3. Continuous Integration (CI)

The repository features a multi-platform GitHub Actions workflow ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) utilizing `Jarod42/install-premake5@v7` across:
* **Windows**: Visual Studio 2022 (`v143`) and Visual Studio 2026 (`v145`), running `premake5 test --test-all` and `premake5 validate-build`.
* **Linux (Ubuntu)**: Full test suite execution (`premake5 test --test-all`).
* **macOS**: Full test suite execution (`premake5 test --test-all`).

---

## Non-Goals

To maintain a clean scope and lightweight core, `premake-fetch` intentionally excludes:

* **Non-Premake Build Systems**: `premake-fetch` will not convert or build external projects using CMake, Meson, MSBuild, or Autotools. External dependencies must provide a Premake script (`premake5.lua` or custom) to be integrated automatically into the workspace.
* **Binary Package Management**: It is not a replacement for binary package managers (such as `vcpkg`, `conan`, `apt`, or `brew`). It focuses on native source and workspace integration.

---

## Contributing & Feedback

As this project is a proof of concept targeting integration into [premake-core](https://github.com/premake/premake-core), feedback, issue reports, and design discussions are welcomed!

## License

This project is licensed under the BSD 3-Clause License. See [LICENSE.txt](LICENSE.txt) for details.
