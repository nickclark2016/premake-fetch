fetch("transitive_opt_child", { path = "../transitive_opt_child" }, { group = "ChildGroup" })

project "OptParentProj"
    kind "StaticLib"
    language "C++"
