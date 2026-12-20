<?php

declare(strict_types=1);

if (!defined('QDU_APP')) {
    http_response_code(404);
    exit;
}

function qdu_page_head(string $title): void
{
    echo '<!doctype html><html lang="' . h(qdu_lang()) . '"><head><meta charset="utf-8">';
    echo '<meta name="viewport" content="width=device-width, initial-scale=1">';
    echo '<title>' . h($title) . '</title><style>';
    echo 'body{font-family:system-ui,sans-serif;background:#0d1117;color:#e6edf3;margin:0;padding:24px}'
       . '.wrap{max-width:85%;margin:0 auto}h1{font-size:22px;margin:0 0 4px}'
       . '.card{background:#161b22;border:1px solid #30363d;border-radius:10px;padding:18px;margin:18px 0}'
       . 'table{width:100%;border-collapse:collapse;font-size:14px}'
       . 'th,td{text-align:left;padding:8px 6px;border-bottom:1px solid #21262d;vertical-align:middle}'
       . 'th{color:#8b949e;font-weight:600}.muted{color:#8b949e}'
       . '.btn{display:inline-block;padding:7px 12px;border:0;border-radius:6px;background:#238636;color:#fff;'
       . 'font-size:13px;cursor:pointer;text-decoration:none}'
       . '.btn-ghost{background:#21262d}.btn-warn{background:#9e6a03}.btn-danger{background:#da3633}'
       . '.btn:disabled,.btn[aria-disabled=true]{opacity:.45;cursor:not-allowed}'
       . '.badge{display:inline-block;padding:2px 8px;border-radius:10px;font-size:12px}'
       . '.b-pending{background:#3d2e00;color:#e3b341}.b-active{background:#12261a;color:#3fb950}'
       . '.b-revoked{background:#3d1d1d;color:#f85149}'
       . '.b-expired{background:#21262d;color:#8b949e}'
       . '.code{font-family:monospace;font-size:22px;letter-spacing:2px;background:#0d1117;'
       . 'border:1px dashed #30363d;border-radius:8px;padding:8px 14px;display:inline-block}'
       . '.ok{background:#12261a;border:1px solid #3fb950;color:#b7f7c8;padding:10px;border-radius:6px;margin:10px 0}'
       . '.err{background:#3d1d1d;border:1px solid #f85149;color:#ffb3b3;padding:10px;border-radius:6px;margin:10px 0}'
       . 'input[type=text]{padding:7px;border-radius:6px;border:1px solid #30363d;background:#0d1117;'
       . 'color:#e6edf3;width:150px}form.inline{display:inline}'
       . 'a{color:#58a6ff}'
       . '.bar{display:flex;align-items:baseline;justify-content:space-between;gap:12px}'
       . '.bar .lang{white-space:nowrap}'
       . '.bar .lang a,.bar .lang strong{font-weight:700}'
       . '</style></head><body><div class="wrap">';
}

function qdu_page_foot(array $cfg): void
{
    [$base] = qdu_bridge_cfg($cfg);
    echo '<p class="muted" style="font-size:12px">' . h(t('footer_bridge', $base)) . '</p>';
    // Elenchi reattivi: ogni 4 s si rilegge qduconnect.php e si sostituisce
    // solo il corpo dei due riquadri (inviti, connessioni) se e' cambiato.
    // Non tocca il campo dove si sta scrivendo (es. password del CONNECT).
    echo '<script>(function(){'
       . 'var busy=false;'
       . 'function typingIn(el){var a=document.activeElement;'
       . 'if(!a){return false;}'
       . 'var t=(a.tagName||"").toUpperCase();'
       . 'if(t!=="INPUT"&&t!=="TEXTAREA"&&t!=="SELECT"){return false;}'
       . 'return !!el&&el.contains(a);}'
       . 'function swap(id,doc){var cur=document.getElementById(id);'
       . 'var nw=doc.getElementById(id);'
       . 'if(!cur||!nw){return;}'
       . 'if(typingIn(cur)){return;}'
       . 'if(cur.innerHTML!==nw.innerHTML){cur.innerHTML=nw.innerHTML;}}'
       . 'function refresh(){if(busy||document.hidden){return;}busy=true;'
       . 'fetch("qduconnect.php",{credentials:"same-origin",cache:"no-store"})'
       . '.then(function(r){return r.ok?r.text():null;})'
       . '.then(function(html){if(!html){return;}'
       . 'var doc=new DOMParser().parseFromString(html,"text/html");'
       . 'swap("qdu-invites-body",doc);'
       . 'swap("qdu-agents-body",doc);})'
       . '.catch(function(){}).then(function(){busy=false;});}'
       . 'setInterval(refresh,4000);'
       . 'setTimeout(refresh,1500);'
       // Il messaggio di conferma verde in alto (.ok) sparisce da solo dopo
       // ~3,5 s invece di restare li' fino al cambio pagina (chiesto da Alby).
       . 'var fl=document.querySelector(".wrap > .ok");'
       . 'if(fl){setTimeout(function(){fl.style.transition="opacity .5s";fl.style.opacity="0";'
       . 'setTimeout(function(){if(fl.parentNode){fl.parentNode.removeChild(fl);}},550);},3500);}'
       . '})();</script>';
    echo '</div></body></html>';
}

function qdu_flash_box(?array $flash): void
{
    if (!is_array($flash) || empty($flash['message'])) {
        return;
    }
    $cls = (($flash['type'] ?? '') === 'ok') ? 'ok' : 'err';
    echo '<div class="' . $cls . '">' . h((string) $flash['message']) . '</div>';
}

function qdu_page_toolbar(string $email): void
{
    echo '<h1>' . t('panel_title') . '</h1>';
    echo '<div class="bar"><span class="muted">' . h(t('access_as', $email)) . ' &middot; ';
    echo '<a href="?logout=1">' . h(t('logout')) . '</a></span>';
    echo '<span class="lang">' . qdu_lang_links() . '</span></div>';
}

function qdu_page_invites(array $invites, string $lastCode): void
{
    echo '<div class="card"><h2 style="font-size:17px;margin:0 0 10px">' . h(t('invites_title')) . '</h2>';
    if ($lastCode !== '') {
        echo '<p>' . h(t('invites_new_code')) . '</p>';
        echo '<p><span class="code">' . h($lastCode) . '</span></p>';
    }
    echo '<form method="post" style="margin:6px 0 14px">';
    echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
    echo '<input type="hidden" name="action" value="invite">';
    echo '<button class="btn" type="submit">' . h(t('invite_new')) . '</button>';
    echo '</form>';

    echo '<div id="qdu-invites-body">';
    if (count($invites) === 0) {
        echo '<p class="muted">' . h(t('invites_none')) . '</p>';
        echo '</div></div>';
        return;
    }
    echo '<table><tr><th>' . h(t('th_code')) . '</th><th>' . h(t('th_created')) . '</th><th>'
       . h(t('th_expires')) . '</th><th>' . h(t('th_status')) . '</th><th></th></tr>';
    // In elenco restano solo gli inviti non usati (in attesa/validi e scaduti):
    // quelli usati li toglie gia' qdu_invites_clean (li cancella dal ponte).
    $now = time();
    foreach ($invites as $inv) {
        $code = (string) ($inv['code'] ?? '');
        $expUtc = (string) ($inv['expires_at'] ?? '');
        $expTs = $expUtc !== '' ? strtotime($expUtc) : false;
        $expired = ($expTs !== false && $expTs <= $now);
        echo '<tr><td class="code" style="font-size:15px">' . h($code) . '</td>';
        echo '<td class="muted">' . h((string) ($inv['created_at'] ?? '')) . '</td>';
        echo '<td class="muted">' . h($expUtc) . '</td>';
        echo '<td>' . ($expired
            ? '<span class="badge b-expired">' . h(t('badge_expired')) . '</span>'
            : '<span class="badge b-pending">' . h(t('badge_active')) . '</span>') . '</td>';
        echo '<td>';
        // Scaduto: non e' piu' valido, si CANCELLA (come gli altri inviti inutili),
        // con la conferma dedicata; gli inviti in attesa restano "annulla".
        $confirmKey = $expired ? 'confirm_delete_expired' : 'confirm_cancel_invite';
        $labelKey = $expired ? 'btn_delete' : 'cancel';
        $btnClass = $expired ? 'btn btn-danger' : 'btn btn-ghost';
        echo '<form class="inline" method="post" onsubmit="return confirm(' . h(json_encode(t($confirmKey, $code), JSON_UNESCAPED_UNICODE)) . ')">';
        echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
        echo '<input type="hidden" name="action" value="invite_cancel">';
        echo '<input type="hidden" name="code" value="' . h($code) . '">';
        echo '<button class="' . $btnClass . '" type="submit">' . h(t($labelKey)) . '</button></form>';
        echo '</td></tr>';
    }
    echo '</table>';
    echo '</div></div>';
}

function qdu_page_agents(array $agents): void
{
    echo '<div class="card"><h2 style="font-size:17px;margin:0 0 10px">' . h(t('agents_title')) . '</h2>';
    echo '<div id="qdu-agents-body">';
    if (count($agents) === 0) {
        echo '<p class="muted">' . h(t('agents_none')) . '</p>';
        echo '</div></div>';
        return;
    }
    echo '<table><tr><th>' . h(t('th_code')) . '</th><th>' . h(t('th_name')) . '</th><th>'
       . h(t('th_host')) . '</th><th>' . h(t('th_status')) . '</th><th>' . h(t('th_online')) . '</th><th>'
       . h(t('th_last')) . '</th><th>' . h(t('th_password')) . '</th><th>' . h(t('th_actions')) . '</th></tr>';
    foreach ($agents as $a) {
        $code = (string) ($a['code'] ?? '');
        $name = (string) ($a['name'] ?? '');
        $status = (string) ($a['status'] ?? '');
        $online = !empty($a['online']);
        $badge = $status === 'active' ? 'b-active' : ($status === 'revoked' ? 'b-revoked' : 'b-pending');

        echo '<tr><td class="code" style="font-size:15px">' . h($code) . '</td>';
        echo '<td>' . ($name !== '' ? h($name) : '<span class="muted">&mdash;</span>') . '</td>';
        echo '<td class="muted">' . h((string) ($a['hostname'] ?? '')) . '</td>';
        echo '<td><span class="badge ' . $badge . '">' . h($status) . '</span></td>';
        echo '<td class="qdu-online" data-code="' . h($code) . '">' . ($online ? '<span class="badge b-active">' . h(t('online')) . '</span>'
                              : '<span class="muted">' . h(t('offline')) . '</span>') . '</td>';
        echo '<td class="muted qdu-last" data-code="' . h($code) . '">' . h((string) ($a['last_seen'] ?? '')) . '</td>';

        // Colonna Password: il campo del CONNETTI. Il form ha un id e il pulsante
        // CONNETTI sta nella colonna Azioni e lo richiama con form="...": cosi'
        // l'intestazione "Azioni" sta sopra i pulsanti e "Password" sopra il campo.
        $cfId = 'qdu-cf-' . $code;
        echo '<td>';
        if ($status === 'active' && $name !== '' && $online) {
            // Scheda aperta da script (window.open): cosi' window.close() e' permesso
            // anche dove il browser lo vieta per le schede target="_blank".
            echo '<form class="inline" id="' . h($cfId) . '" method="post" target="quelo_tui" action="qduconnect.php" onsubmit="window.open(\'about:blank\',\'quelo_tui\');">';
            echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
            echo '<input type="hidden" name="action" value="connect">';
            echo '<input type="hidden" name="code" value="' . h($code) . '">';
            echo '<input type="hidden" name="machine" value="' . h($name) . '">';
            echo '<input type="password" name="password" placeholder="' . h(t('placeholder_password')) . '" autocomplete="off" required style="width:130px">';
            echo '</form>';
        }
        echo '</td>';

        echo '<td>';

        if ($status === 'pending') {
            echo '<form class="inline" method="post">';
            echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
            echo '<input type="hidden" name="action" value="approve">';
            echo '<input type="hidden" name="code" value="' . h($code) . '">';
            echo '<input type="text" name="name" placeholder="' . h(t('placeholder_name')) . '" required>';
            echo ' <button class="btn" type="submit">' . h(t('btn_approve')) . '</button></form>';
        }

        if ($status === 'active' && $name !== '') {
            if ($online) {
                // Il pulsante sta qui (colonna Azioni) ma invia il form della
                // colonna Password (form="id").
                echo '<button class="btn" type="submit" form="' . h($cfId) . '">' . h(t('btn_connect')) . '</button> ';
            } else {
                echo '<span class="btn" aria-disabled="true">' . h(t('btn_connect')) . '</span> ';
            }
            echo '<form class="inline" method="post" onsubmit="return confirm(' . h(json_encode(t('confirm_detach', $name), JSON_UNESCAPED_UNICODE)) . ')">';
            echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
            echo '<input type="hidden" name="action" value="detach">';
            echo '<input type="hidden" name="code" value="' . h($code) . '">';
            echo '<input type="hidden" name="name" value="' . h($name) . '">';
            echo '<button class="btn btn-ghost" type="submit" title="' . h(t('hint_disconnect')) . '">' . h(t('btn_disconnect')) . '</button></form> ';
            echo '<form class="inline" method="post" onsubmit="return confirm(' . h(json_encode(t('confirm_revoke', $name), JSON_UNESCAPED_UNICODE)) . ')">';
            echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
            echo '<input type="hidden" name="action" value="revoke">';
            echo '<input type="hidden" name="name" value="' . h($name) . '">';
            echo '<button class="btn btn-warn" type="submit">' . h(t('btn_revoke')) . '</button></form> ';
        }

        echo '<form class="inline" method="post" onsubmit="return confirm(' . h(json_encode(t('confirm_delete', $code), JSON_UNESCAPED_UNICODE)) . ')">';
        echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
        echo '<input type="hidden" name="action" value="delete">';
        echo '<input type="hidden" name="code" value="' . h($code) . '">';
        echo '<button class="btn btn-danger" type="submit">' . h(t('btn_delete')) . '</button></form>';

        echo '</td></tr>';
    }
    echo '</table>';
    echo '</div></div>';
}
