#!/usr/bin/env bash
# install.sh - copy the AFC macros to the Duet's SD card (or a mounted copy of it) without touching your own files (K8-01).
# usage: ./install.sh /path/to/sd-card-root        (the folder that contains sys/ and macros/)
#        ./install.sh /path/to/sd-card-root --dry  (only list what would be copied)
# sys/ -> <target>/sys/, macros/ -> <target>/macros/. Never overwritten: your settings and state
#   sys/AFC/*/AFC_user_vars.g, sys/AFC/Machine/Machine_user_vars.g, sys/AFC/AFC_Unit_Count.g, sys/AFC/Status/, sys/AFC/user/, spools/
# Files that exist and are different are replaced after a copy of the old one with the extension .bak (one generation).
# After the first install, or after an update, re-run the macro "Create System Files" (-> All) on the printer.
set -eu

target="${1:-}"
dry="${2:-}"
if [ -z "$target" ] || [ ! -d "$target" ]; then
    echo "usage: $0 <SD card root> [--dry]" >&2
    exit 1
fi
here="$(cd "$(dirname "$0")" && pwd)"

keep() {   # 0 = never overwrite this path (relative to the target)
    case "$1" in
        sys/AFC/*/AFC_user_vars.g|sys/AFC/Machine/Machine_user_vars.g|sys/AFC/AFC_Unit_Count.g) return 0 ;;
        sys/AFC/Status/*|sys/AFC/user/*|spools/*) return 0 ;;
    esac
    return 1
}

copied=0; skipped=0; same=0
for root in sys macros; do
    [ -d "$here/$root" ] || continue
    while IFS= read -r -d '' src; do
        rel="${src#"$here"/}"
        dst="$target/$rel"
        if keep "$rel" && [ -e "$dst" ]; then skipped=$((skipped + 1)); continue; fi
        if [ -e "$dst" ] && cmp -s "$src" "$dst"; then same=$((same + 1)); continue; fi
        if [ "$dry" = "--dry" ]; then echo "would copy $rel"; copied=$((copied + 1)); continue; fi
        mkdir -p "$(dirname "$dst")"
        [ -e "$dst" ] && cp -p "$dst" "$dst.bak"
        cp -p "$src" "$dst"
        copied=$((copied + 1))
    done < <(find "$here/$root" -type f -print0)
done
echo "copied $copied, unchanged $same, kept $skipped (your files)"
[ "$dry" = "--dry" ] || echo "Next: run the macro Create System Files (All) on the printer."
