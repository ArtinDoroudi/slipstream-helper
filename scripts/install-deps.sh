#!/usr/bin/env bash
#
# install-deps.sh - Install Slipstream build dependencies
# Supports: Ubuntu/Debian, macOS (Homebrew), WSL
#
set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info()  { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }

detect_os() {
    if [[ "$OSTYPE" == "linux-gnu"* ]]; then
        if [ -f /etc/os-release ]; then
            . /etc/os-release
            case "$ID" in
                ubuntu|debian|linuxmint|pop)
                    echo "debian"
                    ;;
                fedora|rhel|centos|rocky|alma)
                    echo "redhat"
                    ;;
                arch|manjaro)
                    echo "arch"
                    ;;
                *)
                    if [ -n "${ID_LIKE:-}" ]; then
                        case "$ID_LIKE" in
                            *debian*|*ubuntu*) echo "debian" ;;
                            *rhel*|*fedora*)   echo "redhat" ;;
                            *arch*)            echo "arch" ;;
                            *)                 echo "unknown" ;;
                        esac
                    else
                        echo "unknown"
                    fi
                    ;;
            esac
        else
            echo "unknown"
        fi
    elif [[ "$OSTYPE" == "darwin"* ]]; then
        echo "macos"
    elif [[ "$OSTYPE" == "msys" ]] || [[ "$OSTYPE" == "cygwin" ]]; then
        echo "windows"
    else
        echo "unknown"
    fi
}

check_command() {
    if command -v "$1" &>/dev/null; then
        return 0
    fi
    return 1
}

install_debian() {
    log_info "Detected Debian/Ubuntu-based system"
    
    log_info "Updating package lists..."
    sudo apt-get update -qq
    
    local packages=(
        meson
        cmake
        git
        pkg-config
        libssl-dev
        ninja-build
        clang
        curl
        wget
        build-essential
    )
    
    log_info "Installing: ${packages[*]}"
    sudo apt-get install -y "${packages[@]}"
    
    log_ok "Dependencies installed successfully"
}

install_macos() {
    log_info "Detected macOS"
    
    if ! check_command brew; then
        log_error "Homebrew not found. Install it from https://brew.sh"
        log_info "Run: /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
        exit 1
    fi
    
    local packages=(
        meson
        cmake
        git
        pkg-config
        openssl@3
        ninja
        llvm
        curl
        wget
    )
    
    log_info "Installing: ${packages[*]}"
    brew install "${packages[@]}" 2>/dev/null || true
    
    # Ensure openssl is linked properly
    if brew --prefix openssl@3 &>/dev/null; then
        log_info "OpenSSL 3 installed at: $(brew --prefix openssl@3)"
        log_warn "You may need to set: export PKG_CONFIG_PATH=\"\$(brew --prefix openssl@3)/lib/pkgconfig:\$PKG_CONFIG_PATH\""
    fi
    
    log_ok "Dependencies installed successfully"
}

install_redhat() {
    log_info "Detected RHEL/Fedora-based system"
    
    local pm="dnf"
    if ! check_command dnf; then
        pm="yum"
    fi
    
    local packages=(
        meson
        cmake
        git
        pkgconfig
        openssl-devel
        ninja-build
        clang
        curl
        wget
        gcc
        gcc-c++
    )
    
    log_info "Installing: ${packages[*]}"
    sudo "$pm" install -y "${packages[@]}"
    
    log_ok "Dependencies installed successfully"
}

install_arch() {
    log_info "Detected Arch-based system"
    
    local packages=(
        meson
        cmake
        git
        pkgconf
        openssl
        ninja
        clang
        curl
        wget
        base-devel
    )
    
    log_info "Installing: ${packages[*]}"
    sudo pacman -S --noconfirm "${packages[@]}"
    
    log_ok "Dependencies installed successfully"
}

install_windows() {
    log_info "Detected Windows (MSYS2/Cygwin)"
    log_warn "For Windows, we recommend using WSL2 with Ubuntu"
    log_info "If using MSYS2, run in MSYS2 MinGW shell:"
    echo "  pacman -S mingw-w64-x86_64-meson mingw-w64-x86_64-cmake git mingw-w64-x86_64-openssl mingw-w64-x86_64-ninja mingw-w64-x86_64-clang"
    exit 1
}

verify_deps() {
    log_info "Verifying installed dependencies..."
    
    local missing=()
    local deps=(meson cmake git pkg-config ninja)
    
    for dep in "${deps[@]}"; do
        if check_command "$dep"; then
            local ver
            case "$dep" in
                meson)    ver=$(meson --version 2>/dev/null || echo "unknown") ;;
                cmake)    ver=$(cmake --version 2>/dev/null | head -1 | awk '{print $3}' || echo "unknown") ;;
                git)      ver=$(git --version 2>/dev/null | awk '{print $3}' || echo "unknown") ;;
                ninja)    ver=$(ninja --version 2>/dev/null || echo "unknown") ;;
                *)        ver="installed" ;;
            esac
            log_ok "$dep: $ver"
        else
            missing+=("$dep")
            log_error "$dep: NOT FOUND"
        fi
    done
    
    # Check for C/C++ compiler
    if check_command clang; then
        log_ok "clang: $(clang --version 2>/dev/null | head -1)"
    elif check_command gcc; then
        log_ok "gcc: $(gcc --version 2>/dev/null | head -1)"
    else
        missing+=("compiler")
        log_error "No C/C++ compiler found"
    fi
    
    # Check OpenSSL
    if check_command openssl; then
        log_ok "openssl: $(openssl version 2>/dev/null)"
    else
        log_warn "openssl CLI not found (library may still be present)"
    fi
    
    if [ ${#missing[@]} -gt 0 ]; then
        log_error "Missing dependencies: ${missing[*]}"
        return 1
    fi
    
    log_ok "All dependencies verified!"
    return 0
}

main() {
    echo "=========================================="
    echo "  Slipstream Dependency Installer"
    echo "=========================================="
    echo ""
    
    local os_type
    os_type=$(detect_os)
    
    case "$os_type" in
        debian)  install_debian ;;
        macos)   install_macos ;;
        redhat)  install_redhat ;;
        arch)    install_arch ;;
        windows) install_windows ;;
        *)
            log_error "Unsupported OS: $OSTYPE"
            log_info "Please install manually: meson, cmake, git, pkg-config, libssl-dev, ninja-build, clang"
            exit 1
            ;;
    esac
    
    echo ""
    verify_deps
}

# Allow sourcing without running
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi

