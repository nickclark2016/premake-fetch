top_level_var = "top_level"

include "sub_module"

project "SandboxTopProject"
    kind "StaticLib"
    language "C++"
    targetdir "bin/%{cfg.buildcfg}"
