local b_exp = fetch({ name = "transitive_chain_b", path = "../transitive_chain_b" })

exports.msg_a = "from_a"
exports.b_exports = b_exp

project "ChainAProj"
    kind "StaticLib"
    language "C++"
