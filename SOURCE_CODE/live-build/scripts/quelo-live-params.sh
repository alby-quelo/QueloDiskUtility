#!/bin/bash
# Unica fonte: cmdline live, volume ISO, nome file. Sourcata da auto/config e auto/build.
# Non editare bootappend in config/binary a mano: lb config + align lo riscrivono.

quelo_load_params() {
	local lb="${1:-}"
	local src v
	if [[ -z "${lb}" ]]; then
		echo "quelo_load_params: manca path live-build" >&2
		return 1
	fi
	src="$(cd "${lb}/.." && pwd)"
	v="$(tr -d '\n\r' < "${src}/VERSION")"
	[[ -n "${v}" ]] || {
		echo "quelo_load_params: VERSION vuoto" >&2
		return 1
	}
	QUELO_VERSION="${v}"
	# console=tty2: boot kernel su tty2. systemd.show_status=0: niente [ OK ] a schermo.
	# quiet: obbligatorio per spegnere le righe «EFI stub: Loaded initrd from
	# LINUX_EFI_INITRD_MEDIA_GUID device path» (e la gemella) che compaiono fra il
	# countdown di GRUB e lo splash. Lo stub EFI ha un SUO livello (efi_loglevel) e
	# lo abbassa solo con `quiet`: `loglevel=` non lo tocca (kernel 6.12,
	# libstub/printk.c + efi-stub-helper.c). Deve stare PRIMA di loglevel=3, che
	# riporta la console del kernel a 3 (solo errori, panic compreso).
	# nottyautologin: live-config non riattiva getty su tty1 (TUI su tty1, shell su tty2).
	# uas acceso nella live (dischi USB/SATA). In initramfs e' spento
	# (hook quelo-no-uas) cosi' qualsiasi chiavetta avvia l'ISO; dopo il
	# pivot quelo-uas-after-boot carica uas e mette IGNORE_UAS solo
	# sulla chiavetta di QUESTO avvio (ID letto da /run/live/medium).
	# `quiet` RIMESSO: con la lista di boot
	# stampata da noi, le righe «EFI stub: …» e dell'initramfs sporcavano lo
	# schermo prima della lista. `quiet` le nasconde (lo stub stesso legge
	# `quiet` dalla cmdline). systemd.show_status=1 resta: il suo output va su
	# tty2 (invisibile) e journald registra tutto lo stesso.
	QUELO_BOOTAPPEND_LIVE="boot=live components quiet locales=it_IT.UTF-8 console=tty2 systemd.show_status=1 systemd.log_target=journal loglevel=3 username=root nottyautologin"
	QUELO_BOOTAPPEND_FAILSAFE="boot=live components memtest nofb nomodeset vga=normal username=root nottyautologin"
	QUELO_ISO_VOLUME="QUELO-DU-${QUELO_VERSION}"
	if [[ ${#QUELO_ISO_VOLUME} -gt 32 ]]; then
		QUELO_ISO_VOLUME="${QUELO_ISO_VOLUME:0:32}"
	fi
	QUELO_ISO_FILENAME="quelodiskutility-${QUELO_VERSION}.iso"
	export QUELO_VERSION QUELO_BOOTAPPEND_LIVE QUELO_BOOTAPPEND_FAILSAFE QUELO_ISO_VOLUME QUELO_ISO_FILENAME
}
