fetch("transitive_opt_optout_child", { path = "../transitive_opt_grandchild" }, { group = false })

project "OptOptoutProj"
    kind "StaticLib"
    language "C++"
