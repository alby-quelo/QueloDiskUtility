<?php

declare(strict_types=1);

/** Pagina TUI a tre riquadri: Quelo (sinistra), motto (alto), terminale (resto). */

define('QDU_APP', 1);

require __DIR__ . '/lib/bootstrap.php';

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

// Hostname della macchina (colonna Host del pannello) per il popup di
// disconnessione: "nome / hostname". Se l'API non risponde resta il nome.
$hostname = '';
[$sa, $agents] = qdu_agents($cfg);
if (is_array($agents)) {
    foreach ($agents as $a) {
        if (is_array($a) && strtolower((string) ($a['name'] ?? '')) === $machine) {
            $hostname = (string) ($a['hostname'] ?? '');
            break;
        }
    }
}
if ($hostname === '') {
    $hostname = $machine;
}
?><!doctype html>
<html lang="it"><head><meta charset="utf-8">
<title>Quelo TUI - <?= h($machine) ?></title>
<style>
html,body{margin:0;height:100%;background:#000;color:#e6edf3;overflow:hidden;font-family:system-ui,sans-serif}
#shell{position:fixed;inset:0;display:grid;grid-template-columns:calc(100vh * 255 / 813) 1fr;grid-template-rows:calc(100vh * 151 / 813 - 10px) 1fr;grid-template-areas:"left top" "left term"}
#left{grid-area:left;overflow:hidden}
#left img{display:block;width:100%;height:100%}
#top{grid-area:top;overflow:hidden}
#top img{display:block;height:100%;width:auto}
#term{grid-area:term}
#term iframe{display:block;position:relative;left:-12px;width:calc(100% + 12px);height:100%;border:0;background:#000}
#bar{position:fixed;right:10px;top:6px;z-index:10;display:flex;gap:10px;align-items:center;padding:3px 8px;background:rgba(0,0,0,.55);border:1px solid #30363d;border-radius:6px;font-size:12px;color:#8b949e}
.link{color:#58a6ff;text-decoration:none}
#disc{position:fixed;inset:0;z-index:50;display:flex;align-items:center;justify-content:center;background:rgba(0,0,0,.72)}
#disc[hidden]{display:none}
#discbox{background:#161b22;border:1px solid #30363d;border-radius:10px;padding:26px 30px;text-align:center;color:#e6edf3;font-size:20px;box-shadow:0 8px 30px rgba(0,0,0,.6)}
#discok{margin-top:18px;font-size:16px;padding:8px 26px;cursor:pointer;background:#238636;color:#fff;border:0;border-radius:6px}
#discok:hover{background:#2ea043}
#discmsg{margin-top:6px;font-size:14px;color:#8b949e}
</style></head><body>
<div id="shell">
  <div id="left"><img src="queloconnection-qdu/branding/left_quelo.png" alt=""></div>
  <div id="top"><img src="queloconnection-qdu/branding/top_motto.png" alt=""></div>
  <div id="term"><iframe src="qdu_term.php?machine=<?= rawurlencode($machine) ?>" title="Quelo TUI"></iframe></div>
</div>
<div id="bar"><strong style="color:#e6edf3">Quelo TUI &middot; <?= h($machine) ?></strong>
<a class="link" href="#" onclick="window.close();return false;"><?= h(t('tui_close')) ?></a></div>
<div id="disc" hidden>
  <div id="discbox">
    <div id="disctext"><?= h($machine) ?> / <?= h($hostname) ?></div>
    <div id="discmsg"><?= h(t('tui_host_down')) ?></div>
    <button id="discok" type="button"><?= h(t('btn_ok')) ?></button>
  </div>
</div>
<script>
// Dà il focus all'iframe del terminale all'apertura, cosi' i tasti arrivano
// subito senza dover cliccare col mouse.
window.addEventListener('load', function () {
  var f = document.querySelector('#term iframe');
  if (f) { try { f.focus(); } catch (e) {} }
});
// Host disconnesso (ferro spento/sessione caduta): l'iframe del terminale
// avvisa con postMessage; si mostra il popup e OK chiude la scheda.
(function () {
  var disc = document.getElementById('disc');
  var ok = document.getElementById('discok');
  function closeTab() {
    try { window.close(); } catch (e) {}
    setTimeout(function () {
      try { window.open('', '_self'); window.close(); } catch (e) {}
    }, 120);
    setTimeout(function () {
      // Ultima risorsa se il browser vieta window.close(): niente TUI congelata.
      try { location.replace('about:blank'); } catch (e) {}
    }, 450);
  }
  function showDisc() {
    if (!disc) { return; }
    disc.hidden = false;
    try { ok.focus(); } catch (e) {}
  }
  if (ok) { ok.addEventListener('click', closeTab); }
  window.addEventListener('message', function (ev) {
    if (ev && ev.data && ev.data.type === 'qdu-disconnected') { showDisc(); }
  });
})();
</script>
</body></html>
