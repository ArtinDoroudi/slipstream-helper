#!/usr/bin/env bash
#
# install-vpn-service.sh - Install Slipstream VPN as systemd services
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER_DIR="$(dirname "$SCRIPT_DIR")"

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
Usage: $(basename "$0") <server|client> [OPTIONS]

Install Slipstream VPN as systemd services.

Commands:
    server              Install server services (Slipstream + Xray)
    client              Install client services (Slipstream + Xray)

Options:
    --domain DOMAIN     Domain for the tunnel (required)
    --target HOST:PORT  Target address (server only, default: 127.0.0.1:10086)
    --resolver HOST:PORT DNS resolver (client only, default: 1.1.1.1:53)
    --uuid UUID         UUID for Xray (default: auto-generated)
    --uninstall         Remove the services
    -h, --help          Show this help message

Examples:
    sudo $(basename "$0") server --domain t.example.com
    sudo $(basename "$0") client --domain t.example.com --resolver 1.1.1.1:53
    sudo $(basename "$0") --uninstall server
EOF
    exit 0
}

# Check root
if [ "$(id -u)" -ne 0 ]; then
    log_error "This script must be run as root"
    exit 1
fi

MODE=""
DOMAIN=""
TARGET="127.0.0.1:10086"
RESOLVER="1.1.1.1:53"
UUID="a3482e88-686a-4a58-8126-99c9034e4b09"
UNINSTALL=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        server|client)  MODE="$1"; shift ;;
        --domain)       DOMAIN="$2"; shift 2 ;;
        --target)       TARGET="$2"; shift 2 ;;
        --resolver)     RESOLVER="$2"; shift 2 ;;
        --uuid)         UUID="$2"; shift 2 ;;
        --uninstall)    UNINSTALL=true; shift ;;
        -h|--help)      usage ;;
        *)              log_error "Unknown option: $1"; usage ;;
    esac
done

if [ -z "$MODE" ]; then
    log_error "Mode required: server or client"
    usage
fi

INSTALL_DIR="/opt/slipstream-helper"
CONFIG_DIR="/etc/slipstream"
SYSTEMD_DIR="/etc/systemd/system"

uninstall_services() {
    log_info "Uninstalling $MODE services..."
    
    if [ "$MODE" = "server" ]; then
        systemctl stop slipstream-vpn-server 2>/dev/null || true
        systemctl disable slipstream-vpn-server 2>/dev/null || true
        rm -f "${SYSTEMD_DIR}/slipstream-vpn-server.service"
    else
        systemctl stop slipstream-vpn-client 2>/dev/null || true
        systemctl disable slipstream-vpn-client 2>/dev/null || true
        rm -f "${SYSTEMD_DIR}/slipstream-vpn-client.service"
    fi
    
    systemctl daemon-reload
    log_ok "Services uninstalled"
    exit 0
}

if [ "$UNINSTALL" = true ]; then
    uninstall_services
fi

if [ -z "$DOMAIN" ]; then
    log_error "Domain required. Use --domain"
    usage
fi

install_server() {
    log_info "Installing server services..."
    
    # Copy files
    mkdir -p "$INSTALL_DIR"
    cp -r "${HELPER_DIR}/dist" "$INSTALL_DIR/"
    cp -r "${HELPER_DIR}/certs" "$INSTALL_DIR/" 2>/dev/null || true
    
    # Create config
    mkdir -p "$CONFIG_DIR"
    cat > "${CONFIG_DIR}/server.env" <<EOF
SLIPSTREAM_DOMAIN=${DOMAIN}
SLIPSTREAM_TARGET_ADDRESS=${TARGET}
EOF
    
    # Install Xray config
    mkdir -p /usr/local/etc/xray
    cat > /usr/local/etc/xray/config.json <<EOF
{
  "log": { "loglevel": "warning" },
  "inbounds": [{
    "port": 10086,
    "listen": "127.0.0.1",
    "protocol": "vless",
    "settings": {
      "clients": [{ "id": "${UUID}", "level": 0 }],
      "decryption": "none"
    },
    "streamSettings": { "network": "tcp" }
  }],
  "outbounds": [{ "protocol": "freedom", "settings": {} }]
}
EOF
    
    # Install service
    cp "${SCRIPT_DIR}/slipstream-vpn-server.service" "$SYSTEMD_DIR/"
    systemctl daemon-reload
    systemctl enable slipstream-vpn-server
    systemctl enable xray
    
    log_ok "Server services installed"
    log_info "Start with: sudo systemctl start xray slipstream-vpn-server"
}

install_client() {
    log_info "Installing client services..."
    
    # Copy files
    mkdir -p "$INSTALL_DIR"
    cp -r "${HELPER_DIR}/dist" "$INSTALL_DIR/"
    
    # Create config
    mkdir -p "$CONFIG_DIR"
    cat > "${CONFIG_DIR}/client.env" <<EOF
SLIPSTREAM_DOMAIN=${DOMAIN}
SLIPSTREAM_RESOLVER=${RESOLVER}
SLIPSTREAM_TUNNEL_PORT=7000
EOF
    
    # Install Xray config
    mkdir -p /usr/local/etc/xray
    cat > /usr/local/etc/xray/config.json <<EOF
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    { "port": 1080, "listen": "0.0.0.0", "protocol": "socks", "settings": { "auth": "noauth", "udp": true } },
    { "port": 1081, "listen": "0.0.0.0", "protocol": "http", "settings": {} }
  ],
  "outbounds": [{
    "protocol": "vless",
    "settings": {
      "vnext": [{
        "address": "127.0.0.1",
        "port": 7000,
        "users": [{ "id": "${UUID}", "encryption": "none" }]
      }]
    },
    "streamSettings": { "network": "tcp" }
  }]
}
EOF
    
    # Install service
    cp "${SCRIPT_DIR}/slipstream-vpn-client.service" "$SYSTEMD_DIR/"
    systemctl daemon-reload
    systemctl enable slipstream-vpn-client
    systemctl enable xray
    
    log_ok "Client services installed"
    log_info "Start with: sudo systemctl start slipstream-vpn-client xray"
}

case "$MODE" in
    server) install_server ;;
    client) install_client ;;
esac

echo ""
log_ok "Installation complete!"
echo ""
echo "UUID: $UUID"
echo ""
echo "Manage services:"
echo "  sudo systemctl start slipstream-vpn-${MODE}"
echo "  sudo systemctl status slipstream-vpn-${MODE}"
echo "  sudo journalctl -u slipstream-vpn-${MODE} -f"

