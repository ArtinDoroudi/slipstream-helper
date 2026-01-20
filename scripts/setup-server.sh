#!/usr/bin/env bash
#
# setup-server.sh - Complete one-command server setup for Slipstream VPN over DNS
#
# This script:
#   1. Installs dependencies
#   2. Downloads Slipstream binaries
#   3. Stops systemd-resolved (frees port 53)
#   4. Generates TLS certificates
#   5. Installs and configures Xray
#   6. Starts Slipstream server
#   7. Fixes common SSH issues (cloud-init)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER_DIR="$(dirname "$SCRIPT_DIR")"
DIST_DIR="${HELPER_DIR}/dist"
CERTS_DIR="${HELPER_DIR}/certs"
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

# Default UUID - users should change this for production
DEFAULT_UUID="a3482e88-686a-4a58-8126-99c9034e4b09"

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Complete one-command setup for Slipstream VPN-over-DNS server.

Options:
    -d, --domain DOMAIN       Domain for the tunnel (required)
    -t, --target HOST:PORT    Target for forwarding (default: 127.0.0.1:10086 for Xray)
    -u, --uuid UUID           UUID for Xray authentication (default: generated)
    --no-xray                 Skip Xray installation (tunnel only)
    --no-ssh-fix              Skip SSH password authentication fix
    -h, --help                Show this help message

Examples:
    $(basename "$0") --domain t.example.com
    $(basename "$0") --domain t.example.com --uuid \$(uuidgen)
    $(basename "$0") --domain t.example.com --no-xray --target 127.0.0.1:22
EOF
    exit 0
}

# Defaults
DOMAIN=""
TARGET_ADDRESS="127.0.0.1:10086"
UUID="$DEFAULT_UUID"
INSTALL_XRAY=true
FIX_SSH=true

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -d|--domain)    DOMAIN="$2"; shift 2 ;;
        -t|--target)    TARGET_ADDRESS="$2"; shift 2 ;;
        -u|--uuid)      UUID="$2"; shift 2 ;;
        --no-xray)      INSTALL_XRAY=false; shift ;;
        --no-ssh-fix)   FIX_SSH=false; shift ;;
        -h|--help)      usage ;;
        *)              log_error "Unknown option: $1"; usage ;;
    esac
done

if [ -z "$DOMAIN" ]; then
    log_error "Domain is required. Use --domain"
    usage
fi

# Check root
if [ "$(id -u)" -ne 0 ]; then
    log_error "This script must be run as root"
    echo "Run: sudo $0 $*"
    exit 1
fi

echo ""
echo "=========================================="
echo "  Slipstream VPN Server Setup"
echo "=========================================="
echo ""
echo "  Domain:  $DOMAIN"
echo "  Target:  $TARGET_ADDRESS"
echo "  UUID:    $UUID"
echo "  Xray:    $INSTALL_XRAY"
echo ""
echo "=========================================="
echo ""

# Step 1: Install dependencies
log_step "Installing dependencies..."
apt-get update -qq
apt-get install -y curl wget openssl >/dev/null 2>&1
log_ok "Dependencies installed"

# Step 2: Download Slipstream binaries
log_step "Checking Slipstream binaries..."
if [ ! -x "${DIST_DIR}/slipstream-server" ]; then
    log_info "Downloading Slipstream binaries..."
    "${SCRIPT_DIR}/fetch-release.sh" || {
        log_error "Failed to download binaries"
        exit 1
    }
fi
log_ok "Slipstream binaries ready"

# Step 3: Stop systemd-resolved (frees port 53)
log_step "Checking port 53..."
if systemctl is-active systemd-resolved &>/dev/null; then
    log_warn "systemd-resolved is using port 53, stopping it..."
    systemctl stop systemd-resolved
    systemctl disable systemd-resolved
    # Set up basic DNS resolution
    echo "nameserver 8.8.8.8" > /etc/resolv.conf
    echo "nameserver 1.1.1.1" >> /etc/resolv.conf
    log_ok "systemd-resolved stopped, using 8.8.8.8 for DNS"
else
    log_ok "Port 53 is available"
fi

# Step 4: Generate TLS certificates
log_step "Setting up TLS certificates..."
mkdir -p "$CERTS_DIR"
if [ ! -f "${CERTS_DIR}/cert.pem" ] || [ ! -f "${CERTS_DIR}/key.pem" ]; then
    openssl req -x509 -newkey rsa:2048 \
        -keyout "${CERTS_DIR}/key.pem" \
        -out "${CERTS_DIR}/cert.pem" \
        -days 365 -nodes \
        -subj "/CN=${DOMAIN}" \
        2>/dev/null
    chmod 600 "${CERTS_DIR}/key.pem"
    log_ok "Certificates generated"
else
    log_ok "Using existing certificates"
fi

# Step 5: Install and configure Xray
if [ "$INSTALL_XRAY" = true ]; then
    log_step "Installing Xray..."
    if ! command -v xray &>/dev/null; then
        bash <(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh) install >/dev/null 2>&1
        log_ok "Xray installed"
    else
        log_ok "Xray already installed"
    fi
    
    log_step "Configuring Xray server..."
    mkdir -p "$XRAY_CONFIG_DIR"
    cat > "${XRAY_CONFIG_DIR}/config.json" <<EOF
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "port": 10086,
      "listen": "127.0.0.1",
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "${UUID}",
            "level": 0
          }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp"
      }
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom",
      "settings": {}
    }
  ]
}
EOF
    
    systemctl restart xray
    systemctl enable xray
    log_ok "Xray configured and started on port 10086"
fi

# Step 6: Fix SSH cloud-init issues
if [ "$FIX_SSH" = true ]; then
    log_step "Fixing SSH configuration..."
    # Remove cloud-init overrides that disable password auth
    rm -f /etc/ssh/sshd_config.d/50-cloud-init.conf 2>/dev/null || true
    rm -f /etc/ssh/sshd_config.d/60-cloudimg-settings.conf 2>/dev/null || true
    
    # Ensure password authentication is enabled
    sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config
    sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
    
    systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || true
    log_ok "SSH password authentication enabled"
fi

# Step 7: Start Slipstream server
log_step "Starting Slipstream server..."
# Kill any existing instance
pkill -9 slipstream-server 2>/dev/null || true
sleep 1

# Start in background
cd "$HELPER_DIR"
nohup "${DIST_DIR}/slipstream-server" \
    --domain="$DOMAIN" \
    --target-address="$TARGET_ADDRESS" \
    > /tmp/slipstream-server.log 2>&1 &

sleep 2

# Verify it's running
if pgrep -f slipstream-server >/dev/null; then
    log_ok "Slipstream server started"
else
    log_error "Failed to start Slipstream server"
    cat /tmp/slipstream-server.log
    exit 1
fi

# Verify port 53 is listening
if ss -ulnp | grep -q ':53 '; then
    log_ok "Listening on port 53 (UDP)"
else
    log_warn "Port 53 may not be listening correctly"
fi

echo ""
echo "=========================================="
echo "  Server Setup Complete!"
echo "=========================================="
echo ""
echo "  Slipstream: Running on port 53"
if [ "$INSTALL_XRAY" = true ]; then
echo "  Xray:       Running on port 10086"
echo ""
echo "  UUID:       $UUID"
echo "  (Save this UUID - you'll need it for the client)"
fi
echo ""
echo "  Logs:       /tmp/slipstream-server.log"
echo ""
echo "  Next: Run setup-client.sh on your client machine"
echo "=========================================="

