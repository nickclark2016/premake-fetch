leak_implicit = "implicit_leaked_value"
_G.leak_explicit = "explicit_leaked_value"

newoption {
    trigger = "sandbox-opt",
    description = "A Premake option registered from sandbox"
}

project "SandboxLeakLib"
    kind "StaticLib"
    language "C++"
    targetdir "bin/%{cfg.buildcfg}"
    files { "src/**.cpp" }
