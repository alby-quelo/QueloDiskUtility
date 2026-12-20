<?php

declare(strict_types=1);

if (!defined('QDU_APP')) {
    http_response_code(404);
    exit;
}

require __DIR__ . '/auth_store.php';
require __DIR__ . '/../qdu_lang.php';
require __DIR__ . '/auth_mail.php';
require __DIR__ . '/auth_views.php';

// Switch lingua anche qui: ?lang=it|en (poi si torna all ingresso).
if (isset($_GET['lang'])) {
    qdu_lang_set((string) $_GET['lang']);
    redirect('index.php', $cfg);
}

/** @var array $cfg  definita da index.php */

$qdu_ttl = (int) ($cfg['qdu_code_ttl'] ?? 900);
$qdu_maxtries = (int) ($cfg['qdu_code_tries'] ?? 3);
$qdu_data = qdu_auth_load($cfg);
$qdu_step = (string) ($_POST['step'] ?? '');

// Gia' dentro: dritto alla pagina principale.
if (qdu_auth_is_active($qdu_data) && !empty($_SESSION['qdu_ok'])) {
    redirect('qduconnect.php', $cfg);
}

// --- SETUP (primo avvio) ---------------------------------------------------
if ($_SERVER['REQUEST_METHOD'] === 'POST' && $qdu_step === 'setup' && $qdu_data === null) {
    verify_csrf();
    $email = trim((string) ($_POST['email'] ?? ''));
    $pw1 = (string) ($_POST['pw1'] ?? '');
    $pw2 = (string) ($_POST['pw2'] ?? '');
    $err = '';
    if (filter_var($email, FILTER_VALIDATE_EMAIL) === false) {
        $err = t('err_email_invalid');
    } elseif (strlen($pw1) < 10) {
        $err = t('err_pw_short');
    } elseif ($pw1 !== $pw2) {
        $err = t('err_pw_mismatch');
    }
    if ($err !== '') {
        qdu_view_setup($err, $email);
        exit;
    }

    $code = qdu_auth_new_code();
    $record = [
        'status' => 'pending',
        'email' => $email,
        'pass_hash' => password_hash($pw1, PASSWORD_DEFAULT),
        'created_at' => gmdate('c'),
        'code_hash' => password_hash($code, PASSWORD_DEFAULT),
        'code_expires' => time() + $qdu_ttl,
        'code_tries' => 0,
    ];
    if (!qdu_auth_save($cfg, $record)) {
        qdu_view_setup(t('err_save'), $email);
        exit;
    }
    if (!qdu_auth_send_code($cfg, $email, $code)) {
        qdu_auth_delete($cfg);
        qdu_view_setup(t('err_mail'), $email);
        exit;
    }
    qdu_view_code($email, t('ok_code_sent'));
    exit;
}

// --- CODICE di conferma ----------------------------------------------------
if ($_SERVER['REQUEST_METHOD'] === 'POST' && $qdu_step === 'code') {
    verify_csrf();
    if (!qdu_auth_is_pending($qdu_data)) {
        qdu_view_login();
        exit;
    }
    $email = (string) ($qdu_data['email'] ?? '');
    if (empty($qdu_data['code_hash'])) {
        qdu_view_code($email, '', t('err_code_none'));
        exit;
    }
    if ((int) ($qdu_data['code_expires'] ?? 0) < time()) {
        unset($qdu_data['code_hash'], $qdu_data['code_expires']);
        $qdu_data['code_tries'] = 0;
        qdu_auth_save($cfg, $qdu_data);
        qdu_view_code($email, '', t('err_code_expired'));
        exit;
    }
    $codeIn = preg_replace('/\D+/', '', (string) ($_POST['code'] ?? ''));
    if (is_string($codeIn) && $codeIn !== '' && password_verify($codeIn, (string) $qdu_data['code_hash'])) {
        $qdu_data['status'] = 'active';
        $qdu_data['activated_at'] = gmdate('c');
        unset($qdu_data['code_hash'], $qdu_data['code_expires'], $qdu_data['code_tries']);
        if (!qdu_auth_save($cfg, $qdu_data)) {
            qdu_view_code($email, '', t('err_save_generic'));
            exit;
        }
        session_regenerate_id(true);
        $_SESSION['qdu_ok'] = true;
        $_SESSION['qdu_email'] = $email;
        redirect('qduconnect.php', $cfg);
    }
    $tries = (int) ($qdu_data['code_tries'] ?? 0) + 1;
    if ($tries >= $qdu_maxtries) {
        unset($qdu_data['code_hash'], $qdu_data['code_expires']);
        $qdu_data['code_tries'] = 0;
        qdu_auth_save($cfg, $qdu_data);
        qdu_view_code($email, '', t('err_too_many'));
        exit;
    }
    $qdu_data['code_tries'] = $tries;
    qdu_auth_save($cfg, $qdu_data);
    qdu_view_code($email, '', t('err_wrong_code', $qdu_maxtries - $tries));
    exit;
}

// --- REINVIO del codice ----------------------------------------------------
if ($_SERVER['REQUEST_METHOD'] === 'POST' && $qdu_step === 'resend') {
    verify_csrf();
    if (!qdu_auth_is_pending($qdu_data)) {
        qdu_view_login();
        exit;
    }
    $email = (string) ($qdu_data['email'] ?? '');
    $code = qdu_auth_new_code();
    $qdu_data['code_hash'] = password_hash($code, PASSWORD_DEFAULT);
    $qdu_data['code_expires'] = time() + $qdu_ttl;
    $qdu_data['code_tries'] = 0;
    if (!qdu_auth_save($cfg, $qdu_data)) {
        qdu_view_code($email, '', t('err_save_generic'));
        exit;
    }
    if (!qdu_auth_send_code($cfg, $email, $code)) {
        qdu_view_code($email, '', t('err_mail_retry'));
        exit;
    }
    qdu_view_code($email, t('ok_new_code'));
    exit;
}

// --- LOGIN -----------------------------------------------------------------
if ($_SERVER['REQUEST_METHOD'] === 'POST' && $qdu_step === 'login') {
    verify_csrf();
    if (!qdu_auth_is_active($qdu_data)) {
        qdu_view_setup();
        exit;
    }
    $email = trim((string) ($_POST['email'] ?? ''));
    $pw = (string) ($_POST['pw'] ?? '');
    $now = time();
    $lockUntil = (int) ($qdu_data['lock_until'] ?? 0);
    if ($lockUntil > $now) {
        $min = intdiv($lockUntil - $now, 60) + 1;
        qdu_view_login(t('err_locked', $min), $email);
        exit;
    }
    $sameEmail = (strcasecmp($email, (string) ($qdu_data['email'] ?? '')) === 0);
    $samePass = password_verify($pw, (string) ($qdu_data['pass_hash'] ?? ''));
    if (!$sameEmail || !$samePass) {
        $fails = (int) ($qdu_data['login_fails'] ?? 0) + 1;
        $qdu_data['login_fails'] = $fails;
        if ($fails >= 5) {
            $qdu_data['lock_until'] = $now + 300;
            $qdu_data['login_fails'] = 0;
        }
        qdu_auth_save($cfg, $qdu_data);
        qdu_view_login(t('err_wrong_credentials'), $email);
        exit;
    }
    $qdu_data['login_fails'] = 0;
    unset($qdu_data['lock_until']);
    $qdu_data['last_login'] = gmdate('c');
    qdu_auth_save($cfg, $qdu_data);
    session_regenerate_id(true);
    $_SESSION['qdu_ok'] = true;
    $_SESSION['qdu_email'] = (string) ($qdu_data['email'] ?? '');
    redirect('qduconnect.php', $cfg);
}

// --- GET: quale vista? ------------------------------------------------------
if ($qdu_data === null) {
    qdu_view_setup();
    exit;
}
if (qdu_auth_is_pending($qdu_data)) {
    qdu_view_code((string) ($qdu_data['email'] ?? ''));
    exit;
}
qdu_view_login();
