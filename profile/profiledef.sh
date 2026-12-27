#!/usr/bin/env bash
# shellcheck disable=SC2034
# NØRD DECK OS — archiso profile definition

iso_name="nord-deck-os"
iso_label="NORD_DECK_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"
iso_publisher="NØRD DECK OS"
iso_application="NØRD DECK OS — Omarchy Gaming Linux for Steam Deck"
iso_version="${NORD_ISO_VERSION:-$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)}"
install_dir="arch"
bootmodes=('uefi.systemd-boot')
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '19' '-b' '1M')
bootstrap_tarball_compression=('zstd' '-c' '-T0' '--auto-threads=logical' '--long' '-19')
kernel_params_aarch64="clk_ignore_unused pd_ignore_unused arm64.nopauth"
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  ["/etc/sudoers.d/nord-session"]="0:0:440"
  ["/root"]="0:0:750"
  ["/root/.automated_script.sh"]="0:0:755"
  ["/root/.gnupg"]="0:0:700"
  ["/usr/local/bin/nord-gaming-session"]="0:0:755"
  ["/usr/local/bin/nord-desktop-session"]="0:0:755"
  ["/usr/local/bin/nord-session-select"]="0:0:755"
  ["/usr/local/bin/nord-session-launcher"]="0:0:755"
  ["/usr/local/bin/steamos-session-select"]="0:0:755"
  ["/usr/local/bin/nord-firstboot"]="0:0:755"
  ["/usr/local/bin/nord-install"]="0:0:755"
  ["/usr/local/bin/nord-recovery"]="0:0:755"
)
