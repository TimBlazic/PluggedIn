#!/bin/bash
# Builds Artifacts/FreeRDP.xcframework from pinned sources. Needs only Xcode; see ../README.md.
set -euo pipefail

source "$(dirname "$0")/freerdp-sources.sh"

IOS_VERSION=26.0
output=$package/Artifacts/FreeRDP.xcframework

build_openssl() {
    local target=$1 minimum_flag=$2 sdk_folder=$3
    local build=$sdk_folder/openssl-build
    rm -rf "$build" "$sdk_folder/openssl"
    mkdir -p "$build"
    (
        cd "$build"
        "$work/sources/openssl-$OPENSSL_VERSION/Configure" "$target" \
            --prefix=/openssl --libdir=lib --openssldir=/var/empty \
            no-shared no-module no-apps no-tests no-docs no-autoload-config \
            no-comp no-engine no-legacy no-quic no-srp no-ssl3 no-tls1 no-tls1_1 \
            "$minimum_flag=$IOS_VERSION"
        make -j "$jobs" build_libs
        make install_dev DESTDIR="$sdk_folder"
    ) >"$build.log" 2>&1 || { tail -40 "$build.log" >&2; exit 1; }
}

# Only the clipboard and graphics channels are compiled. A server can't talk to code that
# isn't there, so drives, printers, sound, cameras, smart cards and USB stay out for good.
freerdp_options=(
    -DBUILD_SHARED_LIBS=OFF
    -DBUILTIN_CHANNELS=ON
    # Link time optimization would tie the archive to one version of Xcode.
    -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF
    -DWITH_SERVER=OFF
    -DWITH_CLIENT=OFF
    -DWITH_CLIENT_COMMON=ON
    -DWITH_SAMPLE=OFF
    -DWITH_MANPAGES=OFF
    -DWITH_WINPR_TOOLS=OFF
    -DWITH_X11=OFF
    -DWITH_CCACHE=OFF
    -DWITH_CLANG_FORMAT=OFF
    -DWITH_FFMPEG=OFF
    -DWITH_SWSCALE=OFF
    -DWITH_OPENH264=OFF
    -DWITH_APPLE_VIDEOTOOLBOX=ON
    -DWITH_AAD=OFF
    -DWITH_WINPR_JSON=OFF
    -DWITH_KRB5=OFF
    -DWITH_SMARTCARD_PCSC=OFF
    -DWITH_PKCS11=OFF
    -DWITH_SMARTCARD_EMULATE=OFF
    -DWITH_CUPS=OFF
    -DWITH_FUSE=OFF
    -DWITH_OPUS=OFF
    -DWITH_LAME=OFF
    -DWITH_FAAD2=OFF
    -DWITH_FAAC=OFF
    -DWITH_FDK_AAC=OFF
    -DWITH_GSM=OFF
    -DWITH_SOXR=OFF
    -DWITH_INTERNAL_MD4=ON
    -DWITH_INTERNAL_MD5=ON
    -DWITH_INTERNAL_RC4=ON
)
for channel in "$work/sources/freerdp-$FREERDP_VERSION"/channels/*/ChannelOptions.cmake; do
    name=$(basename "$(dirname "$channel")")
    case $name in
        cliprdr | drdynvc | rdpgfx) enabled=ON ;;
        *) enabled=OFF ;;
    esac
    freerdp_options+=("-DCHANNEL_$(tr '[:lower:]' '[:upper:]' <<<"$name")=$enabled")
done

build_freerdp() {
    local sdk=$1 openssl=$2 prefix=$3 build=$4
    rm -rf "$build" "$prefix"
    {
        "$cmake" -S "$work/sources/freerdp-$FREERDP_VERSION" -B "$build" -G "Unix Makefiles" \
            -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_INSTALL_PREFIX=/freerdp -DCMAKE_INSTALL_LIBDIR=lib \
            -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk" -DCMAKE_OSX_ARCHITECTURES=arm64 \
            -DCMAKE_OSX_DEPLOYMENT_TARGET="$IOS_VERSION" \
            -DCMAKE_C_FLAGS="-ffile-prefix-map=$work/sources/freerdp-$FREERDP_VERSION=." \
            -DCMAKE_FIND_ROOT_PATH="$openssl" -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local;/opt/local" \
            -DPKG_CONFIG_EXECUTABLE=/usr/bin/false \
            -DOPENSSL_ROOT_DIR="$openssl" -DOPENSSL_USE_STATIC_LIBS=ON \
            "${freerdp_options[@]}" &&
            "$cmake" --build "$build" --parallel "$jobs" &&
            DESTDIR=$(dirname "$prefix") "$cmake" --install "$build"
    } >"$build.log" 2>&1 || { tail -40 "$build.log" >&2; exit 1; }
}

# One archive per platform with every library in it.
merge() {
    local openssl=$1 freerdp=$2 library=$3
    mkdir -p "$(dirname "$library")"
    local archives=()
    while IFS= read -r archive; do archives+=("$archive"); done \
        < <(find "$openssl/lib" "$freerdp/lib" -name '*.a' | sort)
    xcrun libtool -static -no_warning_for_no_symbols -o "$library" "${archives[@]}"
}

for platform in iphoneos:ios64-xcrun:-mios-version-min \
    iphonesimulator:iossimulator-arm64-xcrun:-mios-simulator-version-min; do
    IFS=: read -r sdk target minimum_flag <<<"$platform"
    echo "Building OpenSSL $OPENSSL_VERSION for $sdk"
    build_openssl "$target" "$minimum_flag" "$work/$sdk"
    echo "Building FreeRDP $FREERDP_VERSION for $sdk"
    build_freerdp "$sdk" "$work/$sdk/openssl" "$work/$sdk/freerdp" "$work/$sdk/freerdp-build"
    merge "$work/$sdk/openssl" "$work/$sdk/freerdp" "$work/$sdk/libFreeRDP.a"
done

headers=$work/headers
rm -rf "$headers" "$output"
mkdir -p "$headers" "$(dirname "$output")"
cp -R "$work/iphoneos/freerdp/include/freerdp3/freerdp" "$work/iphoneos/freerdp/include/winpr3/winpr" "$headers"
xcodebuild -create-xcframework \
    -library "$work/iphoneos/libFreeRDP.a" -headers "$headers" \
    -library "$work/iphonesimulator/libFreeRDP.a" -headers "$headers" \
    -output "$output"
cp "$work/sources/freerdp-$FREERDP_VERSION/LICENSE" "$output/LICENSE-FreeRDP"
cp "$work/sources/openssl-$OPENSSL_VERSION/LICENSE.txt" "$output/LICENSE-OpenSSL"
