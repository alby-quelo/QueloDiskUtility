# Branding Quelo Disk Utility

- `logo-menu.png` — **1024×768**, sfondo framebuffer TUI (REGOLA 13: UI solo nella zona nera)
- `logo-boot.png` — **1024×768**, Quelo a sinistra + nero opaco (boot, prima della TUI)
- In GRUB il menu usa **800×600** (stessa immagine ridimensionata)

## Margini UI (tarati)

Sorgente unica: `ui-layout.conf`

| Zona | @ 1024×768 | GRUB @ 800×600 | TUI (char 8×16) |
|------|------------|----------------|-----------------|
| Sinistra (dopo logo Quelo) | 224 px | 175 px | LEFT=28 |
| Alto (sotto motto) | 176 px | 137 px | TOP=11 |
| Destra | 1008 px | — | RIGHT=2 |
| Basso (sopra dischi) | 544 px | — | BOTTOM=14 |

## Ricalibrazione con logo reale

Quando `logo-menu.png` è presente:

```bash
python3 calibrate-layout.py logo-menu.png --write
./../live-build/scripts/apply-ui-layout-grub.sh
```

Poi verifica visivamente su hardware reale.
