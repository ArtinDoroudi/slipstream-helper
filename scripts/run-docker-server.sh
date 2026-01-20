#!/usr/bin/env bash
#
# run-docker-server.sh - Run Slipstream server via Docker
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
Usage: $(basename "$0") [OPTIONS]

Run Slipstream server in Docker container.

Options:
    -d, --domain DOMAIN       Domain for the tunnel (required)
    -t, --target HOST:PORT    Target address to forward to (required)
    -p, --port PORT           DNS listen port (default: 53)
    -e, --env FILE            Load configuration from env file
    --detach                  Run container in background
    --rm                      Remove container when stopped (default: true)
    -v, --version VERSION     Docker image version (default: latest)
    --dry-run                 Show command without executing
    -h, --help                Show this help message

Examples:
    $(basename "$0") --domain tunnel.example.com --target 192.168.1.10:22
    $(basename "$0") --env server.env --detach
EOF
    exit 0
}

# Defaults
DOMAIN=""
TARGET_ADDRESS=""
DNS_PORT="53"
ENV_FILE=""
DETACH=false
REMOVE="--rm"
VERSION="latest"
DRY_RUN=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -d|--domain)    DOMAIN="$2"; shift 2 ;;
        -t|--target)    TARGET_ADDRESS="$2"; shift 2 ;;
        -p|--port)      DNS_PORT="$2"; shift 2 ;;
        -e|--env)       ENV_FILE="$2"; shift 2 ;;
        --detach)       DETACH=true; shift ;;
        --rm)           REMOVE="--rm"; shift ;;
        -v|--version)   VERSION="$2"; shift 2 ;;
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

# Apply env vars
DOMAIN="${DOMAIN:-${SLIPSTREAM_DOMAIN:-}}"
TARGET_ADDRESS="${TARGET_ADDRESS:-${SLIPSTREAM_TARGET_ADDRESS:-}}"
DNS_PORT="${DNS_PORT:-${SLIPSTREAM_DNS_PORT:-53}}"

# Validate
if [ -z "$DOMAIN" ]; then
    log_error "Domain is required. Use --domain or set SLIPSTREAM_DOMAIN"
    exit 1
fi

if [ -z "$TARGET_ADDRESS" ]; then
    log_error "Target address is required. Use --target or set SLIPSTREAM_TARGET_ADDRESS"
    exit 1
fi

# Check Docker
if ! command -v docker &>/dev/null; then
    log_error "Docker not found. Please install Docker first."
    exit 1
fi

# Build command
IMAGE="ghcr.io/endpositive/slipstream-server:${VERSION}"
CMD=(
    docker run
    $REMOVE
    --name slipstream-server
    -p "${DNS_PORT}:53/udp"
    -p "${DNS_PORT}:53/tcp"
    --add-host=host.docker.internal:host-gateway
)

if [ "$DETACH" = true ]; then
    CMD+=(-d)
fi

CMD+=(
    "$IMAGE"
    "--domain=${DOMAIN}"
    "--target-address=${TARGET_ADDRESS}"
)

echo ""
log_info "Docker Server Configuration:"
echo "  Image:          $IMAGE"
echo "  Domain:         $DOMAIN"
echo "  Target:         $TARGET_ADDRESS"
echo "  DNS Port:       $DNS_PORT"
echo "  Detached:       $DETACH"
echo ""

if [ "$DRY_RUN" = true ]; then
    log_info "Command (dry run):"
    echo "  ${CMD[*]}"
    exit 0
fi

log_info "Starting Docker container..."
echo "=========================================="
exec "${CMD[@]}"

