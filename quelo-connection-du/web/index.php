<?php

declare(strict_types=1);

/**
 * Quelo Connection DU - pagina iniziale.
 *
 * Volutamente SOTTILE: fa da ingresso. Setup iniziale, codice via email,
 * login e sessione vivono nei moduli sotto web/queloconnection-qdu/auth/.
 */

// ---------------------------------------------------------------------------
// FULL DEBUG (installazione nuova, richiesto da Alby il 13 dic 2026).
// Errori e warning SEMPRE visibili a schermo e scritti in web/logs/.
// Quando il pannello sara' stabile: mettere false.
// ---------------------------------------------------------------------------
const QDU_FULL_DEBUG = true;

if (QDU_FULL_DEBUG) {
    error_reporting(E_ALL);
    ini_set('display_errors', '1');
    ini_set('display_startup_errors', '1');
}

define('QDU_APP', 1);

require __DIR__ . '/lib/bootstrap.php';

$cfg = load_config();
if (QDU_FULL_DEBUG) {
    // Attiva anche il debug del pannello: log in web/logs/, handler degli
    // errori e pagina d'errore con i dettagli.
    $cfg['debug'] = true;
}

start_session($cfg);
init_debug($cfg);

require __DIR__ . '/queloconnection-qdu/auth/auth.php';
