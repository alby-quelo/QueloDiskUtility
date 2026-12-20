<?php

declare(strict_types=1);

/** Terminale ntwebterm, caricato nell'iframe della pagina TUI. */

define('QDU_APP', 1);

require __DIR__ . '/lib/bootstrap.php';
require __DIR__ . '/lib/terminal.php';

$cfg = load_config();
start_session($cfg);
init_debug($cfg);

require __DIR__ . '/queloconnection-qdu/auth/auth_guard.php';
require __DIR__ . '/queloconnection-qdu/qdu_bridge.php';
require __DIR__ . '/queloconnection-qdu/qdu_lang.php';

$machine = strtolower(trim((string) ($_GET['machine'] ?? '')));
if (!machine_name_valid($machine)) {
    http_response_code(400);
    exit('Nome macchina non valido.');
}

// Token firmato col token del PONTE QDU (non quello del ponte attuale).
[$qduBase, $qduToken] = qdu_bridge_cfg($cfg);
$cfgQdu = $cfg;
$cfgQdu['admin_token'] = $qduToken;
$token = terminal_sign_token($machine, $cfgQdu);

$secure = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')
    || (($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '') === 'https');
$host = $_SERVER['HTTP_HOST'] ?? 'localhost';
$wsUrl = ($secure ? 'wss' : 'ws') . '://' . $host . url('ws/qdu', $cfg);
$cols = (int) ($cfg['qdu_tui_cols'] ?? 170);
$rows = (int) ($cfg['qdu_tui_rows'] ?? 54);
?><!doctype html>
<html lang="it"><head><meta charset="utf-8">
<title>Quelo TUI - <?= h($machine) ?></title>
<style>
html,body{margin:0;background:#000;height:100%;overflow:hidden}
#viewport{position:fixed;inset:0;display:flex;align-items:center;justify-content:center;background:#000;overflow:hidden}
#term{position:relative;overflow:hidden;background:#000}
#term > *{transform:translate(var(--px,0px),var(--py,0px));transform-origin:0 0}
#term .xterm{height:100%}
.xterm-viewport{overflow:hidden !important}
</style>
<link rel="stylesheet" href="queloconnection-qdu/vendor/xterm/xterm.min.css">
</head><body>
<div id="viewport"><div id="term"></div></div>
<script src="queloconnection-qdu/vendor/xterm/xterm.min.js"></script>
<script>
(function () {
  var cols = <?= $cols ?>, rows = <?= $rows ?>;
  var host = document.getElementById('term');
  // Menu della TUI dentro la griglia: col 52, riga 11, 85x36 celle.
  var MENU_COL = 52, MENU_ROW = 8, MENU_W = 85, MENU_H = 36;

  function fontForMenu() {
    var vw = Math.max(300, window.innerWidth), vh = Math.max(200, window.innerHeight);
    var s = Math.floor(Math.min(vw / (MENU_W * 0.60), vh / (MENU_H * 1.20)));
    if (s < 8) { s = 8; }
    if (s > 28) { s = 28; }
    return s;
  }

  // Dimensioni della cassa PRIMA di open(): xterm non disegna in un box 0x0.
  var f0 = fontForMenu();
  host.style.width = Math.round(MENU_W * 0.60 * f0) + 'px';
  host.style.height = Math.round(MENU_H * 1.20 * f0) + 'px';

  var term = new Terminal({
    cols: cols, rows: rows,
    fontSize: fontForMenu(),
    fontFamily: 'Menlo, Monaco, "Courier New", monospace',
    cursorBlink: true,
    scrollback: 1000,
    // Palette a 16 colori della console Linux del ferro: il "nero" ANSI e'
    // #000000 (in xterm.js il default e' #2e3436 -> il grigio che si vedeva).
    theme: {
      background: '#000000', foreground: '#aaaaaa',
      black: '#000000', red: '#aa0000', green: '#00aa00', yellow: '#aa5500',
      blue: '#0000aa', magenta: '#aa00aa', cyan: '#00aaaa', white: '#aaaaaa',
      brightBlack: '#555555', brightRed: '#ff5555', brightGreen: '#55ff55',
      brightYellow: '#ffff55', brightBlue: '#5555ff', brightMagenta: '#ff55ff',
      brightCyan: '#55ffff', brightWhite: '#ffffff'
    }
  });
  term.open(host);
  term.resize(cols, rows);
  // Focus automatico: senza, dentro l'iframe le frecce/i tasti non arrivano
  // finche' non si clicca col mouse sul terminale.
  function takeFocus() {
    try { window.focus(); term.focus(); } catch (e) {}
  }
  takeFocus();
  setTimeout(takeFocus, 300);
  setTimeout(takeFocus, 1000);
  window.addEventListener('focus', takeFocus);
  document.addEventListener('click', takeFocus);

  function layoutMenu() {
    var f = fontForMenu();
    term.options.fontSize = f;
    var cw = 0.60 * f, ch = 1.20 * f;
    host.style.width = Math.round(MENU_W * cw) + 'px';
    host.style.height = Math.round(MENU_H * ch) + 'px';
    host.style.setProperty('--px', Math.round(-MENU_COL * cw) + 'px');
    host.style.setProperty('--py', Math.round(-MENU_ROW * ch) + 'px');
    if (term.cols !== cols || term.rows !== rows) { term.resize(cols, rows); }
  }
  layoutMenu();
  setTimeout(layoutMenu, 200);
  window.addEventListener('resize', function () {
    layoutMenu();
    setTimeout(layoutMenu, 200);
  });

  window.addEventListener('keydown', function (ev) {
    if (ev.ctrlKey && !ev.altKey && !ev.metaKey && (ev.key === 'w' || ev.key === 'W')) { ev.preventDefault(); }
  }, true);

  function sendResize(ws) {
    if (ws && ws.readyState === WebSocket.OPEN) {
      ws.send(JSON.stringify({ type: 'resize', cols: term.cols, rows: term.rows }));
    }
  }

  var url = <?= json_encode($wsUrl) ?> +
    '?machine=' + encodeURIComponent(<?= json_encode($machine) ?>) +
    '&token=' + encodeURIComponent(<?= json_encode($token) ?>);
  var ws = new WebSocket(url);
  ws.binaryType = 'arraybuffer';
  ws.onopen = function () { sendResize(ws); term.write(String.fromCharCode(27) + '[2J'); takeFocus(); };

  // Filtro OSC 11/111: l'app non deve cambiare il fondo del terminale.
  var ESC = String.fromCharCode(27), BEL = String.fromCharCode(7);
  var dec = new TextDecoder('utf-8');
  var FSTATE = 0, FSEQ = '', FPRE = '';
  function filt(s) {
    var out = '';
    for (var i = 0; i < s.length; i++) {
      var c = s.charAt(i);
      if (FSTATE === 0) {
        if (c === ESC) { FSTATE = 1; } else { out += c; }
      } else if (FSTATE === 1) {
        if (c === ']') { FSTATE = 2; FSEQ = ''; FPRE = ''; }
        else { out += ESC + c; FSTATE = 0; }
      } else if (FSTATE === 2) {
        if (c === BEL) {
          if (FPRE !== '11;' && FPRE !== '111;') { out += ESC + ']' + FSEQ + BEL; }
          FSTATE = 0;
        } else if (c === ESC) {
          FSTATE = 3;
        } else {
          FSEQ += c;
          if (FPRE.indexOf(';') < 0) {
            if (c === ';') { FPRE += ';'; }
            else if (c >= '0' && c <= '9' && FPRE.length < 3) { FPRE += c; }
          }
        }
      } else if (FSTATE === 3) {
        if (c === String.fromCharCode(92)) {
          if (FPRE !== '11;' && FPRE !== '111;') { out += ESC + ']' + FSEQ + ESC + String.fromCharCode(92); }
          FSTATE = 0;
        } else {
          FSEQ += ESC + c;
          FSTATE = 2;
        }
      }
    }
    return out;
  }

  ws.onmessage = function (ev) {
    var s = (typeof ev.data === 'string') ? ev.data : dec.decode(new Uint8Array(ev.data), { stream: true });
    var out = filt(s);
    if (out) { term.write(out); }
  };
  ws.onclose = function () {
    term.write(String.fromCharCode(13) + String.fromCharCode(10) + '[sessione terminata]');
    // Avvisa la pagina TUI che l'host non risponde piu': compare il popup
    // "machine / host disconnesso" con OK per chiudere la scheda.
    try {
      if (window.parent && window.parent !== window) {
        window.parent.postMessage({ type: 'qdu-disconnected', machine: <?= json_encode($machine) ?> }, '*');
      }
    } catch (e) {}
  };
  term.onData(function (data) { if (ws.readyState === WebSocket.OPEN) { ws.send(data); } });
})();
</script>
</body></html>
