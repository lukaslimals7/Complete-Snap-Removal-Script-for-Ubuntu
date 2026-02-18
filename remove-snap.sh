#!/usr/bin/env bash
set -euo pipefail

# ============================================================
#  Snap Complete Removal Script (Ubuntu) [Lukas]
# ============================================================

# Configuration
LOG_FILE="/var/log/snap-removal-$(date +%Y%m%d-%H%M%S).log"
BACKUP_FILE="/var/backups/snap-list-$(date +%Y%m%d-%H%M%S).txt"
DRY_RUN=false
INSTALL_FIREFOX=true

# Parse arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --no-firefox)
      INSTALL_FIREFOX=false
      shift
      ;;
    --help)
      echo "Usage: sudo bash $0 [OPTIONS]"
      echo "Options:"
      echo "  --dry-run       Show what would be removed without doing it"
      echo "  --no-firefox    Skip Firefox installation"
      echo "  --help          Show this help message"
      exit 0
      ;;
    *)
      echo "Unknown option: $1"
      echo "Use --help for usage information"
      exit 1
      ;;
  esac
done

if [[ $EUID -ne 0 ]]; then
  echo "Please run as root: sudo bash $0"
  exit 1
fi

# Logging function
log() {
  echo "$1" | tee -a "$LOG_FILE"
}

log_error() {
  echo "[ERROR] $1" | tee -a "$LOG_FILE" >&2
}

# Execute command with logging
exec_cmd() {
  if [[ $DRY_RUN == true ]]; then
    log "[DRY-RUN] Would execute: $*"
    return 0
  fi
  log "[EXEC] $*"
  "$@" 2>&1 | tee -a "$LOG_FILE"
  return ${PIPESTATUS[0]}
}

log "============================================================"
log "Snap Removal Script Started: $(date)"
log "Log file: $LOG_FILE"
if [[ $DRY_RUN == true ]]; then
  log "Running in DRY-RUN mode - no changes will be made"
fi
log "============================================================"

# User confirmation
if [[ $DRY_RUN == false ]]; then
  log ""
  log "WARNING: This will completely remove Snap and all snap packages."
  if command -v snap &>/dev/null; then
    SNAP_COUNT=$(snap list 2>/dev/null | awk 'NR>1' | wc -l)
    log "Currently installed snap packages: $SNAP_COUNT"
    log ""
    snap list 2>/dev/null | tee -a "$LOG_FILE"
  fi
  log ""
  read -p "Do you want to continue? (yes/no): " -r
  if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
    log "Operation cancelled by user."
    exit 0
  fi
fi

log ""
log "[+] Updating package index..."
if ! exec_cmd apt update -y; then
  log_error "Failed to update package index"
fi

log ""
log "[+] Backing up snap package list..."
if command -v snap &>/dev/null; then
    if snap list &>/dev/null; then
      if [[ $DRY_RUN == false ]]; then
        mkdir -p "$(dirname "$BACKUP_FILE")"
        snap list | tee "$BACKUP_FILE" | tee -a "$LOG_FILE"
        log "Backup saved to: $BACKUP_FILE"
      else
        log "[DRY-RUN] Would backup snap list to: $BACKUP_FILE"
        snap list 2>/dev/null | tee -a "$LOG_FILE"
      fi
    fi
fi

log ""
log "[+] Removing installed snap packages..."

if command -v snap &>/dev/null; then
    SNAP_LIST=$(snap list 2>/dev/null | awk 'NR>1 {print $1}' | tac)

    if [[ -z "$SNAP_LIST" ]]; then
        log "    No snap packages found."
    else
        for snap_pkg in $SNAP_LIST; do
            log "    Removing $snap_pkg ..."
            if ! exec_cmd snap remove --purge "$snap_pkg"; then
                log_error "Failed to remove $snap_pkg, continuing..."
            fi
        done
    fi
else
    log "    Snap not found, skipping snap removal."
fi

log ""
log "[+] Stopping and disabling snapd service..."
if ! exec_cmd systemctl stop snapd.service; then
  true
fi
if ! exec_cmd systemctl disable snapd.service; then
  true
fi
if ! exec_cmd systemctl mask snapd.service; then
  true
fi

log ""
log "[+] Purging snapd..."
if ! exec_cmd apt purge snapd -y; then
  true
fi
if ! exec_cmd apt autoremove -y; then
  true
fi
if ! exec_cmd apt autoclean -y; then
  true
fi

log ""
log "[+] Removing snap directories..."
if ! exec_cmd rm -rf /snap; then
  true
fi
if ! exec_cmd rm -rf /var/snap; then
  true
fi
if ! exec_cmd rm -rf /var/lib/snapd; then
  true
fi
if ! exec_cmd rm -rf /var/cache/snapd; then
  true
fi
if ! exec_cmd rm -rf "$HOME/snap"; then
  true
fi

log ""
log "[+] Preventing snapd from reinstalling..."
if [[ $DRY_RUN == false ]]; then
  cat <<EOF > /etc/apt/preferences.d/nosnap.pref
Package: snapd
Pin: release a=*
Pin-Priority: -10
EOF
else
  log "[DRY-RUN] Would create /etc/apt/preferences.d/nosnap.pref"
fi

if ! exec_cmd apt-mark hold snapd; then
  true
fi

log ""
log "[+] Installing GNOME Software (non-snap version)..."
if ! exec_cmd apt install --install-suggests -y gnome-software; then
  true
fi

if [[ $INSTALL_FIREFOX == true ]]; then
  log ""
  log "[+] Installing Firefox from APT..."
  if ! exec_cmd apt install -y firefox; then
    true
  fi
fi

if [[ $DRY_RUN == false ]]; then
  if ! exec_cmd apt update -y; then
    true
  fi
fi

log ""
log "============================================================"
log " Snap has been completely removed."
log " Please reboot your system."
log "============================================================"
