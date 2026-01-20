# Slipstream Helper

Automation scripts for [Slipstream](https://github.com/EndPositive/slipstream) - a high-performance covert channel over DNS, powered by QUIC multipath.

**Features:**
- One-command server and client setup
- Full VPN functionality with Xray integration
- Automatic certificate generation
- Handles common issues (systemd-resolved, cloud-init SSH, etc.)

---

## Quick Start: VPN over DNS

### Prerequisites

1. **A domain you control** (e.g., `example.com`)
2. **A VPS with a public IP** for the server
3. DNS records configured (see below)

### DNS Configuration

Add these records to your domain (e.g., in Cloudflare):

| Type | Name | Value | Notes |
|------|------|-------|-------|
| A | `tns` | `YOUR_SERVER_IP` | DNS only (not proxied) |
| NS | `t` | `tns.example.com` | Points to your server |

This tells DNS resolvers that your server is authoritative for `t.example.com`.

### Server Setup (One Command)

SSH into your server and run:

```bash
# Clone this repo
git clone https://github.com/YOUR_USERNAME/slipstream-helper.git
cd slipstream-helper

# Run complete setup
sudo ./scripts/setup-server.sh --domain t.example.com
```

This will:
- Download Slipstream binaries
- Stop systemd-resolved (frees port 53)
- Generate TLS certificates
- Install and configure Xray
- Start everything

**Save the UUID shown at the end** - you'll need it for the client.

### Client Setup (One Command)

On your client machine:

```bash
# Clone this repo
git clone https://github.com/YOUR_USERNAME/slipstream-helper.git
cd slipstream-helper

# Run complete setup (use the UUID from server setup)
sudo ./scripts/setup-client.sh --domain t.example.com --uuid YOUR-UUID-HERE
```

### Use the VPN

After setup, you have:
- **SOCKS5 proxy:** `127.0.0.1:1080`
- **HTTP proxy:** `127.0.0.1:1081`

```bash
# Test it works (should show server IP)
curl --socks5 127.0.0.1:1080 ifconfig.me

# Use with any app
export ALL_PROXY=socks5://127.0.0.1:1080
```

---

## Architecture

```
Your Device                              Your Server
┌─────────────────────────┐              ┌─────────────────────────┐
│  Browser/Apps           │              │      Internet           │
│         ↓               │              │          ↑              │
│  SOCKS5 127.0.0.1:1080  │              │    Xray (10086)         │
│         ↓               │              │          ↑              │
│  Xray Client            │              │    Slipstream Server    │
│         ↓               │   DNS        │       (port 53)         │
│  Slipstream Client ─────┼──────────────┼──→                      │
│    (port 7000)          │  via 1.1.1.1 │                         │
└─────────────────────────┘              └─────────────────────────┘
```

**Traffic flow:**
1. Your app connects to SOCKS5 proxy (127.0.0.1:1080)
2. Xray sends traffic through Slipstream tunnel (port 7000)
3. Slipstream encodes data as DNS queries
4. Queries go through public resolver (1.1.1.1) to your server
5. Server decodes and forwards to Xray, then to internet

---

## Alternative: SSH-only Tunnel (No Xray)

If you just want to tunnel SSH:

**Server:**
```bash
sudo ./scripts/setup-server.sh --domain t.example.com --no-xray --target 127.0.0.1:22
```

**Client:**
```bash
./scripts/setup-client.sh --domain t.example.com --no-xray
ssh -p 7000 user@127.0.0.1
```

---

## Manual Setup

### Download Binaries

```bash
./scripts/fetch-release.sh
```

### Build from Source

```bash
./scripts/install-deps.sh
./scripts/build-from-source.sh
```

### Run Server Manually

```bash
./scripts/run-server.sh --domain t.example.com --target 127.0.0.1:22
```

### Run Client Manually

```bash
./scripts/run-client.sh --domain t.example.com --resolver 1.1.1.1:53
```

---

## Troubleshooting

### Server won't start / silent failure

**Cause:** Missing TLS certificates (fixed in this version)

**Solution:** Certificates are now auto-generated. If issues persist:
```bash
cd slipstream-helper
mkdir -p certs
openssl req -x509 -newkey rsa:2048 -keyout certs/key.pem -out certs/cert.pem -days 365 -nodes -subj "/CN=your.domain.com"
```

### Port 53 already in use

**Cause:** `systemd-resolved` is running (common on Ubuntu)

**Solution:**
```bash
sudo systemctl stop systemd-resolved
sudo systemctl disable systemd-resolved
echo "nameserver 8.8.8.8" | sudo tee /etc/resolv.conf
```

### SSH "Permission denied (publickey)"

**Cause:** Cloud providers disable password auth by default

**Solution:**
```bash
# Remove cloud-init overrides
sudo rm -f /etc/ssh/sshd_config.d/50-cloud-init.conf
sudo rm -f /etc/ssh/sshd_config.d/60-cloudimg-settings.conf

# Enable password auth
sudo sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config
sudo systemctl restart ssh
```

### Client connects but closes immediately

**Causes:**
1. Server not running
2. DNS records not propagated
3. Firewall blocking port 53

**Debug:**
```bash
# Check DNS records
dig @1.1.1.1 t.example.com NS
dig @1.1.1.1 tns.example.com A

# Check server is listening
sudo ss -ulnp | grep 53

# Check firewall
sudo ufw allow 53/udp
sudo ufw allow 53/tcp
```

### Xray connection fails

**Cause:** UUID mismatch between server and client

**Solution:** Ensure the UUID in both configs matches:
```bash
# Check server UUID
cat /usr/local/etc/xray/config.json | grep id

# Check client UUID
cat /usr/local/etc/xray/config.json | grep id
```

### Direct connection test (bypass DNS)

Test the tunnel directly without public DNS:

**Server:**
```bash
sudo ./dist/slipstream-server --domain test.local --target-address 127.0.0.1:22 --dns-listen-port 8853
```

**Client:**
```bash
./dist/slipstream-client --domain test.local --resolver SERVER_IP:8853 --tcp-listen-port 7000 --congestion-control bbr
```

---

## Scripts Reference

| Script | Description |
|--------|-------------|
| `scripts/setup-server.sh` | **One-command server setup** (recommended) |
| `scripts/setup-client.sh` | **One-command client setup** (recommended) |
| `scripts/fetch-release.sh` | Download pre-built binaries |
| `scripts/build-from-source.sh` | Build from source |
| `scripts/install-deps.sh` | Install build dependencies |
| `scripts/run-server.sh` | Run server with options |
| `scripts/run-client.sh` | Run client with options |
| `scripts/gen-certs.sh` | Generate TLS certificates |
| `scripts/firewall-check.sh` | Check ports and firewall |
| `scripts/smoke-test.sh` | Verify installation |

---

## Configuration Files

| File | Description |
|------|-------------|
| `xray/server-config.json` | Xray server template |
| `xray/client-config.json` | Xray client template |
| `examples/server.env` | Server environment template |
| `examples/client.env` | Client environment template |
| `systemd/slipstream-server.service` | Server systemd unit |
| `systemd/slipstream-client.service` | Client systemd unit |

---

## File Structure

```
slipstream-helper/
├── README.md
├── scripts/
│   ├── setup-server.sh        # One-command server setup
│   ├── setup-client.sh        # One-command client setup
│   ├── fetch-release.sh       # Download binaries
│   ├── build-from-source.sh   # Build from source
│   ├── install-deps.sh        # Install dependencies
│   ├── run-server.sh          # Run server
│   ├── run-client.sh          # Run client
│   ├── gen-certs.sh           # Generate certificates
│   ├── firewall-check.sh      # Check firewall
│   └── smoke-test.sh          # Test installation
├── xray/
│   ├── server-config.json     # Xray server config
│   └── client-config.json     # Xray client config
├── systemd/
│   ├── slipstream-server.service
│   ├── slipstream-client.service
│   └── install-service.sh
├── docker/
│   ├── compose.yaml
│   └── env-example
├── examples/
│   ├── server.env
│   ├── client.env
│   └── direct-mode.env
├── dist/                      # Binaries (created by scripts)
└── certs/                     # Certificates (auto-generated)
```

---

## Security Notes

1. **Change the default UUID** for production use:
   ```bash
   # Generate a new UUID
   uuidgen
   # Use it in setup
   sudo ./scripts/setup-server.sh --domain t.example.com --uuid YOUR-NEW-UUID
   ```

2. **The domain acts as a shared secret** - don't share it publicly

3. **TLS certificates are self-signed** - this is fine for the tunnel

4. **Disable SSH password auth** after setup for security

---

## Platform Support

| Platform | Status |
|----------|--------|
| Ubuntu 22.04/24.04 | ✅ Tested |
| Debian 11/12 | ✅ Tested |
| macOS | ⚠️ Client only |
| Windows (WSL2) | ⚠️ Client only |

---

## Credits

- [Slipstream](https://github.com/EndPositive/slipstream) by EndPositive
- [Xray-core](https://github.com/XTLS/Xray-core) for VPN functionality
- Inspired by DNSTT and the Turbo Tunnel concept
