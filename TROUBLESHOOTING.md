# OpenClaw Troubleshooting Guide

## SSH Access

**Primary access:** SSH as openclaw user

```bash
ssh openclaw@openclaw-02-7
```

**For system operations requiring root:**

```bash
# Use sudo for specific commands
sudo systemctl restart openclaw
sudo journalctl -u openclaw

# Or switch to root when needed
sudo -i
```

**Why:** The openclaw user owns `/opt/openclaw/`, so all file operations should be performed as this user to maintain correct ownership. This prevents permission issues where files created as root cannot be written by the OpenClaw service.

**Legacy root access:** If you need direct root access for system-level operations:

```bash
ssh root@openclaw-02-7
```

---

## Token Mismatch Issues

### Symptoms

- Slack bot reports token mismatch errors
- Gateway authentication failures
- Device pairing errors in logs

### Quick Fix

If the OpenClaw service is experiencing token authentication issues:

```bash
# SSH to the server
ssh openclaw@openclaw-02-7

# Restart the service
sudo systemctl restart openclaw

# Verify it's running
sudo systemctl status openclaw

# Check for errors in recent logs
sudo journalctl -u openclaw -n 50 --no-pager
```

### Root Cause

OpenClaw has an internal device pairing/authentication system where:
- Device tokens can be rotated internally by the application
- Tokens are stored in `/opt/openclaw/.openclaw/identity/device-auth.json` and `/opt/openclaw/.openclaw/devices/paired.json`
- The gateway process loads these tokens at startup
- When tokens are rotated while the gateway is running, the in-memory tokens become stale

### Monitoring

A health check script has been deployed to detect token mismatches before they cause extended outages:

**Script location:** `/opt/openclaw/scripts/check-token-health.sh`
**Runs:** Every 5 minutes via cron
**Logs to:** `/var/log/openclaw-token-health.log`

To check monitoring status:

```bash
# View recent health checks
ssh openclaw@openclaw-02-7 "tail -20 /var/log/openclaw-token-health.log"

# Run health check manually
ssh openclaw@openclaw-02-7 "/opt/openclaw/scripts/check-token-health.sh"

# View cron job
ssh openclaw@openclaw-02-7 "crontab -l | grep token-health"
```

### Manual Verification

Check if tokens are in sync:

```bash
ssh openclaw@openclaw-02-7 "
  DEVICE_TOKEN=\$(jq -r '.tokens.operator.token' /opt/openclaw/.openclaw/identity/device-auth.json)
  PAIRED_TOKEN=\$(jq -r '.[].tokens.operator.token' /opt/openclaw/.openclaw/devices/paired.json)
  echo 'device-auth: '\$DEVICE_TOKEN
  echo 'paired:      '\$PAIRED_TOKEN
  if [ \"\$DEVICE_TOKEN\" = \"\$PAIRED_TOKEN\" ]; then
    echo '✓ Tokens match'
  else
    echo '✗ Tokens mismatch - restart needed'
  fi
"
```

### Service Information

- **Server:** openclaw-02-7 (Hetzner cloud instance)
- **Service:** `/etc/systemd/system/openclaw.service`
- **Logs:** `journalctl -u openclaw`
- **Gateway port:** 18789 (localhost only)

### Critical Files

**Token Files:**
- `/opt/openclaw/.openclaw/identity/device-auth.json` - Primary device authentication
- `/opt/openclaw/.openclaw/devices/paired.json` - Paired devices registry
- `/opt/openclaw/.openclaw/.env` - Environment variables

**Configuration:**
- `/etc/systemd/system/openclaw.service` - Systemd service definition
- `/opt/openclaw/.openclaw/config.json` - Platform/channel configuration

### Common Issues

#### Service Won't Start

```bash
# Check service logs for errors
ssh openclaw@openclaw-02-7 "journalctl -u openclaw -n 100 --no-pager"

# Check if port 18789 is in use
ssh openclaw@openclaw-02-7 "lsof -i :18789"

# Verify OpenClaw is installed
ssh openclaw@openclaw-02-7 "which openclaw"
```

#### Gateway Not Responding

```bash
# Test gateway health endpoint
ssh openclaw@openclaw-02-7 "curl -s http://localhost:18789/health | head -5"

# Check if gateway process is running
ssh openclaw@openclaw-02-7 "ps aux | grep openclaw-gateway"

# Check systemd service status
ssh openclaw@openclaw-02-7 "systemctl status openclaw"
```

#### High Memory Usage

```bash
# Check current memory usage
ssh openclaw@openclaw-02-7 "systemctl status openclaw | grep Memory"

# The service has memory limits configured:
# - Max: 7.0G
# - Will restart if exceeded
```

### Getting Help

For issues not covered in this guide:

1. Check recent logs: `journalctl -u openclaw -n 200 --no-pager`
2. Verify token sync with the health check script
3. Check OpenClaw documentation
4. Review deployment logs in `~/Nimbus/openclaw-simple/`

### Related Documentation

- [ROTATING-SECRETS.md](./ROTATING-SECRETS.md) - Credential management
- [README.md](./README.md) - Deployment guide
