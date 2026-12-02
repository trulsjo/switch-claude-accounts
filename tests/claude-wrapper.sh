#!/usr/bin/env bash
# Checks which CLAUDE_CONFIG_DIR the Git Bash claude() wrapper hands to claude, with a stand-in
# claude that prints it, in folders with no .claude-account, a personal one and a work one.
# Usage: bash tests/claude-wrapper.sh [path/to/switch-claude.sh]; exits 1 on any mismatch.
set -u
script=$(cd "$(dirname "$0")/.." && pwd)/switch-claude.sh
script=${1:-$script}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/none/sub" "$tmp/pers" "$tmp/work"
printf '#!/bin/sh\necho "${CLAUDE_CONFIG_DIR:-<unset>}"\n' > "$tmp/bin/claude"
chmod +x "$tmp/bin/claude"
echo personal > "$tmp/pers/.claude-account"
echo work > "$tmp/work/.claude-account"

fail=0
# check <name> <folder> <CLAUDE_CONFIG_DIR to export, or - for none> <keep to export
# CLAUDE_CONFIG_KEEP=1, or - for none> <expected>
check() {
    local got
    got=$(cd "$2" && PATH="$tmp/bin:$PATH" bash -c '
        [ "$(command -v claude)" = "$0/bin/claude" ] || { echo "stand-in claude not first on PATH"; exit; }
        source "$1" > /dev/null 2>&1
        if [ "$2" = "-" ]; then unset CLAUDE_CONFIG_DIR; else export CLAUDE_CONFIG_DIR="$2"; fi
        if [ "$3" = keep ]; then export CLAUDE_CONFIG_KEEP=1; else unset CLAUDE_CONFIG_KEEP; fi
        claude' "$tmp" "$script" "$3" "$4" < /dev/null)
    if [ "$got" = "$5" ]; then
        echo "ok   $1"
    else
        echo "FAIL $1: got $got, want $5"
        fail=1
    fi
}

# The "none" folder must have no .claude-account above it, or its cases test the wrong thing.
dir="$tmp/none/sub"
while :; do
    if [ -f "$dir/.claude-account" ]; then
        echo "FAIL setup: $dir/.claude-account sits above the temp folder"
        exit 1
    fi
    [ "$dir" = / ] && break
    dir=$(dirname "$dir")
done

check "no file, an exported dir kept on CLAUDE_CONFIG_KEEP=1" "$tmp/none/sub" "/x/cfg" keep "/x/cfg"
check "no file, an exported dir unset without the keep"       "$tmp/none/sub" "/x/cfg" -    "<unset>"
check "no file, nothing exported stays unset"                 "$tmp/none/sub" -        keep "<unset>"
check "personal file wins over an exported dir"               "$tmp/pers"     "/x/cfg" keep "$HOME/.claude-personal"
check "work file unsets an exported dir"                      "$tmp/work"     "/x/cfg" keep "<unset>"
exit $fail
