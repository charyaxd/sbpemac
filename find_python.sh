# Sourced by run.command and build_mac.sh: sets SBPE_PY to a Python 3 that can
# run as x86_64 (Intel). StarBreak's mac client is Intel-only, and SBPE runs
# inside it, so it needs an Intel-capable Python (on Apple Silicon it runs
# through Rosetta).
#
# Since macOS 27, the Python of Apple's Command Line Tools is Apple-Silicon-only,
# so the python.org installer (a "universal2" build: Intel + Apple Silicon) is
# preferred. Set SBPE_PYTHON to force a particular interpreter.

sbpe_python_ok() {  # python -> succeeds if it runs as x86_64
    [ -x "$1" ] && arch -x86_64 "$1" -c 'import sys' >/dev/null 2>&1
}

find_sbpe_python() {
    local c
    if [ -n "${SBPE_PYTHON:-}" ] && sbpe_python_ok "$SBPE_PYTHON"; then
        SBPE_PY="$SBPE_PYTHON"; return 0
    fi
    # python.org installs, newest first (skip free-threaded "t" builds)
    for c in $(ls -d /Library/Frameworks/Python.framework/Versions/3.* 2>/dev/null \
               | grep -v 't$' | sort -V -r); do
        if sbpe_python_ok "$c/bin/python3"; then
            SBPE_PY="$c/bin/python3"; return 0
        fi
    done
    # Intel Homebrew, then Apple's (older Command Line Tools were universal)
    for c in /usr/local/bin/python3 /Library/Developer/CommandLineTools/usr/bin/python3; do
        if sbpe_python_ok "$c"; then
            SBPE_PY="$c"; return 0
        fi
    done
    SBPE_PY=""
    return 1
}

sbpe_python_help() {
    echo "SBPE needs a Python that can run as Intel (x86_64): StarBreak is an"
    echo "Intel-only game and SBPE runs inside it."
    echo
    echo "Install Python from python.org (free):"
    echo "  1. On the page that opens, download the latest Python 3"
    echo "     \"macOS 64-bit universal2 installer\""
    echo "  2. Open it and click through the installer"
    echo "  3. Double-click run.command again"
}
