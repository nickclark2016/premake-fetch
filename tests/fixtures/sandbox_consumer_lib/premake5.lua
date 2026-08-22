local producer_exports = fetch.get("sandbox_merged")

exports.consumer_got_version = producer_exports and producer_exports.version
exports.consumer_got_foo = producer_exports and producer_exports.foo

project "SandboxConsumerLib"
    kind "StaticLib"
    language "C++"
