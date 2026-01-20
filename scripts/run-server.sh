#!/usr/bin/env bash
#
# run-server.sh - Run Slipstream server with configuration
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
Usage: $(basename "$0") [OPTIONS]

Run the Slipstream server.

Options:
    -d, --domain DOMAIN       Domain for the tunnel (required)
    -t, --target HOST:PORT    Target address to forward connections to (required)
    -p, --port PORT           DNS listen port (default: 53)
    -e, --env FILE            Load configuration from env file
    -b, --binary PATH         Path to slipstream-server binary
    --dry-run                 Show command without executing
    -h, --help                Show this help message

Environment variables (can also be set in env file):
    SLIPSTREAM_DOMAIN         Domain for the tunnel
    SLIPSTREAM_TARGET_ADDRESS Target address (host:port)
    SLIPSTREAM_DNS_PORT       DNS listen port

Examples:
    $(basename "$0") --domain tunnel.example.com --target 127.0.0.1:22
    $(basename "$0") --env server.env
    $(basename "$0") --domain test.com --target 127.0.0.1:8080 --port 8853
EOF
    exit 0
}

# Defaults
DOMAIN=""
TARGET_ADDRESS=""
DNS_PORT=""
ENV_FILE=""
BINARY_PATH=""
DRY_RUN=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -d|--domain)    DOMAIN="$2"; shift 2 ;;
        -t|--target)    TARGET_ADDRESS="$2"; shift 2 ;;
        -p|--port)      DNS_PORT="$2"; shift 2 ;;
        -e|--env)       ENV_FILE="$2"; shift 2 ;;
        -b|--binary)    BINARY_PATH="$2"; shift 2 ;;
        --dry-run)      DRY_RUN=true; shift ;;
        -h|--help)      usage ;;
        *)              log_error "Unknown option: $1"; usage ;;
    esac
done

# Load env file if specified
if [ -n "$ENV_FILE" ]; then
    if [ -f "$ENV_FILE" ]; then
        log_info "Loading config from: $ENV_FILE"
        set -a
        # shellcheck source=/dev/null
        source "$ENV_FILE"
        set +a
    else
        log_error "Env file not found: $ENV_FILE"
        exit 1
    fi
fi

# Apply defaults from env vars
DOMAIN="${DOMAIN:-${SLIPSTREAM_DOMAIN:-}}"
TARGET_ADDRESS="${TARGET_ADDRESS:-${SLIPSTREAM_TARGET_ADDRESS:-}}"
DNS_PORT="${DNS_PORT:-${SLIPSTREAM_DNS_PORT:-53}}"

# Validate required params
if [ -z "$DOMAIN" ]; then
    log_error "Domain is required. Use --domain or set SLIPSTREAM_DOMAIN"
    exit 1
fi

if [ -z "$TARGET_ADDRESS" ]; then
    log_error "Target address is required. Use --target or set SLIPSTREAM_TARGET_ADDRESS"
    exit 1
fi

# Find binary
find_binary() {
    local candidates=(
        "$BINARY_PATH"
        "${DIST_DIR}/slipstream-server"
        "${HELPER_DIR}/slipstream-server"
        "$(command -v slipstream-server 2>/dev/null || true)"
        "/usr/local/bin/slipstream-server"
    )
    
    for path in "${candidates[@]}"; do
        if [ -n "$path" ] && [ -x "$path" ]; then
            echo "$path"
            return 0
        fi
    done
    
    return 1
}

BINARY=$(find_binary) || {
    log_error "slipstream-server binary not found"
    log_info "Run: ./scripts/fetch-release.sh or ./scripts/build-from-source.sh"
    exit 1
}

# Certificate handling - Slipstream requires TLS certs
CERTS_DIR="${HELPER_DIR}/certs"
CERT_FILE="${CERTS_DIR}/cert.pem"
KEY_FILE="${CERTS_DIR}/key.pem"

generate_certs() {
    log_info "Generating TLS certificates..."
    mkdir -p "$CERTS_DIR"
    
    if ! command -v openssl &>/dev/null; then
        log_error "OpenSSL not found. Please install it first."
        exit 1
    fi
    
    openssl req -x509 -newkey rsa:2048 \
        -keyout "$KEY_FILE" \
        -out "$CERT_FILE" \
        -days 365 -nodes \
        -subj "/CN=${DOMAIN}" \
        2>/dev/null
    
    chmod 600 "$KEY_FILE"
    chmod 644 "$CERT_FILE"
    log_ok "Certificates generated in $CERTS_DIR"
}

# Auto-generate certificates if missing
if [ ! -f "$CERT_FILE" ] || [ ! -f "$KEY_FILE" ]; then
    log_warn "TLS certificates not found (required by Slipstream)"
    generate_certs
else
    log_ok "Using existing certificates from $CERTS_DIR"
fi

# Check port permissions
if [ "$DNS_PORT" -lt 1024 ] && [ "$(id -u)" -ne 0 ]; then
    log_warn "Port $DNS_PORT requires root privileges"
    log_info "Either run with sudo or use --port 8853 for testing"
fi

# Build command
CMD=(
    "$BINARY"
    "--domain=${DOMAIN}"
    "--target-address=${TARGET_ADDRESS}"
)

if [ "$DNS_PORT" != "53" ]; then
    CMD+=("--dns-listen-port=${DNS_PORT}")
fi

echo ""
log_info "Slipstream Server Configuration:"
echo "  Domain:         $DOMAIN"
echo "  Target:         $TARGET_ADDRESS"
echo "  DNS Port:       $DNS_PORT"
echo "  Binary:         $BINARY"
echo "  Cert:           $CERT_FILE"
echo "  Key:            $KEY_FILE"
echo ""

if [ "$DRY_RUN" = true ]; then
    log_info "Command (dry run):"
    echo "  ${CMD[*]}"
    exit 0
fi

log_info "Starting server..."
echo "=========================================="
exec "${CMD[@]}"

