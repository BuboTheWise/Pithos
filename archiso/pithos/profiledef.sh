#!/usr/bin/env bash
# archiso profile for the Pithos offline live image.
# shellcheck disable=SC2034
# mkarchiso sources this file and reads these variables.

iso_name="pithos-offline"
iso_label="PITHOS_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"
iso_publisher="Pithos"
iso_application="Pithos offline installer"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="arch"
bootmodes=('bios.syslinux' 'uefi.systemd-boot')
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'xz' '-Xbcj' 'x86' '-b' '1M' '-Xdict-size' '1M')
file_permissions=(
  ["/usr/local/bin/pithos-usb-install"]="0:0:755"
  ["/usr/local/bin/pithos-usb-install-smoke"]="0:0:755"
)
