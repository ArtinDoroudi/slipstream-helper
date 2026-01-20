#!/usr/bin/env bash
#
# firewall-check.sh - Check port availability and firewall configuration
#
set -euo pipefail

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

Check port availability and firewall configuration for Slipstream.

Options:
    --server            Check server-side ports (DNS port 53)
    --client            Check client-side ports (TCP port 5201)
    --port PORT         Check specific port
    --all               Run all checks
    -h, --help          Show this help message

Examples:
    $(basename "$0") --server      # Check DNS port for server
    $(basename "$0") --client      # Check TCP port for client
    $(basename "$0") --port 8853   # Check custom port
EOF
    exit 0
}

# Defaults
CHECK_SERVER=false
CHECK_CLIENT=false
CUSTOM_PORT=""

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        --server)   CHECK_SERVER=true; shift ;;
        --client)   CHECK_CLIENT=true; shift ;;
        --port)     CUSTOM_PORT="$2"; shift 2 ;;
        --all)      CHECK_SERVER=true; CHECK_CLIENT=true; shift ;;
        -h|--help)  usage ;;
        *)          log_error "Unknown option: $1"; usage ;;
    esac
done

# Default to all checks
if [ "$CHECK_SERVER" = false ] && [ "$CHECK_CLIENT" = false ] && [ -z "$CUSTOM_PORT" ]; then
    CHECK_SERVER=true
    CHECK_CLIENT=true
fi

check_port_in_use() {
    local port="$1"
    local proto="${2:-tcp}"
    
    if command -v ss &>/dev/null; then
        ss -tuln 2>/dev/null | grep -q ":${port} " && return 0
    elif command -v netstat &>/dev/null; then
        netstat -tuln 2>/dev/null | grep -q ":${port} " && return 0
    elif command -v lsof &>/dev/null; then
        lsof -i ":${port}" &>/dev/null && return 0
    fi
    return 1
}

check_port_accessible() {
    local port="$1"
    
    # Try nc/netcat
    if command -v nc &>/dev/null; then
        if nc -z -w1 127.0.0.1 "$port" 2>/dev/null; then
            return 0
        fi
    fi
    
    # Try with /dev/tcp (bash)
    if (echo >/dev/tcp/127.0.0.1/"$port") 2>/dev/null; then
        return 0
    fi
    
    return 1
}

get_process_on_port() {
    local port="$1"
    
    if command -v lsof &>/dev/null; then
        lsof -i ":${port}" 2>/dev/null | tail -1 | awk '{print $1, $2}' || true
    elif command -v ss &>/dev/null; then
        ss -tlnp 2>/dev/null | grep ":${port} " | sed 's/.*users:(("\([^"]*\)".*/\1/' || true
    fi
}

check_single_port() {
    local port="$1"
    local name="${2:-Port $port}"
    
    echo ""
    log_info "Checking $name (port $port)..."
    
    # Check if port requires root
    if [ "$port" -lt 1024 ] && [ "$(id -u)" -ne 0 ]; then
        log_warn "Port $port requires root/sudo to bind"
    fi
    
    # Check if port is in use
    if check_port_in_use "$port"; then
        local proc
        proc=$(get_process_on_port "$port")
        log_warn "Port $port is already in use"
        if [ -n "$proc" ]; then
            echo "  Process: $proc"
        fi
    else
        log_ok "Port $port is available"
    fi
}

check_firewall_status() {
    echo ""
    log_info "Checking firewall status..."
    
    # UFW (Ubuntu/Debian)
    if command -v ufw &>/dev/null; then
        local status
        status=$(sudo ufw status 2>/dev/null | head -1 || echo "unknown")
        echo "  UFW: $status"
        if echo "$status" | grep -qi "active"; then
            log_warn "UFW is active. You may need to allow ports:"
            echo "    sudo ufw allow 53/udp   # For DNS server"
            echo "    sudo ufw allow 53/tcp   # For DNS server"
            echo "    sudo ufw allow 5201/tcp # For client"
        fi
    fi
    
    # firewalld (RHEL/Fedora)
    if command -v firewall-cmd &>/dev/null; then
        local state
        state=$(sudo firewall-cmd --state 2>/dev/null || echo "unknown")
        echo "  firewalld: $state"
        if [ "$state" = "running" ]; then
            log_warn "firewalld is active. You may need to allow ports:"
            echo "    sudo firewall-cmd --add-port=53/udp --permanent"
            echo "    sudo firewall-cmd --add-port=53/tcp --permanent"
            echo "    sudo firewall-cmd --add-port=5201/tcp --permanent"
            echo "    sudo firewall-cmd --reload"
        fi
    fi
    
    # iptables
    if command -v iptables &>/dev/null; then
        local rules
        rules=$(sudo iptables -L INPUT -n 2>/dev/null | wc -l || echo 0)
        if [ "$rules" -gt 2 ]; then
            log_info "iptables has $((rules - 2)) INPUT rules"
        fi
    fi
    
    # macOS pf
    if [[ "$OSTYPE" == "darwin"* ]]; then
        if sudo pfctl -s info 2>/dev/null | grep -q "Status: Enabled"; then
            log_warn "macOS Packet Filter is enabled"
        else
            log_ok "macOS Packet Filter is disabled"
        fi
    fi
}

check_dns_resolution() {
    echo ""
    log_info "Checking DNS resolution..."
    
    local resolvers=("1.1.1.1" "8.8.8.8" "9.9.9.9")
    
    for resolver in "${resolvers[@]}"; do
        if command -v dig &>/dev/null; then
            if dig +short +time=2 +tries=1 @"$resolver" example.com A &>/dev/null; then
                log_ok "Resolver $resolver is reachable"
            else
                log_warn "Resolver $resolver is not reachable"
            fi
        elif command -v nslookup &>/dev/null; then
            if nslookup example.com "$resolver" &>/dev/null; then
                log_ok "Resolver $resolver is reachable"
            else
                log_warn "Resolver $resolver is not reachable"
            fi
        fi
    done
}

check_systemd_resolved() {
    echo ""
    log_info "Checking for systemd-resolved conflicts..."
    
    if systemctl is-active systemd-resolved &>/dev/null; then
        log_warn "systemd-resolved is running"
        echo "  This may conflict with Slipstream server on port 53"
        echo ""
        echo "  Options to resolve:"
        echo "  1. Use a different port: --dns-listen-port=8853"
        echo "  2. Temporarily stop resolved: sudo systemctl stop systemd-resolved"
        echo "  3. Disable resolved: sudo systemctl disable --now systemd-resolved"
        echo "  4. Configure resolved to not listen on 53 (see docs)"
    else
        log_ok "systemd-resolved is not active"
    fi
}

main() {
    echo "=========================================="
    echo "  Slipstream Firewall & Port Check"
    echo "=========================================="
    
    if [ "$CHECK_SERVER" = true ]; then
        echo ""
        echo "=== Server-side checks ==="
        check_single_port 53 "DNS port"
        check_systemd_resolved
    fi
    
    if [ "$CHECK_CLIENT" = true ]; then
        echo ""
        echo "=== Client-side checks ==="
        check_single_port 5201 "TCP tunnel port"
        check_dns_resolution
    fi
    
    if [ -n "$CUSTOM_PORT" ]; then
        check_single_port "$CUSTOM_PORT" "Custom port"
    fi
    
    check_firewall_status
    
    echo ""
    echo "=========================================="
    log_ok "Check complete"
    echo "=========================================="
}

main "$@"

