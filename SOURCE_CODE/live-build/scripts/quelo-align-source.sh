#!/bin/bash
# Allinea overlay, systemd wants, permessi, config/binary a quelo-live-params.
# Chiamato da auto/config e auto/build a ogni ISO — niente allineamento a mano.
set -euo pipefail

LB="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE_ROOT="$(cd "${LB}/.." && pwd)"
SYSD="${LB}/config/includes.chroot/etc/systemd/system"
# shellcheck source=quelo-live-params.sh
. "${LB}/scripts/quelo-live-params.sh"
quelo_load_params "${LB}"

MODE="${1:-all}"

quelo_hash_paths() {
	find "$@" -type f -print 2>/dev/null | LC_ALL=C sort | while IFS= read -r f; do
		sha256sum "${f}"
	done | sha256sum | awk '{print $1}'
}

quelo_chroot_hash() {
	(
		cd "${LB}"
		quelo_hash_paths \
			config/package-lists \
			config/hooks \
			config/preseed \
			auto/config
	)
}

quelo_binary_hash() {
	(
		cd "${LB}"
		quelo_hash_paths \
			config/includes.chroot \
			config/bootloaders \
			scripts/quelo-live-params.sh \
			scripts/apply-ui-layout-grub.sh \
			"${SOURCE_ROOT}/VERSION" \
			"${SOURCE_ROOT}/assets/branding"
	)
}

quelo_enable_overlay() {
	local unit="$1" target="$2"
	mkdir -p "${SYSD}/${target}.wants"
	ln -sfn "../${unit}" "${SYSD}/${target}.wants/${unit}"
}

quelo_enable_pkg_unit() {
	local unit="$1" target="$2" src="$3"
	mkdir -p "${SYSD}/${target}.wants"
	ln -sfn "${src}" "${SYSD}/${target}.wants/${unit}"
}

quelo_disable_overlay() {
	local unit="$1" target="$2"
	rm -f "${SYSD}/${target}.wants/${unit}"
}

quelo_chmod_scripts() {
	local root="${1}"
	[[ -d "${root}/usr/local" ]] || return 0
	find "${root}/usr/local/bin" "${root}/usr/local/sbin" -type f 2>/dev/null | while IFS= read -r f; do
		head -1 "${f}" 2>/dev/null | grep -q '^#!' || continue
		chmod 755 "${f}"
	done
	if [[ -f "${root}/etc/NetworkManager/dispatcher.d/10-quelo-eth-dhcp" ]]; then
		chmod 755 "${root}/etc/NetworkManager/dispatcher.d/10-quelo-eth-dhcp"
	fi
	if [[ -f "${root}/etc/NetworkManager/dispatcher.d/99-quelo-ntp" ]]; then
		chmod 755 "${root}/etc/NetworkManager/dispatcher.d/99-quelo-ntp"
	fi
	if [[ -f "${root}/etc/initramfs-tools/hooks/quelo-no-uas" ]]; then
		chmod 755 "${root}/etc/initramfs-tools/hooks/quelo-no-uas"
	fi
	# Binario ELF vendored (exfat-resize): non ha shebang, quindi il find sopra
	# non lo tocca; il bit eseguibile va garantito a parte.
	if [[ -f "${root}/usr/local/sbin/exfat-resize" ]]; then
		chmod 755 "${root}/usr/local/sbin/exfat-resize"
	fi
	if [[ -f "${root}/usr/local/sbin/fatresize-quelo" ]]; then
		chmod 755 "${root}/usr/local/sbin/fatresize-quelo"
	fi
}

quelo_scrub_python() {
	local root="${1}"
	[[ -d "${root}/usr/local" ]] || return 0
	rm -f "${root}/usr/local/lib/quelo-du/ansi_tty.py" \
		"${root}/usr/local/lib/quelo-du/ansi_tty.pyo" \
		"${root}/usr/local/lib/quelo-du/ansi_tty.pyc"
	rm -rf "${root}/usr/local/lib/quelo-du/__pycache__" \
		"${root}/usr/local/bin/__pycache__" \
		"${root}/usr/local/sbin/__pycache__"
}

quelo_sync_branding() {
	local src="${SOURCE_ROOT}/assets/branding"
	local dst="${LB}/config/includes.chroot/usr/share/quelo-du/branding"
	mkdir -p "${dst}"
	if [[ -f "${src}/logo-menu.png" ]]; then
		cp -f "${src}/logo-menu.png" "${dst}/logo-menu.png"
	fi
}

quelo_write_version_file() {
	local dst="${LB}/config/includes.chroot/etc/quelo-du/version"
	mkdir -p "$(dirname "${dst}")"
	printf '%s\n' "${QUELO_VERSION}" >"${dst}"
}

quelo_align_wants() {
	[[ -d "${SYSD}" ]] || return 0
	# Overlay Quelo — symlink relativi (leggibili anche sull'host)
	quelo_enable_overlay quelo-ssh-root.service basic.target
	quelo_enable_overlay quelo-ssh-root.service multi-user.target
	quelo_disable_overlay quelo-du-tui.service multi-user.target
	quelo_enable_overlay quelo-du-start-tui.service multi-user.target
	quelo_enable_overlay quelo-du-fb-setup.service multi-user.target
	quelo_enable_overlay quelo-du-boot-splash.service sysinit.target
	quelo_disable_overlay quelo-du-fb-bg.service multi-user.target
	quelo_disable_overlay quelo-du-fb-boot-redraw.service multi-user.target
	quelo_disable_overlay quelo-du-logo-boot-early.service sysinit.target
	quelo_enable_pkg_unit getty@tty2.service multi-user.target /lib/systemd/system/getty@.service
	quelo_enable_overlay quelo-nm-eth-autoconnect.service multi-user.target
	quelo_enable_overlay quelo-du-ensure-data.service multi-user.target
	quelo_enable_overlay quelo-du-mount-data.service multi-user.target
	# Profilo di rete al boot (scelto in SETTING): parte dopo il mount della QUELO-DATA.
	quelo_enable_overlay quelo-net-boot-profile.service multi-user.target
	quelo_enable_overlay quelo-du-logging.service multi-user.target
	quelo_enable_overlay quelo-du-flush-logs.service multi-user.target
	# rete.log (TEMPORANEO, test assistenza) — parte presto, si ferma prima del flush
	quelo_enable_overlay quelo-netlog.service sysinit.target
	# rete.log per IP: regola nft di solo conteggio, fissa nell'ISO
	quelo_enable_overlay quelo-conntrack.service multi-user.target
	# Swap solo in zram (35% RAM, max 2 GiB, lzo-rle) — niente swap su disco/USB
	quelo_enable_overlay quelo-zram.service multi-user.target
	quelo_enable_overlay quelo-zram.service swap.target
	quelo_enable_overlay quelo-uas-after-boot.service multi-user.target
	# Pacchetti (risolvono solo in chroot/live)
	quelo_enable_pkg_unit ssh.service basic.target /lib/systemd/system/ssh.service
	quelo_enable_pkg_unit ssh.service multi-user.target /lib/systemd/system/ssh.service
	# TUI è l'unica UI su tty1 — questi NON devono partire
	quelo_disable_overlay quelo-du-reboot-prompt.service multi-user.target
	quelo_disable_overlay quelo-du-logging-attach.timer timers.target
}

quelo_patch_common_config() {
	# Policy: bootstrap,chroot (richiesti da live-build). MAI rootfs. MAI none.
	local f="${LB}/config/common"
	[[ -f "${f}" ]] || return 0
	grep -q '^LB_CACHE_STAGES="bootstrap,chroot"$' "${f}" && return 0
	command -v python3 >/dev/null 2>&1 || {
		echo "[quelo-align] ERRORE: python3 assente, impossibile patch LB_CACHE_STAGES" >&2
		return 1
	}
	python3 - "${f}" <<'PY'
import re
from pathlib import Path
path = Path(__import__("sys").argv[1])
text = path.read_text()
replacement = (
    "# Control if completed stages should be cached\n"
    "# Policy: bootstrap+chroot required; never rootfs; never none.\n"
    'LB_CACHE_STAGES="bootstrap,chroot"\n'
)
text, n = re.subn(
    r"# Control if completed stages should be cached\n(?:#.*\n)*LB_CACHE_STAGES=\"[^\"]*\"\n",
    replacement,
    text,
    count=1,
)
if n == 0:
    text = text.replace('LB_CACHE_STAGES="none"', 'LB_CACHE_STAGES="bootstrap,chroot"')
    text = text.replace('LB_CACHE_STAGES="bootstrap"', 'LB_CACHE_STAGES="bootstrap,chroot"')
    text = text.replace('LB_CACHE_STAGES=""', 'LB_CACHE_STAGES="bootstrap,chroot"')
path.write_text(text)
if 'LB_CACHE_STAGES="bootstrap,chroot"' not in path.read_text():
    raise SystemExit("patch LB_CACHE_STAGES=bootstrap,chroot fallito")
PY
}

quelo_patch_binary_config() {
	local required="${1:-0}"
	local f="${LB}/config/binary"
	if [[ ! -f "${f}" ]]; then
		if [[ "${required}" == "1" ]]; then
			echo "[quelo-align] ERRORE: manca config/binary dopo lb config" >&2
			return 1
		fi
		return 0
	fi
	command -v python3 >/dev/null 2>&1 || {
		echo "[quelo-align] ERRORE: python3 assente, impossibile allineare config/binary" >&2
		return 1
	}
	python3 - "${f}" "${QUELO_BOOTAPPEND_LIVE}" "${QUELO_BOOTAPPEND_FAILSAFE}" "${QUELO_ISO_VOLUME}" <<'PY'
import sys
from pathlib import Path
path, live, failsafe, volume = sys.argv[1:5]
text = Path(path).read_text()
repl = {
    "LB_BOOTAPPEND_LIVE": live,
    "LB_BOOTAPPEND_LIVE_FAILSAFE": failsafe,
    "LB_ISO_VOLUME": volume,
}
out = []
for line in text.splitlines(True):
    stripped = line.lstrip()
    key = None
    for k in repl:
        if stripped.startswith(k + "="):
            key = k
            break
    if key:
        pad = line[: len(line) - len(stripped)]
        out.append(f'{pad}{key}="{repl[key]}"\n')
    else:
        out.append(line)
Path(path).write_text("".join(out))
PY
}

# Sintassi obbligatoria su TUTTI gli script dell'overlay e degli hook.
# Motivo (regressione): in quelo-tui-common.sh un apostrofo non chiuso
# faceva fallire il source dell'intera libreria a runtime, quindi ogni funzione
# TUI diventava «comando non trovato» sul tty1. Nessun grep poteva vederlo:
# serve bash -n, e deve bloccare la build PRIMA di generare l'ISO.
quelo_assert_syntax() {
	local err=0 f out first
	while IFS= read -r f; do
		# tr -d '\000': i binari vendored (es. exfat-resize, ELF) hanno null
		# byte nella prima riga; senza il filtro bash avvisa "ignored null byte".
		first="$(head -1 "${f}" 2>/dev/null | tr -d '\000' || true)"
		case "${first}" in
		'#!'*sh*) ;;
		*)
			# Librerie sourcate da quelo-tui: nessuno shebang, ma sono bash.
			case "${f}" in
			*/usr/local/lib/quelo-du/*.sh) ;;
			*) continue ;;
			esac
			;;
		esac
		out="$(bash -n "${f}" 2>&1)" || {
			echo "[quelo-align] ERRORE sintassi bash: ${f}" >&2
			printf '%s\n' "${out}" >&2
			err=1
		}
	done < <(find "${LB}/config/includes.chroot" "${LB}/config/hooks" -type f 2>/dev/null | sort)
	return "${err}"
}

# Il riquadro del menu deve cadere dentro la zona nera del logo a TUTTE le
# risoluzioni tipiche. Esegue la funzione VERA di quelo-setup-display, mai una
# copia della sua matematica: il menu è finito 17 colonne sopra Quelo
# proprio perché testo e sfondo erano posizionati da due formule divergenti.
# Confronto sui pixel scritti dalla funzione stessa (SAFE_PX_*), così qui non
# si ricalcola nulla e non nasce una terza copia.
quelo_assert_layout() {
	local sd="${LB}/config/includes.chroot/usr/local/bin/quelo-setup-display"
	local conf="${LB}/config/includes.chroot/etc/quelo-du/tui.conf"
	local logo="${LB}/config/includes.chroot/usr/share/quelo-du/branding/logo-menu.png"
	local f
	for f in "${sd}" "${conf}" "${logo}"; do
		[[ -f "${f}" ]] || {
			echo "[quelo-align] ERRORE layout: manca ${f}" >&2
			return 1
		}
	done

	local tmp err=0
	tmp="$(mktemp -d)" || return 1
	# stty finto: è da qui che la funzione legge colonne e righe della console.
	printf '#!/bin/bash\necho "${FAKE_ROWS} ${FAKE_COLS}"\n' >"${tmp}/stty"
	chmod +x "${tmp}/stty"
	# Solo le funzioni: il case finale eseguirebbe il lavoro vero.
	awk '/^case "\$\{1:-\}" in/{exit} {print}' "${sd}" >"${tmp}/lib.sh"

	local spec xres yres cols rows box_l box_t box_r box_b
	# Cella del font: 8x14 (Lat15-TerminusBold14) e 8x16 a 800x600.
	for spec in "1366 768 170 54" "1024 768 128 54" "800 600 100 42" "1920 1080 240 77"; do
		read -r xres yres cols rows <<<"${spec}"
		rm -f "${tmp}/out"
		(
			set +u
			PATH="${tmp}:${PATH}"
			export FAKE_COLS="${cols}" FAKE_ROWS="${rows}"
			export QUELO_TUI_CONF="${conf}" QUELO_LOGO_MENU="${logo}"
			# shellcheck disable=SC1090
			source "${tmp}/lib.sh"
			quelo_drm_best_mode() { return 1; }
			FB="${tmp}/fb"
			printf '%s,%s\n' "${xres}" "${yres}" >"${FB}"
			LAYOUT_FILE="${tmp}/out"
			quelo_write_layout
		) >/dev/null 2>&1
		if [[ ! -s "${tmp}/out" ]]; then
			echo "[quelo-align] ERRORE layout ${xres}x${yres}: nessun layout prodotto" >&2
			err=1
			continue
		fi
		# shellcheck disable=SC1090
		source "${tmp}/out" 2>/dev/null || {
			echo "[quelo-align] ERRORE layout ${xres}x${yres}: layout illeggibile" >&2
			err=1
			continue
		}
		if [[ -z "${SAFE_PX_L:-}" ]]; then
			echo "[quelo-align] ERRORE layout: quelo-setup-display non scrive SAFE_PX_*" >&2
			err=1
			break
		fi
		box_l=$((MENU_COL * XRES / COLS))
		box_r=$(((MENU_COL + MENU_WIDTH) * XRES / COLS))
		box_t=$((MENU_ROW * YRES / ROWS))
		box_b=$(((MENU_ROW + MENU_HEIGHT) * YRES / ROWS))
		if ((box_l < SAFE_PX_L || box_r > SAFE_PX_R || box_t < SAFE_PX_T || box_b > SAFE_PX_B)); then
			echo "[quelo-align] ERRORE layout ${xres}x${yres}: riquadro fuori dalla zona nera" >&2
			echo "               menu px  L=${box_l} T=${box_t} R=${box_r} B=${box_b}" >&2
			echo "               zona px  L=${SAFE_PX_L} T=${SAFE_PX_T} R=${SAFE_PX_R} B=${SAFE_PX_B}" >&2
			echo "               COL=${MENU_COL} ROW=${MENU_ROW} W=${MENU_WIDTH} H=${MENU_HEIGHT} su ${cols}x${rows}" >&2
			err=1
		fi
		unset SAFE_PX_L SAFE_PX_T SAFE_PX_R SAFE_PX_B MENU_COL MENU_ROW MENU_WIDTH MENU_HEIGHT
	done
	rm -rf "${tmp}"
	return "${err}"
}

# Ogni riga della TUI deve raggiungere il terminale in UNA sola scrittura.
# Con posizione, testo e riempimento in printf separate, l'indicatore di lavoro
# (che gira in un processo a parte) si infila in mezzo: gli spazi di riempimento
# partono da dove è rimasto il cursore, sfondano il margine destro e finiscono
# sulla riga sotto, dove dipingono di nero il logo. Sono le bande su Quelo della
# su terminale finto: 622 caratteri oltre il margine in pochi secondi.
quelo_assert_una_scrittura() {
	local lib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-tui-common.sh"
	local bk="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-backup-tui.sh"
	local err=0 fn body n src
	if [[ ! -f "${lib}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-tui-common.sh" >&2
		return 1
	fi
	if [[ ! -f "${bk}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-backup-tui.sh" >&2
		return 1
	fi
	# La riga della barra ha due colori e non passa per quelo_put_line_raw:
	# vale per lei la stessa regola, una riga = una scrittura.
	for fn in quelo_put_line_raw quelo_clear_menu_zone quelo_busy_start quelo_bk_put_bar_raw; do
		src="${lib}"
		[[ "${fn}" == quelo_bk_* ]] && src="${bk}"
		body="$(sed -n "/^${fn}() {/,/^}/p" "${src}")"
		if [[ -z "${body}" ]]; then
			echo "[quelo-align] ERRORE scrittura riga: manca ${fn}" >&2
			err=1
			continue
		fi
		n="$(grep -c '>"${OUT}"\|>"${out}"' <<<"${body}" || true)"
		if [[ "${n}" != "1" ]]; then
			echo "[quelo-align] ERRORE scrittura riga: ${fn} scrive ${n} volte sul terminale, deve essere 1" >&2
			err=1
		fi
		if grep -q 'quelo_cup\|quelo_puts' <<<"${body}"; then
			echo "[quelo-align] ERRORE scrittura riga: ${fn} separa posizione e testo (quelo_cup/quelo_puts)" >&2
			err=1
		fi
	done
	# Posizione e riempimento nella stessa printf, non in due.
	for fn in quelo_put_line_raw quelo_busy_start quelo_bk_put_bar_raw; do
		src="${lib}"
		[[ "${fn}" == quelo_bk_* ]] && src="${bk}"
		body="$(sed -n "/^${fn}() {/,/^}/p" "${src}")"
		if ! grep -q ';%sH.*%\*s' <<<"${body}"; then
			echo "[quelo-align] ERRORE scrittura riga: ${fn} non ha posizione e riempimento nella stessa printf" >&2
			err=1
		fi
	done
	return "${err}"
}

# --- Lingue: dizionari lang/*.sh ------------------------------------------
# Il caricatore (quelo-tui-common.sh) LEGGE i file, non li esegue: qui si
# controlla il formato documentato, i doppioni,
# i caratteri vietati, la lunghezza e che ogni chiave usata nel codice esista
# in it.sh (la BASE, sempre caricata: le altre lingue si mettono sopra).
quelo_assert_lang() {
	local dir="${LB}/config/includes.chroot/usr/local/lib/quelo-du/lang"
	local base="${dir}/it.sh" f line key val bt err=0
	local -a keys_it=()
	local -A seen=()
	local re='^(T_[A-Z0-9_]+)="[^"]*"$'
	bt="$(printf '\140')"
	if [[ ! -s "${base}" ]]; then
		echo "[quelo-align] ERRORE lingua: manca o e vuoto ${base}" >&2
		return 1
	fi
	grep -qx 'T_LANG_NAME="[^"]*"' "${base}" || {
		echo "[quelo-align] ERRORE lingua: in it.sh manca T_LANG_NAME" >&2
		err=1
	}
	for f in "${dir}"/*.sh; do
		[[ -r "${f}" ]] || continue
		seen=()
		while IFS= read -r line; do
			[[ -z "${line}" || "${line}" == \#* ]] && continue
			if [[ ! "${line}" =~ ${re} ]]; then
				echo "[quelo-align] ERRORE lingua: riga fuori schema in ${f}: ${line}" >&2
				err=1
				continue
			fi
			key="${BASH_REMATCH[1]}"
			if [[ -n "${seen[${key}]:-}" ]]; then
				echo "[quelo-align] ERRORE lingua: chiave doppia ${key} in ${f}" >&2
				err=1
			fi
			seen[${key}]=1
			case "${line}" in
			*'$'*|*"${bt}"*|*\\*)
				echo "[quelo-align] ERRORE lingua: carattere vietato in ${f}: ${key}" >&2
				err=1
				;;
			esac
			val="${line#*=}"
			val="${val#\"}"
			val="${val%\"}"
			# Limite PER CHIAVE: i testi che stanno
			# su UNA riga devono entrarci (60). I messaggi possono essere lunghi,
			# perche' ora vanno a capo da soli (regola TUI: messaggi mai troncati).
			local maxlen=200
			case "${key}" in
			T_MENU_*|T_MAIN_*|T_NETCFG_*|T_NAV_*|T_LEG_*|T_HELP_*|T_LANG_*|T_LOC_*|T_STATIC_ACT_*|T_STATIC_HINT|T_STATIC_LEGEND|T_NET_TITLE|T_NET_1|T_NET_2|T_NET_3|T_NET_4|T_NET_5|T_NET_6|T_NET_A)
				maxlen=60
				;;
			esac
			if (( ${#val} > maxlen )); then
				echo "[quelo-align] ERRORE lingua: valore troppo lungo (${#val} > ${maxlen}) in ${f}: ${key}" >&2
				err=1
			fi
			[[ "${f}" == "${base}" ]] && keys_it+=("${key}")
		done <"${f}"
	done
	# Ogni chiave ESPANSA nel codice deve esistere in it.sh.
	local k
	while IFS= read -r k; do
		[[ -n "${k}" ]] || continue
		case " ${keys_it[*]} " in
		*" ${k} "*) ;;
		*)
			echo "[quelo-align] ERRORE lingua: chiave ${k} usata nel codice ma assente in it.sh" >&2
			err=1
			;;
		esac
	done < <(grep -rhoE '\$\{?T_[A-Z0-9_]+' \
		"${LB}/config/includes.chroot/usr/local/bin/quelo-tui" \
		"${LB}/config/includes.chroot/usr/local/lib/quelo-du" --exclude-dir=lang 2>/dev/null \
		| sed 's/^\${//; s/^\$//' | sort -u)
	return "${err}"
}

# Vietato l'apostrofo dentro un fallback ${T_...:-...}.
# Dentro ${...} l'apostrofo APRE una stringa per il parser di bash: il codice
# successivo viene "mangiato" fino all'apostrofo seguente, il file resta
# sintatticamente valido (bash -n NON lo vede) ma le funzioni che stanno in mezzo
# non vengono definite: sulla macchina diventano "command not found" a runtime.
# Caso reale in CLONA: tre funzioni sparite, form che non si apriva.
# Nei fallback si usa l'apostrofo tipografico (’): stesso effetto a schermo, nessun
# significato per bash. Nei dizionari (lang/*.sh) l'apostrofo normale va bene.
quelo_assert_fallback() {
	local dir="${LB}/config/includes.chroot/usr/local"
	local pat hits
	pat='\$\{T_[A-Z0-9_]+:-[^}]*'"'"
	hits="$(grep -rnE "${pat}" "${dir}/bin" "${dir}/lib" "${dir}/sbin" 2>/dev/null || true)"
	if [[ -n "${hits}" ]]; then
		echo "[quelo-align] ERRORE: apostrofo dentro un fallback \${T_...:-...} (rompe il sourcing)" >&2
		printf '%s\n' "${hits}" | head -5 >&2
		return 1
	fi
	return 0
}

quelo_assert() {
	local require_binary="${1:-0}"
	local err=0
	quelo_assert_syntax || err=1
	quelo_assert_fallback || err=1
	quelo_assert_lang || err=1
	quelo_assert_layout || err=1
	quelo_assert_una_scrittura || err=1
	local tui="${LB}/config/includes.chroot/usr/local/bin/quelo-tui"
	local lib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-du-data-lib.sh"
	local emaillib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-email-lib.sh"
	local profilelib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-config-profile-lib.sh"
	local backuplib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-backup-tui.sh"
	local restorelib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-restore-tui.sh"
	local emailpkg="${LB}/config/package-lists/16-email.list.chroot"
	local backuppkg="${LB}/config/package-lists/17-backup.list.chroot"
	local displayhook="${LB}/config/hooks/normal/0080-quelo-display.hook.chroot"
	local testdiskhook="${LB}/config/hooks/normal/0083-quelo-remove-test-disks.hook.chroot"
	local aptmaskhook="${LB}/config/hooks/normal/0084-quelo-mask-apt-timers.hook.chroot"
	local bin="${LB}/config/binary"
	if [[ ! -f "${tui}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-tui" >&2
		err=1
	else
		head -1 "${tui}" | grep -qx '#!/bin/bash' || {
			echo "[quelo-align] ERRORE: quelo-tui non è bash" >&2
			err=1
		}
		grep -q 'quelo_safety_confirm' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza conferma SI/NO" >&2
			err=1
		}
		grep -q 'quelo-email-lib.sh' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui non carica quelo-email-lib.sh" >&2
			err=1
		}
		grep -q 'quelo-backup-tui.sh' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui non carica quelo-backup-tui.sh" >&2
			err=1
		}
		grep -q 'screen_backup' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza screen_backup nello state loop" >&2
			err=1
		}
		grep -q 'screen_restore' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza screen_restore nello state loop" >&2
			err=1
		}
		grep -q 'quelo-restore-tui.sh' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui non carica quelo-restore-tui.sh" >&2
			err=1
		}
		# Voce [3] del menu: la riga usa la chiave del catalogo
		# (il testo italiano sta in lang/it.sh).
		grep -qF '3 "${T_MENU_3}"' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [3] senza la riga T_MENU_3 (voce BACKUP)" >&2
			err=1
		}
		grep -q '"RESTORE (future)"' "${tui}" && {
			echo "[quelo-align] ERRORE: RESTORE e' ancora marcato (future)" >&2
			err=1
		}
		# Voce [4] del menu: la riga usa la chiave del catalogo
		# (il testo italiano sta in lang/it.sh).
		grep -qF '4 "${T_MENU_4}"' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [4] senza la riga T_MENU_4 (voce RESTORE)" >&2
			err=1
		}
		grep -q '"CLONA DISCO (future)"' "${tui}" && {
			echo "[quelo-align] ERRORE: CLONA DISCO e' ancora marcata (future)" >&2
			err=1
		}
		# Voce [5] del menu: la riga usa la chiave del catalogo
		# (il testo italiano sta in lang/it.sh).
		grep -qF '5 "${T_MENU_5}"' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [5] senza la riga T_MENU_5 (voce CLONA DISCO)" >&2
			err=1
		}
		grep -q 'quelo-clone-tui.sh' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui non carica quelo-clone-tui.sh" >&2
			err=1
		}
		grep -q 'quelo-clone-lib.sh' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui non carica quelo-clone-lib.sh" >&2
			err=1
		}
		grep -q '5) echo clone' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [5] non apre Clona Disco" >&2
			err=1
		}
		grep -q 'act="\$(screen_clone)"' "${tui}" || {
			echo "[quelo-align] ERRORE: MENU PRINCIPALE non passa a Clona Disco" >&2
			err=1
		}
		# Voce [1] del menu: la riga usa la chiave del catalogo
		# (il testo italiano sta in lang/it.sh).
		grep -qF '1 "${T_MENU_1}"' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [1] senza la riga T_MENU_1 (voce RETE e MAIL)" >&2
			err=1
		}
		# Le voci ora arrivano dal catalogo: si verificano le righe che le usano.
		grep -qF '5 "${T_NET_5}"' "${tui}" && grep -qF '6 "${T_NET_6}"' "${tui}" \
			&& grep -q 'screen_network_connect' "${tui}" || {
			echo "[quelo-align] ERRORE: menu RETE senza le righe T_NET_5/T_NET_6 (CONNETTI/DISCONNETTI)" >&2
			err=1
		}
		grep -q 'logger -t quelo-net' "${profilelib}" || {
			echo "[quelo-align] ERRORE: quelo-config-profile-lib.sh senza log quelo-net" >&2
			err=1
		}
		# Voce [6] del menu: la riga usa la chiave del catalogo
		# (il testo italiano sta in lang/it.sh).
		grep -qF '6 "${T_MENU_6}"' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [6] senza la riga T_MENU_6 (voce Partiziona Dischi)" >&2
			err=1
		}
		grep -q '"Partiziona Dischi (future)"' "${tui}" && {
			echo "[quelo-align] ERRORE: Partiziona Dischi e' ancora marcata (future)" >&2
			err=1
		}
		grep -q '6) echo partitions' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [6] non apre Partiziona Dischi" >&2
			err=1
		}
		grep -q 'act="\$(screen_partitions)"' "${tui}" || {
			echo "[quelo-align] ERRORE: MENU PRINCIPALE non passa a Partiziona Dischi" >&2
			err=1
		}
		# Voce [7] del menu: la riga usa la chiave del catalogo
		# (il testo italiano sta in lang/it.sh).
		grep -qF '7 "${T_MENU_7}"' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [7] senza la riga T_MENU_7 (voce File Manager ed Editor)" >&2
			err=1
		}
		grep -q 'screen_editor' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza screen_editor (voce 7 File Editor)" >&2
			err=1
		}
		grep -Fq 'editor="$(command -v mc 2>/dev/null || true)"' "${tui}" || {
			echo "[quelo-align] ERRORE: screen_editor senza mc (command -v mc)" >&2
			err=1
		}
		grep -Fq 'start_dir="${DATA_MNT}"' "${tui}" || {
			echo "[quelo-align] ERRORE: mc non parte dalla exFAT QUELO-DATA (manca start_dir DATA_MNT)" >&2
			err=1
		}
		grep -q '7) echo editor' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [7] non apre File Editor" >&2
			err=1
		}
		grep -q 'state="\$(screen_editor)"' "${tui}" || {
			echo "[quelo-align] ERRORE: MENU PRINCIPALE non passa a File Editor" >&2
			err=1
		}
		local edbody
		edbody="$(sed -n '/^screen_editor() {/,/^}/p' "${tui}")"
		grep -q 'quelo-box-shell' <<<"${edbody}" || {
			echo "[quelo-align] ERRORE: screen_editor non passa da quelo-box-shell (riquadro)" >&2
			err=1
		}
		grep -Fq 'box_h=$(( MENU_HEIGHT - 6 ))' <<<"${edbody}" || {
			echo "[quelo-align] ERRORE: editor senza box_h=MENU_HEIGHT-6 (stessa dimensione della shell)" >&2
			err=1
		}
		grep -q '"Carica Setting (future)"' "${tui}" && {
			echo "[quelo-align] ERRORE: Carica Setting e' ancora marcato (future)" >&2
			err=1
		}
		# Voce [C] del menu: la riga usa la chiave del catalogo
		# (il testo italiano sta in lang/it.sh).
		grep -qF 'C "${T_MENU_C}"' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [C] senza la riga T_MENU_C (voce Carica Setting)" >&2
			err=1
		}
		grep -q 'echo loadcfg' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [C] non apre Carica Setting" >&2
			err=1
		}
		grep -q 'state=restore' "${tui}" || {
			echo "[quelo-align] ERRORE: MENU PRINCIPALE non passa a RESTORE" >&2
			err=1
		}
		grep -q 'state=loadcfg' "${tui}" || {
			echo "[quelo-align] ERRORE: MENU PRINCIPALE non passa a Carica Setting" >&2
			err=1
		}
		grep -q 'state=settings' "${tui}" || {
			echo "[quelo-align] ERRORE: MENU PRINCIPALE non passa a Setting" >&2
			err=1
		}
		grep -q '"Setting (future)"' "${tui}" && {
			echo "[quelo-align] ERRORE: Setting e' ancora marcato (future)" >&2
			err=1
		}
		# Voce [S] del menu: la riga usa la chiave del catalogo
		# (il testo italiano sta in lang/it.sh).
		grep -qF 'S "${T_MENU_S}"' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [S] senza la riga T_MENU_S (voce Setting)" >&2
			err=1
		}
		grep -q 'echo settings' "${tui}" || {
			echo "[quelo-align] ERRORE: menu [S] non apre Setting" >&2
			err=1
		}
		grep -q 'quelo_profile_delete' "${tui}" || {
			echo "[quelo-align] ERRORE: Setting senza cancellazione profilo" >&2
			err=1
		}
		grep -q 'screen_email_configure' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza screen_email_configure" >&2
			err=1
		}
		grep -qF '2 "${T_NET_2}"' "${tui}" || {
			echo "[quelo-align] ERRORE: menu RETE senza la riga T_NET_2 (CONFIGURA MAIL)" >&2
			err=1
		}
		grep -q 'CONFIGURA EMAIL' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza CONFIGURA EMAIL" >&2
			err=1
		}
		grep -q 'quelo_pause_msg_color' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza quelo_pause_msg_color (esito APPLICA azzurro a capo)" >&2
			err=1
		}
		# Voce RETE «CARICA CONFIGURAZIONI SALVATE»: la riga usa la chiave
		# del catalogo (il testo italiano sta in lang/it.sh).
		grep -qF 'T_NET_3' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza T_NET_3 (voce CARICA CONFIGURAZIONI SALVATE)" >&2
			err=1
		}
		grep -q 'quelo_return_if_nav' "${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-tui-common.sh" || {
			echo "[quelo-align] ERRORE: manca quelo_return_if_nav (propaga M/ESC)" >&2
			err=1
		}
		grep -q 'quelo_propagate_nav' "${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-tui-common.sh" || {
			echo "[quelo-align] ERRORE: manca quelo_propagate_nav" >&2
			err=1
		}
		grep -q 'NAVIGAZIONE UNIVERSALE' "${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-tui-common.sh" || {
			echo "[quelo-align] ERRORE: manca contratto NAVIGAZIONE UNIVERSALE in tui-common" >&2
			err=1
		}
		common="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-tui-common.sh"
		grep -q 'quelo_put_legend' "${common}" || {
			echo "[quelo-align] ERRORE: manca quelo_put_legend (legenda fissa in basso)" >&2
			err=1
		}
		grep -q 'quelo_status_set_after_content' "${common}" || {
			echo "[quelo-align] ERRORE: manca quelo_status_set_after_content (status dopo contenuto)" >&2
			err=1
		}
		grep -q 'quelo_status_row_write' "${common}" || {
			echo "[quelo-align] ERRORE: manca quelo_status_row_write (riga status dopo contenuto)" >&2
			err=1
		}
		if grep -qE 'legend_row\) - 2|quelo_legend_row\) - 2' "${common}" 2>/dev/null; then
			echo "[quelo-align] ERRORE: status fisso in basso (legenda-2) — deve seguire il contenuto" >&2
			err=1
		fi
		if grep -nE 'quelo_tui_input_password|quelo_tui_input_line' -A40 "${common}" 2>/dev/null \
			| grep -qE 'MENU_HEIGHT - [34]'; then
			echo "[quelo-align] ERRORE: input_line/password ancora ancorati a MENU_HEIGHT-3/4 (sotto/vicino legenda)" >&2
			err=1
		fi
		local overlaydir="${LB}/config/includes.chroot"
		if grep -rnE '^[[:space:]]*(up[|]left|down[|]right)\)' \
			"${overlaydir}/usr/local/bin" "${overlaydir}/usr/local/lib" "${overlaydir}/usr/local/sbin" 2>/dev/null \
			| grep -q .; then
			echo "[quelo-align] ERRORE: sinistra/destra usate per navigare (naviga SOLO su/giu)" >&2
			err=1
		fi
		if grep -nE 'quelo_nav_from_pause_rc \$\? && return \$\?' "${tui}" >/dev/null 2>&1; then
			echo "[quelo-align] ERRORE: quelo-tui ha pattern rotto nav_from_pause_rc \$? && return \$?" >&2
			err=1
		fi
		if grep -nE 'quelo_nav_from_pause_rc "\$\{?prc\}?" && return' "${tui}" >/dev/null 2>&1; then
			echo "[quelo-align] ERRORE: quelo-tui usa ancora nav_from_pause_rc && return (usa quelo_return_if_nav)" >&2
			err=1
		fi
		if grep -nE 'net_collect_static[^|;
]*\|\| return 0' "${tui}" >/dev/null 2>&1; then
			echo "[quelo-align] ERRORE: net_collect_static || return 0 mangia tasto M" >&2
			err=1
		fi
		if grep -nE 'ask_profile_name[^|;
]*\|\| return 0' "${tui}" >/dev/null 2>&1; then
			echo "[quelo-align] ERRORE: ask_profile_name || return 0 mangia tasto M" >&2
			err=1
		fi
		if [[ ! -f "${SOURCE_ROOT}/../docs/tui-navigation.md" ]]; then
			echo "[quelo-align] ERRORE: manca docs/tui-navigation.md" >&2
			err=1
		fi
		grep -q 'quelo-config-profile-lib.sh' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui non carica quelo-config-profile-lib.sh" >&2
			err=1
		}
		# Pagina About (HELP -> A): testi bilingui, licenza agente, PgUp/PgDn.
		local aboutdir="${LB}/config/includes.chroot/usr/share/quelo-du"
		local af
		for af in about.it.txt about.en.txt; do
			if [[ ! -s "${aboutdir}/${af}" ]]; then
				echo "[quelo-align] ERRORE: manca o e' vuoto usr/share/quelo-du/${af}" >&2
				err=1
			fi
		done
		if [[ ! -f "${LB}/config/includes.chroot/usr/local/bin/nossh-agent.LICENSE" ]]; then
			echo "[quelo-align] ERRORE: manca nossh-agent.LICENSE accanto all'agente" >&2
			err=1
		fi
		grep -q 'screen_about()' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza screen_about (pagina About)" >&2
			err=1
		}
		grep -q 'a|A)' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza tasto A in HELP (About)" >&2
			err=1
		}
		grep -q 'echo pgup' "${common}" || {
			echo "[quelo-align] ERRORE: quelo_read_key senza pgup (PgUp/PgDn)" >&2
			err=1
		}
		grep -q 'echo pgdown' "${common}" || {
			echo "[quelo-align] ERRORE: quelo_read_key senza pgdown (PgUp/PgDn)" >&2
			err=1
		}
	fi
	if [[ ! -f "${lib}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-du-data-lib.sh" >&2
		err=1
	else
		grep -q 'lsblk -ndno TYPE' "${lib}" || {
			echo "[quelo-align] ERRORE: data-lib senza TYPE disco intero" >&2
			err=1
		}
		grep -q 'lsblk -ndno PKNAME' "${lib}" || {
			echo "[quelo-align] ERRORE: data-lib senza PKNAME -d" >&2
			err=1
		}
		grep -q '"${mnt}/config"' "${lib}" || grep -q '${mnt}/config' "${lib}" || {
			echo "[quelo-align] ERRORE: data-lib senza creazione QUELO-DATA/config/" >&2
			err=1
		}
		grep -q 'quelo_time_sync_from_net' "${lib}" || {
			echo "[quelo-align] ERRORE: data-lib senza quelo_time_sync_from_net (NTP)" >&2
			err=1
		}
		grep -q 'quelo_tz_name' "${lib}" || {
			echo "[quelo-align] ERRORE: data-lib senza quelo_tz_name" >&2
			err=1
		}
		grep -q 'quelo_tz_is_utc' "${lib}" || {
			echo "[quelo-align] ERRORE: data-lib senza quelo_tz_is_utc (blocca UTC)" >&2
			err=1
		}
		grep -q 'QUELO_TZ_DEFAULT' "${lib}" || {
			echo "[quelo-align] ERRORE: data-lib senza QUELO_TZ_DEFAULT" >&2
			err=1
		}
	fi
	local netpkg="${LB}/config/package-lists/15-usb-network.list.chroot"
	local ntpdisp="${LB}/config/includes.chroot/etc/NetworkManager/dispatcher.d/99-quelo-ntp"
	local ntpconf="${LB}/config/includes.chroot/etc/systemd/timesyncd.conf.d/quelo-ntp.conf"
	local backuplib_chk="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-backup-tui.sh"
	if [[ -f "${backuplib_chk}" ]]; then
		grep -q 'zip -ry' "${backuplib_chk}" || {
			echo "[quelo-align] ERRORE: backup zip senza -ry (symlink non seguiti)" >&2
			err=1
		}
		grep -q 'Alt+S' "${backuplib_chk}" || {
			echo "[quelo-align] ERRORE: backup poll_key senza Alt+S (screenshot ≠ ESC)" >&2
			err=1
		}
		grep -q -- '--one-file-system' "${backuplib_chk}" || {
			echo "[quelo-align] ERRORE: backup tar senza --one-file-system" >&2
			err=1
		}
		# Barre a blocchi: ammesse, ma solo con le condizioni che le rendono
		# innocue. Le bande nere su Quelo non venivano dai glifi: venivano
		# dall'a-capo automatico acceso e dalle righe scritte a pezzi (e04479b).
		# Prima qui c'era il divieto di █/░ con scritto «usa ASCII #/-»: cercava
		# una sola forma di scrittura (bar+="█"), quindi non copriva le altre, e
		# dopo la correzione diceva il falso a chi tocca le barre.
		# La riga in una scrittura sola la controlla quelo_assert_una_scrittura.
		if grep -qE '█|░' "${backuplib_chk}" 2>/dev/null; then
			local tuicommon="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-tui-common.sh"
			local initbody=""
			[[ -f "${tuicommon}" ]] && initbody="$(sed -n '/^quelo_tty_init() {/,/^}/p' "${tuicommon}")"
			grep -q '\[?7l' "${tuicommon}" 2>/dev/null || {
				echo "[quelo-align] ERRORE: barre a blocchi senza a-capo automatico spento (\\033[?7l): tornano le bande su Quelo" >&2
				err=1
			}
			grep -q 'quelo_wrap_off' <<<"${initbody}" || {
				echo "[quelo-align] ERRORE: quelo_tty_init non spegne l'a-capo automatico, e le barre usano █/░" >&2
				err=1
			}
			if grep -nE "tr ' ' '(█|░)'" "${backuplib_chk}" >/dev/null 2>&1; then
				echo "[quelo-align] ERRORE: glifi a blocchi ripetuti con tr (lavora a byte, █ ne occupa tre): usa la sostituzione di bash" >&2
				err=1
			fi
		fi
		grep -q 'unzip -t "' "${backuplib_chk}" || {
			echo "[quelo-align] ERRORE: controllo zip deve usare unzip -t (progress live, non solo -tqq)" >&2
			err=1
		}
		grep -q 'quelo_bk_ctrl_log_done' "${backuplib_chk}" || {
			echo "[quelo-align] ERRORE: manca quelo_bk_ctrl_log_done (Controllo % live)" >&2
			err=1
		}
	fi
	if [[ -f "${common}" ]]; then
		grep -q 'quelo_menu_line_width' "${common}" || {
			echo "[quelo-align] ERRORE: common senza quelo_menu_line_width (anti-wrap su Quelo)" >&2
			err=1
		}
		grep -q 'quelo_text_wrap' "${common}" || {
			echo "[quelo-align] ERRORE: common senza quelo_text_wrap (a capo esito APPLICA)" >&2
			err=1
		}
		grep -q 'C_AZZURRO' "${common}" || {
			echo "[quelo-align] ERRORE: common senza C_AZZURRO (colore esito APPLICA)" >&2
			err=1
		}
	fi
	local lbcommon="${LB}/config/common"
	if [[ -f "${lbcommon}" ]]; then
		if grep -qE '^LB_CACHE_STAGES="none"|^LB_CACHE_STAGES=""$' "${lbcommon}"; then
			echo "[quelo-align] ERRORE: LB_CACHE_STAGES none/vuoto — serve bootstrap,chroot (policy)." >&2
			err=1
		fi
		if grep -q 'rootfs' "${lbcommon}" 2>/dev/null && grep -q '^LB_CACHE_STAGES=.*rootfs' "${lbcommon}"; then
			echo "[quelo-align] ERRORE: rootfs in LB_CACHE_STAGES congela la squashfs" >&2
			err=1
		fi
		grep -q '^LB_CACHE_STAGES="bootstrap,chroot"$' "${lbcommon}" || {
			echo "[quelo-align] ERRORE: config/common senza LB_CACHE_STAGES=\"bootstrap,chroot\"" >&2
			err=1
		}
	fi
	if grep -q 'export LIVE_BUILD=' "${LB}/auto/build" 2>/dev/null; then
		echo "[quelo-align] ERRORE: auto/build non deve esportare LIVE_BUILD (rompe path GRUB)" >&2
		err=1
	fi
	local lbbin="${LB}/config/binary"
	if [[ -f "${lbbin}" ]] && ! grep -q '^LB_DEBIAN_INSTALLER="none"$' "${lbbin}"; then
		echo "[quelo-align] ERRORE: LB_DEBIAN_INSTALLER deve essere none (Quelo live-only)" >&2
		err=1
	fi
	if [[ ! -f "${netpkg}" ]]; then
		echo "[quelo-align] ERRORE: manca package-lists/15-usb-network.list.chroot" >&2
		err=1
	else
		grep -qE '^[[:space:]]*systemd-timesyncd[[:space:]]*$' "${netpkg}" || {
			echo "[quelo-align] ERRORE: 15-usb-network senza systemd-timesyncd" >&2
			err=1
		}
	fi
	if [[ ! -f "${ntpdisp}" ]]; then
		echo "[quelo-align] ERRORE: manca dispatcher 99-quelo-ntp" >&2
		err=1
	else
		grep -q 'bash -c' "${ntpdisp}" || {
			echo "[quelo-align] ERRORE: 99-quelo-ntp deve usare bash -c (non source dash)" >&2
			err=1
		}
	fi
	if [[ ! -f "${ntpconf}" ]]; then
		echo "[quelo-align] ERRORE: manca timesyncd.conf.d/quelo-ntp.conf" >&2
		err=1
	fi
	if [[ -f "${tui}" ]]; then
		grep -q 'quelo_time_sync_from_net' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui senza sync NTP dopo rete validata" >&2
			err=1
		}
	fi
	if [[ ! -f "${profilelib}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-config-profile-lib.sh" >&2
		err=1
	else
		grep -q 'quelo_profile_list' "${profilelib}" || {
			echo "[quelo-align] ERRORE: profile-lib senza quelo_profile_list" >&2
			err=1
		}
		grep -q 'quelo_network_save' "${profilelib}" || {
			echo "[quelo-align] ERRORE: profile-lib senza quelo_network_save" >&2
			err=1
		}
		grep -q 'quelo_network_apply' "${profilelib}" || {
			echo "[quelo-align] ERRORE: profile-lib senza quelo_network_apply" >&2
			err=1
		}
		grep -q 'quelo_profile_qc_path' "${profilelib}" || {
			echo "[quelo-align] ERRORE: profile-lib senza quelo_profile_qc_path (connection.conf)" >&2
			err=1
		}
		grep -q 'QUELO_PROFILE_DIRNAME' "${profilelib}" || {
			echo "[quelo-align] ERRORE: profile-lib senza QUELO_PROFILE_DIRNAME" >&2
			err=1
		}
		local qclib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-connection-lib.sh"
		grep -q 'quelo_qc_profile_apply' "${qclib}" || {
			echo "[quelo-align] ERRORE: quelo-connection-lib.sh senza quelo_qc_profile_apply (profilo)" >&2
			err=1
		}
	fi
	if [[ ! -f "${emaillib}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-email-lib.sh" >&2
		err=1
	else
		grep -q 'quelo_email_send_test' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza quelo_email_send_test" >&2
			err=1
		}
		grep -q 'quelo_email_write_msmtprc' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza quelo_email_write_msmtprc" >&2
			err=1
		}
		grep -q 'multipart/alternative' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza MIME multipart/alternative" >&2
			err=1
		}
		grep -q 'quelo_email_compose()' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza compositore unico quelo_email_compose" >&2
			err=1
		}
		grep -q 'quelo_email_header_encode' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza codifica RFC 2047 dell'oggetto" >&2
			err=1
		}
		grep -q 'Auto-Submitted: auto-generated' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza Auto-Submitted (report automatico)" >&2
			err=1
		}
		grep -q 'quelo_email_sanitize_text' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza pulizia dei caratteri di controllo nel corpo" >&2
			err=1
		}
		grep -q 'domain \$(quelo_email_addr_domain)' "${emaillib}" || {
			echo "[quelo-align] ERRORE: msmtprc senza domain (msmtp saluterebbe EHLO localhost)" >&2
			err=1
		}
		grep -q 'SMTP_SSH_CREDS' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza interruttore credenziali SSH nella mail" >&2
			err=1
		}
		grep -q 'quelo_email_report_html()' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza il modello HTML dei report" >&2
			err=1
		}
		for f in "${backuplib}" "${restorelib}" "${tui}"; do
			[[ -f "${f}" ]] || continue
			grep -q 'quelo_email_report_html' "${f}" || {
				echo "[quelo-align] ERRORE: $(basename "${f}") manda il report senza la parte HTML" >&2
				err=1
			}
		done
		grep -q 'quelo_email_form_ssh_disp' "${tui}" || {
			echo "[quelo-align] ERRORE: CONFIGURA EMAIL senza la voce Dati SSH" >&2
			err=1
		}
		# Quattro compositori MIME scritti a mano erano quattro posti dove
		# sbagliare: l'oggetto con il byte UTF-8 crudo stava solo in due.
		for f in "${tui}" "${backuplib}" "${restorelib}"; do
			[[ -f "${f}" ]] || continue
			grep -q 'quelo_email_compose' "${f}" || {
				echo "[quelo-align] ERRORE: $(basename "${f}") manda mail senza quelo_email_compose" >&2
				err=1
			}
			grep -q '^\s*printf .MIME-Version' "${f}" && {
				echo "[quelo-align] ERRORE: $(basename "${f}") torna a costruire il MIME a mano" >&2
				err=1
			}
		done
		grep -q 'tls_certcheck' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza tls_certcheck" >&2
			err=1
		}
		grep -q 'SMTP_TLS_CERTCHECK' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza SMTP_TLS_CERTCHECK" >&2
			err=1
		}
		grep -q 'hostname -I' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza fallback hostname -I per IPv4" >&2
			err=1
		}
		grep -q 'quelo_email_collect_ipv4_list' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza quelo_email_collect_ipv4_list" >&2
			err=1
		}
		grep -q 'quelo-config-profile-lib.sh' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib non usa quelo-config-profile-lib.sh" >&2
			err=1
		}
		grep -q 'quelo_profile_email_path' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza path profilo email" >&2
			err=1
		}
		grep -q 'quelo_email_disk_do_smart' "${emaillib}" || {
			echo "[quelo-align] ERRORE: email-lib senza filtro SMART solo dischi interni" >&2
			err=1
		}
		if grep -q 'out=$(smartctl -H' "${emaillib}"; then
			echo "[quelo-align] ERRORE: email-lib chiama smartctl senza timeout (blocca la mail)" >&2
			err=1
		fi
		# Formato printf che inizia con -- : bash lo prende come opzione (rompe MIME).
		if grep -nE "printf[[:space:]]+'--" "${emaillib}" >/dev/null 2>&1; then
			echo "[quelo-align] ERRORE: email-lib ha printf con formato '--' (rompe MIME boundary)" >&2
			err=1
		fi
	fi
	if [[ ! -f "${emailpkg}" ]]; then
		echo "[quelo-align] ERRORE: manca package-lists/16-email.list.chroot" >&2
		err=1
	else
		grep -qE '^[[:space:]]*msmtp[[:space:]]*$' "${emailpkg}" || {
			echo "[quelo-align] ERRORE: 16-email.list.chroot senza pacchetto msmtp" >&2
			err=1
		}
	fi
	if [[ ! -f "${backuplib}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-backup-tui.sh" >&2
		err=1
	else
		grep -q 'screen_backup' "${backuplib}" || {
			echo "[quelo-align] ERRORE: backup-tui senza screen_backup" >&2
			err=1
		}
		grep -q 'SIMULAZIONE' "${backuplib}" || {
			echo "[quelo-align] ERRORE: backup-tui senza SIMULAZIONE" >&2
			err=1
		}
		grep -q 'quelo_bk_run_restic_job' "${backuplib}" || {
			echo "[quelo-align] ERRORE: backup-tui senza motore restic" >&2
			err=1
		}
		grep -q 'restic (future)' "${backuplib}" && {
			echo "[quelo-align] ERRORE: restic e' ancora marcato (future)" >&2
			err=1
		}
		if grep -q 'row_c=$((r + 3))' "${backuplib}" || grep -q 'row_s=$((r + 3))' "${backuplib}"; then
			echo "[quelo-align] ERRORE: barre rsync attaccate (manca riga vuota)" >&2
			err=1
		fi
		grep -q 'row_s=$((QUELO_BK_BAR_ROW_LAST + 1))' "${backuplib}" || {
			echo "[quelo-align] ERRORE: barre rsync senza riga vuota (BAR_ROW_LAST+1)" >&2
			err=1
		}
	fi
	if [[ ! -f "${restorelib}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-restore-tui.sh" >&2
		err=1
	else
		grep -q 'screen_restore' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza screen_restore" >&2
			err=1
		}
		grep -q 'BACKUP DA USARE' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza BACKUP DA USARE" >&2
			err=1
		}
		grep -q 'DESTINAZIONE RESTORE' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza DESTINAZIONE RESTORE" >&2
			err=1
		}
		grep -q 'Ancora senza motore' "${restorelib}" && {
			echo "[quelo-align] ERRORE: restore-tui e' ancora un placeholder senza motore restic" >&2
			err=1
		}
		grep -q 'restore latest' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza restic restore latest" >&2
			err=1
		}
		grep -q -- '--dry-run' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui SIMULAZIONE senza restic --dry-run" >&2
			err=1
		}
		grep -q 'quelo_bk_restic_is_repo' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui non riusa quelo_bk_restic_is_repo" >&2
			err=1
		}
		grep -q 'quelo_bk_restic_pass_path' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza QUELO-RESTIC.pass (quelo_bk_restic_pass_path)" >&2
			err=1
		}
		grep -q 'row_k=$((QUELO_BK_BAR_ROW_LAST + 1))' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore restic senza riga vuota tra barre (BAR_ROW_LAST+1)" >&2
			err=1
		}
		grep -q 'echo menu' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza echo menu (screen catturato da \$())" >&2
			err=1
		}
		grep -q 'echo back' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza echo back" >&2
			err=1
		}
		if grep -nE '^[[:space:]]*python3 - <<' "${restorelib}" >/dev/null 2>&1; then
			echo "[quelo-align] ERRORE: restore-tui python heredoc su stdin (non legge lo snapshot)" >&2
			err=1
		fi
		grep -q 'python3 -c' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza python3 -c (pipe restic → nome cartella)" >&2
			err=1
		}
		if grep -nE 'quelo_nav_from_pause_rc \$\? && return \$\?' "${restorelib}" >/dev/null 2>&1; then
			echo "[quelo-align] ERRORE: restore-tui usa nav_from_pause_rc && return (M/ESC morti)" >&2
			err=1
		fi
		grep -q 'files_restored' "${backuplib}" || {
			echo "[quelo-align] ERRORE: parser restic senza files_restored (barra restore)" >&2
			err=1
		}
		grep -q 'quelo_job_log_mail_note' "${backuplib}" || {
			echo "[quelo-align] ERRORE: backup-tui senza quelo_job_log_mail_note" >&2
			err=1
		}
		grep -q 'quelo_job_log_mail_note' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza accodo esito mail nel log" >&2
			err=1
		}
		grep -q 'QUELO_RS_ORIG_NAME' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza QUELO_RS_ORIG_NAME (cartella = nome sorgente)" >&2
			err=1
		}
		grep -q 'quelo_rs_flatten_restore' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza flatten dopo restic restore (path mnt/)" >&2
			err=1
		}
		# Etichetta della barra a dizionario: il controllo resta
		# della stessa forza, ma ora riconosce la forma IT/EN con fallback.
		grep -qF 'bar_av="${T_BK_LBL_WRITE:-Scrittura}"' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui barra non si chiama Scrittura" >&2
			err=1
		}
		grep -q 'Stato avanzamento' "${restorelib}" && {
			echo "[quelo-align] ERRORE: restore-tui ancora Stato avanzamento al posto di Scrittura" >&2
			err=1
		}
		grep -q 'quelo_rs_dest_disk' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza misura dei settori scritti dal disco" >&2
			err=1
		}
		grep -q 'quelo_rs_write_pct' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza minimo fra restic e disco (barra bugiarda)" >&2
			err=1
		}
		grep -q 'quelo_rs_ctrl_progress_line' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui controllo senza progresso a voci confrontate" >&2
			err=1
		}
		grep -q 'scrivo su disco...' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza sync a video sotto Scrittura" >&2
			err=1
		}
		grep -q 'sistemo il nome della cartella' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui flatten senza messaggio a video" >&2
			err=1
		}
		grep -q 'rileggo i file in destinazione' "${restorelib}" && {
			echo "[quelo-align] ERRORE: restore-tui ancora 'rileggo' sul controllo (sembra scrittura)" >&2
			err=1
		}
		grep -q 'quelo_rs_load_snap_meta' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza lettura path snapshot" >&2
			err=1
		}
		grep -q 'Controllo · Veloce (nomi e dimensioni)' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui CONTROLLO senza Veloce su destinazione" >&2
			err=1
		}
		grep -q 'quelo_rs_dest_align' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza confronto destinazione vs snapshot" >&2
			err=1
		}
		grep -q 'QUELO_RS_ERR_HINT' "${restorelib}" || {
			echo "[quelo-align] ERRORE: restore-tui senza tipo errore breve (ERR_HINT)" >&2
			err=1
		}
		if grep -q 'check --read-data' "${restorelib}"; then
			echo "[quelo-align] ERRORE: restore-tui controlla ancora il repo (check --read-data), non la destinazione" >&2
			err=1
		fi
		grep -q '\-\- Mail \-\-' "${backuplib}" || {
			echo "[quelo-align] ERRORE: backup-tui senza blocco -- Mail -- nel log job" >&2
			err=1
		}
	fi
	if [[ ! -f "${backuppkg}" ]]; then
		echo "[quelo-align] ERRORE: manca package-lists/17-backup.list.chroot" >&2
		err=1
	else
		grep -qE '^[[:space:]]*rsync[[:space:]]*$' "${backuppkg}" || {
			echo "[quelo-align] ERRORE: 17-backup.list.chroot senza pacchetto rsync" >&2
			err=1
		}
		grep -qE '^[[:space:]]*zip[[:space:]]*$' "${backuppkg}" || {
			echo "[quelo-align] ERRORE: 17-backup.list.chroot senza pacchetto zip" >&2
			err=1
		}
		grep -qE '^[[:space:]]*restic[[:space:]]*$' "${backuppkg}" || {
			echo "[quelo-align] ERRORE: 17-backup.list.chroot senza pacchetto restic" >&2
			err=1
		}
	fi
	if [[ ! -f "${displayhook}" ]]; then
		echo "[quelo-align] ERRORE: manca hook 0080-quelo-display" >&2
		err=1
	else
		grep -q 'quelo-email-lib.sh' "${displayhook}" || {
			echo "[quelo-align] ERRORE: hook display senza chmod quelo-email-lib.sh" >&2
			err=1
		}
		grep -q 'quelo-config-profile-lib.sh' "${displayhook}" || {
			echo "[quelo-align] ERRORE: hook display senza chmod quelo-config-profile-lib.sh" >&2
			err=1
		}
		grep -q 'quelo-backup-tui.sh' "${displayhook}" || {
			echo "[quelo-align] ERRORE: hook display senza chmod quelo-backup-tui.sh" >&2
			err=1
		}
		grep -q 'quelo-restore-tui.sh' "${displayhook}" || {
			echo "[quelo-align] ERRORE: hook display senza chmod quelo-restore-tui.sh" >&2
			err=1
		}
		grep -q 'quelo-clone-tui.sh' "${displayhook}" || {
			echo "[quelo-align] ERRORE: hook display senza chmod quelo-clone-tui.sh" >&2
			err=1
		}
	fi
	# Residuo del test "dischi finti": il servizio/binario non sono piu' nei
	# sorgenti ma la cache del chroot li puo' riportare. L'hook 0083 li rimuove
	# e fa fallire la build se restano; qui si impedisce che l'hook sparisca o
	# che quelo-test-disks rientri nei sorgenti.
	if [[ ! -f "${testdiskhook}" ]]; then
		echo "[quelo-align] ERRORE: manca hook 0083-quelo-remove-test-disks" >&2
		err=1
	else
		grep -q 'rm -f /usr/local/bin/quelo-test-disks' "${testdiskhook}" || {
			echo "[quelo-align] ERRORE: hook 0083 senza rimozione del binario quelo-test-disks" >&2
			err=1
		}
		grep -q 'rm -f /etc/systemd/system/quelo-test-disks.service' "${testdiskhook}" || {
			echo "[quelo-align] ERRORE: hook 0083 senza rimozione del servizio quelo-test-disks" >&2
			err=1
		}
	fi
	if find "${LB}/config/includes.chroot" -name 'quelo-test-disks*' -print -quit | grep -q .; then
		echo "[quelo-align] ERRORE: quelo-test-disks ancora nei sorgenti" >&2
		err=1
	fi
	if [[ ! -f "${aptmaskhook}" ]]; then
		echo "[quelo-align] ERRORE: manca hook 0084-quelo-mask-apt-timers" >&2
		err=1
	else
		grep -q 'apt-daily.timer' "${aptmaskhook}" || {
			echo "[quelo-align] ERRORE: hook 0084 senza apt-daily.timer" >&2
			err=1
		}
		grep -q 'apt-daily-upgrade.timer' "${aptmaskhook}" || {
			echo "[quelo-align] ERRORE: hook 0084 senza apt-daily-upgrade.timer" >&2
			err=1
		}
		grep -q 'ln -sfn /dev/null' "${aptmaskhook}" || {
			echo "[quelo-align] ERRORE: hook 0084 senza maschera ln -sfn /dev/null" >&2
			err=1
		}
	fi
	# L'opzione certificato ora e' nel catalogo: si verifica la chiave usata.
	grep -qF 'T_MAILCFG_CERT_OFF' "${tui}" || {
		echo "[quelo-align] ERRORE: TUI senza l'opzione certificato (T_MAILCFG_CERT_OFF)" >&2
		err=1
	}
	if ! grep -REl '^[[:space:]]*smartmontools[[:space:]]*$' \
		"${LB}/config/package-lists" --include='*.list.chroot' >/dev/null 2>&1; then
		echo "[quelo-align] ERRORE: smartmontools assente dalle package-lists" >&2
		err=1
	fi
	if ! grep -REl '^[[:space:]]*iproute2[[:space:]]*$' \
		"${LB}/config/package-lists" --include='*.list.chroot' >/dev/null 2>&1; then
		echo "[quelo-align] ERRORE: iproute2 assente dalle package-lists" >&2
		err=1
	fi
	if ! grep -REl '^[[:space:]]*msmtp[[:space:]]*$' \
		"${LB}/config/package-lists" --include='*.list.chroot' >/dev/null 2>&1; then
		echo "[quelo-align] ERRORE: msmtp assente dalle package-lists" >&2
		err=1
	fi
	if ! grep -REl '^[[:space:]]*mc[[:space:]]*$' \
		"${LB}/config/package-lists" --include='*.list.chroot' >/dev/null 2>&1; then
		echo "[quelo-align] ERRORE: mc assente dalle package-lists" >&2
		err=1
	fi
	if grep -REl '^[[:space:]]*micro[[:space:]]*$' \
		"${LB}/config/package-lists" --include='*.list.chroot' >/dev/null 2>&1; then
		echo "[quelo-align] ERRORE: micro ancora nelle package-lists (sostituito da mc)" >&2
		err=1
	fi
	if find "${LB}/config/includes.chroot/root/.config" -maxdepth 1 -name 'micro' -print -quit | grep -q .; then
		echo "[quelo-align] ERRORE: resta la config vendored di micro (root/.config/micro)" >&2
		err=1
	fi
	if find "${LB}/config/includes.chroot" -name 'ansi_tty.py*' -print -quit | grep -q .; then
		echo "[quelo-align] ERRORE: resti ansi_tty nell'overlay" >&2
		err=1
	fi
	if grep -q 'modprobe.blacklist=uas' "${LB}/scripts/quelo-live-params.sh"; then
		echo "[quelo-align] ERRORE: uas in blacklist globale (dischi USB/SATA invisibili)" >&2
		err=1
	fi
	if grep -REl '346d:5678' "${LB}/config/includes.chroot" >/dev/null 2>&1; then
		echo "[quelo-align] ERRORE: ID chiavetta live fisso nell'overlay (ISO non portabile)" >&2
		err=1
	fi
	local uaschroot="${LB}/config/hooks/normal/0076-quelo-uas.hook.chroot"
	if [[ ! -f "${uaschroot}" ]] \
		|| ! grep -q 'rm -f /etc/modprobe.d/quelo-usb-storage.conf' "${uaschroot}"; then
		echo "[quelo-align] ERRORE: 0076 deve cancellare il quirk usb-storage della cache chroot" >&2
		err=1
	fi
	local purgehook="${LB}/config/hooks/normal/0035-quelo-purge-old-kernels.hook.chroot"
	if [[ ! -f "${purgehook}" ]] \
		|| ! grep -q 'sort -V' "${purgehook}" \
		|| ! grep -q 'purge kernel vecchio' "${purgehook}"; then
		echo "[quelo-align] ERRORE: manca hook 0035 purge kernel vecchi (menu GRUB sporco + kernel vecchio avviato)" >&2
		err=1
	fi
	if grep -l 'blacklist uas' "${LB}/config/includes.chroot/etc/modprobe.d/"* >/dev/null 2>&1; then
		echo "[quelo-align] ERRORE: blacklist uas nella live (deve stare solo nell'initramfs)" >&2
		err=1
	fi
	local uashook="${LB}/config/includes.chroot/etc/initramfs-tools/hooks/quelo-no-uas"
	if [[ ! -f "${uashook}" ]] || ! grep -q 'blacklist uas' "${uashook}"; then
		echo "[quelo-align] ERRORE: manca hook initramfs quelo-no-uas (blacklist uas solo li')" >&2
		err=1
	fi
	if ! grep -q 'quelo-usb-storage.conf' "${uashook}"; then
		echo "[quelo-align] ERRORE: hook initramfs deve togliere quelo-usb-storage.conf dal DESTDIR" >&2
		err=1
	fi
	local uassbin="${LB}/config/includes.chroot/usr/local/sbin/quelo-uas-after-boot"
	if [[ ! -f "${uassbin}" ]] || ! grep -q 'modprobe uas' "${uassbin}"; then
		echo "[quelo-align] ERRORE: manca quelo-uas-after-boot (carica uas dopo il pivot)" >&2
		err=1
	fi
	if ! grep -q 'ID_USB_VENDOR_ID' "${uassbin}" 2>/dev/null; then
		echo "[quelo-align] ERRORE: quelo-uas-after-boot senza quirk dinamico sulla chiavetta live" >&2
		err=1
	fi
	local uasunit="${LB}/config/includes.chroot/etc/systemd/system/quelo-uas-after-boot.service"
	if [[ ! -f "${uasunit}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-uas-after-boot.service" >&2
		err=1
	fi
	if [[ "${require_binary}" == "1" && ! -f "${bin}" ]]; then
		echo "[quelo-align] ERRORE: manca config/binary (allineamento impossibile)" >&2
		err=1
	fi
	if [[ -f "${bin}" ]]; then
		grep -Fx "LB_BOOTAPPEND_LIVE=\"${QUELO_BOOTAPPEND_LIVE}\"" "${bin}" >/dev/null || {
			echo "[quelo-align] ERRORE: LB_BOOTAPPEND_LIVE non coincide con quelo-live-params.sh" >&2
			err=1
		}
		grep -Fx "LB_BOOTAPPEND_LIVE_FAILSAFE=\"${QUELO_BOOTAPPEND_FAILSAFE}\"" "${bin}" >/dev/null || {
			echo "[quelo-align] ERRORE: LB_BOOTAPPEND_LIVE_FAILSAFE non coincide con quelo-live-params.sh" >&2
			err=1
		}
		grep -Fx "LB_ISO_VOLUME=\"${QUELO_ISO_VOLUME}\"" "${bin}" >/dev/null || {
			echo "[quelo-align] ERRORE: ISO volume non allineato a VERSION (${QUELO_ISO_VOLUME})" >&2
			err=1
		}
	fi
	if grep -REl '^(firmware-linux|firmware-linux-nonfree|firmware-amd-graphics|firmware-intel-graphics|firmware-nvidia-graphics)[[:space:]]*$' \
		"${LB}/config/package-lists" --include='*.list.chroot' >/dev/null 2>&1; then
		echo "[quelo-align] ERRORE: firmware GPU/meta in package-lists" >&2
		err=1
	fi
	local partlib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-partition-lib.sh"
	local parttui="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-partition-tui.sh"
	if [[ ! -f "${partlib}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-partition-lib.sh" >&2
		err=1
	else
		grep -q 'quelo_part_fs_resize' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib senza quelo_part_fs_resize (motore resize)" >&2
			err=1
		}
		grep -q 'quelo_part_resolve_resize' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib senza quelo_part_resolve_resize" >&2
			err=1
		}
		grep -qE '^[[:space:]]*resize\)' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib senza op resize in quelo_part_apply_ops" >&2
			err=1
		}
		grep -q 'quelo_part_move_data' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib senza quelo_part_move_data (motore move)" >&2
			err=1
		}
		grep -q 'quelo_part_resolve_move' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib senza quelo_part_resolve_move" >&2
			err=1
		}
		grep -qE '^[[:space:]]*move\)' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib senza op move in quelo_part_apply_ops" >&2
			err=1
		}
		grep -q 'move-use-fsync' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib move senza --move-use-fsync" >&2
			err=1
		}
		grep -q 'exfat-resize' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib resize exFAT senza exfat-resize (grow)" >&2
			err=1
		}
		grep -q 'quelo_part_human_bytes_dec2' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib senza quelo_part_human_bytes_dec2 (resize 2 decimali)" >&2
			err=1
		}
		grep -q 'quelo_part_size_parse_dec' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib senza quelo_part_size_parse_dec (input desiderata decimale)" >&2
			err=1
		}
		grep -q 'quelo_part_fs_used' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib senza quelo_part_fs_used (occupato per controllo riduzione)" >&2
			err=1
		}
		grep -q 'dumpe2fs' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib fs_used senza dumpe2fs (ext4)" >&2
			err=1
		}
		grep -q 'ntfsresize -i' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib fs_used senza ntfsresize -i (ntfs)" >&2
			err=1
		}
		# Il dirty flag NTFS va pulito DOPO ntfsresize (che lo lascia SEMPRE
		# settato), non prima, e con esito loggato. Il vecchio pattern "prima,
		# in silenzio" lasciava il volume non montabile da ntfs3/udisks (caja).
		grep -q 'ntfsfix -d "${node}" 2>&1' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib resize ntfs senza ntfsfix -d (clear dirty) loggato dopo ntfsresize" >&2
			err=1
		}
		if grep -q 'ntfsfix -d "${node}" </dev/null >/dev/null 2>&1 || true' "${partlib}"; then
			echo "[quelo-align] ERRORE: partition-lib resize ntfs pulisce il dirty PRIMA di ntfsresize e in silenzio (volume non montabile)" >&2
			err=1
		fi
		# L'esito di fs_resize va a log con rc+output SEMPRE (successo E fallimento):
		# il vecchio "OK" nudo non lasciava l'output di ntfsresize/resize2fs/fatresize.
		grep -qF 'fs_resize ${node} (${norm} ${dir}): OK rc=0: ${out}' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib fs_resize a successo senza rc+output (deve loggare OK rc=0 + output)" >&2
			err=1
		}
		if grep -qF 'fs_resize ${node} (${norm} ${dir}): OK"' "${partlib}"; then
			echo "[quelo-align] ERRORE: partition-lib fs_resize a successo logga solo OK senza rc+output" >&2
			err=1
		fi
		# FAT: si usa il binario vendored fatresize-quelo (fork 1.0.4 patchato,
		# fs-only) sul node nudo. Il fatresize Debian 1.1.x e' rotto (perde la
		# cifra della partizione + riscrive la tabella con ped_disk_commit) e il
		# vecchio approccio su loop device andava in segfault: entrambi vietati.
		grep -qF 'fatresize-quelo -s "$((newsize * 512))" "${node}"' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib resize fat shrink senza fatresize-quelo sul node" >&2
			err=1
		}
		grep -qF 'fatresize-quelo -s max "${node}"' "${partlib}" || {
			echo "[quelo-align] ERRORE: partition-lib resize fat grow senza fatresize-quelo sul node" >&2
			err=1
		}
		if grep -qF 'fatresize -f' "${partlib}"; then
			echo "[quelo-align] ERRORE: partition-lib resize fat usa ancora fatresize Debian 1.1.x (rotto)" >&2
			err=1
		fi
		if grep -qF 'type -P fatresize >' "${partlib}"; then
			echo "[quelo-align] ERRORE: partition-lib fs_used/resize fat cerca ancora il tool Debian 'fatresize'" >&2
			err=1
		fi
	fi
	local exfatresize="${LB}/config/includes.chroot/usr/local/sbin/exfat-resize"
	if [[ ! -x "${exfatresize}" ]]; then
		echo "[quelo-align] ERRORE: manca/exeguibile usr/local/sbin/exfat-resize (grow exFAT)" >&2
		err=1
	fi
	local fatresizeq="${LB}/config/includes.chroot/usr/local/sbin/fatresize-quelo"
	if [[ ! -x "${fatresizeq}" ]]; then
		echo "[quelo-align] ERRORE: manca/eseguibile usr/local/sbin/fatresize-quelo (resize FAT)" >&2
		err=1
	fi
	if [[ ! -f "${parttui}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-partition-tui.sh" >&2
		err=1
	else
		grep -q 'quelo_part_op_resize' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui senza quelo_part_op_resize" >&2
			err=1
		}
		grep -q '5) quelo_part_op_resize' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui voce [5] non apre Resize" >&2
			err=1
		}
		grep -qF 'T_PT_OP_RESIZE:-Resize partizione' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui senza voce Resize partizione" >&2
			err=1
		}
		grep -q 'resize possibile solo in AUMENTA' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui resize exFAT senza avviso solo AUMENTA" >&2
			err=1
		}
		grep -q '"exFAT"' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui menu fs senza voce exFAT" >&2
			err=1
		}
		grep -q 'BACKUP dei dati' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui resize senza avviso backup su riduzione" >&2
			err=1
		}
		grep -q 'quelo_part_resize_form' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui senza quelo_part_resize_form (pagina resize)" >&2
			err=1
		}
		grep -q 'quelo_part_fs_used' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui resize senza controllo spazio occupato (DIMINUISCE)" >&2
			err=1
		}
		grep -q 'quelo_part_op_move' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui senza quelo_part_op_move" >&2
			err=1
		}
		grep -q '6) quelo_part_op_move' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui voce [6] non apre Sposta" >&2
			err=1
		}
		grep -qF 'T_PT_OP_MOVE:-Sposta partizione' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui senza voce Sposta partizione" >&2
			err=1
		}
		grep -q 'rischiosa' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui move senza avviso rischiosa/backup" >&2
			err=1
		}
		grep -q '4) quelo_part_op_newtable' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui voce [4] non apre Nuova tabella" >&2
			err=1
		}
		grep -q 'a|A) quelo_part_apply' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui tasto A non apre Applica" >&2
			err=1
		}
		grep -qF 'T_PT_L_APPLY:-Applica (scrive su disco)' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui senza riga [A] Applica" >&2
			err=1
		}
		# L'esito dell'APPLICA non usa piu' una pagina intermedia: messaggio BREVE
		# in fondo alla pagina partizioni (verde/rosso) e SEMPRE nel journal
				grep -qF 'QUELO_PART_LAST_MSG="$(quelo_fmt "${T_PT_OK_TABLE' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui esito APPLICA non impostato in QUELO_PART_LAST_MSG" >&2
			err=1
		}
		grep -qF 'logger -t quelo-part "APPLICA ${disk}: ${msg}"' "${parttui}" || {
			echo "[quelo-align] ERRORE: partition-tui esito APPLICA non loggato su journal" >&2
			err=1
		}
	fi
	local footerlib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-footer-lib.sh"
	if [[ ! -f "${footerlib}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-footer-lib.sh (riga di stato TUI)" >&2
		err=1
	else
		grep -q 'quelo-footer-lib.sh' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui non carica quelo-footer-lib.sh" >&2
			err=1
		}
	fi
	local diskslib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-disks-lib.sh"
	if [[ ! -f "${diskslib}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-disks-lib.sh (pagina DISCHI)" >&2
		err=1
	else
		grep -q 'quelo-disks-lib.sh' "${tui}" || {
			echo "[quelo-align] ERRORE: quelo-tui non carica quelo-disks-lib.sh" >&2
			err=1
		}
	fi
	local clonelib="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-clone-lib.sh"
	local clonetui="${LB}/config/includes.chroot/usr/local/lib/quelo-du/quelo-clone-tui.sh"
	if [[ ! -f "${clonelib}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-clone-lib.sh (motore clone)" >&2
		err=1
	else
		grep -q 'quelo_cl_run_save' "${clonelib}" || {
			echo "[quelo-align] ERRORE: clone-lib senza quelo_cl_run_save (motore save immagine reale)" >&2
			err=1
		}
		grep -q 'quelo_cl_run_check' "${clonelib}" || {
			echo "[quelo-align] ERRORE: clone-lib senza quelo_cl_run_check (controllo immagine)" >&2
			err=1
		}
		grep -q 'quelo_cl_run_clone' "${clonelib}" || {
			echo "[quelo-align] ERRORE: clone-lib senza quelo_cl_run_clone (motore disco→disco reale)" >&2
			err=1
		}
		grep -q 'partclone.dd -s' "${clonelib}" || {
			echo "[quelo-align] ERRORE: clone-lib senza partclone.dd -s (raw: partclone.dd NON usa -c/-r/-b)" >&2
			err=1
		}
		if grep -qE 'partclone\.dd[[:space:]]+-[crb]([[:space:]]|$)' "${clonelib}"; then
			echo "[quelo-align] ERRORE: clone-lib usa partclone.dd con -c/-r/-b (non supportati da partclone.dd)" >&2
			err=1
		fi
		if grep -q 'partclone.fat32' "${clonelib}"; then
			echo "[quelo-align] ERRORE: clone-lib usa partclone.fat32 (FAT/ESP va clonata raw partclone.dd)" >&2
			err=1
		fi
		grep -q 'logger -t quelo-clone' "${clonelib}" || {
			echo "[quelo-align] ERRORE: clone-lib senza log esito (logger -t quelo-clone)" >&2
			err=1
		}
		grep -q 'partclone.chkimg' "${clonelib}" || {
			echo "[quelo-align] ERRORE: clone-lib controllo senza partclone.chkimg" >&2
			err=1
		}
		grep -q 'partclone.chkimg -s' "${clonelib}" || {
			echo "[quelo-align] ERRORE: clone-lib controllo senza partclone.chkimg -s (file, non stdin)" >&2
			err=1
		}
		if grep -qE 'partclone\.chkimg -($|[[:space:]])' "${clonelib}"; then
			echo "[quelo-align] ERRORE: clone-lib controllo usa partclone.chkimg da stdin (pipe non supportata per chkimg)" >&2
			err=1
		fi
		grep -q 'sfdisk --dump' "${clonelib}" || {
			echo "[quelo-align] ERRORE: clone-lib save senza sfdisk --dump (tabella partizioni)" >&2
			err=1
		}
		grep -q 'quelo_cl_fs_to_pcl' "${clonelib}" || {
			echo "[quelo-align] ERRORE: clone-lib senza quelo_cl_fs_to_pcl (mapping fs→partclone)" >&2
			err=1
		}
	fi
	if [[ ! -f "${clonetui}" ]]; then
		echo "[quelo-align] ERRORE: manca quelo-clone-tui.sh" >&2
		err=1
	else
		grep -q 'quelo_cl_run_save' "${clonetui}" || {
			echo "[quelo-align] ERRORE: clone-tui ramo di non usa quelo_cl_run_save (save reale)" >&2
			err=1
		}
		grep -q 'QUELO_CL_CHECK' "${clonetui}" || {
			echo "[quelo-align] ERRORE: clone-tui senza opzione Controlla (QUELO_CL_CHECK)" >&2
			err=1
		}
		grep -q 'quelo_cl_run_check' "${clonetui}" || {
			echo "[quelo-align] ERRORE: clone-tui non chiama quelo_cl_run_check" >&2
			err=1
		}
		grep -qF '${T_CL_F_CHECKIMG:-' "${clonetui}" || {
			echo "[quelo-align] ERRORE: clone-tui senza campo Controlla immagine (T_CL_F_CHECKIMG)" >&2
			err=1
		}
		grep -q 'quelo_cl_send_notify_mail' "${clonetui}" || {
			echo "[quelo-align] ERRORE: clone-tui senza quelo_cl_send_notify_mail (avvisi email)" >&2
			err=1
		}
		grep -qF '${T_CL_F_MAIL:-' "${clonetui}" || {
			echo "[quelo-align] ERRORE: clone-tui senza campo Invia avvisi a (T_CL_F_MAIL)" >&2
			err=1
		}
		grep -q 'quelo_cl_run_restore' "${clonetui}" || {
			echo "[quelo-align] ERRORE: clone-tui senza quelo_cl_run_restore (ripristino reale)" >&2
			err=1
		}
		grep -q 'quelo_cl_run_clone' "${clonetui}" || {
			echo "[quelo-align] ERRORE: clone-tui non chiama quelo_cl_run_clone (clone reale)" >&2
			err=1
		}
		grep -q 'partclone.restore' "${clonelib}" || {
			echo "[quelo-align] ERRORE: clone-lib senza partclone.restore (ripristino reale)" >&2
			err=1
		}
	fi
	[[ "${err}" -eq 0 ]] || return 1
	echo "[quelo-align] assert OK (v${QUELO_VERSION} volume=${QUELO_ISO_VOLUME})"
}

quelo_align_overlay() {
	echo "[quelo-align] overlay + wants + chmod (v${QUELO_VERSION})"
	rm -f "${LB}/config/includes.chroot/etc/modprobe.d/quelo-usb-storage.conf"
	quelo_sync_branding
	quelo_write_version_file
	quelo_align_wants
	quelo_scrub_python "${LB}/config/includes.chroot"
	quelo_chmod_scripts "${LB}/config/includes.chroot"
	chmod 755 "${LB}/scripts/"*.sh "${LB}/auto/config" "${LB}/auto/build" "${LB}/auto/clean" 2>/dev/null || true
	chmod 755 "${LB}/config/includes.chroot/usr/local/bin/quelo-tui" 2>/dev/null || true
}

case "${MODE}" in
overlay-only)
	# Usato da SOURCE_CODE/build.sh: prepara sorgenti; cache policy.
	quelo_patch_common_config
	quelo_align_overlay
	quelo_patch_binary_config 0
	quelo_assert 0
	;;
after-config)
	echo "[quelo-align] allineamento obbligatorio dopo lb config (v${QUELO_VERSION})"
	quelo_patch_common_config
	quelo_patch_binary_config 1
	quelo_assert 1
	;;
assert)
	quelo_assert 1
	;;
hash-chroot)
	quelo_chroot_hash
	;;
hash-binary)
	quelo_binary_hash
	;;
all | *)
	echo "[quelo-align] allineamento obbligatorio pre-build (v${QUELO_VERSION})"
	quelo_patch_common_config
	quelo_align_overlay
	quelo_patch_binary_config 0
	quelo_assert 0
	;;
esac
