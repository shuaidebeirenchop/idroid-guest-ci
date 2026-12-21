#!/bin/bash
set -euo pipefail
ROOT="$PWD"
DEPS="$ROOT/deps"
OUT="$ROOT/out"
rm -rf "$OUT"
mkdir -p "$OUT"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
echo "SDK=$SDK"
xcrun --sdk iphoneos clang --version
COMMON=(-G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64e -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO)

# generate_kbsync lives in src/store/core.cpp, which CMake only adds with
# APPLE_AUTH_WITH_TESTFLIGHT=ON (and that flag also requires curl/client).
# We only need the store core symbols, so add the source directly.
python3 - <<'PY'
p = 'deps/apple-auth/CMakeLists.txt'
s = open(p).read()
if '    src/store/core.cpp)' not in s:
    old = '    src/sap/certificate.cpp)'
    assert old in s
    s = s.replace(old, '    src/sap/certificate.cpp\n    src/store/core.cpp)', 1)
    open(p, 'w').write(s)
    print('patched CMakeLists: added src/store/core.cpp')
else:
    print('CMakeLists already includes store core')
PY

cmake -S "$DEPS/mbedtls" -B "$OUT/mbedtls" "${COMMON[@]}" \
  -DENABLE_TESTING=OFF -DENABLE_PROGRAMS=OFF \
  -DUSE_SHARED_MBEDTLS_LIBRARY=OFF -DUSE_STATIC_MBEDTLS_LIBRARY=ON \
  -DCMAKE_INSTALL_PREFIX="$OUT/mbedtls-install"
cmake --build "$OUT/mbedtls" --target mbedcrypto mbedx509 --parallel 4
mkdir -p "$OUT/mbedtls-install/lib" "$OUT/mbedtls-install/include"
cp "$OUT/mbedtls/library/libmbedcrypto.a" "$OUT/mbedtls/library/libmbedx509.a" "$OUT/mbedtls-install/lib/"
cp -R "$DEPS/mbedtls/include/"* "$OUT/mbedtls-install/include/"
if [ -d "$OUT/mbedtls/include" ]; then cp -R "$OUT/mbedtls/include/"* "$OUT/mbedtls-install/include/" 2>/dev/null || true; fi

cmake -S "$DEPS/apple-auth" -B "$OUT/apple-auth" "${COMMON[@]}" \
  -DCMAKE_PREFIX_PATH="$OUT/mbedtls-install" \
  -DCMAKE_FIND_ROOT_PATH="$OUT/mbedtls-install" \
  -DAPPLE_AUTH_WITH_CLIENT=OFF -DAPPLE_AUTH_WITH_CURL=OFF \
  -DAPPLE_AUTH_BUILD_EXAMPLES=OFF -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_INSTALL_PREFIX="$OUT/apple-auth-install"
cmake --build "$OUT/apple-auth" --target apple_auth --parallel 4
cmake --install "$OUT/apple-auth" --prefix "$OUT/apple-auth-install"

libtool -static -o "$OUT/libapple_auth_arm64e.a" \
  "$OUT/apple-auth-install"/lib/libapple_auth*.a "$OUT/mbedtls-install"/lib/*.a
mkdir -p "$OUT/aa_inc"
cp -R "$OUT/apple-auth-install/include/"* "$OUT/aa_inc/"

xcrun --sdk iphoneos clang++ -arch arm64e -isysroot "$SDK" -miphoneos-version-min=26.0 \
  -std=c++20 -Os -fobjc-arc -Wall -Wextra \
  -I"$DEPS/apple-auth/include" -I"$OUT/aa_inc" \
  "$DEPS/hakios/userland/redwood_anisetted.mm" \
  "$OUT/libapple_auth_arm64e.a" \
  -framework Foundation -framework Security \
  -o "$OUT/redwood_anisetted"
codesign -f -s - "$OUT/redwood_anisetted"
codesign -v "$OUT/redwood_anisetted"

xcrun --sdk iphoneos clang -arch arm64e -isysroot "$SDK" -miphoneos-version-min=26.0 \
  -Os -Wall -Wextra -I"$DEPS/hakios/userland" \
  "$DEPS/hakios/userland/redwood_fpdec.c" -o "$OUT/redwood_fpdec"
codesign -f -s - "$OUT/redwood_fpdec"

xcrun --sdk iphoneos clang -arch arm64e -isysroot "$SDK" -miphoneos-version-min=26.0 \
  -Os -Wall -Wextra -I"$DEPS/hakios/userland" \
  "$DEPS/hakios/userland/redwood_bio_ctl.c" -o "$OUT/redwood_bio_ctl"
codesign -f -s - "$OUT/redwood_bio_ctl"

# Store / accountsd / akd compatibility dylib (injected as a tweak into daemons).
xcrun --sdk iphoneos clang -arch arm64e -isysroot "$SDK" -miphoneos-version-min=26.0 \
  -Os -fobjc-arc -fblocks -dynamiclib -Wall -Wextra \
  -install_name /redwood/lib/libredwood26_store.dylib \
  -I"$DEPS/hakios/userland" \
  -framework Foundation -framework CoreFoundation -framework Security -lobjc \
  "$DEPS/hakios/userland/inject_store26.m" -o "$OUT/libredwood26_store.dylib"
codesign -f -s - "$OUT/libredwood26_store.dylib"

# Installer / FileProvider / HFSX FairPlay guard dylib.
xcrun --sdk iphoneos clang -arch arm64e -isysroot "$SDK" -miphoneos-version-min=26.0 \
  -Os -dynamiclib -Wall -Wextra \
  -install_name /redwood/lib/libredwood26_fp.dylib \
  -I"$DEPS/hakios/userland" \
  -lobjc \
  "$DEPS/hakios/userland/inject_fp26.c" -o "$OUT/libredwood26_fp.dylib"
codesign -f -s - "$OUT/libredwood26_fp.dylib"

file "$OUT/redwood_anisetted" "$OUT/redwood_fpdec" "$OUT/redwood_bio_ctl" "$OUT/libredwood26_store.dylib" "$OUT/libredwood26_fp.dylib"
otool -L "$OUT/redwood_anisetted"
otool -L "$OUT/redwood_fpdec"
otool -L "$OUT/redwood_bio_ctl"
otool -L "$OUT/libredwood26_store.dylib"
otool -L "$OUT/libredwood26_fp.dylib"
ls -l "$OUT"
