#!/bin/bash
# Smonta mount residui live-build su chroot (proc/sys/dev: target is busy).
set -uo pipefail

LB="$(cd "$(dirname "$0")/.." && pwd)"
CHROOT="${LB}/chroot"

[[ -d "${CHROOT}" ]] || exit 0

if [[ "$(id -u)" -ne 0 ]]; then
  echo "[quelo] serve root per release mount chroot" >&2
  exit 1
fi

# rg/Cursor su chroot/proc|sys blocca umount live-build
kill_chroot_blockers() {
  local pid mp
  for mp in "${CHROOT}/proc" "${CHROOT}/sys" "${CHROOT}/dev"; do
  [[ -d "${mp}" ]] || continue
  fuser -vm "${mp}" 2>/dev/null | awk '/^[[:space:]]*[0-9]/ {print $2}' | while read -r pid; do
    [[ -n "${pid}" && "${pid}" =~ ^[0-9]+$ ]] || continue
    kill -TERM "${pid}" 2>/dev/null || true
  done
  done
  sleep 0.5
}

if [[ -x /usr/bin/umount ]]; then
	REAL=/usr/bin/umount
elif [[ -x /bin/umount ]]; then
	REAL=/bin/umount
else
	exit 127
fi

release_one() {
  local mp="$1"
  mountpoint -q "${mp}" 2>/dev/null || return 0
  fuser -km "${mp}" 2>/dev/null || true
  sleep 0.3
  "${REAL}" -l "${mp}" 2>/dev/null || "${REAL}" -f "${mp}" 2>/dev/null || true
}

kill_chroot_blockers

for mp in \
  "${CHROOT}/proc" \
  "${CHROOT}/sys" \
  "${CHROOT}/dev/pts" \
  "${CHROOT}/dev" \
  "${CHROOT}/run"
do
  release_one "${mp}"
done

for _ in 1 2 3; do
  changed=0
  while IFS= read -r mp; do
    release_one "${mp}" && changed=1
  done < <(mount | awk -v p="${CHROOT}" '$3 ~ "^"p {print $3}' | sort -r)
  [[ "${changed}" -eq 0 ]] && break
  sleep 0.2
done

echo "[quelo] chroot mount release completato."
