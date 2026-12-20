# Omarchy Google Drive Backup

Encrypted, versioned Google Drive backups for Omarchy using **restic + rclone**, with automatic **systemd** timers and a status **Omarchy bar widget**.

It backs up **`$HOME`** by default using a curated [excludes.txt](config/excludes.txt) so **all data that cannot be reinstalled after a crash** (dotfiles, `~/.config`, `~/.ssh`, `~/.gnupg`, keyrings, `Documents`, `Pictures`, `Work`, local projects, and an exported pacman/AUR package list) is encrypted locally before being uploaded to Google Drive.

## Layout

- `bin/omarchy-gdrive-backup` — CLI for `setup`, `init`, `backup`, `prune`, `snapshots`, `restore`, `status`, and `log`
- `config/config.env.example` — default settings (`gdrive`, `omarchy-backup`, retention, stale threshold)
- `config/excludes.txt` — skips caches, `node_modules`, build outputs, Steam/Flatpak/containers, and `Downloads`
- `systemd/` — daily backup timer and weekly prune timer (user units, low CPU/IO priority)
- `manifest.json` & `BarWidget.qml` — Omarchy shell bar widget (`local.gdrive-backup`) showing status/age and quick actions
- `install.sh` — installs CLI, config defaults, systemd units, and the bar plugin

## Quick Start

1. **Install the integration:**
   ```bash
   ./install.sh
   ```

2. **Run guided setup** (installs `restic` + `rclone` if missing, configures `rclone` remote `gdrive`, creates your `restic` password file, and initializes the encrypted repo):
   ```bash
   omarchy-gdrive-backup setup
   ```
   > **Store your restic password in a password manager.** Without it, your backups cannot be decrypted or restored.

3. **Run a dry run, then your first backup:**
   ```bash
   omarchy-gdrive-backup backup --dry-run
   omarchy-gdrive-backup backup
   ```

4. **Enable scheduled backups:**
   ```bash
   systemctl --user daemon-reload
   systemctl --user enable --now omarchy-gdrive-backup.timer omarchy-gdrive-prune.timer
   ```

5. **Enable the Omarchy bar widget:**
   ```bash
   omarchy plugin enable local.gdrive-backup
   ```
   Or install just the bar widget directly from GitHub:
   ```bash
   omarchy plugin add https://github.com/pesam64-ai/omarchy-google-drive-backup.git --enable
   ```

## Google Cloud OAuth Client (recommended)

rclone's shared Google Drive client is rate-limited. When running `rclone config`, create your own free **Desktop app** OAuth client ID in [Google Cloud Console](https://console.cloud.google.com/) with the **Google Drive API** enabled, and paste your `client_id` and `client_secret` when prompted.

## Commands

```bash
omarchy-gdrive-backup status          # Show status summary (or --json)
omarchy-gdrive-backup backup          # Run an encrypted backup now
omarchy-gdrive-backup backup --dry-run
omarchy-gdrive-backup snapshots       # List recent snapshots
omarchy-gdrive-backup prune           # Keep 7 daily / 4 weekly / 6 monthly
omarchy-gdrive-backup log             # Tail the last 100 lines of backup.log
omarchy-gdrive-backup restore latest ~/restore-test ~/.config/hypr
```

## Crash / Disaster Recovery

On a fresh Arch/Omarchy install:

```bash
sudo pacman -S restic rclone
rclone config   # recreate the 'gdrive' remote with your client_id/client_secret
export RESTIC_REPOSITORY="rclone:gdrive:omarchy-backup"
restic snapshots
restic restore latest --target ~/restored
```

Your explicitly installed packages are saved inside the snapshot under `~/.local/state/omarchy-gdrive-backup/packages.txt` (repo packages) and `packages-aur.txt` (AUR/foreign packages):

```bash
sudo pacman -S --needed - < ~/restored/home/$USER/.local/state/omarchy-gdrive-backup/packages.txt
```
