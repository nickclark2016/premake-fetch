exports.foo = "bar"
exports.keep = "intact"

project "SandboxMergedExportsLib"
    kind "StaticLib"
    language "C++"

return {
    version = "2.0",
    foo = "override"
}
