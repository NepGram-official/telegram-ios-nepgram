# Host-arch-aware archive download for MODULE.bazel (use_repo_rule).
#
# Bazel's http_archive picks a fixed URL, but Telegram-iOS must build on both arm64 and x86_64
# macOS hosts (GitHub's macos-15/macos-26 runners are arm64, macos-*-intel are x86_64, and a local
# VirtualBox VM is x86_64). This rule selects url/sha256/strip_prefix by `repository_ctx.os.arch`.

def _arch_http_archive_impl(rctx):
    arch = rctx.os.arch.lower()
    if "arm" in arch or "aarch64" in arch:
        key = "arm64"
    else:
        key = "x86_64"

    url = rctx.attr.urls.get(key)
    if not url:
        fail("arch_http_archive %s: no url for key %s (host arch: %s)" % (rctx.name, key, rctx.os.arch))

    sha256 = rctx.attr.sha256s.get(key, "")
    strip_prefix = rctx.attr.strip_prefixs.get(key, "")

    rctx.download_and_extract(
        url = url,
        sha256 = sha256,
        stripPrefix = strip_prefix,
    )

    if rctx.attr.build_file:
        rctx.symlink(rctx.path(rctx.attr.build_file), "BUILD.bazel")
    elif rctx.attr.build_file_content:
        rctx.file("BUILD.bazel", rctx.attr.build_file_content)

arch_http_archive = repository_rule(
    implementation = _arch_http_archive_impl,
    attrs = {
        "urls": attr.string_dict(mandatory = True, doc = "arch key (arm64/x86_64) -> url"),
        "sha256s": attr.string_dict(doc = "arch key -> sha256"),
        "strip_prefixs": attr.string_dict(doc = "arch key -> strip_prefix"),
        "build_file": attr.label(doc = "label of a BUILD file to symlink as BUILD.bazel"),
        "build_file_content": attr.string(doc = "inline BUILD file content"),
    },
)
