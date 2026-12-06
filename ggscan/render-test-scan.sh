#!/bin/sh
# render-test-scan.sh -- sourced by the ggscan/test-*.sh suites (round 3, 6 Dec 2026, security's ruling on bot-jeremys-mac 1796444322.773479).
# The installed scan (files/ggshield-prepush-scan) takes ggshield and python3 only from /usr/local/bin (round 4: python3 no longer from /usr/bin); it has NO override, so no
# environment variable of the pusher changes where its tools come from. The suites still need a stub ggshield, so they run a TEST COPY of the
# scan whose ONE tool-folder line is rewritten to name the stub's folder first. Nothing that is installed or pinned is touched.
#   render_scan_file FILE TOOLDIRS      rewrites the line in FILE (a copy, never the repository's own file) so both tools are looked up in TOOLDIRS
#   render_hooks_copy FROM TO TOOLDIRS  copies the folder FROM (symlinks kept) to the new folder TO, then render_scan_file TO/ggshield-prepush-scan
# The line must be there exactly once. A scan from a snapshot older than the fixed-folder lookup (no such line, and no _ggshield_find at all) is
# left as it is: it looks tools up on PATH, which is where the suites already put the stub. Anything else is refused (rc 2).
RENDER_PROD_LINE='_ggshield_gg=$(_ggshield_find ggshield /usr/local/bin); _ggshield_py=$(_ggshield_find python3 /usr/local/bin); _ggshield_test_env='
# round 4: the scan runs the judge and the oversize helper under an allowlisted environment; the stubs read these few variables of the suites, so the
# test copy (never the installed file, whose _ggshield_test_env is empty) lets exactly these through
RENDER_TEST_ENV='SCANLOG R15LOG R15KEYS R15PATHSPEC STUBVER STUBREASON STUBEXTRA STUBDROPENT STUBERR STUBDROP'
render_scan_file() { # FILE TOOLDIRS
    _rs_f=$1; _rs_d=$2
    [ -f "$_rs_f" ] && [ ! -L "$_rs_f" ] || { echo "render-test-scan: $_rs_f is not a plain file" >&2; return 2; }
    _rs_n=0; _rs_tmp=$_rs_f.render.$$
    _rs_new="_ggshield_gg=\$(_ggshield_find ggshield $_rs_d); _ggshield_py=\$(_ggshield_find python3 $_rs_d); _ggshield_test_env='$RENDER_TEST_ENV'"
    while IFS= read -r _rs_l || [ -n "$_rs_l" ]; do
        if [ "$_rs_l" = "$RENDER_PROD_LINE" ]; then printf '%s\n' "$_rs_new"; _rs_n=$((_rs_n + 1)); else printf '%s\n' "$_rs_l"; fi
    done < "$_rs_f" > "$_rs_tmp" || { rm -f "$_rs_tmp"; return 2; }
    if [ "$_rs_n" -eq 1 ]; then cat "$_rs_tmp" > "$_rs_f"; rm -f "$_rs_tmp"; return 0; fi
    rm -f "$_rs_tmp"
    if [ "$_rs_n" -eq 0 ] && ! grep -q '_ggshield_find' "$_rs_f"; then return 0; fi
    echo "render-test-scan: $_rs_f has $_rs_n tool-folder lines, expected exactly 1" >&2; return 2
}
render_hooks_copy() { # FROM TO TOOLDIRS
    [ -d "$1" ] && [ ! -e "$2" ] || { echo "render-test-scan: $1 must be a folder and $2 must not exist" >&2; return 2; }
    cp -RP "$1" "$2" || return 2
    render_scan_file "$2/ggshield-prepush-scan" "$3"
}
