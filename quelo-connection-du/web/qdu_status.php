<?php

declare(strict_types=1);

/** Stato agenti QDU in JSON per l'aggiornamento live del pannello (polling). */

define('QDU_APP', 1);

require __DIR__ . '/lib/bootstrap.php';

$cfg = load_config();
start_session($cfg);
init_debug($cfg);

require __DIR__ . '/queloconnection-qdu/auth/auth_guard.php';
require __DIR__ . '/queloconnection-qdu/qdu_bridge.php';

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');

[$st, $agents, $err] = qdu_agents($cfg);
if ($err !== null || !is_array($agents)) {
    http_response_code(502);
    echo json_encode(['ok' => false, 'error' => $err ?? 'risposta non valida'], JSON_UNESCAPED_UNICODE);
    exit;
}

$out = [];
foreach ($agents as $a) {
    if (!is_array($a)) {
        continue;
    }
    $out[] = [
        'code' => (string) ($a['code'] ?? ''),
        'name' => (string) ($a['name'] ?? ''),
        'status' => (string) ($a['status'] ?? ''),
        'online' => !empty($a['online']),
        'last_seen' => (string) ($a['last_seen'] ?? ''),
    ];
}
echo json_encode(['ok' => true, 'agents' => $out], JSON_UNESCAPED_UNICODE);
