#!/bin/bash
# GRUB @ 800x600: splash.png + live-theme/theme.txt (percentuali).
set -euo pipefail

ASSETS="$(cd "$(dirname "$0")/../../assets/branding" && pwd)"
LB="$(cd "$(dirname "$0")/.." && pwd)"
GRUB_PC="${LB}/config/bootloaders/grub-pc"
LOGO="${ASSETS}/logo-menu.png"
SPLASH="${GRUB_PC}/splash.png"
THEME_SRC="${GRUB_PC}/live-theme/theme.txt"
THEME_DST="${GRUB_PC}/live-theme/theme.txt"

if [[ ! -f "${LOGO}" ]]; then
  echo "[quelo] ERRORE: logo mancante: ${LOGO}" >&2
  exit 1
fi

mkdir -p "${GRUB_PC}/live-theme"

scale_splash() {
  local src="$1" dst="$2"
  if python3 - "${src}" "${dst}" <<'PY'
import sys
from pathlib import Path
try:
    from PIL import Image
except ImportError:
    sys.exit(2)
src, dst = sys.argv[1:3]
img = Image.open(src).convert("RGB")
img = img.resize((800, 600), Image.Resampling.LANCZOS)
Path(dst).parent.mkdir(parents=True, exist_ok=True)
img.save(dst)
PY
  then
    return 0
  fi
  if command -v convert >/dev/null 2>&1; then
    convert "${src}" -resize 800x600! "${dst}"
    return 0
  fi
  if command -v ffmpeg >/dev/null 2>&1; then
    ffmpeg -y -loglevel error -i "${src}" -vf "scale=800:600" "${dst}"
    return 0
  fi
  echo "[quelo] ERRORE: serve python3-pil, imagemagick o ffmpeg per splash GRUB" >&2
  return 1
}

scale_splash "${LOGO}" "${SPLASH}"

echo "[quelo] GRUB splash -> ${SPLASH} (800x600)"
echo "[quelo] GRUB theme -> ${THEME_DST}"
