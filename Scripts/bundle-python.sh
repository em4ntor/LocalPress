#!/bin/bash
# Package the command-line runtime used by the converter. All non-system
# libraries resolve relative to their loader, including the TLS libraries.
set -euo pipefail
src="/Library/Frameworks/Python.framework/Versions/3.13"
dest="$1"
mkdir -p "$dest/bin" "$dest/lib"
# The framework-level LICENSE is not in every install; the standard library always carries one.
if [ -f "$src/LICENSE" ]; then cp "$src/LICENSE" "$dest/"; else cp "$src/lib/python3.13/LICENSE.txt" "$dest/LICENSE"; fi
rsync -a --delete --exclude site-packages --exclude __pycache__ --exclude '*.pyc' \
    --exclude /test --exclude /idlelib --exclude /tkinter --exclude '_tkinter*.so' \
    --exclude /ensurepip --exclude '/config-*' "$src/lib/python3.13/" "$dest/lib/python3.13/"
cp "$src/Python" "$dest/lib/Python"
cp "$src/lib/libssl.3.dylib" "$src/lib/libcrypto.3.dylib" "$dest/lib/"
# Python.org's framework launcher can redirect to the installed Python.app.
# Link the ordinary CPython CLI entry point directly for a relocatable launcher.
cc -mmacosx-version-min=14.0 -x c - -o "$dest/bin/python3" -I"$src/include/python3.13" -F/Library/Frameworks -framework Python <<'C'
#include <Python.h>
int main(int argc, char **argv) { return Py_BytesMain(argc, argv); }
C
install_name_tool -change "$src/Python" @loader_path/../lib/Python "$dest/bin/python3"
install_name_tool -id @loader_path/Python "$dest/lib/Python"
install_name_tool -id @loader_path/libcrypto.3.dylib "$dest/lib/libcrypto.3.dylib"
install_name_tool -id @loader_path/libssl.3.dylib -change "$src/lib/libcrypto.3.dylib" @loader_path/libcrypto.3.dylib "$dest/lib/libssl.3.dylib"
for module in "$dest"/lib/python3.13/lib-dynload/{_hashlib,_ssl}*.so; do
    install_name_tool -change "$src/lib/libssl.3.dylib" @loader_path/../../libssl.3.dylib \
        -change "$src/lib/libcrypto.3.dylib" @loader_path/../../libcrypto.3.dylib "$module"
    codesign --force --sign - "$module"
done
for binary in "$dest/bin/python3" "$dest/lib/Python" "$dest"/lib/*.dylib; do
    codesign --force --sign - "$binary"
done
