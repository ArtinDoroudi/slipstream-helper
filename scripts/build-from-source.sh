#!/usr/bin/env bash
#
# build-from-source.sh - Clone and build Slipstream from source
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER_DIR="$(dirname "$SCRIPT_DIR")"
DIST_DIR="${HELPER_DIR}/dist"
SLIPSTREAM_REPO="https://github.com/EndPositive/slipstream.git"
SLIPSTREAM_DIR="${HELPER_DIR}/slipstream-src"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info()  { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Build Slipstream from source.

Options:
    -d, --debug         Build with debug symbols (default: release)
    -s, --static        Enable static linking where possible
    -l, --logging       Enable picoquic logging library
    -c, --clean         Clean build directory before building
    -j, --jobs N        Number of parallel build jobs (default: auto)
    -o, --output DIR    Output directory for binaries (default: ./dist)
    -h, --help          Show this help message

Examples:
    $(basename "$0")                    # Release build
    $(basename "$0") --debug --logging  # Debug build with logging
    $(basename "$0") --static           # Static release build
EOF
    exit 0
}

# Parse arguments
BUILD_TYPE="release"
STATIC_BUILD=false
ENABLE_LOGGING=false
CLEAN_BUILD=false
JOBS=""
OUTPUT_DIR=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -d|--debug)    BUILD_TYPE="debug"; shift ;;
        -s|--static)   STATIC_BUILD=true; shift ;;
        -l|--logging)  ENABLE_LOGGING=true; shift ;;
        -c|--clean)    CLEAN_BUILD=true; shift ;;
        -j|--jobs)     JOBS="$2"; shift 2 ;;
        -o|--output)   OUTPUT_DIR="$2"; shift 2 ;;
        -h|--help)     usage ;;
        *)             log_error "Unknown option: $1"; usage ;;
    esac
done

OUTPUT_DIR="${OUTPUT_DIR:-$DIST_DIR}"

check_deps() {
    log_info "Checking build dependencies..."
    
    local missing=()
    for cmd in meson cmake git ninja; do
        if ! command -v "$cmd" &>/dev/null; then
            missing+=("$cmd")
        fi
    done
    
    if [ ${#missing[@]} -gt 0 ]; then
        log_error "Missing dependencies: ${missing[*]}"
        log_info "Run: ./scripts/install-deps.sh"
        exit 1
    fi
    
    log_ok "All build dependencies found"
}

clone_repo() {
    if [ -d "$SLIPSTREAM_DIR" ]; then
        log_info "Slipstream source exists, updating..."
        cd "$SLIPSTREAM_DIR"
        git fetch --all
        git pull --ff-only || log_warn "Could not fast-forward, using existing state"
        git submodule update --init --recursive
    else
        log_info "Cloning Slipstream repository..."
        git clone --recurse-submodules "$SLIPSTREAM_REPO" "$SLIPSTREAM_DIR"
    fi
    
    cd "$SLIPSTREAM_DIR"
    log_ok "Source ready at: $SLIPSTREAM_DIR"
}

setup_macos_openssl() {
    if [[ "$OSTYPE" == "darwin"* ]]; then
        if command -v brew &>/dev/null; then
            local openssl_prefix
            openssl_prefix="$(brew --prefix openssl@3 2>/dev/null || brew --prefix openssl 2>/dev/null || true)"
            if [ -n "$openssl_prefix" ] && [ -d "$openssl_prefix" ]; then
                export PKG_CONFIG_PATH="${openssl_prefix}/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
                log_info "Set PKG_CONFIG_PATH for OpenSSL: $openssl_prefix"
            fi
        fi
    fi
}

build_slipstream() {
    cd "$SLIPSTREAM_DIR"
    
    local build_dir="build"
    
    if [ "$CLEAN_BUILD" = true ] && [ -d "$build_dir" ]; then
        log_info "Cleaning previous build..."
        rm -rf "$build_dir"
    fi
    
    # Build meson setup command
    local meson_args=()
    
    if [ "$BUILD_TYPE" = "release" ]; then
        meson_args+=(--buildtype=release -Db_lto=true --warnlevel=0)
    else
        meson_args+=(--buildtype=debug)
    fi
    
    if [ "$STATIC_BUILD" = true ]; then
        meson_args+=(-Ddefault_library=static)
    fi
    
    if [ "$ENABLE_LOGGING" = true ]; then
        meson_args+=(-Dbuild_loglib=true)
    fi
    
    if [ ! -d "$build_dir" ]; then
        log_info "Configuring with meson..."
        log_info "Options: ${meson_args[*]}"
        meson setup "${meson_args[@]}" "$build_dir"
    else
        log_info "Build directory exists, reconfiguring..."
        meson setup "${meson_args[@]}" "$build_dir" --reconfigure || true
    fi
    
    # Build
    log_info "Compiling..."
    local compile_args=(-C "$build_dir")
    if [ -n "$JOBS" ]; then
        compile_args+=(-j "$JOBS")
    fi
    meson compile "${compile_args[@]}"
    
    log_ok "Build completed"
}

install_binaries() {
    mkdir -p "$OUTPUT_DIR"
    
    local build_dir="${SLIPSTREAM_DIR}/build"
    local found=0
    
    for binary in slipstream-client slipstream-server; do
        if [ -f "${build_dir}/${binary}" ]; then
            cp "${build_dir}/${binary}" "$OUTPUT_DIR/"
            chmod +x "${OUTPUT_DIR}/${binary}"
            log_ok "Installed: ${OUTPUT_DIR}/${binary}"
            found=$((found + 1))
        fi
    done
    
    if [ $found -eq 0 ]; then
        log_error "No binaries found in ${build_dir}"
        log_info "Looking for executables..."
        find "$build_dir" -type f -perm +111 -name "slipstream*" 2>/dev/null || true
        exit 1
    fi
    
    echo ""
    log_ok "Binaries installed to: $OUTPUT_DIR"
    ls -la "$OUTPUT_DIR"/slipstream-* 2>/dev/null || true
}

main() {
    echo "=========================================="
    echo "  Slipstream Source Build"
    echo "=========================================="
    echo ""
    
    check_deps
    setup_macos_openssl
    clone_repo
    build_slipstream
    install_binaries
    
    echo ""
    echo "=========================================="
    log_ok "Build complete!"
    echo ""
    echo "Next steps:"
    echo "  1. Test: ${OUTPUT_DIR}/slipstream-server --help"
    echo "  2. Test: ${OUTPUT_DIR}/slipstream-client --help"
    echo "=========================================="
}

main "$@"

