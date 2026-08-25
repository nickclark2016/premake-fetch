--
-- tests/test_integrity_checksums.lua
-- Unit tests for SHA256, SHA1, and MD5 cryptographic integrity checksum verification.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local suite = test.declare("fetch_integrity_checksums")

local p = premake
local m = premake.modules.fetch

local _orig_http = nil
local _orig_execute = nil
local _orig_outputof = nil
local _orig_isfile = nil
local _orig_isdir = nil
local _orig_mkdir = nil
local _orig_rmdir = nil
local _orig_remove = nil
local _orig_ishost = nil
local _orig_warnOnce = nil
local _orig_info = nil

function suite.setup()
    m.reset()
    _orig_http = p.http
    _orig_execute = os.execute
    _orig_outputof = os.outputof
    _orig_isfile = os.isfile
    _orig_isdir = os.isdir
    _orig_mkdir = os.mkdir
    _orig_rmdir = os.rmdir
    _orig_remove = os.remove
    _orig_ishost = os.ishost
    _orig_warnOnce = p.warnOnce
    _orig_info = p.info
end

function suite.teardown()
    p.http = _orig_http
    os.execute = _orig_execute
    os.outputof = _orig_outputof
    os.isfile = _orig_isfile
    os.isdir = _orig_isdir
    os.mkdir = _orig_mkdir
    os.rmdir = _orig_rmdir
    os.remove = _orig_remove
    os.ishost = _orig_ishost
    p.warnOnce = _orig_warnOnce
    p.info = _orig_info
    m.reset()
end


--
-- compute_file_hash tests
--
function suite.computeFileHashFailsIfFileNotFound()
    os.isfile = function(f) return false end

    local hash, err = m.compute_file_hash("nonexistent/archive.zip", "sha256")
    test.isnil(hash)
    test.isnotnil(err:find("File not found", 1, true))
end

function suite.computeFileHashWindowsCertUtilSha256()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h == "windows" end

    local executed_cmd = nil
    os.outputof = function(cmd)
        executed_cmd = cmd
        return "SHA256 hash of c:\\cache\\lib.zip:\r\n" ..
               "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\r\n" ..
               "CertUtil: -hashfile command completed successfully.\r\n"
    end

    local hash, err = m.compute_file_hash("c:/cache/lib.zip", "sha256")
    test.isequal("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", hash)
    test.isnil(err)
    test.isnotnil(executed_cmd:find('certutil -hashfile "c:\\cache\\lib.zip" SHA256', 1, true))
end

function suite.computeFileHashWindowsCertUtilSha1AndMd5()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h == "windows" end

    -- SHA1
    os.outputof = function(cmd)
        return "SHA1 hash of file:\r\nDA39A3EE5E6B4B0D3255BFEF95601890AFD80709\r\nCertUtil: done.\r\n"
    end
    local hash_sha1, err1 = m.compute_file_hash("cache/file.tar.gz", "sha1")
    test.isequal("da39a3ee5e6b4b0d3255bfef95601890afd80709", hash_sha1)
    test.isnil(err1)

    -- MD5
    os.outputof = function(cmd)
        return "MD5 hash of file:\r\nD41D8CD98F00B204E9800998ECF8427E\r\nCertUtil: done.\r\n"
    end
    local hash_md5, err2 = m.compute_file_hash("cache/file.tar.gz", "md5")
    test.isequal("d41d8cd98f00b204e9800998ecf8427e", hash_md5)
    test.isnil(err2)
end

function suite.computeFileHashPosixSha256sum()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h ~= "windows" end

    local executed_cmd = nil
    os.outputof = function(cmd)
        executed_cmd = cmd
        return "E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855  /tmp/lib.zip\n"
    end

    local hash, err = m.compute_file_hash("/tmp/lib.zip", "sha256")
    test.isequal("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", hash)
    test.isnil(err)
    test.isnotnil(executed_cmd:find('sha256sum "/tmp/lib.zip"', 1, true))
end

function suite.computeFileHashPosixShasumFallback()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h ~= "windows" end

    local executed_cmds = {}
    os.outputof = function(cmd)
        table.insert(executed_cmds, cmd)
        if cmd:find("sha256sum") then
            return nil
        elseif cmd:find("shasum") then
            return "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855  /tmp/lib.zip\n"
        end
        return nil
    end

    local hash, err = m.compute_file_hash("/tmp/lib.zip", "sha256")
    test.isequal("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", hash)
    test.isnil(err)
    test.isequal(2, #executed_cmds)
end

function suite.computeFileHashPosixMd5Fallback()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h ~= "windows" end

    local executed_cmds = {}
    os.outputof = function(cmd)
        table.insert(executed_cmds, cmd)
        if cmd:find("md5sum") then
            return nil
        elseif cmd:find('md5 "/tmp/lib.zip"') then
            return "MD5 (/tmp/lib.zip) = d41d8cd98f00b204e9800998ecf8427e\n"
        end
        return nil
    end

    local hash, err = m.compute_file_hash("/tmp/lib.zip", "md5")
    test.isequal("d41d8cd98f00b204e9800998ecf8427e", hash)
    test.isnil(err)
end

--
-- verify_file_checksum tests
--
function suite.verifyFileChecksumNoChecksumSpecified()
    local ok, err = m.verify_file_checksum("test/archive.zip", { url = "https://example.com/file.zip" }, {})
    test.istrue(ok)
    test.isnil(err)
end

function suite.verifyFileChecksumValidSha256Matches()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h == "windows" end
    os.outputof = function(cmd)
        return "SHA256 hash of file:\r\ne3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\r\nCertUtil: done.\r\n"
    end

    local info_logged = nil
    p.info = function(fmt, ...)
        info_logged = string.format(fmt, ...)
    end

    -- Test case insensitivity and extra whitespace in expected hash
    local source = {
        url = "https://example.com/archive.zip",
        sha256 = "  E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855  "
    }
    local ok, err = m.verify_file_checksum("cache/archive.zip", source)
    test.istrue(ok)
    test.isnil(err)
    test.isnotnil(info_logged)
    test.isnotnil(info_logged:find("Verified archive.zip integrity (SHA256: e3b0c44298)", 1, true))
end

function suite.verifyFileChecksumValidSha1Matches()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h == "windows" end
    os.outputof = function(cmd)
        return "SHA1 hash of file:\r\nda39a3ee5e6b4b0d3255bfef95601890afd80709\r\nCertUtil: done.\r\n"
    end

    local source = {
        url = "https://example.com/archive.zip",
        sha1 = "da39a3ee5e6b4b0d3255bfef95601890afd80709"
    }
    local ok, err = m.verify_file_checksum("cache/archive.zip", source)
    test.istrue(ok)
    test.isnil(err)
end

function suite.verifyFileChecksumValidMd5Matches()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h == "windows" end
    os.outputof = function(cmd)
        return "MD5 hash of file:\r\nd41d8cd98f00b204e9800998ecf8427e\r\nCertUtil: done.\r\n"
    end

    local source = {
        url = "https://example.com/archive.zip",
        md5 = "d41d8cd98f00b204e9800998ecf8427e"
    }
    local ok, err = m.verify_file_checksum("cache/archive.zip", source)
    test.istrue(ok)
    test.isnil(err)
end

function suite.verifyFileChecksumPrecedenceSha256OverSha1OverMd5()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h == "windows" end

    local requested_algo = nil
    os.outputof = function(cmd)
        requested_algo = cmd:match("([%a%d]+)$")
        return "hash of file:\r\n1111111111111111111111111111111111111111111111111111111111111111\r\nCertUtil: done.\r\n"
    end

    local source = {
        url = "https://example.com/archive.zip",
        sha256 = "1111111111111111111111111111111111111111111111111111111111111111",
        sha1 = "2222222222222222222222222222222222222222",
        md5 = "33333333333333333333333333333333"
    }
    m.verify_file_checksum("cache/archive.zip", source)
    test.isequal("SHA256", requested_algo)
end

function suite.verifyFileChecksumSourcesLocations()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h == "windows" end
    os.outputof = function(cmd)
        return "hash:\r\ne3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\r\nCertUtil: done.\r\n"
    end

    -- 1. Table url source
    local s1 = { url = { url = "https://example.com/pkg.zip", sha256 = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" } }
    test.istrue(m.verify_file_checksum("cache/pkg.zip", s1))

    -- 2. Options table
    local s2 = { url = "https://example.com/pkg.zip" }
    local opt2 = { sha256 = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" }
    test.istrue(m.verify_file_checksum("cache/pkg.zip", s2, opt2))
end

function suite.verifyFileChecksumMismatchDeletesFileAndThrowsError()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h == "windows" end
    os.outputof = function(cmd)
        return "hash:\r\n9999999999999999999999999999999999999999999999999999999999999999\r\nCertUtil: done.\r\n"
    end

    local removed_file = nil
    os.remove = function(f)
        removed_file = f
        return true
    end

    local source = {
        url = "https://example.com/corrupt.zip",
        sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    }

    local ok, err = pcall(function()
        m.verify_file_checksum("cache/corrupt.zip", source)
    end)

    test.isfalse(ok)
    test.isequal("cache/corrupt.zip", removed_file)
    test.isnotnil(err:find("Integrity validation failed for downloaded archive", 1, true))
    test.isnotnil(err:find("Expected:  aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", 1, true))
    test.isnotnil(err:find("Actual:    9999999999999999999999999999999999999999999999999999999999999999", 1, true))
    test.isnotnil(err:find("Corrupt file removed", 1, true))
end

function suite.verifyFileChecksumMismatchIgnoredWhenOptionSet()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h == "windows" end
    os.outputof = function(cmd)
        return "hash:\r\n9999999999999999999999999999999999999999999999999999999999999999\r\nCertUtil: done.\r\n"
    end

    local removed_file = nil
    os.remove = function(f)
        removed_file = f
        return true
    end

    local warned = false
    p.warnOnce = function(tag, fmt, ...)
        warned = true
    end

    local source = {
        url = "https://example.com/corrupt.zip",
        sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    }

    local ok, err = m.verify_file_checksum("cache/corrupt.zip", source, { ignore_checksum = true })
    test.istrue(ok)
    test.isnil(err)
    test.isnil(removed_file)
    test.istrue(warned)
end

function suite.verifyFileChecksumToolFailureThrowsErrorUnlessIgnored()
    os.isfile = function(f) return true end
    os.ishost = function(h) return h == "windows" end
    os.outputof = function(cmd) return nil end -- Tool failed

    local source = {
        url = "https://example.com/archive.zip",
        sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    }

    -- Default: throws error
    local ok, err = pcall(function()
        m.verify_file_checksum("cache/archive.zip", source)
    end)
    test.isfalse(ok)
    test.isnotnil(err:find("Integrity validation failed", 1, true))
    test.isnotnil(err:find("Failed to compute SHA256 hash", 1, true))

    -- With ignore_checksum: warns and returns true
    local warned = false
    p.warnOnce = function(tag, fmt, ...)
        warned = true
    end

    local ok_ignore, err_ignore = m.verify_file_checksum("cache/archive.zip", source, { ignore_checksum = true })
    test.istrue(ok_ignore)
    test.isnil(err_ignore)
    test.istrue(warned)
end

--
-- Provider normalization & equality tests
--
function suite.providerNormalizeSourceIncludesChecksums()
    local norm = m.normalize_source({
        url = "https://EXAMPLE.COM/Path/archive.zip",
        sha256 = "  E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855  ",
        sha1 = "DA39A3EE5E6B4B0D3255BFEF95601890AFD80709",
        md5 = "D41D8CD98F00B204E9800998ECF8427E"
    })

    test.isequal("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", norm.sha256)
    test.isequal("da39a3ee5e6b4b0d3255bfef95601890afd80709", norm.sha1)
    test.isequal("d41d8cd98f00b204e9800998ecf8427e", norm.md5)
end

function suite.providerSourcesEqualChecksumComparison()
    local s1 = m.normalize_source({ url = "https://example.com/a.zip", sha256 = "aaa" })
    local s2 = m.normalize_source({ url = "https://example.com/a.zip", sha256 = "aaa" })
    local s3 = m.normalize_source({ url = "https://example.com/a.zip", sha256 = "bbb" })
    local s4 = m.normalize_source({ url = "https://example.com/a.zip" })

    test.istrue(m.sources_equal(s1, s2))
    test.isfalse(m.sources_equal(s1, s3))
    test.isfalse(m.sources_equal(s1, s4))
end

--
-- fetch_url_source integration tests
--
function suite.fetchUrlSourceVerifiesChecksumSuccess()
    p.http = {
        download = function(url, dest, opts) return "OK" end
    }
    local existing_dirs = { ["build/test_dep"] = true }
    os.isdir = function(d) return existing_dirs[d] == true end
    os.mkdir = function(d) existing_dirs[d] = true; return true end
    os.rmdir = function(d) existing_dirs[d] = nil; return true end
    os.execute = function() return 0 end
    os.isfile = function(f)
        return f:find("test_dep.lua", 1, true) ~= nil
    end
    os.ishost = function(h) return h == "windows" end
    os.outputof = function(cmd)
        return "hash:\r\ne3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\r\nCertUtil: done.\r\n"
    end

    local ok, res = m.fetch_url_source("test_dep", {
        url = "https://example.com/test_dep.lua",
        sha256 = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    }, {}, "build/test_dep")

    test.istrue(ok)
    test.isnotnil(res:find("test_dep.lua", 1, true))
end

function suite.fetchUrlSourceMismatchedChecksumDeletesFileAndFails()
    p.http = {
        download = function(url, dest, opts) return "OK" end
    }
    local removed_file = nil
    os.remove = function(f)
        removed_file = f
        return true
    end

    local existing_dirs = { ["build/corrupt_dep"] = true }
    os.isdir = function(d) return existing_dirs[d] == true end
    os.mkdir = function(d) existing_dirs[d] = true; return true end
    os.rmdir = function(d) existing_dirs[d] = nil; return true end
    os.execute = function() return 0 end
    os.isfile = function(f)
        if removed_file and f == removed_file then return false end
        return true
    end
    os.ishost = function(h) return h == "windows" end
    os.outputof = function(cmd)
        return "hash:\r\n9999999999999999999999999999999999999999999999999999999999999999\r\nCertUtil: done.\r\n"
    end

    local ok, err = pcall(function()
        m.fetch_url_source("corrupt_dep", {
            url = "https://example.com/corrupt.lua",
            sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        }, {}, "build/corrupt_dep")
    end)

    test.isfalse(ok)
    test.isnotnil(removed_file)
    test.isnotnil(err:find("Integrity validation failed", 1, true))
end

