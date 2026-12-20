#!/usr/bin/env bash
set -Eeuo pipefail
trap 'echo "Setup stopped at line $LINENO; do not reboot until checked." >&2' ERR
[[ $EUID == 0 ]] || exit 1
[[ -f /etc/arch-release && -d /sys/firmware/efi ]] || exit 1
[[ "$(findmnt -n -o SOURCE /)" == /dev/nvme0n1p8 ]] || { echo "Wrong root; run inside arch-chroot /mnt"; exit 1; }
[[ "$(findmnt -n -o SOURCE /boot)" == /dev/nvme0n1p7 ]] || exit 1
[[ -s /etc/fstab ]] || { echo "Missing fstab"; exit 1; }
ln -sf /usr/share/zoneinfo/Asia/Baghdad /etc/localtime
hwclock --systohc
printf 'en_US.UTF-8 UTF-8\nar_IQ.UTF-8 UTF-8\n' > /etc/locale.gen
locale-gen
echo LANG=en_US.UTF-8 > /etc/locale.conf
echo arch > /etc/hostname
id p9he >/dev/null 2>&1 || useradd -m -G wheel -s /usr/bin/fish p9he
passwd p9he </dev/tty
install -d /etc/sudoers.d
echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/10-wheel
chmod 440 /etc/sudoers.d/10-wheel
visudo -cf /etc/sudoers
systemctl enable NetworkManager
pacman -Syu --needed --noconfirm grub efibootmgr linux-headers nvidia-open-dkms nvidia-utils hyprland kitty waybar rofi sddm pipewire pipewire-pulse wireplumber xdg-desktop-portal-hyprland noto-fonts noto-fonts-emoji ttf-dejavu base-devel git
uuid=$(blkid -s UUID -o value /dev/nvme0n1p1)
[[ -n "$uuid" ]] || exit 1
mkdir -p /run/windows-esp-check
mount -o ro /dev/nvme0n1p1 /run/windows-esp-check
if [[ ! -f /run/windows-esp-check/EFI/Microsoft/Boot/bootmgfw.efi ]]; then
  umount /run/windows-esp-check
  echo "Windows EFI loader not found"; exit 1
fi
umount /run/windows-esp-check
cat > /etc/grub.d/41_windows <<EOF
#!/bin/sh
exec tail -n +3 \$0
menuentry 'Windows Boot Manager' {
  insmod part_gpt
  insmod fat
  search --no-floppy --fs-uuid --set=root $uuid
  chainloader /EFI/Microsoft/Boot/bootmgfw.efi
}
EOF
chmod 755 /etc/grub.d/41_windows
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=Arch
grub-mkconfig -o /boot/grub/grub.cfg
systemctl enable sddm
echo "Base desktop and dual boot configured. Theme installers are a separate stage."
echo "Do not run both upstream installers in the same home directory."
