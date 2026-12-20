#!/bin/sh
# Avvia Quelo Remote Client dalla cartella dello script.
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec python3 "$DIR/quelo-remote-gui.py" "$@"
