#!/usr/bin/env bash
#
# setup-client.sh - Complete one-command client setup for Slipstream VPN over DNS
#
# This script:
#   1. Downloads Slipstream binaries
#   2. Installs and configures Xray
#   3. Starts Slipstream client (tunnel)
#   4. Connects Xray through the tunnel
#   5. Provides SOCKS5 and HTTP proxy endpoints
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER_DIR="$(dirname "$SCRIPT_DIR")"
DIST_DIR="${HELPER_DIR}/dist"
XRAY_CONFIG_DIR="/usr/local/etc/xray"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info()  { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }
log_step()  { echo -e "${CYAN}[STEP]${NC} $*"; }

# Default UUID - must match server
DEFAULT_UUID="a3482e88-686a-4a58-8126-99c9034e4b09"

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Complete one-command setup for Slipstream VPN-over-DNS client.

Options:
    -d, --domain DOMAIN       Domain for the tunnel (required)
    -r, --resolver HOST:PORT  DNS resolver to use (default: 1.1.1.1:53)
    -u, --uuid UUID           UUID for Xray authentication (must match server)
    -p, --port PORT           Local tunnel port (default: 7000)
    --socks-port PORT         SOCKS5 proxy port (default: 1080)
    --http-port PORT          HTTP proxy port (default: 1081)
    --no-xray                 Skip Xray (tunnel only, useful for SSH)
    -h, --help                Show this help message

Examples:
    $(basename "$0") --domain t.example.com
    $(basename "$0") --domain t.example.com --resolver 8.8.8.8:53
    $(basename "$0") --domain t.example.com --uuid YOUR-UUID-HERE
EOF
    exit 0
}

# Defaults
DOMAIN=""
RESOLVER="1.1.1.1:53"
UUID="$DEFAULT_UUID"
TUNNEL_PORT="7000"
SOCKS_PORT="1080"
HTTP_PORT="1081"
INSTALL_XRAY=true

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -d|--domain)      DOMAIN="$2"; shift 2 ;;
        -r|--resolver)    RESOLVER="$2"; shift 2 ;;
        -u|--uuid)        UUID="$2"; shift 2 ;;
        -p|--port)        TUNNEL_PORT="$2"; shift 2 ;;
        --socks-port)     SOCKS_PORT="$2"; shift 2 ;;
        --http-port)      HTTP_PORT="$2"; shift 2 ;;
        --no-xray)        INSTALL_XRAY=false; shift ;;
        -h|--help)        usage ;;
        *)                log_error "Unknown option: $1"; usage ;;
    esac
done

if [ -z "$DOMAIN" ]; then
    log_error "Domain is required. Use --domain"
    usage
fi

# Check root for Xray installation
if [ "$INSTALL_XRAY" = true ] && [ "$(id -u)" -ne 0 ]; then
    log_error "Root required for Xray installation. Run with sudo or use --no-xray"
    exit 1
fi

echo ""
echo "=========================================="
echo "  Slipstream VPN Client Setup"
echo "=========================================="
echo ""
echo "  Domain:     $DOMAIN"
echo "  Resolver:   $RESOLVER"
echo "  UUID:       $UUID"
echo "  Tunnel:     127.0.0.1:$TUNNEL_PORT"
if [ "$INSTALL_XRAY" = true ]; then
echo "  SOCKS5:     0.0.0.0:$SOCKS_PORT"
echo "  HTTP:       0.0.0.0:$HTTP_PORT"
fi
echo ""
echo "=========================================="
echo ""

# Step 1: Install dependencies
log_step "Installing dependencies..."
if command -v apt-get &>/dev/null; then
    apt-get update -qq 2>/dev/null || true
    apt-get install -y curl wget >/dev/null 2>&1 || true
fi
log_ok "Dependencies ready"

# Step 2: Download Slipstream binaries
log_step "Checking Slipstream binaries..."
if [ ! -x "${DIST_DIR}/slipstream-client" ]; then
    log_info "Downloading Slipstream binaries..."
    "${SCRIPT_DIR}/fetch-release.sh" || {
        log_error "Failed to download binaries"
        exit 1
    }
fi
log_ok "Slipstream binaries ready"

# Step 3: Install and configure Xray
if [ "$INSTALL_XRAY" = true ]; then
    log_step "Installing Xray..."
    if ! command -v xray &>/dev/null; then
        bash <(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh) install >/dev/null 2>&1
        log_ok "Xray installed"
    else
        log_ok "Xray already installed"
    fi
    
    log_step "Configuring Xray client..."
    mkdir -p "$XRAY_CONFIG_DIR"
    cat > "${XRAY_CONFIG_DIR}/config.json" <<EOF
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "port": ${SOCKS_PORT},
      "listen": "0.0.0.0",
      "protocol": "socks",
      "settings": {
        "auth": "noauth",
        "udp": true
      },
      "tag": "socks-in"
    },
    {
      "port": ${HTTP_PORT},
      "listen": "0.0.0.0",
      "protocol": "http",
      "settings": {},
      "tag": "http-in"
    }
  ],
  "outbounds": [
    {
      "protocol": "vless",
      "settings": {
        "vnext": [
          {
            "address": "127.0.0.1",
            "port": ${TUNNEL_PORT},
            "users": [
              {
                "id": "${UUID}",
                "encryption": "none"
              }
            ]
          }
        ]
      },
      "streamSettings": {
        "network": "tcp"
      },
      "tag": "proxy"
    },
    {
      "protocol": "freedom",
      "settings": {},
      "tag": "direct"
    }
  ],
  "routing": {
    "rules": [
      {
        "type": "field",
        "inboundTag": ["socks-in", "http-in"],
        "outboundTag": "proxy"
      }
    ]
  }
}
EOF
    log_ok "Xray configured"
fi

# Step 4: Start Slipstream client
log_step "Starting Slipstream client..."
# Kill any existing instance
pkill -9 slipstream-client 2>/dev/null || true
sleep 1

# Start in background
cd "$HELPER_DIR"
nohup "${DIST_DIR}/slipstream-client" \
    --domain="$DOMAIN" \
    --resolver="$RESOLVER" \
    --tcp-listen-port="$TUNNEL_PORT" \
    > /tmp/slipstream-client.log 2>&1 &

# Wait for connection
log_info "Waiting for tunnel connection..."
for i in {1..10}; do
    sleep 1
    if grep -q "Connection confirmed" /tmp/slipstream-client.log 2>/dev/null; then
        log_ok "Tunnel connected!"
        break
    fi
    if [ $i -eq 10 ]; then
        log_warn "Connection taking longer than expected, check logs"
    fi
done

# Show connection status
tail -5 /tmp/slipstream-client.log 2>/dev/null || true

# Step 5: Start Xray
if [ "$INSTALL_XRAY" = true ]; then
    log_step "Starting Xray..."
    systemctl restart xray
    systemctl enable xray
    sleep 2
    
    if systemctl is-active xray &>/dev/null; then
        log_ok "Xray started"
    else
        log_error "Xray failed to start"
        journalctl -u xray --no-pager -n 10
        exit 1
    fi
fi

# Step 6: Test the connection
log_step "Testing VPN connection..."
sleep 2

if [ "$INSTALL_XRAY" = true ]; then
    EXTERNAL_IP=$(curl -s --max-time 10 --socks5 127.0.0.1:${SOCKS_PORT} ifconfig.me 2>/dev/null || echo "failed")
    if [ "$EXTERNAL_IP" != "failed" ] && [ -n "$EXTERNAL_IP" ]; then
        log_ok "VPN working! External IP: $EXTERNAL_IP"
    else
        log_warn "Could not verify VPN connection"
        log_info "The tunnel may still be working - try manually:"
        echo "  curl --socks5 127.0.0.1:${SOCKS_PORT} ifconfig.me"
    fi
fi

echo ""
echo "=========================================="
echo "  Client Setup Complete!"
echo "=========================================="
echo ""
echo "  Tunnel:     127.0.0.1:$TUNNEL_PORT"
if [ "$INSTALL_XRAY" = true ]; then
echo ""
echo "  Proxy Endpoints:"
echo "    SOCKS5:   127.0.0.1:$SOCKS_PORT"
echo "    HTTP:     127.0.0.1:$HTTP_PORT"
echo ""
echo "  Test with:"
echo "    curl --socks5 127.0.0.1:$SOCKS_PORT ifconfig.me"
echo "    curl --proxy http://127.0.0.1:$HTTP_PORT ifconfig.me"
else
echo ""
echo "  Use the tunnel for SSH:"
echo "    ssh -p $TUNNEL_PORT user@127.0.0.1"
fi
echo ""
echo "  Logs:       /tmp/slipstream-client.log"
echo "=========================================="

