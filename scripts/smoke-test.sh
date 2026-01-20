#!/usr/bin/env bash
#
# smoke-test.sh - Verify Slipstream installation and basic functionality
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
log_ok()    { echo -e "${GREEN}[PASS]${NC} $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[FAIL]${NC} $*"; }

TESTS_PASSED=0
TESTS_FAILED=0

run_test() {
    local name="$1"
    local cmd="$2"
    
    if eval "$cmd" &>/dev/null; then
        log_ok "$name"
        TESTS_PASSED=$((TESTS_PASSED + 1))
        return 0
    else
        log_error "$name"
        TESTS_FAILED=$((TESTS_FAILED + 1))
        return 1
    fi
}

find_binary() {
    local name="$1"
    local candidates=(
        "${DIST_DIR}/${name}"
        "${HELPER_DIR}/${name}"
        "$(command -v "$name" 2>/dev/null || true)"
        "/usr/local/bin/${name}"
    )
    
    for path in "${candidates[@]}"; do
        if [ -n "$path" ] && [ -x "$path" ]; then
            echo "$path"
            return 0
        fi
    done
    return 1
}

main() {
    echo "=========================================="
    echo "  Slipstream Smoke Test"
    echo "=========================================="
    echo ""
    
    # Find binaries
    log_info "Looking for binaries..."
    
    local server_bin client_bin
    server_bin=$(find_binary "slipstream-server" || true)
    client_bin=$(find_binary "slipstream-client" || true)
    
    if [ -z "$server_bin" ]; then
        log_error "slipstream-server not found"
        TESTS_FAILED=$((TESTS_FAILED + 1))
    else
        echo "  Server: $server_bin"
        TESTS_PASSED=$((TESTS_PASSED + 1))
    fi
    
    if [ -z "$client_bin" ]; then
        log_error "slipstream-client not found"
        TESTS_FAILED=$((TESTS_FAILED + 1))
    else
        echo "  Client: $client_bin"
        TESTS_PASSED=$((TESTS_PASSED + 1))
    fi
    
    echo ""
    
    # Test binaries
    if [ -n "$server_bin" ]; then
        log_info "Testing server binary..."
        run_test "Server --help works" "$server_bin --help"
        run_test "Server binary is executable" "test -x '$server_bin'"
    fi
    
    if [ -n "$client_bin" ]; then
        log_info "Testing client binary..."
        run_test "Client --help works" "$client_bin --help"
        run_test "Client binary is executable" "test -x '$client_bin'"
    fi
    
    echo ""
    
    # Test helper scripts
    log_info "Testing helper scripts..."
    run_test "install-deps.sh exists" "test -f '${SCRIPT_DIR}/install-deps.sh'"
    run_test "build-from-source.sh exists" "test -f '${SCRIPT_DIR}/build-from-source.sh'"
    run_test "fetch-release.sh exists" "test -f '${SCRIPT_DIR}/fetch-release.sh'"
    run_test "run-server.sh exists" "test -f '${SCRIPT_DIR}/run-server.sh'"
    run_test "run-client.sh exists" "test -f '${SCRIPT_DIR}/run-client.sh'"
    run_test "gen-certs.sh exists" "test -f '${SCRIPT_DIR}/gen-certs.sh'"
    run_test "firewall-check.sh exists" "test -f '${SCRIPT_DIR}/firewall-check.sh'"
    
    echo ""
    
    # Test examples
    log_info "Testing example configs..."
    run_test "server.env example exists" "test -f '${HELPER_DIR}/examples/server.env'"
    run_test "client.env example exists" "test -f '${HELPER_DIR}/examples/client.env'"
    
    echo ""
    
    # Test dependencies
    log_info "Testing required tools..."
    run_test "curl or wget available" "command -v curl || command -v wget"
    run_test "openssl available" "command -v openssl"
    
    echo ""
    
    # Test network (optional)
    log_info "Testing network connectivity..."
    if command -v curl &>/dev/null; then
        run_test "GitHub API reachable" "curl -sf --max-time 5 https://api.github.com/repos/EndPositive/slipstream/releases/latest >/dev/null" || true
    fi
    
    # Summary
    echo ""
    echo "=========================================="
    echo "  Results: $TESTS_PASSED passed, $TESTS_FAILED failed"
    echo "=========================================="
    
    if [ $TESTS_FAILED -gt 0 ]; then
        echo ""
        log_warn "Some tests failed. See above for details."
        exit 1
    else
        log_ok "All tests passed!"
        exit 0
    fi
}

main "$@"

