#!/bin/bash
# Build SBPE for macOS. Needs the Xcode Command Line Tools (xcode-select --install).
# StarBreak's mac client is x86_64, so everything is built for x86_64 and the
# game (and the loader) run under Rosetta on Apple Silicon.
set -euo pipefail
cd "$(dirname "$0")"

if ! xcode-select -p >/dev/null 2>&1; then
    echo "Command Line Tools missing: run 'xcode-select --install' first" >&2
    exit 1
fi

. ./find_python.sh
if ! find_sbpe_python; then
    sbpe_python_help >&2
    exit 1
fi
PY=(arch -x86_64 "$SBPE_PY")
echo "using $("${PY[@]}" -c 'import sys; print("Python %d.%d.%d" % sys.version_info[:3])') ($SBPE_PY)"
# build only the Intel version (universal Pythons ask for arm64 too)
export ARCHFLAGS="-arch x86_64"
# the build runs Python as x86_64, and child processes inherit that; since
# macOS 27 the Command Line Tools' compiler driver (xcrun) is arm64-only, so
# start the compiler natively (it still produces x86_64 code: -arch x86_64)
if [ "$(uname -m)" = "arm64" ]; then
    export CC="arch -arm64 /usr/bin/clang" CXX="arch -arm64 /usr/bin/clang++"
fi

# libs/subhook and libs/plthook are git submodules: a plain "git clone" or
# GitHub's "Download ZIP" leaves them empty, so fetch them if needed.
# (pinned commits, same as the submodule entries)
fetch_lib() {  # name url commit file-that-must-exist
    local name="$1" url="$2" commit="$3" check="$4"
    [ -f "libs/$name/$check" ] && return 0
    echo "fetching libs/$name"
    if [ -d .git ] && git submodule update --init "libs/$name" 2>/dev/null \
            && [ -f "libs/$name/$check" ]; then
        return 0
    fi
    mkdir -p "libs/$name"
    curl -sfL "$url/archive/$commit.tar.gz" | tar xz -C "libs/$name" --strip-components=1
    if [ ! -f "libs/$name/$check" ]; then
        echo "error: could not download libs/$name from $url" >&2
        exit 1
    fi
}
fetch_lib subhook https://github.com/Dasharo/subhook \
    29cb47ea7674b36cf2b742c11cf2568add1f47fc subhook_x86.c
fetch_lib plthook https://github.com/kubo/plthook \
    bab7db26896d9c92b7bead673ea91a7cb6071604 plthook.h

# subhook needs x86_64 fixes (near trampolines, instruction decoder)
if ! grep -q "sbpe:" libs/subhook/subhook_x86.c; then
    echo "patching libs/subhook"
    # -t: never stop to ask questions, fail instead
    patch -t -p1 -N -d libs/subhook < patches/subhook-x86_64-fixes.patch
fi

export PYTHONPATH="$PWD/site-packages"
if ! "${PY[@]}" -c "import cffi, PIL, google.protobuf, setuptools" 2>/dev/null; then
    # modules are built for one Python version: start over for a new one
    echo "installing python modules into site-packages/"
    rm -rf site-packages
    "${PY[@]}" -m pip install --disable-pip-version-check -q --target site-packages \
        cffi Pillow "protobuf==3.20.3" setuptools
fi

echo "testing subhook decoder"
mkdir -p build
clang -arch x86_64 -w patches/test_subhook_disasm.c -o build/test_subhook_disasm
arch -x86_64 build/test_subhook_disasm > /dev/null

echo "building rectbinpack"
(cd rectbinpack && "${PY[@]}" rbp_builder.py > ../build/rbp.log 2>&1) \
    || { tail -20 build/rbp.log; exit 1; }

echo "building remote.bin"
"${PY[@]}" builder.py > build/build.log 2>&1 || { grep -E "error" build/build.log; exit 1; }
# drop debug info (it records local build paths), then ad-hoc sign so macOS
# is happy to load the freshly built code
strip -S build/remote.bin rectbinpack/_rbp*.so
codesign -f -s - build/remote.bin rectbinpack/_rbp*.so 2>/dev/null || true
"${PY[@]}" -c 'import sys; print("%d.%d" % sys.version_info[:2])' > build/python_version
echo "$SBPE_PY" > build/python_path

[ -f config.ini ] || {
    sed -e "s|^game = .*|game = ~/Library/Application Support/Steam/steamapps/common/StarBreak/MVMMOClient.app|" \
        config_template.ini > config.ini
    echo "created config.ini"
}
echo "done: start the game with ./run.command (Steam must be running)"
