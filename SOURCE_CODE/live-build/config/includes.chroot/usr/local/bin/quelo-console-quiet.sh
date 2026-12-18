#!/bin/bash
# Silenzia messaggi kernel/console per menu TUI.

QUELO_CONSOLE_QUIET_PRINTK_FILE=/run/quelo-console-printk-saved
QUELO_CONSOLE_QUIET_ACTIVE_FILE=/run/quelo-console-quiet-active
QUELO_CONSOLE_QUIET_SHELL_PRINTK='7 4 1 7'
QUELO_CONSOLE_QUIET_MENU_PRINTK='1 4 1 1'

# /dev/tty esiste come nodo ma non e' apribile quando il processo non ha un
# terminale di controllo (ExecStartPre di un servizio, prima che il TTY sia
# assegnato). In quel caso il redirect '< /dev/tty' fa fallire bash stesso, e
# il '|| true' del comando non lo copre: l'errore «Device o indirizzo non
# esistente» finiva nel journal a ogni avvio.
#
# Due accorgimenti: l'apertura si prova dentro una subshell, cosi' un
# fallimento resta in quella e non tocca bash principale; e setterm resta in
# una subshell per lo stesso motivo. Su un tty vero il comportamento non
# cambia.
quelo_console_tty_usable() {
  [[ -c /dev/tty ]] || return 1
  local rc=0
  # Le ridirezioni girano in una subshell: se /dev/tty non e' apribile, muore
  # la subshell con un errore che qui viene inghiottito, non bash principale.
  ( : </dev/tty ) >/dev/null 2>&1 || rc=1
  [[ "${rc}" -eq 0 ]] || return 1
  ( : >/dev/tty ) >/dev/null 2>&1 || return 1
  return 0
}

# setterm con il tty, dentro una subshell: se il tty non e' apribile fallisce
# in silenzio e non porta giu' lo script (che gira in ExecStartPre).
quelo_console_setterm() {
  local onoff="$1"
  quelo_console_tty_usable || return 0
  ( setterm -msg "${onoff}" </dev/tty >/dev/tty ) >/dev/null 2>&1 \
    || ( setterm --msg "${onoff}" </dev/tty >/dev/tty ) >/dev/null 2>&1 \
    || true
}

quelo_console_quiet_on() {
  if [[ -r /proc/sys/kernel/printk && ! -f "${QUELO_CONSOLE_QUIET_PRINTK_FILE}" ]]; then
    cat /proc/sys/kernel/printk >"${QUELO_CONSOLE_QUIET_PRINTK_FILE}" 2>/dev/null || true
  fi
  if [[ -w /proc/sys/kernel/printk ]]; then
    echo "${QUELO_CONSOLE_QUIET_MENU_PRINTK}" >/proc/sys/kernel/printk 2>/dev/null || true
  fi
  if [[ ! -f "${QUELO_CONSOLE_QUIET_ACTIVE_FILE}" ]] && command -v setterm >/dev/null 2>&1; then
    if quelo_console_tty_usable; then
      quelo_console_setterm off
      : >"${QUELO_CONSOLE_QUIET_ACTIVE_FILE}"
    fi
  fi
}

quelo_console_quiet_off() {
  if command -v setterm >/dev/null 2>&1; then
    quelo_console_setterm on
  fi
  if [[ -f "${QUELO_CONSOLE_QUIET_ACTIVE_FILE}" ]]; then
    rm -f "${QUELO_CONSOLE_QUIET_ACTIVE_FILE}"
  fi
  if [[ -w /proc/sys/kernel/printk ]]; then
    echo "${QUELO_CONSOLE_QUIET_SHELL_PRINTK}" >/proc/sys/kernel/printk 2>/dev/null || true
  fi
  rm -f "${QUELO_CONSOLE_QUIET_PRINTK_FILE}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  case "${1:-}" in
    on) quelo_console_quiet_on ;;
    off) quelo_console_quiet_off ;;
  esac
fi
