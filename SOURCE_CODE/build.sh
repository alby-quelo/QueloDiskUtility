#!/bin/bash
# Pipeline di build: build throwaway in /var/tmp, cache bootstrap tenuta.
# Distribuzione: trixie.
# Sorgenti restano in live-build/config (includes/hooks/package-lists); non si builda in-tree.
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true

SORGENTI="$(cd "$(dirname "$0")" && pwd)"
LB_SRC="${SORGENTI}/live-build"
PROJECT="$(cd "${SORGENTI}/.." && pwd)"
LB_DIR="/var/tmp/quelodiskutility-live-build"
LB_CACHE="/var/tmp/quelodiskutility-lb-cache"
VERSION_FILE="${SORGENTI}/VERSION"
LOG="${PROJECT}/.build/build.log"
BUILD_USER="${SUDO_USER:-${USER:-root}}"
# Cartella di uscita ISO. Override senza modificare lo script:
#   sudo QUELO_ISO_DIR=/percorso/ISO2 ./build.sh
ISO_DIR="${QUELO_ISO_DIR:-${SORGENTI}/ISO}"

if [[ "${EUID}" -ne 0 ]]; then
	echo "Esegui come root: sudo $0"
	exit 1
fi

if [[ ! -f "${VERSION_FILE}" ]]; then
	echo "1.0-rc1" >"${VERSION_FILE}"
fi

VERSION="$(tr -d '[:space:]' <"${VERSION_FILE}")"
OUTPUT_ISO="${ISO_DIR}/quelodiskutility-${VERSION}.iso"

# shellcheck source=live-build/scripts/quelo-live-params.sh
. "${LB_SRC}/scripts/quelo-live-params.sh"
quelo_load_params "${LB_SRC}"

quelo_safe_umount() {
	local mp="$1"
	local lb_real mp_real
	lb_real="$(realpath "${LB_DIR}" 2>/dev/null)" || return 0
	mp_real="$(realpath "${mp}" 2>/dev/null)" || return 0
	[[ "${mp_real}" == "${lb_real}/"* ]] || return 0
	mountpoint -q "${mp}" 2>/dev/null || return 0
	umount -l "${mp}" 2>/dev/null || true
}

quelo_cleanup_build() {
	local chroot="${LB_DIR}/chroot"
	[[ -d "${chroot}" ]] || return 0
	echo "Smonto mount live-build (solo lazy umount, sicuro)..."
	for _ in 1 2 3; do
		for mp in \
			"${chroot}/proc/sys/fs/binfmt_misc" \
			"${chroot}/proc" \
			"${chroot}/sys" \
			"${chroot}/dev/pts" \
			"${chroot}/dev/shm" \
			"${chroot}/dev" \
			"${chroot}/run"
		do
			quelo_safe_umount "${mp}"
		done
		sleep 1
	done
}

quelo_build_still_mounted() {
	mount | grep -qF "${LB_DIR}/"
}

quelo_preserve_lb_cache() {
	local saved=""
	if [[ -d "${LB_DIR}/cache" ]]; then
		saved="$(mktemp -d "${LB_CACHE}/saved.XXXXXX")"
		mv "${LB_DIR}/cache" "${saved}/cache"
		echo "${saved}"
	fi
}

quelo_restore_lb_cache() {
	local saved="$1"
	if [[ -n "${saved}" && -d "${saved}/cache" ]]; then
		rm -rf "${LB_DIR}/cache"
		mv "${saved}/cache" "${LB_DIR}/cache"
		rm -rf "${saved}"
		return
	fi
	if [[ -d "${LB_CACHE}/cache" ]]; then
		mkdir -p "${LB_DIR}"
		rm -rf "${LB_DIR}/cache"
		cp -a "${LB_CACHE}/cache" "${LB_DIR}/cache"
	fi
}

quelo_save_lb_cache() {
	[[ -d "${LB_DIR}/cache" ]] || return 0
	rm -rf "${LB_CACHE}/cache"
	mkdir -p "${LB_CACHE}"
	cp -a "${LB_DIR}/cache" "${LB_CACHE}/cache"
}

quelo_prepare_sources() {
	chmod +x "${LB_SRC}/scripts/quelo-align-source.sh" \
		"${LB_SRC}/scripts/quelo-live-params.sh" \
		"${LB_SRC}/scripts/apply-ui-layout-grub.sh" 2>/dev/null || true
	echo "[quelo] Allineo overlay/wants/assert sui sorgenti (non sull'albero di build)..."
	"${LB_SRC}/scripts/quelo-align-source.sh" overlay-only
	"${LB_SRC}/scripts/apply-ui-layout-grub.sh"
}

quelo_copy_into_lb() {
	local src="${LB_SRC}/config"
	local dst="${LB_DIR}/config"
	mkdir -p "${dst}/includes.chroot" \
		"${dst}/hooks/normal" \
		"${dst}/hooks/live" \
		"${dst}/package-lists" \
		"${dst}/bootloaders" \
		"${dst}/preseed" \
		"${dst}/includes.binary"

	cp -a "${src}/includes.chroot/." "${dst}/includes.chroot/"

	if [[ -d "${src}/hooks/normal" ]]; then
		cp -a "${src}/hooks/normal/." "${dst}/hooks/normal/"
	fi
	# Hook live/ (es. disable-kexec) — prima non venivano copiati: buco.
	if [[ -d "${src}/hooks/live" ]]; then
		cp -a "${src}/hooks/live/." "${dst}/hooks/live/"
	fi
	chmod +x "${dst}/hooks/normal/"* "${dst}/hooks/live/"* 2>/dev/null || true

	if [[ -d "${src}/package-lists" ]]; then
		cp -a "${src}/package-lists/." "${dst}/package-lists/"
	fi
	if [[ -d "${src}/bootloaders" ]]; then
		cp -a "${src}/bootloaders/." "${dst}/bootloaders/"
	fi
	if [[ -d "${src}/preseed" ]]; then
		cp -a "${src}/preseed/." "${dst}/preseed/"
	fi
	if [[ -d "${src}/includes.binary" ]] && [[ -n "$(find "${src}/includes.binary" -type f -print -quit 2>/dev/null)" ]]; then
		cp -a "${src}/includes.binary/." "${dst}/includes.binary/"
	fi
	# Eventuali includes staged (se un giorno non sono vuoti)
	for staged in includes.chroot_before_packages includes.chroot_after_packages includes-bootloader; do
		if [[ -d "${src}/${staged}" ]] && [[ -n "$(find "${src}/${staged}" -type f -print -quit 2>/dev/null)" ]]; then
			mkdir -p "${dst}/${staged}"
			cp -a "${src}/${staged}/." "${dst}/${staged}/"
		fi
	done

	mkdir -p "${dst}/includes.chroot/etc/quelo-du"
	echo "${VERSION}" >"${dst}/includes.chroot/etc/quelo-du/version"
}

mkdir -p "${PROJECT}/.build" "${ISO_DIR}" "${LB_CACHE}"
exec > >(tee -a "${LOG}") 2>&1

echo "=== BUILD $(date -Iseconds) versione ${VERSION} ==="
echo "ISO di uscita: ${OUTPUT_ISO}"
echo "Build dir: ${LB_DIR}"
echo "Cache live-build: ${LB_CACHE}"
echo "Sorgenti: ${LB_SRC}"

quelo_prepare_sources

missing=()
for cmd in lb debootstrap mksquashfs xorriso; do
	command -v "$cmd" >/dev/null || missing+=("$cmd")
done
if ((${#missing[@]})); then
	apt-get update
	apt-get install -y live-build debootstrap squashfs-tools xorriso rsync
fi

quelo_cleanup_build
if quelo_build_still_mounted; then
	echo ""
	echo "ERRORE: mount live-build ancora attivi sotto ${LB_DIR}"
	echo "Esegui: sudo umount -l \$(mount | awk -v p=\"${LB_DIR}/\" '\$3 ~ \"^\"p {print \$3}')"
	exit 1
fi

CACHE_SAVED=""
if [[ "${QUELO_FULL_REBUILD:-0}" != "1" ]]; then
	CACHE_SAVED="$(quelo_preserve_lb_cache || true)"
fi

rm -rf "${LB_DIR}"
mkdir -p "${LB_DIR}/config/includes.chroot" \
	"${LB_DIR}/config/includes.binary" \
	"${LB_DIR}/config/hooks/normal"

# VERSION leggibile dal hook binary anche in /var/tmp (niente ../VERSION).
printf '%s\n' "${VERSION}" >"${LB_DIR}/VERSION"

if [[ "${QUELO_FULL_REBUILD:-0}" != "1" ]]; then
	quelo_restore_lb_cache "${CACHE_SAVED}"
fi

# Teniamo bootstrap/chroot; MAI rootfs (squashfs congelata).
rm -rf "${LB_DIR}/cache/binary_rootfs"
rm -rf "${LB_CACHE}/cache/binary_rootfs"

cd "${LB_DIR}"

# ATTENZIONE: NON aggiungere "rootfs" a --cache-stages.
# bootstrap+chroot: richiesti da live-build (binary_chroot/installer_chroot).
lb config \
	--distribution trixie \
	--archive-areas "main contrib non-free non-free-firmware" \
	--architectures amd64 \
	--linux-flavours amd64 \
	--linux-packages "linux-image" \
	--bootloaders "grub-pc grub-efi" \
	--image iso-hybrid \
	--cache true \
	--cache-indices false \
	--cache-packages true \
	--cache-stages bootstrap,chroot \
	--debconf-frontend noninteractive \
	--apt-options "-y" \
	--bootappend-live "${QUELO_BOOTAPPEND_LIVE}" \
	--bootappend-live-failsafe "${QUELO_BOOTAPPEND_FAILSAFE}" \
	--debian-installer none \
	--iso-application "Quelo Disk Utility ${VERSION}" \
	--iso-volume "${QUELO_ISO_VOLUME}" \
	--memtest none \
	--win32-loader false \
	--apt-recommends false \
	--firmware-binary false \
	--firmware-chroot false \
	--debootstrap-options "--variant=minbase" \
	--initramfs "live-boot" \
	--initramfs-compression gzip \
	--initsystem systemd

quelo_copy_into_lb

echo "Output: ${OUTPUT_ISO}"
if ! lb build; then
	echo ""
	echo "ERRORE: lb build fallita."
	echo "Log: ${LOG}"
	exit 1
fi

ISO="$(find "${LB_DIR}" -maxdepth 1 -type f \( -name '*.hybrid.iso' -o -name '*.iso' \) -print | head -1 || true)"
if [[ -z "${ISO}" || ! -f "${ISO}" ]]; then
	echo "ERRORE: ISO non generata. Log: ${LOG}"
	ls -la "${LB_DIR}"/*.iso 2>/dev/null || true
	exit 1
fi
echo "ISO trovata: ${ISO}"

mkdir -p "${ISO_DIR}"
cp -f "${ISO}" "${OUTPUT_ISO}"
chown "${BUILD_USER}:${BUILD_USER}" "${OUTPUT_ISO}" 2>/dev/null || true

quelo_save_lb_cache

# Bump VERSION
NEXT=""
if [[ "${VERSION}" =~ ^([0-9]+)\.([0-9]+)-alpha$ ]]; then
	NEXT="$(printf '%s.%02d-alpha' "${BASH_REMATCH[1]}" "$((10#${BASH_REMATCH[2]} + 1))")"
elif [[ "${VERSION}" =~ ^beta-([0-9]+)\.([0-9]+)$ ]]; then
	# Serie beta: incrementa il numero dopo il punto.
	NEXT="$(printf 'beta-%d.%02d' "$((10#${BASH_REMATCH[1]}))" "$((10#${BASH_REMATCH[2]} + 1))")"
fi
if [[ -n "${NEXT}" ]]; then
	echo "${NEXT}" >"${VERSION_FILE}"
	chown "${BUILD_USER}:${BUILD_USER}" "${VERSION_FILE}" 2>/dev/null || true
	echo "Prossima versione: ${NEXT}"
fi

echo ""
echo "ISO PRONTA: ${OUTPUT_ISO}"
echo "Cache live-build: ${LB_CACHE}/cache"
