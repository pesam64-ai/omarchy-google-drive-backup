# Omarchy Google Drive Backup

Encrypted, versioned Google Drive backups for Omarchy using **restic + rclone**, with automatic **systemd** timers and a status **Omarchy bar widget**.

It backs up **`$HOME`** by default using a curated [excludes.txt](config/excludes.txt) so **all data that cannot be reinstalled after a crash** (dotfiles, `~/.config`, `~/.ssh`, `~/.gnupg`, keyrings, `Documents`, `Pictures`, `Work`, local projects, and an exported pacman/AUR package list) is encrypted locally before being uploaded to Google Drive.

## Layout

- `bin/omarchy-gdrive-backup` — CLI for `setup`, `init`, `backup`, `prune`, `snapshots`, `ls`, `find`, `restore`, `status`, `schedule`, and `log`
- `config/config.env.example` — default settings (`gdrive`, `omarchy-backup`, retention, stale threshold)
- `config/excludes.txt` — skips caches, `node_modules`, build outputs, Steam/Flatpak/containers, and `Downloads`
- `systemd/` — daily backup timer and weekly prune timer (user units, low CPU/IO priority)
- `manifest.json`, `BarWidget.qml`, `RestoreView.qml`, `RestoreModel.js` — Omarchy shell bar widget (`local.gdrive-backup`) with status/schedule controls and an interactive restore browser

## Dependencies

- `restic` — encrypted, deduplicated snapshot engine
- `rclone` — Google Drive storage backend
- `python3` — JSON status/snapshot normalization and atomic state updates
- `systemd` — user timers for scheduled backups and pruning
- `xdg-open` (`xdg-utils`) — optional, used by the **Open folder** button after restore
- `notify-send` (`libnotify`) — optional, for desktop backup/restore notifications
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

> **Avoid 7-day token expiry (`invalid_grant`):** Google automatically revokes OAuth refresh tokens after 7 days while an app's publishing status is **Testing**. In Google Cloud Console under **OAuth consent screen / Audience**, click **Publish App** to switch to **In production** (for personal use, no Google verification review is required — just click **Advanced → Continue** once when authorizing). If a token has already expired, refresh it with:
> ```bash
> rclone config reconnect gdrive:
> ```

## Restoring Files & Snapshots

Click **Restore…** in the bar widget to browse and restore directly from the panel:

- **Full snapshot**: click **Full** on any snapshot row (or leave selection empty in the browser).
- **One or more folders / specific files**: open a snapshot, browse lazily with breadcrumbs or press Enter in the search box to search subfolders, and check any combination of folders and files across directories.
- **Safe folder vs. Original location**: defaults to a timestamped subfolder under `~/Restored` (configurable via `defaultRestoreDir`). Choosing **Original location** defaults to *Skip existing* (`--overwrite never`) and requires confirmation before overwriting files.
- **Live progress**: restores run in the background with live progress tracking and an **Open folder** button when finished.

## Commands

```bash
omarchy-gdrive-backup status          # Show status summary (or --json)
omarchy-gdrive-backup backup          # Run an encrypted backup now
omarchy-gdrive-backup backup --dry-run
omarchy-gdrive-backup snapshots [--json] [--latest N]
omarchy-gdrive-backup ls <snap> [dir] [--json] [--limit N]
omarchy-gdrive-backup find <snap> <query> [--dir <prefix>] [--json] [--limit N]
omarchy-gdrive-backup prune           # Keep 7 daily / 4 weekly / 6 monthly
omarchy-gdrive-backup log             # Tail the last 100 lines of backup.log
omarchy-gdrive-backup restore latest ~/restore-test ~/.config/hypr
omarchy-gdrive-backup restore <snap> --target ~/Restored/pick --root "$HOME" \
  --include "$HOME/Documents" --include "$HOME/Work/report.pdf" --dry-run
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

## Removal / Uninstall

Disable and remove the bar widget, timers, and CLI:

```bash
omarchy plugin disable local.gdrive-backup
rm -rf ~/.config/omarchy/plugins/local.gdrive-backup
systemctl --user disable --now omarchy-gdrive-backup.timer omarchy-gdrive-prune.timer
rm -f ~/.config/systemd/user/omarchy-gdrive-backup.service \
      ~/.config/systemd/user/omarchy-gdrive-backup.timer \
      ~/.config/systemd/user/omarchy-gdrive-prune.service \
      ~/.config/systemd/user/omarchy-gdrive-prune.timer
rm -rf ~/.config/systemd/user/omarchy-gdrive-backup.timer.d
systemctl --user daemon-reload
rm -f ~/.local/bin/omarchy-gdrive-backup
omarchy-restart-shell
```

If you installed the bar plugin via `omarchy plugin add`, you can remove it with `omarchy plugin remove local.gdrive-backup`.

Your configuration and restic password in `~/.config/omarchy-gdrive-backup/`, local logs/state in `~/.local/state/omarchy-gdrive-backup/`, and encrypted backups on Google Drive are preserved unless you delete them manually.
