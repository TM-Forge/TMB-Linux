#!/usr/bin/env python3
# Owner: Time And Time Studio
# Deterministic text patches for Chromium files used by TMA setup.
import re
import sys
from pathlib import Path


def fail(message):
    raise SystemExit("chromium_patch: " + message)


def replace_once(text, old, new, label):
    count = text.count(old)
    if count != 1:
        fail(label + ": expected exactly one match, found " + str(count))
    return text.replace(old, new, 1)


def patch_shell_context_menu(path):
    text = path.read_text()
    pattern = r"void ShellWebContentsViewDelegate::ShowContextMenu\(\n[\s\S]*?\n\}"
    replacement = (
        "void ShellWebContentsViewDelegate::ShowContextMenu(\n"
        "    RenderFrameHost&,\n"
        "    const ContextMenuParams&) {\n"
        "  // TMA disables the Inspect Element context menu.\n"
        "}"
    )
    updated, count = re.subn(pattern, replacement, text, count=1)
    if count != 1:
        fail("ShowContextMenu anchor not found")
    path.write_text(updated)


def patch_shell_pak(path):
    text = path.read_text()
    import_line = 'import("//tma/tma_pak.gni")'
    anchor_import = "shell_use_toolkit_views = toolkit_views && !is_castos"
    anchor_output = '  output = "$root_out_dir/content_shell.pak"'
    lines = text.splitlines(keepends=True)
    out = []
    seen_import = False
    seen_output = False
    for line in lines:
        bare = line.rstrip("\r\n")
        if bare == anchor_import:
            if seen_import:
                fail("content_shell import anchor is not unique")
            out.append(import_line + "\n")
            seen_import = True
        if bare == anchor_output:
            if seen_output:
                fail("content_shell output anchor is not unique")
            out.append(
                "  # --- TMA trimmed resource pack (added by scripts/setup_chromium.sh) ---\n"
                "  # TMA carries no DevTools front-end, no test fixtures and none of the\n"
                "  # chrome:// internals pages. See //tma/tma_pak.gni for the list and why.\n"
                "  # GN refuses to overwrite a nonempty list, so clear it first.\n"
                "  sources = []\n"
                "  sources += tma_pak_sources\n"
                "  deps = []\n"
                "  deps += tma_pak_deps\n"
            )
            seen_output = True
            out.append(line)
            continue
        out.append(line)
    if not seen_import or not seen_output:
        fail("content_shell.pak anchors missing")
    path.write_text("".join(out))


def patch_locales(path):
    text = path.read_text()
    old = "      create_dir = true;\n"
    new = (
        "      // --- TMA leaves the locales directory uncreated (added by scripts/setup_chromium.sh) ---\n"
        "      // TMA ships no locale .pak files, so this directory would always\n"
        "      // come out empty. PathService creates it the instant DIR_LOCALES\n"
        "      // is resolved, before anything asks whether a .pak is inside,\n"
        "      // which leaves a 0700 folder next to the binary on every run.\n"
        "      // Nothing reads the directory itself -- LocaleDataPakExists and\n"
        "      // LoadLocaleResources both test the file path.\n"
        "      create_dir = false;\n"
    )
    path.write_text(replace_once(text, old, new, "locales create_dir"))


def patch_content_browser_visibility(path):
    text = path.read_text()
    target = 'source_set("browser") {'
    if text.count(target) != 1:
        fail("content browser target missing or ambiguous")
    start = text.index(target)
    list_start = text.find("  visibility = [\n", start)
    list_end = text.find("\n  ]", list_start)
    if list_start < 0 or list_end < 0 or "\n}" in text[start:list_start]:
        fail("content browser visibility list missing")
    block = text[list_start:list_end]
    anchor = '    "//content/public/browser:browser_sources",'
    marker = '    "//tma:tma_shell",  # TMS DMA-BUF preview bridge.'
    if marker in block:
        return
    if block.count(anchor) != 1:
        fail("content browser visibility anchor missing or ambiguous")
    updated = text[:list_start] + block.replace(anchor, anchor + "\n" + marker, 1) + text[list_end:]
    path.write_text(updated)


def patch_file_select(path):
    text = path.read_text()
    anchor = '    "browser/shell_platform_delegate.h",\n'
    lines = text.splitlines(keepends=True)
    out = []
    seen = 0
    for line in lines:
        if line == anchor:
            seen += 1
            out.append(
                "    # --- TMA compiles ShellFileSelectHelper (added by scripts/setup_chromium.sh) ---\n"
                '    "browser/shell_file_select_helper.cc",\n'
                '    "browser/shell_file_select_helper.h",\n'
            )
        out.append(line)
    if seen != 1:
        fail("ShellFileSelectHelper anchor count is not one")
    path.write_text("".join(out))


MODES = {
    "shell-context-menu": patch_shell_context_menu,
    "shell-pak": patch_shell_pak,
    "locales": patch_locales,
    "file-select": patch_file_select,
    "content-browser-visibility": patch_content_browser_visibility,
}


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in MODES:
        fail("usage: chromium_patch.py <mode> <file>")
    MODES[sys.argv[1]](Path(sys.argv[2]))


if __name__ == "__main__":
    main()
