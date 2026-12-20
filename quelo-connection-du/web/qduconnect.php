<?php

declare(strict_types=1);

/** Quelo Connection DU - pagina principale (solo connessioni QDU). */

define('QDU_APP', 1);

require __DIR__ . '/lib/bootstrap.php';

$cfg = load_config();
start_session($cfg);
init_debug($cfg);

require __DIR__ . '/queloconnection-qdu/auth/auth_guard.php';
require __DIR__ . '/queloconnection-qdu/qdu_bridge.php';
require __DIR__ . '/queloconnection-qdu/qdu_lang.php';
require __DIR__ . '/queloconnection-qdu/qdu_page.php';

// Switch lingua: ?lang=it|en (resta in sessione).
if (isset($_GET['lang'])) {
    qdu_lang_set((string) $_GET['lang']);
    redirect('qduconnect.php', $cfg);
}

$qdu_email = (string) ($_SESSION['qdu_email'] ?? '');
$qdu_last_code = '';
if (isset($_SESSION['qdu_last_invite'])) {
    $qdu_last_code = (string) $_SESSION['qdu_last_invite'];
    unset($_SESSION['qdu_last_invite']);
}

// --- Azioni (POST con CSRF, poi redirect: niente doppio invio con F5) --------
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    verify_csrf();
    $action = (string) ($_POST['action'] ?? '');
    $err = null;
    $okMsg = null;

    switch ($action) {
        case 'invite':
            [$st, $data, $err] = qdu_invite_create($cfg);
            if ($err === null) {
                $code = is_array($data) ? (string) ($data['code'] ?? '') : '';
                if ($code === '') {
                    $err = t('err_no_code');
                } else {
                    $_SESSION['qdu_last_invite'] = $code;
                    $okMsg = t('flash_invite_created', $code);
                }
            }
            break;

        case 'invite_cancel':
            $code = strtoupper(trim((string) ($_POST['code'] ?? '')));
            if ($code === '') {
                $err = t('err_code_missing');
            } else {
                [$st, $data, $err] = qdu_invite_cancel($cfg, $code);
                if ($err === null) {
                    $okMsg = t('flash_invite_deleted', $code);
                }
            }
            break;

        case 'approve':
            $code = strtoupper(trim((string) ($_POST['code'] ?? '')));
            $name = strtolower(trim((string) ($_POST['name'] ?? '')));
            if ($code === '') {
                $err = t('err_code_missing');
            } elseif (!machine_name_valid($name)) {
                $err = t('err_name_invalid');
            } else {
                [$st, $data, $err] = qdu_approve($cfg, $code, $name);
                if ($err === null) {
                    $okMsg = t('flash_approved', $name);
                }
            }
            break;

        case 'revoke':
            $name = strtolower(trim((string) ($_POST['name'] ?? '')));
            if (!machine_name_valid($name)) {
                $err = t('err_name_invalid');
            } else {
                [$st, $data, $err] = qdu_revoke($cfg, $name);
                if ($err === null) {
                    $okMsg = t('flash_revoked', $name);
                }
            }
            break;

        case 'delete':
            $code = strtoupper(trim((string) ($_POST['code'] ?? '')));
            if ($code === '') {
                $err = t('err_code_missing');
            } else {
                [$st, $data, $err] = qdu_delete($cfg, $code);
                if ($err === null) {
                    $okMsg = t('flash_deleted', $code);
                }
            }
            break;

        case 'connect':
            $code = strtoupper(trim((string) ($_POST['code'] ?? '')));
            $name = strtolower(trim((string) ($_POST['machine'] ?? '')));
            $password = (string) ($_POST['password'] ?? '');
            if ($code === '') {
                $err = t('err_code_missing');
            } elseif (!machine_name_valid($name)) {
                $err = t('err_name_invalid');
            } elseif ($password === '') {
                $err = t('err_password_missing');
            } else {
                [$st, $data, $err] = qdu_set_password($cfg, $code, $password);
                if ($err === null) {
                    redirect('qdu_tui.php?machine=' . rawurlencode($name), $cfg);
                }
            }
            break;

        case 'detach':
            $code = strtoupper(trim((string) ($_POST['code'] ?? '')));
            $name = strtolower(trim((string) ($_POST['name'] ?? '')));
            if ($code === '') {
                $err = t('err_code_missing');
            } else {
                [$st, $data, $err] = qdu_detach($cfg, $code);
                if ($err === null) {
                    $killed = is_array($data) ? (int) ($data['killed'] ?? 0) : 0;
                    $who = $name !== '' ? $name : $code;
                    $okMsg = $killed > 0 ? t('flash_detached', $who) : t('flash_detach_none', $who);
                }
            }
            break;

        default:
            $err = t('err_unknown_action');
    }

    if ($err !== null) {
        flash_set('err', $err);
    } elseif ($okMsg !== null) {
        flash_set('ok', $okMsg);
    }
    redirect('qduconnect.php', $cfg);
}

// --- GET -------------------------------------------------------------------
$flash = flash_get();
[$sa, $agents, $agentsErr] = qdu_agents($cfg);
[$si, $invites, $invitesErr] = qdu_invites($cfg);
if (!is_array($agents)) {
    $agents = [];
}
if (!is_array($invites)) {
    $invites = [];
}
// Inviti usati: via dal ponte e dall'elenco (restano gli in attesa e gli scaduti).
$invites = qdu_invites_clean($cfg, $invites);

qdu_page_head('Quelo Connection QDU');
qdu_page_toolbar($qdu_email);
qdu_flash_box($flash);
if ($agentsErr !== null) {
    echo '<div class="err">' . h(t('err_agents', $agentsErr)) . '</div>';
}
qdu_page_invites($invites, $qdu_last_code);
if ($invitesErr !== null) {
    echo '<div class="err">' . h(t('err_invites', $invitesErr)) . '</div>';
}
qdu_page_agents($agents);
qdu_page_foot($cfg);
