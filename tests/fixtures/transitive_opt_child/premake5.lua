-- Child fetches grandchild without specifying group (inherits cascaded parent group)
fetch({ name = "transitive_opt_grandchild", path = "../transitive_opt_grandchild" })

project "OptChildProj"
    kind "StaticLib"
    language "C++"
