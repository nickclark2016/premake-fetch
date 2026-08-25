# Source Providers & Provider SPI

`premake-fetch` features an extensible Service Provider Interface (SPI) that decouples dependency source protocols from the core engine.

---

## 1. Provider SPI Interface

New source providers can be registered via `m.register_provider(source_type, definition)`:

```lua
local m = premake.modules.fetch

m.register_provider("custom_provider", {
    -- Match function: returns true if the source table applies to this provider
    match = function(source)
        return source.custom_field ~= nil
    end,

    -- Normalization: returns a standardized source table
    normalize = function(source, options, caller_dir)
        return {
            type = "custom_provider",
            id = source.custom_field
        }
    end,

    -- Equality: compares two normalized source descriptors
    equal = function(a, b)
        return a.id == b.id
    end,

    -- Fetch executor: acquires the dependency files and returns (success, script_file_path)
    fetch = function(name, source, options, target_dir, caller_dir)
        -- download or prepare files
        local script_file = path.join(target_dir, "premake5.lua")
        return true, script_file
    end
})
```

---

## 2. Git Provider (`src/providers/git.lua`)

The Git provider manages remote Git repositories using the system `git` CLI:

- **Shallow Clones**: Defaults to `--depth 1` for fast downloads and minimal bandwidth.
- **Tag Checkouts**: Clones with `--depth 1 --branch <tag>` and performs targeted fetch if already cloned.
- **Branch Tracking**: Shallow clones branches, tracking remotes cleanly.
- **Commit Pinning**: When a full or short commit SHA is specified, performs a shallow sync or targeted commit checkout.
- **Submodules**: Automatically runs `git submodule update --init --recursive --depth 1` unless `submodules = false` is specified.
- **Remote Drift Detection**: Detects if a cached repository's remote URL has changed and cleanly refreshes the local clone.

---

## 3. URL / Remote Archive Provider (`src/providers/url.lua`)

The URL provider downloads and extracts remote archives and standalone scripts:

### Download Fallback Chain

```mermaid
flowchart TD
    Start["Download Request"] --> Builtin{"Premake Built-in http.download Available?"}
    Builtin -->|"Yes"| TryBuiltin["Execute http.download"]
    TryBuiltin -->|"Success"| Extract["Proceed to Extraction"]
    TryBuiltin -->|"Failed"| CheckOS{"Check Host OS"}
    Builtin -->|"No"| CheckOS

    CheckOS -->|"Windows"| WinCurl{"curl Available?"}
    WinCurl -->|"Yes"| RunWinCurl["Execute curl -fSL"]
    WinCurl -->|"No"| WinErr["Throw Fatal Error"]
    RunWinCurl --> Extract

    CheckOS -->|"Linux / macOS / POSIX"| HasWget{"wget Available?"}
    HasWget -->|"Yes"| RunWget["Execute wget -q"]
    HasWget -->|"No"| PosixCurl{"curl Available?"}
    PosixCurl -->|"Yes"| RunPosixCurl["Execute curl -fSL"]
    PosixCurl -->|"No"| PosixErr["Throw Fatal Error"]
    RunWget --> Extract
    RunPosixCurl --> Extract
```

### Archive Extraction Support

| Extension | Windows Extractor Priority | Linux / POSIX Extractor Priority |
| :--- | :--- | :--- |
| `.zip` | 1. Premake `zip.extract`<br>2. `tar -xf`<br>3. PowerShell `Expand-Archive` | 1. Premake `zip.extract`<br>2. `tar -xf`<br>3. `unzip -q` |
| `.tar.gz`, `.tgz` | `tar -xf` | `tar -xf` |
| `.tar.bz2`, `.tbz2` | `tar -xf` | `tar -xf` |
| `.tar.xz`, `.txz` | `tar -xf` | `tar -xf` |
| `.tar` | `tar -xf` | `tar -xf` |

### Cryptographic Checksum Validation

Integrity can be validated using `sha256`, `sha1`, or `md5` fields:
- Computed via `certutil -hashfile <file> <ALG>` on Windows.
- Computed via `sha256sum`, `shasum -a 256`, `sha1sum`, or `md5sum` on Linux/macOS.
- If a checksum mismatch occurs, the downloaded corrupted archive is immediately deleted and a descriptive error is raised.

### Cache Stamp & Auto-Flattening

- **`.fetch_stamp`**: Stores downloaded URL and verified hashes. Future builds instantly reuse extracted directories without hitting network or disk re-extraction.
- **Auto Root Directory Flattening**: Archive distributions containing a single top-level directory (e.g. `package-1.0.0/...`) have their internal contents automatically flattened into the dependency root so `include` and `targetdir` paths remain predictable.


---

## 4. Local Path Provider (`src/providers/path.lua`)

The Path provider handles dependencies residing directly on the filesystem:
- **Relative Path Resolution**: Paths are resolved relative to the calling script file (`_SCRIPT_DIR`).
- **Zero Copying**: Operates directly in-place without duplicating large asset directories.
- **Direct Workspace Linking**: Enables instant changes in dependent sibling repositories.
