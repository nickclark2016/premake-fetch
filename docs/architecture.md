# Architecture & System Design

`premake-fetch` is designed to provide high-performance, modular, and non-intrusive dependency management for Premake 5 build scripts.

---

## 1. High-Level Architecture Overview

The system is structured into modular layers covering the entire dependency lifecycle:

```mermaid
graph TD
    A["premake5.lua (Host Workspace)"] -->|"fetch(name, source, options)"| B["API & Dispatcher (src/api.lua)"]
    B --> C{"DAG & Cycle Detector (src/graph.lua)"}
    C -->|"Cycle Detected"| ERR["Raise Cyclic Error"]
    C -->|"Valid Node"| D["Cache & Stamp Manager (src/fs.lua)"]
    D --> E["Source Provider SPI (src/providers/)"]
    E -->|"git"| F["Git Provider (git.lua)"]
    E -->|"url"| G["URL Provider (url.lua)"]
    E -->|"path"| H["Path Provider (path.lua)"]
    F --> I["Sandbox Runner (src/sandbox.lua)"]
    G --> I
    H --> I
    I --> J["Project & Usage Lifter (src/lifting.lua)"]
    J --> K["Target Whitelist / Blacklist (src/filtering.lua)"]
    K --> L["Configuration Shielding Engine (src/shielding.lua)"]
    L --> M["Overrides & Matrix Mapper (src/overrides.lua)"]
    M --> N["Host Workspace (Projects & Usages Attached)"]
```

---

## 2. End-to-End Fetch Lifecycle

When `fetch(name, source, options)` is invoked within a workspace, it executes the following sequence:

```mermaid
sequenceDiagram
    autonumber
    participant Host as Host Workspace (premake5.lua)
    participant API as Fetch API & Dispatcher
    participant Graph as DAG & Option Cascader
    participant Provider as Source Provider SPI
    participant Sandbox as Sandbox Environment
    participant Lifter as Workspace Lifter & Shielding

    Host->>API: fetch("foo", { git = "...", tag = "1.0" }, { group = "Vendor" })
    API->>Graph: Push fetch stack & cascade parent options
    alt Already Fetched
        Graph-->>API: Existing node found
        API->>API: Deduplicate or resolve SemVer conflict
        API->>Lifter: Apply additive targets (if requested)
        API-->>Host: Return cached exports table
    else First Fetch
        API->>Provider: fetch_sources(name, source, options, target_dir)
        Provider-->>API: OK (script_file = "cache/foo/premake5.lua")
        API->>Sandbox: Create isolated env & run premake5.lua
        Sandbox-->>API: Return script exports & new workspaces
        API->>Lifter: Extract projects & usages from dependency workspace
        Lifter->>Lifter: Apply target filters (whitelist/blacklist)
        Lifter->>Lifter: Sanitize & shield inherited workspace blocks
        Lifter->>Lifter: Apply solution folder overrides & config remapping
        Lifter->>Host: Lift projects & usages into Host Workspace
        API->>Graph: Pop fetch stack & record node in DAG
        API-->>Host: Return final exports table
    end
```

---

## 3. Sandboxing, Project Lifting & Shielding Architecture

Third-party `premake5.lua` files frequently declare their own `workspace`, set global variables, or configure build settings meant only for standalone development. The lifting and shielding pipeline ensures clean integration:

```mermaid
flowchart LR
    subgraph Sandbox ["Isolated Sandbox Environment"]
        Script["Dependency premake5.lua"]
        Env["_G = env (Isolated Scope)"]
        Exports["exports table"]
        DepWks["Dependency Workspace"]
        DepPrj["Dependency Project(s)"]
        DepUsg["Dependency Usage(s)"]
    end

    subgraph Lifter ["Lifting & Shielding Engine"]
        Filter{"Target Filter"}
        Sanitize["Block Reflection & Sanitizer"]
        Shield["Host Config Shielding"]
        Prune["Prune Excluded Links"]
        Remap["Configuration Matrix Remapper"]
    end

    subgraph Host ["Host Workspace"]
        HostWks["Host Workspace"]
        HostPrj["Host Application Projects"]
        HostConfig["Host Configuration Blocks"]
    end

    Script --> Env
    Env --> DepWks
    DepWks --> DepPrj
    DepWks --> DepUsg

    DepPrj --> Filter
    Filter -->|"Passed"| Sanitize
    Filter -->|"Excluded"| Prune
    Sanitize --> Shield
    Shield --> Remap
    Remap --> HostWks

    DepUsg --> HostWks
    DepWks -.->|"Workspace Removed"| DepWks
```

---

## 4. Diamond Dependency & SemVer Conflict Resolution

When multiple dependencies require different versions of a shared transitive dependency, `premake-fetch` resolves versions deterministically:

```mermaid
graph TD
    App["App Workspace"] -->|"fetch('libA')"| LibA["libA (v1.0.0)"]
    App -->|"fetch('libB')"| LibB["libB (v2.0.0)"]
    LibA -->|"fetch('shared_lib', { tag = '1.2.0' })"| Shared1["shared_lib (1.2.0)"]
    LibB -->|"fetch('shared_lib', { tag = '1.4.1' })"| Shared2["shared_lib (1.4.1)"]

    subgraph Resolution ["SemVer Conflict Resolver"]
        Compare{"Compare SemVer (1.2.0 vs 1.4.1)"}
        Shared1 --> Compare
        Shared2 --> Compare
        Policy{"version_policy"}
        Compare --> Policy
        Policy -->|"semver (default)"| Latest["Select Higher Compatible Version: 1.4.1"]
        Policy -->|"first"| First["Keep First Version: 1.2.0"]
        Policy -->|"latest"| Latest
        Policy -->|"exact"| Error["Raise Version Mismatch Error"]
    end

    Latest --> Final["Final DAG Node: shared_lib (1.4.1)"]
```

---

## 5. Design Principles

1. **Non-Intrusive Integration**: `premake-fetch` hooks into Premake 5's public APIs and internal engine via `premake.override` and field reflection (`p.field.get()`), without requiring modifications to Premake core binaries.
2. **Zero Global Leakage**: Sandboxing encapsulates Lua environment tables so `_G` modifications in external scripts cannot corrupt the build script state.
3. **Reproducibility & Offline Support**: Dependencies are cached deterministically with SHA-256 integrity validation and full offline playback.
