#!/bin/bash
# Builds and runs the made-up computer that TestComputerTests connects to. It listens only on this
# Mac, on the port given as the first argument, until it is stopped with Control-C. See ../README.md.
set -euo pipefail
source "$(dirname "$0")/freerdp-sources.sh"

port=${1:-33890}
folder=$work/test-computer
source=$folder/source
server=$folder/build/server/shadow/cli/freerdp-shadow-cli
mkdir -p "$folder/home"

if [[ ! -f $folder/lib/libssl.a ]]; then
    echo "Building OpenSSL $OPENSSL_VERSION"
    mkdir -p "$folder/openssl-build"
    (
        cd "$folder/openssl-build"
        "$work/sources/openssl-$OPENSSL_VERSION/Configure" "darwin64-$(uname -m)-cc" --prefix=/ \
            --libdir=lib --openssldir=/var/empty no-shared no-module no-apps no-tests no-docs
        make -j "$jobs" build_libs
        make install_dev DESTDIR="$folder"
    ) >"$folder/openssl.log" 2>&1 || { tail -40 "$folder/openssl.log" >&2; exit 1; }
fi

echo "Building the test computer"
if [[ ! -d $source ]]; then cp -R "$work/sources/freerdp-$FREERDP_VERSION" "$source"; fi
cp "$package/Scripts/TestComputer/test_computer.c" "$source/server/shadow/Sample/sample_shadow.c"
{
    "$cmake" -S "$source" -B "$folder/build" -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=Release \
        -DBUILD_SHARED_LIBS=OFF -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF \
        -DWITH_SERVER=ON -DWITH_SHADOW=ON -DWITH_SHADOW_SUBSYSTEM=OFF -DWITH_WINPR_TOOLS=ON \
        -DWITH_PROXY=OFF -DWITH_PLATFORM_SERVER=OFF -DWITH_CLIENT=OFF -DWITH_SAMPLE=OFF \
        -DWITH_MANPAGES=OFF -DWITH_X11=OFF -DWITH_FFMPEG=OFF -DWITH_SWSCALE=OFF -DWITH_OPENH264=OFF \
        -DWITH_APPLE_VIDEOTOOLBOX=ON -DWITH_AAD=OFF -DWITH_WINPR_JSON=OFF -DWITH_KRB5=OFF \
        -DWITH_SMARTCARD_PCSC=OFF -DWITH_PKCS11=OFF -DWITH_CUPS=OFF -DWITH_FUSE=OFF -DWITH_OPUS=OFF \
        -DWITH_INTERNAL_MD4=ON -DWITH_INTERNAL_MD5=ON -DWITH_INTERNAL_RC4=ON \
        -DCHANNEL_URBDRC=OFF -DCHANNEL_TSMF=OFF \
        -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local;/opt/local" \
        -DPKG_CONFIG_EXECUTABLE=/usr/bin/false \
        -DOPENSSL_ROOT_DIR="$folder" -DOPENSSL_USE_STATIC_LIBS=ON
    "$cmake" --build "$folder/build" --parallel "$jobs"
} >"$folder/build.log" 2>&1 || { tail -40 "$folder/build.log" >&2; exit 1; }

# The login that TestComputerTests uses. It opens nothing but this program.
hash=$("$folder/build/winpr/tools/hash-cli/winpr-hash" -u tester -p loopback-only -f default)
printf 'tester:::%s:::\n' "$hash" >"$folder/users"

echo "The test computer listens on 127.0.0.1:$port"
export HOME=$folder/home XDG_CONFIG_HOME=$folder/home
exec "$server" /port:"$port" /bind-address:127.0.0.1 /sam-file:"$folder/users" \
    /sec:nla +server-side-cursor >"$folder/server.log" 2>&1
