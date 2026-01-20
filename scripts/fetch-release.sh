#!/usr/bin/env bash
#
# fetch-release.sh - Download Slipstream binaries from GitHub releases
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER_DIR="$(dirname "$SCRIPT_DIR")"
DIST_DIR="${HELPER_DIR}/dist"
GITHUB_REPO="EndPositive/slipstream"
GITHUB_API="https://api.github.com/repos/${GITHUB_REPO}/releases"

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

Download Slipstream binaries from GitHub releases.

Options:
    -v, --version VER   Specific version to download (default: latest)
    -o, --output DIR    Output directory (default: ./dist)
    -c, --client-only   Download only the client binary
    -s, --server-only   Download only the server binary
    -l, --list          List available releases
    -h, --help          Show this help message

Examples:
    $(basename "$0")                    # Download latest for current platform
    $(basename "$0") --version v0.0.1   # Download specific version
    $(basename "$0") --client-only      # Download only client
EOF
    exit 0
}

# Parse arguments
VERSION="latest"
OUTPUT_DIR=""
CLIENT_ONLY=false
SERVER_ONLY=false
LIST_RELEASES=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        -v|--version)     VERSION="$2"; shift 2 ;;
        -o|--output)      OUTPUT_DIR="$2"; shift 2 ;;
        -c|--client-only) CLIENT_ONLY=true; shift ;;
        -s|--server-only) SERVER_ONLY=true; shift ;;
        -l|--list)        LIST_RELEASES=true; shift ;;
        -h|--help)        usage ;;
        *)                log_error "Unknown option: $1"; usage ;;
    esac
done

OUTPUT_DIR="${OUTPUT_DIR:-$DIST_DIR}"

detect_platform() {
    local os arch
    
    case "$OSTYPE" in
        linux-gnu*) os="linux" ;;
        darwin*)    os="darwin" ;;
        msys*|cygwin*|mingw*) os="windows" ;;
        *)          log_error "Unsupported OS: $OSTYPE"; exit 1 ;;
    esac
    
    case "$(uname -m)" in
        x86_64|amd64)   arch="x86_64" ;;
        aarch64|arm64)  arch="aarch64" ;;
        armv7l)         arch="armv7" ;;
        *)              log_error "Unsupported arch: $(uname -m)"; exit 1 ;;
    esac
    
    echo "${os}-${arch}"
}

list_releases() {
    log_info "Fetching available releases..."
    
    local releases
    releases=$(curl -sfL "${GITHUB_API}" 2>/dev/null || true)
    
    if [ -z "$releases" ]; then
        log_error "Failed to fetch releases from GitHub"
        exit 1
    fi
    
    echo ""
    echo "Available releases:"
    echo "$releases" | grep -o '"tag_name": *"[^"]*"' | sed 's/"tag_name": *"/  /;s/"$//' | head -20
    echo ""
}

get_release_info() {
    local ver="$1"
    local url
    
    if [ "$ver" = "latest" ]; then
        url="${GITHUB_API}/latest"
    else
        url="${GITHUB_API}/tags/${ver}"
    fi
    
    curl -sfL "$url" 2>/dev/null
}

download_binary() {
    local url="$1"
    local dest="$2"
    local name
    name=$(basename "$dest")
    
    log_info "Downloading: $name"
    
    if command -v curl &>/dev/null; then
        curl -sfL -o "$dest" "$url" || return 1
    elif command -v wget &>/dev/null; then
        wget -q -O "$dest" "$url" || return 1
    else
        log_error "Neither curl nor wget found"
        exit 1
    fi
    
    chmod +x "$dest"
    log_ok "Downloaded: $dest"
}

main() {
    echo "=========================================="
    echo "  Slipstream Release Downloader"
    echo "=========================================="
    echo ""
    
    if [ "$LIST_RELEASES" = true ]; then
        list_releases
        exit 0
    fi
    
    local platform
    platform=$(detect_platform)
    log_info "Detected platform: $platform"
    
    log_info "Fetching release info (${VERSION})..."
    local release_info
    release_info=$(get_release_info "$VERSION")
    
    if [ -z "$release_info" ]; then
        log_error "Failed to fetch release: $VERSION"
        log_info "Use --list to see available releases"
        exit 1
    fi
    
    local tag_name
    tag_name=$(echo "$release_info" | grep -o '"tag_name": *"[^"]*"' | head -1 | sed 's/"tag_name": *"//;s/"$//')
    
    if [ -z "$tag_name" ]; then
        log_error "Could not determine version from release info"
        exit 1
    fi
    
    log_info "Version: $tag_name"
    
    mkdir -p "$OUTPUT_DIR"
    
    local base_url="https://github.com/${GITHUB_REPO}/releases/download/${tag_name}"
    local downloaded=0
    
    # Download client
    if [ "$SERVER_ONLY" = false ]; then
        local client_name="slipstream-client-${tag_name}-${platform}"
        local client_url="${base_url}/${client_name}"
        local client_dest="${OUTPUT_DIR}/slipstream-client"
        
        if download_binary "$client_url" "$client_dest"; then
            downloaded=$((downloaded + 1))
        else
            log_warn "Client binary not found for platform: $platform"
            # Try alternate naming
            client_name="slipstream-client-${tag_name}-linux-x86_64"
            client_url="${base_url}/${client_name}"
            if [ "$platform" != "linux-x86_64" ]; then
                log_info "Trying: $client_name"
                if download_binary "$client_url" "$client_dest"; then
                    downloaded=$((downloaded + 1))
                    log_warn "Downloaded linux-x86_64 binary (may not work on $platform)"
                fi
            fi
        fi
    fi
    
    # Download server
    if [ "$CLIENT_ONLY" = false ]; then
        local server_name="slipstream-server-${tag_name}-${platform}"
        local server_url="${base_url}/${server_name}"
        local server_dest="${OUTPUT_DIR}/slipstream-server"
        
        if download_binary "$server_url" "$server_dest"; then
            downloaded=$((downloaded + 1))
        else
            log_warn "Server binary not found for platform: $platform"
            server_name="slipstream-server-${tag_name}-linux-x86_64"
            server_url="${base_url}/${server_name}"
            if [ "$platform" != "linux-x86_64" ]; then
                log_info "Trying: $server_name"
                if download_binary "$server_url" "$server_dest"; then
                    downloaded=$((downloaded + 1))
                    log_warn "Downloaded linux-x86_64 binary (may not work on $platform)"
                fi
            fi
        fi
    fi
    
    if [ $downloaded -eq 0 ]; then
        log_error "No binaries downloaded"
        log_info "You may need to build from source: ./scripts/build-from-source.sh"
        exit 1
    fi
    
    echo ""
    log_ok "Downloaded $downloaded binary(ies) to: $OUTPUT_DIR"
    ls -la "$OUTPUT_DIR"/slipstream-* 2>/dev/null || true
    
    echo ""
    echo "Next steps:"
    echo "  1. Test: ${OUTPUT_DIR}/slipstream-server --help"
    echo "  2. Test: ${OUTPUT_DIR}/slipstream-client --help"
}

main "$@"

