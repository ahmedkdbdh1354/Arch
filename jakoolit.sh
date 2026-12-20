#!/usr/bin/env bash
# Install KoolDots alongside HyDE without running either project's system installer.
set -Eeuo pipefail
umask 077
trap 'echo "Installation stopped at line $LINENO. HyDE remains selected unless rice was already activated." >&2' ERR
[[ $EUID != 0 ]] || { echo "Run from your normal account, without sudo."; exit 1; }
[[ -f /etc/arch-release ]] || { echo "Arch Linux required."; exit 1; }
[[ -f "$HOME/.config/hypr/hyprland.lua" ]] || { echo "Existing Hyprland Lua config not found."; exit 1; }
[[ "${XDG_CONFIG_HOME:-$HOME/.config}" == "$HOME/.config" ]] || { echo "Nonstandard XDG_CONFIG_HOME; stop."; exit 1; }
command -v start-hyprland >/dev/null || { echo "start-hyprland missing."; exit 1; }
sudo -v
state="$HOME/.local/share/rice"
mkdir -p "$state/profiles" "$state/history"
if [[ -f "$state/active" ]]; then
  echo "Rice already configured. Run rice list."; exit 0
fi
work="$(mktemp -d "$state/install.XXXXXXXX")"
echo "Installation workspace: $work"
dots="$work/Hyprland-Dots"
rev=170b69b846b1cd92ebc6d81c17393e17bed8d416
git init -q "$dots"
git -C "$dots" remote add origin https://github.com/LinuxBeginnings/Hyprland-Dots.git
git -C "$dots" fetch --depth=1 origin "$rev"
git -C "$dots" checkout --detach FETCH_HEAD
[[ "$(git -C "$dots" rev-parse HEAD)" == "$rev" ]]
[[ -f "$dots/config/hypr/hyprland.lua" ]]
# Install only missing desktop dependencies; never remove packages or configure drivers.
core=(bc cliphist curl grim gvfs hyprpolkitagent hyprsunset hyprland-guiutils imagemagick jq kitty kvantum lua
  network-manager-applet pamixer pavucontrol playerctl python-requests python-pyquery qt6ct qt6-5compat qt6-declarative qt6-svg
  quickshell rofi slurp swappy swaync unzip util-linux waybar wget wl-clipboard wlogout xdg-user-dirs xdg-utils yad
  brightnessctl btop cava fastfetch qalculate-gtk thunar hypridle hyprlock rsync dconf gsettings-desktop-schemas
  noto-fonts noto-fonts-emoji otf-font-awesome ttf-jetbrains-mono-nerd ttf-fira-code gtk-engine-murrine)
command -v awww >/dev/null || command -v swww >/dev/null || core+=(awww)
command -v wallust >/dev/null || core+=(wallust)
repo_pkgs=()
aur_pkgs=()
for pkg in "${core[@]}"; do
  if pacman -T "$pkg" >/dev/null 2>&1; then continue; fi
  if pacman -Si "$pkg" >/dev/null 2>&1; then repo_pkgs+=("$pkg"); else aur_pkgs+=("$pkg"); fi
done
if (( ${#repo_pkgs[@]} )); then sudo pacman -S --needed "${repo_pkgs[@]}"; fi
if (( ${#aur_pkgs[@]} )); then
  command -v yay >/dev/null || { echo "Please install yay first."; exit 1; }
  yay -S --needed "${aur_pkgs[@]}"
fi
for pkg in rofi-calc rofi-emoji waybar-weather qt5ct kvantum-qt5 nwg-look nwg-displays nwg-dock-hyprland yazi starship; do
  if pacman -T "$pkg" >/dev/null 2>&1; then continue; fi
  if pacman -Si "$pkg" >/dev/null 2>&1; then
    sudo pacman -S --needed "$pkg" || echo "Optional package skipped: $pkg"
  elif command -v yay >/dev/null; then
    yay -S --needed "$pkg" || echo "Optional package skipped: $pkg"
  fi
done
for bin in waybar rofi kitty wallust qs; do command -v "$bin" >/dev/null || { echo "Missing: $bin"; exit 1; }; done
# Original GTK and icon assets, extracted into an isolated home before merging.
git clone --depth=1 https://github.com/LinuxBeginnings/GTK-themes-icons.git "$work/GTK"
mkdir -p "$work/theme-home" "$HOME/.icons" "$HOME/.themes"
(cd "$work/GTK" && HOME="$work/theme-home" bash auto-extract.sh)
for dir in .icons .themes; do
  if [[ -d "$work/theme-home/$dir" ]]; then
    rsync -a --ignore-existing "$work/theme-home/$dir/" "$HOME/$dir/"
  fi
done
# Use source files directly, with only the upstream installer's standard links.
profile="$work/jakoolit"
mkdir -p "$profile/tree/.config" "$profile/tree/.local/share/rofi/themes"
paths=(hypr waybar rofi wallust swaync quickshell ags Kvantum qt5ct qt6ct gtk-3.0 gtk-4.0 kitty wlogout fastfetch cava btop nwg-dock-hyprland starship swappy dunst ghostty wezterm yazi waybar-weather)
for name in "${paths[@]}"; do
  if [[ -e "$dots/config/$name" ]]; then cp -a "$dots/config/$name" "$profile/tree/.config/$name"; fi
done
h="$profile/tree/.config/hypr"
ln -sfn configs/TOP-Default "$h/waybar/config"
ln -sfn style/Extra-Prismatic-Glow.css "$h/waybar/style.css"
[[ -f "$h/waybar/config" && -f "$h/waybar/style.css" ]]
chmod +x "$h/initial-boot.sh" "$h"/scripts/* "$h"/UserScripts/*
# Rofi reads theme assets via its standard data directory.
for asset in "$h"/rofi/themes/*; do
  [[ -e "$asset" ]] || continue
  ln -s "$HOME/.config/hypr/rofi/themes/$(basename "$asset")" "$profile/tree/.local/share/rofi/themes/$(basename "$asset")"
done
# Repo includes the initial wallpaper and generated palette. Include its wallpaper pack.
mkdir -p "$HOME/Pictures/wallpapers"
rsync -a --ignore-existing "$dots/wallpapers/" "$HOME/Pictures/wallpapers/"
# Upstream fresh-install defaults.
if [[ -f "$profile/tree/.config/quickshell/shell.qml" ]]; then
  mv "$profile/tree/.config/quickshell/shell.qml" "$work/quickshell-default.qml"
fi
# Keep user settings, ALSA mixer and WirePlumber state outside all profiles.
if [[ -f "$h/lua/env.lua" ]]; then
  # Current sources contain NVIDIA environment settings. Do not change the driver.
  true
fi
# Apply fresh-install default symlinks if the included wallpaper link is absent/broken.
if [[ ! -e "$h/wallpaper_effects/.wallpaper_current" ]]; then
  if [[ -L "$h/wallpaper_effects/.wallpaper_current" ]]; then
    mv "$h/wallpaper_effects/.wallpaper_current" "$work/original-wallpaper-link"
  fi
  cp "$dots/wallpapers/Balcony-ja.png" "$h/wallpaper_effects/.wallpaper_current"
fi
if [[ ! -e "$h/rofi/.current_wallpaper" ]]; then
  ln -sfn ../wallpaper_effects/.wallpaper_current "$h/rofi/.current_wallpaper"
fi
# Initial profile snapshot. Keep a permanent recovery copy too.
mkdir -p "$work/hyde/tree"
for name in "${paths[@]}"; do
  if [[ -e "$HOME/.config/$name" || -L "$HOME/.config/$name" ]]; then
    cp -a "$HOME/.config/$name" "$work/hyde/tree/.config-$name"
    mkdir -p "$work/hyde/tree/.config"
    mv "$work/hyde/tree/.config-$name" "$work/hyde/tree/.config/$name"
  fi
done
if [[ -e "$HOME/.local/share/rofi" || -L "$HOME/.local/share/rofi" ]]; then
  mkdir -p "$work/hyde/tree/.local/share"
  cp -a "$HOME/.local/share/rofi" "$work/hyde/tree/.local/share/rofi"
fi
dconf dump /org/gnome/desktop/interface/ > "$work/hyde/interface.dconf" || true
sudo alsactl store || echo "ALSA mixer store failed; existing mixer has not been changed."
for name in hyde jakoolit; do
  if [[ -e "$state/profiles/$name" ]]; then
    mv "$state/profiles/$name" "$work/prior-$name"
  fi
done
mv "$work/hyde" "$state/profiles/hyde"
mv "$profile" "$state/profiles/jakoolit"
cat > "$work/rice" <<'PYTHON'
#!/usr/bin/env python3
"""Select a desktop profile for the next Rice Hyprland login."""
import os, pathlib, sys, shutil, tempfile, time, subprocess, fcntl
home = pathlib.Path.home()
state = home / ".local/share/rice"
profiles = state / "profiles"
names = ("hyde", "jakoolit")
paths = [".config/" + p for p in ("hypr waybar rofi wallust swaync quickshell ags Kvantum qt5ct qt6ct gtk-3.0 gtk-4.0 kitty wlogout fastfetch cava btop nwg-dock-hyprland starship swappy dunst ghostty wezterm yazi waybar-weather").split()] + [".local/share/rofi"]
def exists(p): return p.exists() or p.is_symlink()
def read(name): return (state / name).read_text().strip()
def write(name, value):
    tmp = state / (name + ".tmp")
    tmp.write_text(value + "\n")
    tmp.replace(state / name)
def move(src, dst):
    dst.parent.mkdir(parents=True, exist_ok=True)
    src.rename(dst)
def running():
    return subprocess.run(["pgrep", "-u", str(os.getuid()), "-x", "Hyprland"], stdout=subprocess.DEVNULL).returncode == 0 or subprocess.run(["pgrep", "-u", str(os.getuid()), "-x", "hyprland"], stdout=subprocess.DEVNULL).returncode == 0
def apply(target):
    if target not in names: raise RuntimeError("Invalid profile")
    active = read("active")
    if target == active: return
    if active not in names: raise RuntimeError("Invalid active profile")
    if running(): raise RuntimeError("Log out of all Hyprland sessions first.")
    with (state / "switch.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        active = read("active")
        if target == active: return
        src = profiles / target / "tree"
        if not (src / ".config/hypr/hyprland.lua").is_file():
            raise RuntimeError("Profile missing Hyprland Lua configuration.")
        tx = pathlib.Path(tempfile.mkdtemp(prefix="switch-", dir=state / "history"))
        shutil.copytree(src, tx / "incoming", symlinks=True)
        before = tx / "previous"
        (before / "tree").mkdir(parents=True)
        with (before / "interface.dconf").open("w") as f:
            subprocess.run(["dconf", "dump", "/org/gnome/desktop/interface/"], stdout=f, check=False)
        # Stop only desktop helpers that may have survived logout. Never touch audio services.
        for service in ("waybar.service", "swaync.service", "hypridle.service", "hyprpaper.service"):
            subprocess.run(["systemctl", "--user", "stop", service], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for proc in ("waybar", "swaync", "dunst", "hypridle", "hyprpaper", "swww-daemon", "awww-daemon", "quickshell"):
            subprocess.run(["pkill", "-u", str(os.getuid()), "-x", proc], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        moved, installed = [], []
        archived = tx / "older-snapshot"
        saved = profiles / active
        try:
            for rel in paths:
                live = home / rel
                if exists(live):
                    move(live, before / "tree" / rel)
                    moved.append(rel)
                incoming = tx / "incoming" / rel
                if exists(incoming):
                    move(incoming, live)
                    installed.append(rel)
            if exists(saved): move(saved, archived)
            move(before, saved)
            write("active", target)
        except BaseException:
            # Preserve and roll back any newly installed files rather than deleting them.
            if not exists(before) and exists(saved): move(saved, before)
            if exists(archived) and not exists(saved): move(archived, saved)
            for rel in reversed(installed):
                if exists(home / rel): move(home / rel, tx / "failed" / rel)
            for rel in reversed(moved):
                if exists(before / "tree" / rel): move(before / "tree" / rel, home / rel)
            write("active", active)
            raise
        appearance = profiles / target / "interface.dconf"
        if appearance.exists():
            subprocess.run(["dconf", "reset", "-f", "/org/gnome/desktop/interface/"], check=False)
            with appearance.open() as f:
                subprocess.run(["dconf", "load", "/org/gnome/desktop/interface/"], stdin=f, check=False)
        if target == "jakoolit":
            # Reapply native KooLDots appearance, also after a later switch back.
            for key, val in (("color-scheme","prefer-dark"),("gtk-theme","Flat-Remix-GTK-Blue-Dark"),("icon-theme","Flat-Remix-Blue-Dark"),("cursor-theme","Bibata-Modern-Ice")):
                if not appearance.exists():
                    subprocess.run(["gsettings","set","org.gnome.desktop.interface",key,val], check=False)
        print("Active:", target, flush=True)
if len(sys.argv) != 2 or sys.argv[1] in ("list", "status"):
    print("Active:", read("active"), "| Next login:", read("requested"))
    print("Available: hyde, jakoolit")
    sys.exit(0)
arg = sys.argv[1]
if arg == "--session":
    try: apply(read("requested"))
    except Exception as e:
        print("Rice switch failed:", e, file=sys.stderr, flush=True)
        write("requested", read("active"))
    os.execvp("start-hyprland", ["start-hyprland"])
elif arg == "--apply":
    apply(read("requested"))
elif arg in names:
    write("requested", arg)
    if not running():
        apply(arg)
        print("Log in with Rice Hyprland.")
    else:
        print("Next login:", arg)
        print("Save your work, log out, and select 'Rice Hyprland' in SDDM. No reboot needed.")
        if sys.stdin.isatty() and input("Log out now? [y/N] ").lower() == "y":
            if shutil.which("hyprshutdown"):
                subprocess.run(["hyprshutdown"], check=False)
            else:
                subprocess.run(["hyprctl", "eval", "hl.dispatch(hl.dsp.exit())"], check=False)
else:
    sys.exit("Usage: rice {hyde|jakoolit|list|--apply}")
PYTHON
python3 -m py_compile "$work/rice"
cat > "$work/rice-hyprland.desktop" <<'DESKTOP'
[Desktop Entry]
Name=Rice Hyprland
Comment=HyDE and KooLDots profiles
Exec=/usr/local/bin/rice --session
Type=Application
DesktopNames=Hyprland
DESKTOP
sudo install -Dm755 "$work/rice" /usr/local/bin/rice
sudo install -Dm644 "$work/rice-hyprland.desktop" /usr/share/wayland-sessions/rice-hyprland.desktop
printf 'hyde\n' > "$state/active"
printf 'jakoolit\n' > "$state/requested"
echo "KooLDots prepared. HyDE is still running."
echo "Save work, log out and select Rice Hyprland in SDDM."
echo "Next login: jakoolit. Run rice hyde or rice jakoolit to choose the next login."
echo "No bootloader or audio service changes were made."
