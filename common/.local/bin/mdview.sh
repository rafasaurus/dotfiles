#!/bin/bash

# Live Markdown preview: render with Typst/cmarker, watch with entr, view in Zathura.
# setsid releases the launching terminal and isolates the preview process group.
# The .pid file stores its PGID, not just a child PID: closing Zathura must stop
# the watcher, compiler, and descendants without signaling the launching shell.
# Retire previous/legacy sessions so competing renderers cannot overwrite the PDF.
# Debounce saves and compare content hashes to publish each change only once.
# Compile to a staging PDF, then rename atomically; never open a stale PDF after
# an initial build failure. Keep the final PDF after exit, but remove session files.

[[ -n "${1:-}" ]] || exit 1
INPUT_FILE="$(readlink -f "$1")" || exit 1
PGID="$(ps -o pgid= -p "$BASHPID" | tr -d '[:space:]')"

if [[ -z "${MDVIEW_DETACHED:-}" ]]; then
    MDVIEW_DETACHED=1 MDVIEW_LAUNCH_PGID="$PGID" setsid "$0" "$INPUT_FILE" >/dev/null 2>&1 &
    exit 0
fi

NAME="$(basename "${INPUT_FILE%.*}")"
TEMP_PDF="/tmp/$NAME.pdf"
BUILD_PDF="/tmp/$NAME.build.pdf"
WRAPPER="/tmp/$NAME.typ"
PIDFILE="/tmp/$NAME.mdview.pid"
STATEFILE="/tmp/$NAME.mdview.sha256"

stop_group() {
    local group=$1
    [[ "$group" =~ ^[1-9][0-9]*$ && "$group" != "$PGID" && "$group" != "${MDVIEW_LAUNCH_PGID:-}" ]] || return 0
    kill -TERM -- "-$group" 2>/dev/null || return 0
    for _ in {1..30}; do
        kill -0 -- "-$group" 2>/dev/null || return 0
        sleep 0.1
    done
    kill -KILL -- "-$group" 2>/dev/null || true
}

legacy_groups() {
    local pid group command cwd input
    local -a args
    while read -r pid group command; do
        [[ "$group" != "$PGID" && "$group" != "${MDVIEW_LAUNCH_PGID:-}" ]] || continue
        case "$command" in
            bash|mdview.sh)
                mapfile -d '' -t args < "/proc/$pid/cmdline" 2>/dev/null || continue
                [[ "${args[1]:-}" == */mdview.sh && -n "${args[2]:-}" ]] || continue
                cwd="$(readlink "/proc/$pid/cwd" 2>/dev/null)"
                input="${args[2]}"
                [[ "$input" == /* ]] || input="$cwd/$input"
                [[ "$(readlink -f "$input")" == "$INPUT_FILE" ]] && echo "$group"
                ;;
            entr)
                if grep -zFxq -- "$TEMP_PDF" "/proc/$pid/cmdline" 2>/dev/null \
                    || grep -zFxq -- "TEMP_PDF=$TEMP_PDF" "/proc/$pid/environ" 2>/dev/null; then
                    echo "$group"
                fi
                ;;
        esac
    done < <(ps -u "$UID" -o pid=,pgid=,comm=)
}

stop_group "$(cat "$PIDFILE" 2>/dev/null)"
while read -r group; do stop_group "$group"; done < <(legacy_groups | sort -u)
echo "$PGID" > "$PIDFILE"

cleanup() {
    trap - EXIT TERM INT HUP
    rm -f "$BUILD_PDF" "$WRAPPER" "$STATEFILE"
    [[ "$(cat "$PIDFILE" 2>/dev/null)" == "$PGID" ]] && rm -f "$PIDFILE"
    kill -TERM -- "-$PGID" 2>/dev/null
}
trap cleanup EXIT TERM INT HUP

cat > "$WRAPPER" <<'EOF'
#import "@preview/cmarker:0.1.6": render
#set page(margin: 1in)
#render(read(sys.inputs.file))
EOF

source_hash() {
    local checksum
    checksum="$(sha256sum "$INPUT_FILE" 2>/dev/null)" || return 1
    printf '%s\n' "${checksum%% *}"
}

build() {
    local hash
    hash="$(source_hash)" || return 1
    typst compile --root / --input file="$INPUT_FILE" "$WRAPPER" "$BUILD_PDF" \
        && mv -f "$BUILD_PDF" "$TEMP_PDF" \
        && echo "$hash" > "$STATEFILE"
}

build_if_changed() {
    local hash previous='' stable=0
    for _ in {1..10}; do
        sleep 0.1
        hash="$(source_hash)"
        if [[ -n "$hash" && "$hash" == "$previous" ]]; then
            ((++stable >= 2)) && break
        else
            previous="$hash" stable=0
        fi
    done
    [[ -n "$hash" && "$hash" != "$(cat "$STATEFILE" 2>/dev/null)" ]] && build
}
export -f source_hash build build_if_changed
export INPUT_FILE WRAPPER BUILD_PDF TEMP_PDF STATEFILE

build || exit 1
(
    while true; do
        build_if_changed
        printf '%s\n' "$INPUT_FILE" | entr -n -d -p bash -c build_if_changed
        [[ $? == 1 ]] && sleep 0.2
    done
) >/dev/null 2>&1 &
zathura "$TEMP_PDF"
