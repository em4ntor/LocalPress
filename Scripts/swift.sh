#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Some upgraded Command Line Tools installations retain an older private
# manifest interface and a duplicate Clang module map. Isolate these locally.
cache="$PWD/.build/local-toolchain"
mkdir -p "$cache/modules"
export CLANG_MODULE_CACHE_PATH="$cache/modules"
export SWIFTPM_MODULECACHE_OVERRIDE="$cache/modules"
dev="${DEVELOPER_DIR:-$(xcode-select -p)}"
sdk="${SDKROOT:-$(DEVELOPER_DIR="$dev" xcrun --sdk macosx --show-sdk-path)}"
manifest="$dev/usr/lib/swift/pm/ManifestAPI"
arch="$(uname -m)"
interface="$manifest/PackageDescription.swiftmodule/$arch-apple-macos"
if [[ -f "$interface.private.swiftinterface" && "$interface.swiftinterface" -nt "$interface.private.swiftinterface" ]]; then
    target="$cache/pm/ManifestAPI"
    mkdir -p "$target/PackageDescription.swiftmodule"
    cp "$interface.swiftinterface" "$target/PackageDescription.swiftmodule/"
    ln -sf "$manifest/libPackageDescription.dylib" "$target/"
    export SWIFTPM_CUSTOM_LIBS_DIR="$cache/pm"
fi
command="$1"
shift
# SwiftPM links with --sysroot, which clang doesn't read the SDK version from, so the app would
# record its deployment target (macOS 14) as its SDK and macOS would show it without Liquid Glass.
flags=(-Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$sdk")
old="$dev/usr/include/swift/module.modulemap"
if [[ -f "$old" && -f "$dev/usr/include/swift/bridging.modulemap" ]] && grep -q 'module SwiftBridging' "$old" ; then
    touch "$cache/empty.modulemap"
    /usr/bin/python3 -c 'import json,sys; json.dump({"version":0,"roots":[{"type":"file","name":sys.argv[1],"external-contents":sys.argv[2]}]},sys.stdout)' "$old" "$cache/empty.modulemap" > "$cache/overlay.json"
    flags+=(-Xswiftc -vfsoverlay -Xswiftc "$cache/overlay.json")
fi
exec swift "$command" --manifest-cache local --disable-sandbox ${flags[@]+"${flags[@]}"} "$@"
