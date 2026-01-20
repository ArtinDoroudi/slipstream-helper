#!/usr/bin/env bash
#
# run-client.sh - Run Slipstream client with configuration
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

Run the Slipstream client.

Options:
    -d, --domain DOMAIN       Domain for the tunnel (required)
    -r, --resolver HOST:PORT  DNS resolver address (required)
    -p, --port PORT           Local TCP listen port (default: 5201)
    -c, --cc ALGO             Congestion control: dcubic, bbr (default: dcubic)
    -e, --env FILE            Load configuration from env file
    -b, --binary PATH         Path to slipstream-client binary
    --dry-run                 Show command without executing
    -h, --help                Show this help message

Environment variables (can also be set in env file):
    SLIPSTREAM_DOMAIN         Domain for the tunnel
    SLIPSTREAM_RESOLVER       DNS resolver address
    SLIPSTREAM_TCP_PORT       Local TCP listen port
    SLIPSTREAM_CC             Congestion control algorithm

Examples:
    $(basename "$0") --domain tunnel.example.com --resolver 1.1.1.1:53
    $(basename "$0") --env client.env
    $(basename "$0") --domain test.com --resolver 8.8.8.8:53 --cc bbr
EOF
    exit 0
}

# Defaults
DOMAIN=""
RESOLVER=""
TCP_PORT=""
CC=""
ENV_FILE=""
BINARY_PATH=""
DRY_RUN=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -d|--domain)    DOMAIN="$2"; shift 2 ;;
        -r|--resolver)  RESOLVER="$2"; shift 2 ;;
        -p|--port)      TCP_PORT="$2"; shift 2 ;;
        -c|--cc)        CC="$2"; shift 2 ;;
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
RESOLVER="${RESOLVER:-${SLIPSTREAM_RESOLVER:-}}"
TCP_PORT="${TCP_PORT:-${SLIPSTREAM_TCP_PORT:-5201}}"
CC="${CC:-${SLIPSTREAM_CC:-dcubic}}"

# Validate required params
if [ -z "$DOMAIN" ]; then
    log_error "Domain is required. Use --domain or set SLIPSTREAM_DOMAIN"
    exit 1
fi

if [ -z "$RESOLVER" ]; then
    log_error "Resolver is required. Use --resolver or set SLIPSTREAM_RESOLVER"
    exit 1
fi

# Validate congestion control
case "$CC" in
    dcubic|bbr) ;;
    *)
        log_warn "Unknown congestion control: $CC (using dcubic)"
        CC="dcubic"
        ;;
esac

# Find binary
find_binary() {
    local candidates=(
        "$BINARY_PATH"
        "${DIST_DIR}/slipstream-client"
        "${HELPER_DIR}/slipstream-client"
        "$(command -v slipstream-client 2>/dev/null || true)"
        "/usr/local/bin/slipstream-client"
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
    log_error "slipstream-client binary not found"
    log_info "Run: ./scripts/fetch-release.sh or ./scripts/build-from-source.sh"
    exit 1
}

# Build command
CMD=(
    "$BINARY"
    "--domain=${DOMAIN}"
    "--resolver=${RESOLVER}"
    "--tcp-listen-port=${TCP_PORT}"
    "--congestion-control=${CC}"
)

echo ""
log_info "Slipstream Client Configuration:"
echo "  Domain:         $DOMAIN"
echo "  Resolver:       $RESOLVER"
echo "  TCP Port:       $TCP_PORT"
echo "  Congestion:     $CC"
echo "  Binary:         $BINARY"
echo ""

if [ "$DRY_RUN" = true ]; then
    log_info "Command (dry run):"
    echo "  ${CMD[*]}"
    exit 0
fi

log_info "Starting client..."
log_info "Connect to localhost:$TCP_PORT to use the tunnel"
echo "=========================================="
exec "${CMD[@]}"

