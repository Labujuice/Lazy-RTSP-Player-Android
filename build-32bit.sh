#!/usr/bin/env bash
# Build a 32-bit-only APK of Lazy RTSP Player (Android).
#
# Devices running a 64-bit kernel with 32-bit Android may pick the arm64-v8a
# native libraries from the universal APK, which a 32-bit process cannot load.
# This script builds an APK containing only 32-bit native libraries
# (armeabi-v7a + x86) and verifies that no 64-bit libraries are present.
#
# Usage:
#   ./build-32bit.sh            # Docker build (default, recommended)
#   ./build-32bit.sh --local    # Local Gradle build (JDK 17+, Android SDK 34, NDK)
#   ./build-32bit.sh --debug    # Also build the 32-bit Debug APK
#   ./build-32bit.sh --help     # Show this help
#
# Equivalent Gradle invocation:
#   ./gradlew assembleRelease -Pabi32=true
set -euo pipefail

MODE="docker"
BUILD_DEBUG="false"
IMAGE="rtsp-player-builder:v1.0"

usage() {
    sed -n '2,16p' "$0" | sed 's/^# \?//'
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        --docker) MODE="docker" ;;
        --local) MODE="local" ;;
        --debug) BUILD_DEBUG="true" ;;
        -h|--help) usage ;;
        *) echo "Unknown option: $1" >&2; echo "Run ./build-32bit.sh --help" >&2; exit 1 ;;
    esac
    shift
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

TASKS="assembleRelease"
if [ "$BUILD_DEBUG" = "true" ]; then
    TASKS="$TASKS assembleDebug"
fi

if [ "$MODE" = "docker" ]; then
    if ! command -v docker >/dev/null 2>&1; then
        echo "ERROR: docker is not installed. Use ./build-32bit.sh --local instead." >&2
        exit 1
    fi
    if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
        echo "Docker builder image not found, building it (one-time setup)..."
        docker build -t "$IMAGE" .
    fi
    echo "Building 32-bit APK(s) in Docker ($IMAGE): $TASKS -Pabi32=true"
    docker run --rm \
        -v "$ROOT":/workspace \
        -v "$HOME/.gradle":/root/.gradle \
        -w /workspace \
        "$IMAGE" \
        ./gradlew $TASKS -Pabi32=true
else
    if [ ! -x "$ROOT/gradlew" ]; then
        echo "ERROR: gradlew not found in $ROOT" >&2
        exit 1
    fi
    echo "Building 32-bit APK(s) locally: $TASKS -Pabi32=true"
    "$ROOT/gradlew" $TASKS -Pabi32=true
fi

verify_apk() {
    local apk="$1"
    local label="$2"
    if [ ! -f "$apk" ]; then
        echo "ERROR: expected APK not found: $apk" >&2
        exit 1
    fi
    echo "Verifying $label APK: $apk"
    if ! unzip -l "$apk" | grep -q "lib/armeabi-v7a/liblazyplayer.so"; then
        echo "ERROR: $apk is missing lib/armeabi-v7a/liblazyplayer.so" >&2
        exit 1
    fi
    if unzip -l "$apk" | grep -qE "lib/(arm64-v8a|x86_64)/"; then
        echo "ERROR: $apk contains 64-bit native libraries:" >&2
        unzip -l "$apk" | grep -E "lib/(arm64-v8a|x86_64)/" >&2
        exit 1
    fi
    echo "  OK: 32-bit native libraries only (no arm64-v8a / x86_64)"
    ls -lh "$apk"
}

RELEASE_APK="$(ls "$ROOT"/app/build/outputs/apk/release/*_32bit.apk 2>/dev/null | head -n 1)"
verify_apk "$RELEASE_APK" "32-bit Release"

if [ "$BUILD_DEBUG" = "true" ]; then
    DEBUG_APK="$(ls "$ROOT"/app/build/outputs/apk/debug/*_32bit.apk 2>/dev/null | head -n 1)"
    verify_apk "$DEBUG_APK" "32-bit Debug"
fi

echo "32-bit build succeeded."
echo "Release APK: $RELEASE_APK"
