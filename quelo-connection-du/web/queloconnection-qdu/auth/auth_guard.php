<?php

declare(strict_types=1);

if (!defined('QDU_APP')) {
    http_response_code(404);
    exit;
}

/** @var array $cfg  definita dalla pagina che include questo file */

// Esci: qduconnect.php?logout=1
if (isset($_GET['logout'])) {
    $_SESSION = [];
    if (session_status() === PHP_SESSION_ACTIVE) {
        session_destroy();
    }
    redirect('index.php', $cfg);
}

if (empty($_SESSION['qdu_ok'])) {
    redirect('index.php', $cfg);
}
