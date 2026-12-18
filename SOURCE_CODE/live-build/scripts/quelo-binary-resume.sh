#!/bin/bash
# Riprende fasi binary dopo squashfs se lb binary muore su umount proc/sys.
set -euo pipefail

LB="$(cd "$(dirname "$0")/.." && pwd)"
SQUASHFS="${LB}/binary/live/filesystem.squashfs"
MIN_BYTES=$((200 * 1024 * 1024))

export QUELO_LB_ROOT="${LB}"
export PATH="${LB}/scripts/wrappers:${PATH}"

cd "${LB}"

[[ -s "${SQUASHFS}" ]] || { echo "[quelo] squashfs assente, impossibile riprendere." >&2; exit 1; }
size="$(stat -c%s "${SQUASHFS}")"
if [[ "${size}" -lt "${MIN_BYTES}" ]]; then
	echo "[quelo] squashfs troppo piccolo (${size} byte) — serve rebuild completo." >&2
	exit 1
fi

echo "[quelo] Ripresa binary da squashfs ($(du -h "${SQUASHFS}" | cut -f1))..."
chmod +x "${LB}/scripts/wrappers/umount"
"${LB}/scripts/quelo-release-chroot-mounts.sh" 2>/dev/null || true

stages=(
	binary_dm-verity
	binary_manifest
	binary_package-lists
	binary_linux-image
	binary_memtest
	binary_grub-legacy
	binary_grub-pc
	binary_grub_cfg
	binary_syslinux
	binary_disk
	binary_loadlin
	binary_win32-loader
	binary_includes
	binary_grub-efi
	binary_bootloader_splash
	binary_hooks
	binary_checksums
	binary_iso
)

for stage in "${stages[@]}"; do
	echo "[quelo] lb ${stage} noauto --force"
	lb "${stage}" noauto --force
done

"${LB}/scripts/quelo-release-chroot-mounts.sh" 2>/dev/null || true
echo "[quelo] Ripresa binary completata."
