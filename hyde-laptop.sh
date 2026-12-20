#!/usr/bin/env bash
# HyDE on an existing Arch Linux installation. Keep current bootloader/GPU setup.
set -Eeuo pipefail
umask 077
[[ $EUID != 0 ]] || { echo "Run this as your usual user, without sudo."; exit 1; }
[[ -f /etc/arch-release && -x /usr/bin/pacman ]] || { echo "Arch Linux required."; exit 1; }
[[ "${XDG_CONFIG_HOME:-$HOME/.config}" == "$HOME/.config" ]] || { echo "Custom XDG_CONFIG_HOME is not supported by this wrapper."; exit 1; }
export myShell=fish
export XDG_CONFIG_HOME="$HOME/.config"
stamp="$(date +%Y%m%d-%H%M%S)"
backup="$(mktemp -d "$HOME/hyde-laptop-backup-$stamp.XXXXXX")"
echo "Backup folder: $backup"
trap 'echo "Setup stopped at line $LINENO. Backup is at: $backup" >&2' ERR
sudo -v
# Record previous config (including bootloader config for reference), without altering it.
mkdir -p "$backup/saved"
for rel in .config .local/share/hyde .local/share/hypr .local/share/waybar .local/share/wallbash .local/lib/hyde .gtkrc-2.0 .zshrc .zshenv; do
  if [[ -e "$HOME/$rel" || -L "$HOME/$rel" ]]; then
    mkdir -p "$backup/saved/$(dirname "$rel")"
    cp -a "$HOME/$rel" "$backup/saved/$rel"
  fi
done
systemctl get-default > "$backup/previous-target.txt"
readlink -f /etc/systemd/system/display-manager.service > "$backup/previous-display-manager.txt" || true
getent passwd "$(id -un)" > "$backup/previous-login-shell.txt"
sudo tar -czf "$backup/system-config.tar.gz" --ignore-failed-read /etc/default/grub /etc/grub.d /etc/pacman.conf /etc/sddm.conf /etc/sddm.conf.d /boot/loader/entries 2>/dev/null || true
sudo chown "$(id -u):$(id -g)" "$backup/system-config.tar.gz" 2>/dev/null || true
# Full update first to avoid a partial Arch package upgrade. No GPU-specific packages selected.
sudo pacman -Syu --needed git base-devel curl python fish eza alsa-utils
repo="$HOME/.local/share/hyde-laptop-src-$stamp"
git init -q "$repo"
git -C "$repo" remote add origin https://github.com/HyDE-Project/HyDE.git
revision=cc824554ac63417d58253ea6764dc0045d963dce
git -C "$repo" fetch --depth=1 origin "$revision"
git -C "$repo" checkout --detach FETCH_HEAD
[[ "$(git -C "$repo" rev-parse HEAD)" == "$revision" ]]
cd "$repo/Scripts"
# The combined upstream -i/-r run invokes bootloader/pacman customization.
# Run the verified official package and dotfile operations separately.
# Suppress their intermediate reboot prompt; this wrapper finishes first.
if [[ "$(grep -cE '^[[:space:]]*read -r answer[[:space:]]*$' install.sh)" != 1 ]]; then
  echo "Unexpected installer prompt; refusing to continue."; exit 1
fi
sed -i -E 's/^([[:space:]]*)read -r answer[[:space:]]*$/\1answer=n # wrapper defers reboot/' install.sh
bash -n install.sh
echo "Installing official HyDE dependencies. Accept package prompts with Enter."
bash install.sh --install --no-nvidia
# Move only the desktop and terminal configs that must use HyDE's own defaults.
# Keep browser, documents, audio settings, and unrelated app configs unchanged.
mkdir -p "$backup/previous-desktop"
desktop=(hypr hyde waybar rofi kitty fish starship dunst swaync wlogout fastfetch Kvantum qt5ct qt6ct gtk-3.0 gtk-4.0 nwg-look pypr uwsm xsettingsd)
moved=()
had_missing=()
rollback_desktop() {
  local rc="${1:-$?}"
  trap - ERR INT TERM
  set +e
  echo "HyDE deployment interrupted. Restoring previous desktop config."
  mkdir -p "$backup/failed-desktop"
  for name in "${moved[@]}" "${had_missing[@]}"; do
    if [[ -e "$HOME/.config/$name" || -L "$HOME/.config/$name" ]]; then
      mv "$HOME/.config/$name" "$backup/failed-desktop/$name"
    fi
    if [[ -e "$backup/previous-desktop/$name" || -L "$backup/previous-desktop/$name" ]]; then
      mv "$backup/previous-desktop/$name" "$HOME/.config/$name"
    fi
  done
  echo "Previous desktop folders restored. Packages already installed remain installed."
  echo "Backup: $backup"
  exit "${rc:-1}"
}
if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
  hyprctl eval 'hl.config({misc={disable_autoreload=true}})' >/dev/null 2>&1 ||
    hyprctl keyword misc:disable_autoreload 1 -q >/dev/null 2>&1 || true
fi
mkdir -p "$HOME/.config"
trap rollback_desktop ERR
trap 'rollback_desktop 130' INT
trap 'rollback_desktop 143' TERM
for name in "${desktop[@]}"; do
  if [[ -e "$HOME/.config/$name" || -L "$HOME/.config/$name" ]]; then
    mv "$HOME/.config/$name" "$backup/previous-desktop/$name"
    moved+=("$name")
  else
    had_missing+=("$name")
  fi
done
echo "Installing official HyDE configurations and themes. Select all recommended extras."
bash install.sh --restore --no-nvidia
[[ -s "$HOME/.config/hypr/hyprland.lua" && -s "$HOME/.local/share/hypr/hyde.lua" ]]
trap 'echo "Setup stopped at line $LINENO. Backup: $backup" >&2' ERR
trap - INT TERM
# Use the first official theme from HyDE's own theme list.
if [[ -f "$HOME/.config/hyde/themes/Catppuccin Mocha/hypr.theme" ]]; then
  if ! (export PATH="$HOME/.local/bin:$HOME/.local/lib/hyde:$PATH"
        "$HOME/.local/lib/hyde/theme.switch.sh" -q -s "Catppuccin Mocha"); then
    echo "Theme selection could not finish now. Select Catppuccin Mocha after login."
  fi
else
  echo "Catppuccin Mocha was not found. Check the theme import messages."
fi
# Preserve a working display manager. Install HyDE's Candy theme only with SDDM.
manager_path="$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || true)"
manager="$(basename "$manager_path")"
if [[ ! -L /etc/systemd/system/display-manager.service && ! -f /etc/systemd/system/display-manager.service ]]; then
  manager=""
  for candidate in gdm.service lightdm.service greetd.service lxdm.service ly.service sddm.service; do
    if systemctl is-active --quiet "$candidate" || systemctl is-enabled --quiet "$candidate" 2>/dev/null; then manager="$candidate"; break; fi
  done
fi
if [[ -z "$manager" || "$manager" == sddm.service ]]; then
  if [[ -f "$repo/Source/arcs/Sddm_Candy.tar.gz" ]]; then
    sudo install -d /usr/share/sddm/themes /etc/sddm.conf.d
    sudo tar -xzf "$repo/Source/arcs/Sddm_Candy.tar.gz" -C /usr/share/sddm/themes/
    if [[ -f /usr/share/sddm/themes/Candy/the_hyde_project.conf ]]; then
      sudo install -m644 /usr/share/sddm/themes/Candy/the_hyde_project.conf /etc/sddm.conf.d/the_hyde_project.conf
    fi
  fi
  if [[ -z "$manager" ]]; then
    sudo systemctl enable sddm.service
    sudo systemctl set-default graphical.target
  fi
else
  echo "Preserving existing login manager: $manager"
fi
# Fish and the same terminal conveniences used on the PC.
bash restore_shl.sh
echo
echo "HyDE laptop setup completed."
echo "Official theme import finished. This wrapper skipped upstream bootloader changes."
echo "Backup: $backup"
echo "Save your work, reboot, and select Hyprland (UWSM if offered) on the login screen."
