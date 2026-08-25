# Premake Fetch Module Documentation

`premake-fetch` is a modern dependency management module for [Premake 5](https://premake.github.io). It provides seamless, declarative dependency fetching from Git repositories, remote HTTP/HTTPS archives (`.zip`, `.tar.gz`, `.tar.xz`, `.tgz`), and local directories directly into your Premake workspace.

---

## Key Features

- **Multi-Source Provider SPI**:
  - **Git**: Shallow clones (`--depth 1`), commit-pinned checkouts, branch/tag synchronization, and recursive submodule handling.
  - **URL / Archives**: Built-in HTTP downloader with platform fallbacks (`curl`, `wget`), multi-format extraction (`.zip`, `.tar.gz`, `.tar.bz2`, `.tar.xz`), SHA256/SHA1/MD5 cryptographic checksum validation, and root directory flattening.
  - **Local Path**: Local directory linking for monorepos and local package development.
- **Sandboxed Execution**: Dependencies run in an isolated global scope preventing accidental pollution of `_G` or the host workspace.
- **Project & Usage Lifting**: Automatically extracts projects and `usage` definitions from dependency workspaces and promotes them to the host workspace.
- **Reflection-Based Configuration Shielding**: Prevents host workspace build flags, compiler definitions, and include directories from leaking into external dependencies (unless opted in via `inherit`).
- **Target Filtering & Additive Unions**: Whitelist (`targets = { ... }`) and blacklist (`exclude = { ... }`) specific projects, with automatic link pruning and additive union resolution across multiple consumers.
- **Transitive DAG & Cycle Detection**: Full dependency graph tracking, cycle detection with formatted error chains, and option cascading (warnings, groups, policies).
- **SemVer Conflict Resolution**: Compares version tags across diamond dependency graphs to select the latest compatible version automatically.
- **CLI Control Flags**: `--fetch-offline`, `--fetch-update`, `--fetch-force`, and `--fetch-clean` for build script automation and CI environments.

---

## Documentation Index

- [Architecture & Design](architecture.md): High-level system architecture, design principles, and Mermaid diagrams.
- [API Reference](api_reference.md): Public `fetch()` DSL API, options table, helper methods, and CLI flags.
- [Source Providers](providers.md): Git, URL/Archive, and Local Path provider SPI details, hashing, and tool fallbacks.
- [Shielding & Lifting](shielding_and_lifting.md): In-depth guide to workspace project lifting, sandbox environments, and reflection-based build setting isolation.

---

## Quick Start Example

```lua
-- premake5.lua
include "path/to/premake-fetch"

workspace "MyEngine"
    configurations { "Debug", "Release" }
    platforms { "x64" }

    -- 1. Fetch a remote Git repository (shallow clone pinned to a tag)
    local graphics_lib = fetch("graphics_lib", {
        git = "https://github.com/example-org/example-repo.git",
        tag = "v1.2.0"
    }, {
        group = "ThirdParty",
        warnings = "Off"
    })

    -- 2. Fetch a remote archive with SHA-256 integrity verification
    local compression_lib = fetch("compression_lib", {
        url = "https://example.com/example/path/archive.zip",
        sha256 = "1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef"
    }, {
        group = "ThirdParty/Compression",
        targets = { "compression_lib" }
    })


    -- 3. Fetch a local path dependency
    local core_utils = fetch("core_utils", {
        path = "../shared/core_utils"
    })

    -- Application project consuming the fetched dependencies
    project "SandboxApp"
        kind "ConsoleApp"
        language "C++"
        targetdir "bin/%{cfg.buildcfg}"
        files { "src/**.cpp" }
        links { "graphics_lib", "compression_lib", "core_utils" }
```
