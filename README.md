# Slipstream Helper

Automation scripts and configuration templates for [Slipstream](https://github.com/EndPositive/slipstream) - a high-performance covert channel over DNS, powered by QUIC multipath.

This helper project makes it easy to install, configure, and run Slipstream on Ubuntu/Debian, macOS, and WSL.

## Quick Start

### Option 1: Download Pre-built Binaries (Fastest)

```bash
# Clone this helper repo
git clone https://github.com/YOUR_USERNAME/slipstream-helper.git
cd slipstream-helper

# Download latest release binaries
./scripts/fetch-release.sh

# Verify installation
./scripts/smoke-test.sh
```

### Option 2: Build from Source

```bash
# Install build dependencies
./scripts/install-deps.sh

# Clone and build Slipstream
./scripts/build-from-source.sh

# Verify installation
./scripts/smoke-test.sh
```

### Option 3: Docker

```bash
cd docker

# Copy and edit configuration
cp env-example .env
nano .env

# Run server or client
docker compose up server
# or
docker compose up client
```

---

## DNS Configuration

Before using Slipstream, you need to configure DNS records for your domain.

### Required DNS Records

Assuming you own `tunnel.example.com`, add these records:

```
@   IN  NS  ns.tunnel.example.com.
ns  IN  A   YOUR_SERVER_IP
```

This tells DNS resolvers that your Slipstream server is the authoritative nameserver for your domain.

---

## Server Setup

### 1. On Your Server (Outside Restricted Network)

```bash
# Using the helper script
./scripts/run-server.sh \
    --domain tunnel.example.com \
    --target 127.0.0.1:22 \
    --port 53

# Or with environment file
cp examples/server.env my-server.env
nano my-server.env  # Edit your settings
./scripts/run-server.sh --env my-server.env
```

### Common Server Options

| Option | Description | Default |
|--------|-------------|---------|
| `--domain` | Your tunnel domain | Required |
| `--target` | Service to forward connections to (host:port) | Required |
| `--port` | DNS listen port | 53 |

### Port 53 Permissions

Port 53 requires root privileges. Options:
1. Run with `sudo`
2. Use a higher port (e.g., `--port 8853`) for testing
3. Use Docker (handles port binding)
4. Use systemd service (has capability settings)

### systemd-resolved Conflict

On Ubuntu, `systemd-resolved` may be using port 53:

```bash
# Check if resolved is running
./scripts/firewall-check.sh --server

# Option 1: Use different port
./scripts/run-server.sh --port 8853 ...

# Option 2: Stop resolved temporarily
sudo systemctl stop systemd-resolved

# Option 3: Disable resolved permanently
sudo systemctl disable --now systemd-resolved
```

---

## Client Setup

### 2. On Your Client (Inside Restricted Network)

```bash
# Using the helper script
./scripts/run-client.sh \
    --domain tunnel.example.com \
    --resolver 1.1.1.1:53 \
    --port 5201

# Or with environment file
cp examples/client.env my-client.env
nano my-client.env  # Edit your settings
./scripts/run-client.sh --env my-client.env
```

### Common Client Options

| Option | Description | Default |
|--------|-------------|---------|
| `--domain` | Your tunnel domain | Required |
| `--resolver` | DNS resolver address (host:port) | Required |
| `--port` | Local TCP listen port | 5201 |
| `--cc` | Congestion control: `dcubic` or `bbr` | dcubic |

### Congestion Control

- **dcubic** (default): Best for public DNS resolvers (rate-limited)
- **bbr**: Best for direct connections (no rate limiting)

### Using the Tunnel

Once the client is running, connect to `localhost:5201` to reach the server's target:

```bash
# Example: SSH through the tunnel
ssh -p 5201 user@localhost

# Example: HTTP through the tunnel
curl http://localhost:5201
```

---

## Direct Connection Mode

For testing or when you don't want to use public DNS infrastructure:

### Server (Port 8853)
```bash
./scripts/run-server.sh \
    --domain direct.local \
    --target 127.0.0.1:22 \
    --port 8853
```

### Client (Connect Directly to Server)
```bash
./scripts/run-client.sh \
    --domain direct.local \
    --resolver YOUR_SERVER_IP:8853 \
    --cc bbr
```

---

## Docker Usage

### Docker Compose

```bash
cd docker
cp env-example .env
nano .env  # Configure your settings

# Run server
docker compose up server -d

# Run client
docker compose up client -d

# View logs
docker compose logs -f
```

### Standalone Docker

```bash
# Server
./scripts/run-docker-server.sh \
    --domain tunnel.example.com \
    --target host.docker.internal:22

# Client
./scripts/run-docker-client.sh \
    --domain tunnel.example.com \
    --resolver 1.1.1.1:53
```

---

## systemd Services (Linux)

Install Slipstream as a system service:

```bash
# Install server service
sudo ./systemd/install-service.sh server --enable --start

# Install client service
sudo ./systemd/install-service.sh client --enable --start

# Manage services
sudo systemctl status slipstream-server
sudo systemctl stop slipstream-client
sudo journalctl -u slipstream-server -f
```

Configuration files are stored in `/etc/slipstream/`.

---

## Example: Data Transfer Test

Test the tunnel with netcat:

### Server Side
```bash
# Terminal 1: Start netcat listener
nc -l -p 5201

# Terminal 2: Start slipstream server
./scripts/run-server.sh \
    --domain test.com \
    --target 127.0.0.1:5201 \
    --port 8853
```

### Client Side
```bash
# Terminal 1: Start slipstream client
./scripts/run-client.sh \
    --domain test.com \
    --resolver SERVER_IP:8853 \
    --port 7000 \
    --cc bbr

# Terminal 2: Send data through tunnel
echo "Hello through DNS tunnel!" | nc localhost 7000
```

---

## Scripts Reference

| Script | Description |
|--------|-------------|
| `scripts/install-deps.sh` | Install build dependencies (meson, cmake, etc.) |
| `scripts/build-from-source.sh` | Clone and build Slipstream from source |
| `scripts/fetch-release.sh` | Download pre-built binaries from GitHub |
| `scripts/run-server.sh` | Run Slipstream server with configuration |
| `scripts/run-client.sh` | Run Slipstream client with configuration |
| `scripts/gen-certs.sh` | Generate self-signed TLS certificates |
| `scripts/firewall-check.sh` | Check port availability and firewall status |
| `scripts/smoke-test.sh` | Verify installation and basic functionality |
| `scripts/run-docker-server.sh` | Run server via Docker |
| `scripts/run-docker-client.sh` | Run client via Docker |
| `systemd/install-service.sh` | Install as systemd service |

---

## Troubleshooting

### Binary Not Found

```bash
# Check if binaries exist
./scripts/smoke-test.sh

# Download or build if missing
./scripts/fetch-release.sh
# or
./scripts/build-from-source.sh
```

### Port 53 Already in Use

```bash
# Check what's using port 53
./scripts/firewall-check.sh --server

# Common culprits on Ubuntu:
sudo systemctl stop systemd-resolved
# or use --port 8853 for testing
```

### Connection Timeouts

1. Verify DNS records are configured correctly
2. Check firewall allows UDP/TCP port 53 on server
3. Test with direct connection mode first
4. Try different public resolvers (1.1.1.1, 8.8.8.8, 9.9.9.9)

### Build Failures

```bash
# Ensure all dependencies are installed
./scripts/install-deps.sh

# Try clean build
./scripts/build-from-source.sh --clean

# Check for OpenSSL on macOS
export PKG_CONFIG_PATH="$(brew --prefix openssl@3)/lib/pkgconfig:$PKG_CONFIG_PATH"
```

### Docker Issues

```bash
# Ensure Docker is running
docker info

# Pull latest images
docker pull ghcr.io/endpositive/slipstream-server:latest
docker pull ghcr.io/endpositive/slipstream-client:latest

# Check container logs
docker logs slipstream-server
docker logs slipstream-client
```

---

## Platform Support

| Platform | Status | Notes |
|----------|--------|-------|
| Ubuntu 22.04/24.04 | ✅ Tested | Primary target |
| Debian 11/12 | ✅ Tested | |
| macOS (Intel/Apple Silicon) | ✅ Tested | Requires Homebrew |
| WSL2 | ✅ Tested | Use Ubuntu image |
| Windows (Native) | ⚠️ Limited | Use WSL2 or Docker |
| Fedora/RHEL | ⚠️ Untested | Should work |
| Arch Linux | ⚠️ Untested | Should work |

---

## File Structure

```
slipstream-helper/
├── README.md
├── scripts/
│   ├── install-deps.sh
│   ├── build-from-source.sh
│   ├── fetch-release.sh
│   ├── run-server.sh
│   ├── run-client.sh
│   ├── gen-certs.sh
│   ├── firewall-check.sh
│   ├── smoke-test.sh
│   ├── run-docker-server.sh
│   └── run-docker-client.sh
├── docker/
│   ├── compose.yaml
│   └── env-example
├── systemd/
│   ├── slipstream-server.service
│   ├── slipstream-client.service
│   └── install-service.sh
├── examples/
│   ├── server.env
│   ├── client.env
│   └── direct-mode.env
├── dist/           # Built/downloaded binaries (created by scripts)
└── certs/          # Generated certificates (created by gen-certs.sh)
```

---

## License

This helper project is provided as-is. Slipstream itself is licensed under its own terms - see the [Slipstream repository](https://github.com/EndPositive/slipstream).

## Acknowledgements

- [Slipstream](https://github.com/EndPositive/slipstream) by EndPositive
- Inspired by DNSTT and the Turbo Tunnel concept by David Fifield

