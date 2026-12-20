<?php

declare(strict_types=1);

if (!defined('QDU_APP')) {
    http_response_code(404);
    exit;
}

/** Mittente: config mail_from, altrimenti noreply@example.org. */
function qdu_auth_mail_from(array $cfg): string
{
    $from = trim((string) ($cfg['mail_from'] ?? ''));
    if ($from === '' || filter_var($from, FILTER_VALIDATE_EMAIL) === false) {
        $from = 'noreply@example.org';
    }
    return $from;
}

/**
 * Invia il codice di conferma.
 *
 * Il mittente viene passato anche a msmtp con -f (busta/envelope): il server
 * SMTP di questo VPS accetta solo mittenti dell'utente autenticato.
 * Se la variabile d'ambiente QDU_MAIL_DEBUG_FILE e' impostata, il messaggio
 * viene scritto li' invece di essere spedito (serve per le prove locali).
 */
function qdu_auth_send_code(array $cfg, string $to, string $code): bool
{
    $from = qdu_auth_mail_from($cfg);
    $ttlMin = intdiv((int) ($cfg['qdu_code_ttl'] ?? 900), 60);

    $subject = t('mail_subject');
    $body = t('mail_body', $code, $ttlMin);

    $headers = "From: {$from}\r\n"
             . "MIME-Version: 1.0\r\n"
             . "Content-Type: text/plain; charset=UTF-8\r\n"
             . "X-Mailer: quelo-connection-du\r\n";

    $debugFile = getenv('QDU_MAIL_DEBUG_FILE');
    if ($debugFile !== false && $debugFile !== '') {
        $dump = "To: {$to}\nSubject: {$subject}\n\n{$body}";
        return @file_put_contents($debugFile, $dump, LOCK_EX) !== false;
    }

    $ok = @mail($to, $subject, $body, $headers, '-f ' . $from);
    if (!$ok && function_exists('debug_log_error')) {
        debug_log_error('qdu_auth: invio codice fallito', ['to' => $to, 'from' => $from]);
    }
    return (bool) $ok;
}
