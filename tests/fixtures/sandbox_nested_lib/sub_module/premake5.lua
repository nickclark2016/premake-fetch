nested_var = "nested_value"

project "SandboxNestedProject"
    kind "StaticLib"
    language "C++"
    targetdir "bin/%{cfg.buildcfg}"
