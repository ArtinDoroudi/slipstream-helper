#!/usr/bin/env bash
#
# install-service.sh - Install Slipstream as a systemd service
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER_DIR="$(dirname "$SCRIPT_DIR")"
DIST_DIR="${HELPER_DIR}/dist"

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
Usage: $(basename "$0") [OPTIONS] <server|client>

Install Slipstream as a systemd service.

Options:
    --enable            Enable service to start on boot
    --start             Start service after installation
    --uninstall         Remove the service
    -h, --help          Show this help message

Examples:
    sudo $(basename "$0") server --enable --start
    sudo $(basename "$0") client --enable
    sudo $(basename "$0") --uninstall server
EOF
    exit 0
}

# Check root
if [ "$(id -u)" -ne 0 ]; then
    log_error "This script must be run as root"
    echo "Run: sudo $0 $*"
    exit 1
fi

# Parse arguments
ENABLE=false
START=false
UNINSTALL=false
SERVICE_TYPE=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        server|client) SERVICE_TYPE="$1"; shift ;;
        --enable)      ENABLE=true; shift ;;
        --start)       START=true; shift ;;
        --uninstall)   UNINSTALL=true; shift ;;
        -h|--help)     usage ;;
        *)             log_error "Unknown option: $1"; usage ;;
    esac
done

if [ -z "$SERVICE_TYPE" ]; then
    log_error "Service type required: server or client"
    usage
fi

SERVICE_NAME="slipstream-${SERVICE_TYPE}"
SERVICE_FILE="${SCRIPT_DIR}/${SERVICE_NAME}.service"
SYSTEMD_DIR="/etc/systemd/system"
CONFIG_DIR="/etc/slipstream"

uninstall_service() {
    log_info "Uninstalling ${SERVICE_NAME}..."
    
    if systemctl is-active "${SERVICE_NAME}" &>/dev/null; then
        systemctl stop "${SERVICE_NAME}"
        log_ok "Stopped ${SERVICE_NAME}"
    fi
    
    if systemctl is-enabled "${SERVICE_NAME}" &>/dev/null; then
        systemctl disable "${SERVICE_NAME}"
        log_ok "Disabled ${SERVICE_NAME}"
    fi
    
    if [ -f "${SYSTEMD_DIR}/${SERVICE_NAME}.service" ]; then
        rm "${SYSTEMD_DIR}/${SERVICE_NAME}.service"
        systemctl daemon-reload
        log_ok "Removed service file"
    fi
    
    log_ok "Uninstall complete"
    exit 0
}

if [ "$UNINSTALL" = true ]; then
    uninstall_service
fi

install_binary() {
    local bin_name="slipstream-${SERVICE_TYPE}"
    local src_bin="${DIST_DIR}/${bin_name}"
    local dest_bin="/usr/local/bin/${bin_name}"
    
    if [ ! -f "$src_bin" ]; then
        log_error "Binary not found: $src_bin"
        log_info "Run: ./scripts/fetch-release.sh or ./scripts/build-from-source.sh"
        exit 1
    fi
    
    cp "$src_bin" "$dest_bin"
    chmod +x "$dest_bin"
    log_ok "Installed binary: $dest_bin"
}

install_config() {
    mkdir -p "$CONFIG_DIR"
    
    local env_file="${CONFIG_DIR}/${SERVICE_TYPE}.env"
    local example_file="${HELPER_DIR}/examples/${SERVICE_TYPE}.env"
    
    if [ ! -f "$env_file" ]; then
        if [ -f "$example_file" ]; then
            cp "$example_file" "$env_file"
            chmod 600 "$env_file"
            log_ok "Created config: $env_file"
            log_warn "Edit $env_file with your settings before starting"
        else
            log_error "Example config not found: $example_file"
            exit 1
        fi
    else
        log_info "Config exists: $env_file (not overwritten)"
    fi
}

install_service() {
    if [ ! -f "$SERVICE_FILE" ]; then
        log_error "Service file not found: $SERVICE_FILE"
        exit 1
    fi
    
    cp "$SERVICE_FILE" "${SYSTEMD_DIR}/"
    chmod 644 "${SYSTEMD_DIR}/${SERVICE_NAME}.service"
    
    systemctl daemon-reload
    log_ok "Installed service: ${SERVICE_NAME}"
    
    if [ "$SERVICE_TYPE" = "client" ]; then
        # Create slipstream user for client
        if ! id slipstream &>/dev/null; then
            useradd --system --no-create-home --shell /usr/sbin/nologin slipstream
            log_ok "Created slipstream user"
        fi
    fi
}

main() {
    echo "=========================================="
    echo "  Install Slipstream Service: ${SERVICE_TYPE}"
    echo "=========================================="
    echo ""
    
    install_binary
    install_config
    install_service
    
    if [ "$ENABLE" = true ]; then
        systemctl enable "${SERVICE_NAME}"
        log_ok "Enabled ${SERVICE_NAME} on boot"
    fi
    
    if [ "$START" = true ]; then
        systemctl start "${SERVICE_NAME}"
        log_ok "Started ${SERVICE_NAME}"
        sleep 1
        systemctl status "${SERVICE_NAME}" --no-pager || true
    fi
    
    echo ""
    echo "=========================================="
    log_ok "Installation complete!"
    echo ""
    echo "Next steps:"
    echo "  1. Edit config: sudo nano ${CONFIG_DIR}/${SERVICE_TYPE}.env"
    echo "  2. Start: sudo systemctl start ${SERVICE_NAME}"
    echo "  3. Check: sudo systemctl status ${SERVICE_NAME}"
    echo "  4. Logs: sudo journalctl -u ${SERVICE_NAME} -f"
    echo "=========================================="
}

main

