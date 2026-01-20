#!/usr/bin/env bash
#
# gen-certs.sh - Generate self-signed TLS certificates for QUIC
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER_DIR="$(dirname "$SCRIPT_DIR")"
CERTS_DIR="${HELPER_DIR}/certs"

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

Generate self-signed TLS certificates for Slipstream.

Options:
    -d, --domain DOMAIN   Domain name for the certificate (default: localhost)
    -o, --output DIR      Output directory (default: ./certs)
    -y, --days DAYS       Certificate validity in days (default: 365)
    -f, --force           Overwrite existing certificates
    -h, --help            Show this help message

Examples:
    $(basename "$0")                          # Generate for localhost
    $(basename "$0") --domain tunnel.example.com
    $(basename "$0") --domain test.com --days 730
EOF
    exit 0
}

# Defaults
DOMAIN="localhost"
OUTPUT_DIR=""
DAYS=365
FORCE=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -d|--domain) DOMAIN="$2"; shift 2 ;;
        -o|--output) OUTPUT_DIR="$2"; shift 2 ;;
        -y|--days)   DAYS="$2"; shift 2 ;;
        -f|--force)  FORCE=true; shift ;;
        -h|--help)   usage ;;
        *)           log_error "Unknown option: $1"; usage ;;
    esac
done

OUTPUT_DIR="${OUTPUT_DIR:-$CERTS_DIR}"

# Check for OpenSSL
if ! command -v openssl &>/dev/null; then
    log_error "OpenSSL not found. Please install it first."
    exit 1
fi

main() {
    echo "=========================================="
    echo "  Slipstream Certificate Generator"
    echo "=========================================="
    echo ""
    
    mkdir -p "$OUTPUT_DIR"
    
    local key_file="${OUTPUT_DIR}/server.key"
    local cert_file="${OUTPUT_DIR}/server.crt"
    local pem_file="${OUTPUT_DIR}/server.pem"
    
    # Check existing files
    if [ -f "$key_file" ] || [ -f "$cert_file" ]; then
        if [ "$FORCE" = false ]; then
            log_warn "Certificates already exist in $OUTPUT_DIR"
            log_info "Use --force to overwrite"
            exit 0
        fi
        log_warn "Overwriting existing certificates..."
    fi
    
    log_info "Generating certificates for: $DOMAIN"
    log_info "Validity: $DAYS days"
    log_info "Output directory: $OUTPUT_DIR"
    echo ""
    
    # Generate private key
    log_info "Generating private key..."
    openssl genrsa -out "$key_file" 2048 2>/dev/null
    log_ok "Created: $key_file"
    
    # Generate self-signed certificate
    log_info "Generating certificate..."
    openssl req -new -x509 \
        -key "$key_file" \
        -out "$cert_file" \
        -days "$DAYS" \
        -subj "/CN=${DOMAIN}/O=Slipstream/C=US" \
        -addext "subjectAltName=DNS:${DOMAIN},DNS:*.${DOMAIN},IP:127.0.0.1" \
        2>/dev/null
    log_ok "Created: $cert_file"
    
    # Create combined PEM file
    cat "$cert_file" "$key_file" > "$pem_file"
    log_ok "Created: $pem_file"
    
    # Set permissions
    chmod 600 "$key_file" "$pem_file"
    chmod 644 "$cert_file"
    
    echo ""
    log_ok "Certificates generated successfully!"
    echo ""
    echo "Files:"
    ls -la "$OUTPUT_DIR"/server.* 2>/dev/null
    
    echo ""
    echo "Certificate details:"
    openssl x509 -in "$cert_file" -noout -subject -dates 2>/dev/null
    
    echo ""
    log_warn "These are self-signed certificates for testing only."
    log_warn "For production, use certificates from a trusted CA."
}

main "$@"

