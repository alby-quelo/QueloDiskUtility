# Quelo Disk Utility — Regole di navigazione della TUI / TUI navigation rules

[Italiano](#italiano) · [English](#english)

<a id="italiano"></a>
## Italiano

In **ogni** menu, lista, pausa, conferma, wizard (rete, email, dischi, …):

| Tasto | Significato | Mai altro |
|-------|-------------|-----------|
| **ESC** | Indietro di **un** livello | Non menu, non conferma |
| **M** | **Menu principale** (RETE / dischi / shell / riavvia / spegni) | Non indietro, non “continua” |
| **I** | **Informazioni di sistema** (pagina INFO), da qualunque pagina | Non Intro, non menu |
| **Invio** | Conferma / continua | — |
| **Su / Giù** | Navigano SEMPRE e solo loro (liste, menu, schermate) | Non cambiano valori |
| **Sinistra / Destra** | Cambiano SEMPRE il contenuto/valore/opzione | Mai navigazione; se la riga non ha contenuto da cambiare, non fanno nulla |

**Menu con tasti misti (numeri + lettere):** prima le voci **1…N**, poi **0** in coda; poi lettere/separatori **nell'ordine passato** (es. H, ----, TIMESTAMP). I numeri sono riordinati in `quelo_tui_menu_pick`.

**Layout zona menu (uniforme):** titolo → contenuto → (1 riga vuota) → status/input (giallo se busy, **subito sotto il contenuto**) → legenda fissa in basso (`quelo_put_legend`). Mai in basso vicino alla legenda se c'è spazio. Usare `quelo_status_set_after_content` dopo il disegno del contenuto.

**Messaggi: MAI troncati.** Un messaggio più lungo della larghezza della TUI **va a capo da solo**, e le sequenze `\n` scritte nei testi diventano **veri a capo**. Le funzioni `quelo_pause_*` di `quelo-tui` usano `quelo_pause_wrap_lines`: le righe che ci stanno restano identiche (spazi compresi), si spezzano solo quelle che superano la larghezza.

### Divieti assoluti

1. `quelo_nav_from_pause_rc $? && return $?` — dopo la funzione `$?` è 0 → **M/ESC morti**
2. `comando; || return 0` se `comando` può restituire **3** (menu) — **M diventa “ok/continua”**
3. Trattare qualsiasi `dest` non vuoto come `return 1` **senza** controllare prima `menu`
4. Inventare mapping diversi per sottomenu nuovi
5. `up|left)` / `down|right)` — Sinistra/Destra usate come alias di navigazione: **vietato** (l'assert lo blocca)

### Uso obbligatorio

- Dopo pause: `quelo_return_if_nav $? || return $?`
- Dopo list/menu pick: `dest="$(quelo_nav_pick …)"` poi se `menu` → return 3 / `echo menu`; se `back` → return 1 / `echo back`
- Dopo nested che può dare 3: salvare `rc=$?`, poi `[[ rc -eq 3 ]] && return 3` **prima** di qualsiasi `return 0`

### Assert

`quelo-align-source.sh` deve **fallire** se ricompare uno dei pattern vietati.

L'assert vieta anche `up|left` e `down|right` in `usr/local/bin`, `usr/local/lib/quelo-du`, `usr/local/sbin`: naviga SOLO Su/Giù.

<a id="english"></a>
## English

In **every** menu, list, prompt, confirmation and wizard (network, email, disks, …):

| Key | Meaning | Never anything else |
|-----|---------|---------------------|
| **ESC** | Back **one** level | Not main menu, not confirm |
| **M** | **Main menu** (NETWORK / disks / shell / reboot / power off) | Not back, not “continue” |
| **I** | **System information** (INFO page), from any page | Not Intro, not menu |
| **Enter** | Confirm / continue | — |
| **Up / Down** | ALWAYS and ONLY they navigate (lists, menus, screens) | Never change values |
| **Left / Right** | ALWAYS change the content/value/option | Never navigate; if the row has nothing to change, they do nothing |

**Mixed keys (numbers + letters) menus:** first the **1…N** entries, then **0** at the end; then letters/separators **in the order given** (e.g. H, ----, TIMESTAMP). Numbers are reordered in `quelo_tui_menu_pick`.

**Menu layout (uniform):** title → content → (1 blank line) → status/input (yellow when busy, **right below the content**) → fixed legend at the bottom (`quelo_put_legend`). Never at the bottom near the legend if there is room. Call `quelo_status_set_after_content` after drawing the content.

**Messages: NEVER truncated.** A message longer than the TUI width **wraps by itself**, and `\n` sequences in the text become **real line breaks**. The `quelo_pause_*` functions in `quelo-tui` use `quelo_pause_wrap_lines`: lines that fit stay identical (spaces included); only longer lines are split.

### Absolute prohibitions

1. `quelo_nav_from_pause_rc $? && return $?` — after the function `$?` is 0 → **M/ESC dead**
2. `comando; || return 0` if `comando` can return **3** (menu) — **M becomes “ok/continue”**
3. Treating any non-empty `dest` as `return 1` **without** checking `menu` first
4. Inventing different mappings for new submenus
5. `up|left)` / `down|right)` — Left/Right used as navigation aliases: **forbidden** (the assert blocks it)

### Mandatory usage

- After prompts: `quelo_return_if_nav $? || return $?`
- After list/menu pick: `dest="$(quelo_nav_pick …)"` then if `menu` → return 3 / `echo menu`; if `back` → return 1 / `echo back`
- After nested calls that can return 3: save `rc=$?`, then `[[ rc -eq 3 ]] && return 3` **before** any `return 0`

### Assert

`quelo-align-source.sh` must **fail** if any forbidden pattern reappears.

The assert also forbids `up|left` and `down|right` in `usr/local/bin`, `usr/local/lib/quelo-du`, `usr/local/sbin`: ONLY Up/Down navigate.
