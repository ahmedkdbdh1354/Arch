#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID != 0 ]] || { echo 'Run as your normal user, not root'; exit 1; }
sudo -v
backup="$HOME/rice-backups/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$backup"
for p in .config .local/share/hypr .local/bin; do
  if [[ -e "$HOME/$p" ]]; then mkdir -p "$backup/$(dirname "$p")"; cp -a "$HOME/$p" "$backup/$p"; fi
done
sudo tar -czf "$backup/system-boot.tar.gz" /etc/default/grub /etc/grub.d /boot/grub /etc/pacman.conf
sudo chown "$(id -u):$(id -g)" "$backup/system-boot.tar.gz"
sudo efibootmgr -v > "$backup/efi-before.txt"
sudo pacman -S --needed git base-devel
repo="$HOME/HyDE-rice"
if [[ ! -d "$repo" ]]; then git clone --depth 1 https://github.com/HyDE-Project/HyDE "$repo"; fi
cd "$repo/Scripts"
echo "Backup: $backup"
echo 'Official HyDE installer. Decline bootloader and display-manager changes if offered.'
bash install.sh -n
echo 'HyDE installer completed. Check boot entries and config before reboot.'
sudo efibootmgr -v
echo "Backup: $backup"
