#!/usr/bin/env sh
# Installs the native Reparo Linux runtime. No PowerShell required.

set -eu

umask 077
DATA_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/reparo"
STATE_ROOT="${XDG_STATE_HOME:-$HOME/.local/state}/reparo"
REPARO_URL="${REPARO_URL:-}"
REPARO_RELEASE_URL="${REPARO_RELEASE_URL:-https://raw.githubusercontent.com/16thdoc/Reparo/main/deploy/reparo-release.json}"
latest=0
REPARO_QUIET="${REPARO_QUIET:-1}"
REPARO_INSTALL_LOG="${REPARO_INSTALL_LOG:-${TMPDIR:-/tmp}/reparo-install-linux.log}"

for arg in "$@"; do
    case "$arg" in
        -q|--quiet|--silent|-quiet|-silent) REPARO_QUIET=1 ;;
        -v|--verbose|-verbose) REPARO_QUIET=0 ;;
        --latest) latest=1 ;;
        *) printf '%s\n' "ERROR: Unknown installer option: $arg" >&2; exit 2 ;;
    esac
done

if [ "$REPARO_QUIET" = "1" ]; then
    exec >"$REPARO_INSTALL_LOG" 2>&1
fi

for required in curl mktemp install; do
    if ! command -v "$required" >/dev/null 2>&1; then
        printf '%s\n' "ERROR: $required is required to install Reparo Linux." >&2
        exit 1
    fi
done

quote_shell() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

read_crontab_state() {
    errors=$(mktemp "${TMPDIR:-/tmp}/reparo-install-cron-read.XXXXXX") || return 1
    if state=$(LC_ALL=C crontab -l 2>"$errors"); then
        rm -f "$errors"; printf '%s' "$state"; return 0
    else read_status=$?; fi
    if [ "$read_status" -eq 1 ] && [ "$(wc -l <"$errors")" -eq 1 ] && grep -Eq '^(no crontab for|crontab: no crontab for) ' "$errors"; then
        rm -f "$errors"; return 0
    fi
    rm -f "$errors"
    printf '%s\n' 'ERROR: Existing crontab unreadable; self-update installation aborted without overwriting jobs.' >&2
    return 1
}

tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/reparo-install-linux.XXXXXX")
REPARO_REGISTRY_ATTEMPTED_AT="${REPARO_REGISTRY_ATTEMPTED_AT:-$(date -u "+%Y-%m-%dT%H:%M:%SZ")}"; export REPARO_REGISTRY_ATTEMPTED_AT
registry_started=$(date +%s)
registry_fresh=0
if [ ! -e "$DATA_ROOT/reparo-linux" ] && [ ! -L "$DATA_ROOT/reparo-linux" ]; then registry_fresh=1; fi
registry_source=''
registry_failure_stage=manifest
reporting_previous_version=$(sed -n "s/^REPARO_LINUX_VERSION='\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)'$/\1/p" "$DATA_ROOT/reparo-linux" 2>/dev/null || true)
# The validated downloaded runtime contains the same report utility. Use it even
# if replacement/rollback failed; never execute an unverified downloaded file.
# Failures before a verified runtime is available cannot run this reporting code.
installer_finalization() {
    result=$?
    if [ "${REPARO_REPORT_SKIP:-0}" != 1 ] && [ "${reporting_runtime_verified:-0}" -eq 1 ]; then
        reporting_outcome=failed
        if [ "$result" -eq 0 ]; then
            reporting_outcome=succeeded
            [ "$runtime_matches" -eq 0 ] || reporting_outcome=unchanged
        fi
        registry_event_type=update
        [ "$registry_fresh" -eq 0 ] || registry_event_type=install
        registry_duration=$(( ($(date +%s)-registry_started)*1000 ))
        REPARO_REPORT_PREVIOUS_VERSION="$reporting_previous_version" REPARO_REPORT_OUTCOME="$reporting_outcome" \
          REPARO_REGISTRY_EVENT_TYPE="$registry_event_type" REPARO_REGISTRY_SOURCE="$registry_source" \
          REPARO_REGISTRY_DURATION_MS="$registry_duration" REPARO_REGISTRY_FAILURE_STAGE="$registry_failure_stage" \
          REPARO_REGISTRY_FRESH_INSTALL="$registry_fresh" REPARO_REGISTRY_COMMIT="$release_commit" \
          sh "$runtime_download" --report-lifecycle >/dev/null || true
    fi
    rm -rf "$tmp_dir"
    exit "$result"
}
reporting_runtime_verified=0
runtime_matches=0
trap installer_finalization EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
runtime_download="$tmp_dir/reparo-linux"
runtime_rollback="$tmp_dir/reparo-linux.rollback"
release_version=''
release_hash=''
release_commit=''
if [ -n "$REPARO_URL" ] || [ "$latest" -eq 1 ]; then
    REPARO_URL="${REPARO_URL:-https://raw.githubusercontent.com/16thdoc/Reparo/main/linux/reparo-linux}"
    printf '%s\n' 'WARNING: Explicit latest/custom source is unpinned.'
else
    command -v python3 >/dev/null 2>&1 || { printf '%s\n' 'ERROR: python3 is required for strict release-manifest validation.' >&2; exit 1; }
    command -v sha256sum >/dev/null 2>&1 || { printf '%s\n' 'ERROR: sha256sum is required for release verification.' >&2; exit 1; }
    release_file="${REPARO_RELEASE_FILE:-$tmp_dir/release.json}"
    if [ -z "${REPARO_RELEASE_FILE:-}" ]; then
        curl --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 60 -fsSL "$REPARO_RELEASE_URL" -o "$release_file"
    fi
    release_values=$(python3 - "$release_file" <<'PY'
import json, re, sys
try:
    raw = open(sys.argv[1], 'rb').read(16385)
    if len(raw) > 16384: raise ValueError()
    def unique(pairs):
        result = {}
        for k, v in pairs:
            if k in result: raise ValueError()
            result[k] = v
        return result
    m = json.loads(raw, object_pairs_hook=unique)
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+', m['version']): raise ValueError()
    if not re.fullmatch(r'[0-9a-f]{40}', m['commit']): raise ValueError()
    base = 'https://raw.githubusercontent.com/16thdoc/Reparo/' + m['commit'] + '/'
    for url, digest, path in [('linuxUrl', 'linuxSha256', 'linux/reparo-linux'), ('linuxInstallerUrl', 'linuxInstallerSha256', 'deploy/install-reparo-linux.sh')]:
        if m[url] != base + path or not re.fullmatch(r'[A-F0-9]{64}', m[digest]): raise ValueError()
    print(m['version']); print(m['linuxUrl']); print(m['linuxSha256']); print(m['commit'])
except (ValueError, TypeError, KeyError, OSError):
    sys.exit('ERROR: Invalid immutable Linux release manifest.')
PY
    ) || exit 1
    release_version=$(printf '%s\n' "$release_values" | sed -n '1p')
    REPARO_URL=$(printf '%s\n' "$release_values" | sed -n '2p')
    release_hash=$(printf '%s\n' "$release_values" | sed -n '3p')
    release_commit=$(printf '%s\n' "$release_values" | sed -n '4p')
fi
install_root="${XDG_DATA_HOME:-$HOME/.local/share}/reparo"
runtime_path="$install_root/reparo-linux"
shim_dir="$HOME/.local/bin"
shim_path="$shim_dir/reparo"

# Preflight before replacing runtime/shim: absence is distinct from read failure.
self_update_existing=''
if command -v crontab >/dev/null 2>&1; then
    case "$shim_path" in *%*|*'
'*) printf '%s\n' 'ERROR: Cron shim paths cannot contain percent or newline.' >&2; exit 1 ;; esac
    command -v flock >/dev/null 2>&1 || { printf '%s\n' 'ERROR: flock is required for safe self-update scheduling.' >&2; exit 1; }
    state_root="${XDG_STATE_HOME:-$HOME/.local/state}/reparo"
    install -d -m 700 "$state_root"
    exec 9>"$state_root/task-management.lock"
    flock -n 9 || { printf '%s\n' 'ERROR: Another Reparo task manager owns the crontab; install deferred.' >&2; exit 1; }
    self_update_existing=$(read_crontab_state) || exit 1
fi

printf '%s\n' '+--[ REPARO / LINUX INSTALLER ]' "  Installed   ${reporting_previous_version:-none detected}" "  Runtime     $runtime_path"
printf '%s\n' '  [CHECK]  Download and verify the runtime'
registry_failure_stage=runtime-download
if [ -n "$release_commit" ]; then
    registry_source=mirror
    # The reviewed manifest remains the trust anchor. Only its validated commit
    # selects our fixed mirror path; never accept a mirror URL from the manifest.
    mirror_url="https://file.thetechnologist.io/reparo/$release_commit/reparo-linux"
    printf '%s\n' "Public artifact mirror: $mirror_url"
    if curl --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 60 -fsSL -A 'Reparo-Download/Linux/Install' -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' "$mirror_url" -o "$runtime_download"; then :
    else
        mirror_status=$?
        case "$mirror_status" in
            5|6|7|16|18|22|28|35|47|52|55|56|60|92|95|96) ;;
            *) exit "$mirror_status" ;;
        esac
        registry_source=github-fallback
        printf '%s\n' 'WARNING: Public artifact mirror unavailable; using the reviewed immutable GitHub runtime (download observation omitted).' >&2
        curl --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 60 -fsSL -A 'Reparo-Download/Linux/Install' -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' "$REPARO_URL" -o "$runtime_download"
    fi
else
    registry_source=custom
    [ "$latest" -eq 0 ] || registry_source=latest
    download_url="$REPARO_URL"
    case "$download_url" in
        https://raw.githubusercontent.com/*)
            case "$download_url" in *\?*) separator='&' ;; *) separator='?' ;; esac
            download_url="${download_url}${separator}x=$(date +%s)"
            ;;
    esac
    curl --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 60 -fsSL -A 'Reparo-Download/Linux/Install' -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' "$download_url" -o "$runtime_download"
fi
registry_failure_stage=runtime-integrity
if [ -n "$release_hash" ]; then
    actual_hash=$(sha256sum "$runtime_download" | cut -d ' ' -f 1 | tr '[:lower:]' '[:upper:]')
    [ "$actual_hash" = "$release_hash" ] || { printf '%s\n' 'ERROR: Native runtime SHA-256 does not match release pin; nothing installed.' >&2; exit 1; }
fi

registry_failure_stage=runtime-validation
if [ ! -s "$runtime_download" ] || ! sh -n "$runtime_download"; then
    printf '%s\n' 'ERROR: Downloaded runtime is empty or fails POSIX shell syntax validation.' >&2
    exit 1
fi
expected_version=$(sed -n "s/^REPARO_LINUX_VERSION='\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)'$/\1/p" "$runtime_download")
case "$expected_version" in ''|*'
'*) printf '%s\n' 'ERROR: Downloaded runtime has no unique four-part release identity.' >&2; exit 1 ;; esac
[ -z "$release_version" ] || [ "$expected_version" = "$release_version" ] || { printf '%s\n' 'ERROR: Native runtime version does not match release pin.' >&2; exit 1; }
reporting_runtime_verified=1

registry_failure_stage=runtime-write
install -d -m 700 "$install_root"
mkdir -p "$shim_dir"
if [ -f "$runtime_path" ] && [ ! -L "$runtime_path" ] && [ -x "$runtime_path" ] && cmp -s "$runtime_path" "$runtime_download"; then
    runtime_matches=1
else
    if [ -f "$runtime_path" ]; then
        cp "$runtime_path" "$runtime_rollback"
    fi
    if ! install -m 755 "$runtime_download" "$runtime_path"; then
        printf '%s\n' 'ERROR: Failed to stage the native Reparo runtime.' >&2
        exit 1
    fi
fi
registry_failure_stage=runtime-activation
installed_hash_valid=1
if [ -n "$release_hash" ]; then
    installed_hash=$(sha256sum "$runtime_path" | cut -d ' ' -f 1 | tr '[:lower:]' '[:upper:]')
    [ "$installed_hash" = "$release_hash" ] || installed_hash_valid=0
fi
if [ "$installed_hash_valid" -ne 1 ] || ! sh -n "$runtime_path" || ! version_output=$("$runtime_path" --version 2>/dev/null) || ! printf '%s\n' "$version_output" | grep -Fx "Reparo Linux $expected_version" >/dev/null; then
    if [ -f "$runtime_rollback" ]; then
        cp "$runtime_rollback" "$runtime_path"
        printf '%s\n' "ERROR: Native runtime post-install validation failed; restored previous runtime: $runtime_path" >&2
    elif [ "$runtime_matches" -eq 0 ]; then
        rm -f "$runtime_path"
        printf '%s\n' "ERROR: Native runtime post-install validation failed; removed incomplete first install: $runtime_path" >&2
    else
        printf '%s\n' "ERROR: Existing runtime failed post-install validation: $runtime_path" >&2
    fi
    exit 1
fi
legacy_runtime="$install_root/Reparo.ps1"
if [ -f "$legacy_runtime" ]; then
    rm -f "$legacy_runtime"
    printf '%s\n' "Removed legacy PowerShell runtime: $legacy_runtime"
fi
printf '#!/usr/bin/env sh\nexec %s "$@"\n' "$(quote_shell "$runtime_path")" >"$shim_path"
chmod 755 "$shim_path"

registry_failure_stage=schedule
# Keep the native runner on the reviewed immutable release channel weekly.
# A user crontab entry is used because Linux has no universal machine scheduler.
if command -v crontab >/dev/null 2>&1; then
    self_update_marker='# Reparo self-update task'
    self_update_crontab=$(mktemp "${TMPDIR:-/tmp}/reparo-self-update-crontab.XXXXXX")
    if [ -n "$self_update_existing" ]; then
        printf '%s\n' "$self_update_existing" | awk -v marker="$self_update_marker" 'substr($0,length($0)-length(marker)+1)!=marker' >"$self_update_crontab"
    else : >"$self_update_crontab"; fi
    printf '%s\n' "0 10 * * 2 $(quote_shell "$shim_path") --new $self_update_marker" >>"$self_update_crontab"
    current=$(read_crontab_state) || { rm -f "$self_update_crontab"; exit 1; }
    [ "$current" = "$self_update_existing" ] || { rm -f "$self_update_crontab"; printf '%s\n' 'ERROR: Crontab changed concurrently; runtime installed but self-update schedule not replaced.' >&2; exit 1; }
    if crontab "$self_update_crontab"; then
        registered=$(read_crontab_state) || { rm -f "$self_update_crontab"; exit 1; }
        expected_crontab=$(cat "$self_update_crontab")
        [ "$registered" = "$expected_crontab" ] || { rm -f "$self_update_crontab"; printf '%s\n' 'ERROR: Runtime installed, but self-update crontab verification failed.' >&2; exit 1; }
        printf '%s\n' 'Created/updated weekly self-update cron task: Tuesday 10:00 AM (reparo --new).'
    else
        rm -f "$self_update_crontab"
        printf '%s\n' 'ERROR: Runtime installed, but weekly self-update registration failed; installation is incomplete.' >&2
        exit 1
    fi
    rm -f "$self_update_crontab"
else
    printf '%s\n' 'WARNING: crontab is unavailable; skipped the Reparo weekly self-update schedule.' >&2
fi

hash -r 2>/dev/null || true
case ":$PATH:" in
    *":$shim_dir:"*) printf '%s\n' "PATH already includes $shim_dir." ;;
    *)
        printf '%s\n' "NOTE: Add this to your shell profile if 'reparo' is not found:"
        printf '%s\n' '  export PATH="$HOME/.local/bin:$PATH"'
        ;;
esac

registry_failure_stage=''
if [ "$runtime_matches" -eq 1 ]; then
    printf '%s\n' "  [UP TO DATE]  Reparo Linux $expected_version"
elif [ "$registry_fresh" -eq 1 ]; then
    printf '%s\n' "  [INSTALLED]   Reparo Linux $expected_version"
elif [ -n "$reporting_previous_version" ] && [ "$reporting_previous_version" != "$expected_version" ]; then
    printf '%s\n' "  [UPDATED]     Reparo Linux $reporting_previous_version -> $expected_version"
else
    printf '%s\n' "  [REFRESHED]   Reparo Linux $expected_version"
fi

if [ "$REPARO_QUIET" = "1" ]; then
    printf '%s\n' "Quiet install log: $REPARO_INSTALL_LOG"
fi
