local inner = fetch({ name = "sandbox_chained_inner", path = "../sandbox_exports_lib" })

exports.inner_version = inner.version

project "SandboxChainedOuter"
    kind "StaticLib"
    language "C++"
