<?php

declare(strict_types=1);

if (!defined('QDU_APP')) {
    http_response_code(404);
    exit;
}

/** Lingue disponibili per il pannello QDU. */
const QDU_LANGS = ['it', 'en'];

function qdu_lang(): string
{
    // Sessione, poi cookie (cosi' la scelta resta anche dopo il logout e sulle
    // schermate di accesso), altrimenti italiano.
    $l = (string) ($_SESSION['qdu_lang'] ?? '');
    if ($l === '') {
        $l = (string) ($_COOKIE['qdu_lang'] ?? '');
    }
    return in_array($l, QDU_LANGS, true) ? $l : 'it';
}

function qdu_lang_set(string $l): void
{
    $l = strtolower(substr(trim($l), 0, 2));
    if (!in_array($l, QDU_LANGS, true)) {
        return;
    }
    $_SESSION['qdu_lang'] = $l;
    $_COOKIE['qdu_lang'] = $l;
    if (!headers_sent()) {
        setcookie('qdu_lang', $l, [
            'expires' => time() + 30 * 86400,
            'path' => '/',
            'samesite' => 'Lax',
        ]);
    }
}

/** Testo tradotto. I segnaposto sono %s (sprintf), come nel resto del progetto. */
function t(string $key, ...$args): string
{
    static $dict = null;
    if ($dict === null) {
        $dict = [
            'it' => [
                'panel_title' => 'Quelo Connection &rarr; Quelo Disk Utility &rarr; Pannello di Controllo',
                'access_as' => 'Accesso come %s',
                'logout' => 'Esci',
                'invites_title' => 'Inviti',
                'invites_new_code' => 'Codice appena creato (da digitare nella distro, campo Codice Attivazione):',
                'invite_new' => 'INVITA (nuovo codice)',
                'invites_none' => 'Nessun invito attivo.',
                'th_code' => 'Codice',
                'th_created' => 'Creato',
                'th_expires' => 'Scade',
                'th_status' => 'Stato',
                'th_actions' => 'Azioni',
                'badge_used' => 'usato',
                'badge_active' => 'attivo',
                'badge_expired' => 'scaduto',
                'cancel' => 'annulla',
                'confirm_cancel_invite' => 'Annullare l invito %s?',
                'agents_title' => 'Connessioni QDU',
                'agents_none' => 'Nessuna connessione. Crea un invito e inserisci il codice nella distro.',
                'th_name' => 'Nome',
                'th_host' => 'Host',
                'th_online' => 'Online',
                'th_last' => 'Ultimo contatto',
                'th_password' => 'Password',
                'online' => 'online',
                'offline' => 'offline',
                'placeholder_name' => 'nome-macchina',
                'btn_approve' => 'APPROVA',
                'btn_connect' => 'CONNETTI',
                'placeholder_password' => 'password',
                'btn_disconnect' => 'DISCONNETTI',
                'btn_revoke' => 'REVOCA',
                'btn_delete' => 'CANCELLA',
                'hint_disconnect' => 'Chiude la sessione terminale aperta',
                'confirm_revoke' => 'Revocare %s?',
                'confirm_delete' => 'Cancellare l agente %s?',
                'confirm_detach' => 'Disconnettere la sessione aperta di %s?',
                'footer_bridge' => 'Ponte QDU: %s',
                'err_agents' => 'Elenco agenti non disponibile: %s',
                'err_invites' => 'Elenco inviti non disponibile: %s',
                'flash_invite_created' => 'Invito creato: %s',
                'flash_invite_deleted' => 'Invito %s eliminato.',
                'confirm_delete_invite' => 'Eliminare l invito usato %s?',
                'confirm_delete_expired' => 'Eliminare l invito scaduto %s?',
                'flash_approved' => 'Agente approvato come %s.',
                'flash_revoked' => 'Macchina %s revocata.',
                'flash_deleted' => 'Agente %s cancellato.',
                'flash_detached' => 'Sessione di %s disconnessa.',
                'flash_detach_none' => 'Nessuna sessione aperta per %s.',
                'err_unknown_action' => 'Azione sconosciuta.',
                'err_code_missing' => 'Codice mancante.',
                'err_name_invalid' => 'Nome macchina non valido (minuscole, cifre e trattino).',
                'err_password_missing' => 'Password mancante.',
                'err_no_code' => 'Risposta del ponte senza codice invito.',
                'title_setup' => 'Primo avvio',
                'title_code' => 'Conferma email',
                'title_login' => 'Accesso',
                'auth_setup_hint' => 'Primo avvio: imposta la password del pannello e l email per il codice di conferma.',
                'label_email' => 'Email',
                'label_password_new' => 'Nuova password (min 10 caratteri)',
                'label_password_repeat' => 'Ripeti la password',
                'label_code' => 'Codice (6 cifre)',
                'label_password' => 'Password',
                'btn_send_code' => 'Invia il codice di conferma',
                'btn_confirm' => 'Conferma',
                'btn_resend' => 'Invia un nuovo codice',
                'btn_enter' => 'Entra',
                'hint_code_sent' => 'Codice inviato a %s. Inseriscilo qui sotto.',
                'mail_subject' => 'Quelo Disk Utility - codice di conferma',
                'mail_body' => "Codice di conferma: %s\n\nValido %d minuti, poi scade.\nSe non hai chiesto tu questo codice, ignora questa email.\n",
                'err_email_invalid' => 'Email non valida.',
                'err_pw_short' => 'La password deve avere almeno 10 caratteri.',
                'err_pw_mismatch' => 'Le due password non coincidono.',
                'err_save' => 'Non riesco a salvare le credenziali: controlla i permessi della cartella data.',
                'err_save_generic' => 'Errore nel salvataggio delle credenziali.',
                'err_mail_retry' => 'Invio email non riuscito: riprova tra poco.',
                'err_mail' => 'Invio email non riuscito: controlla il server di posta del VPS.',
                'ok_code_sent' => 'Codice inviato.',
                'err_code_expired' => 'Codice scaduto: inviane uno nuovo.',
                'err_code_none' => 'Nessun codice attivo: inviane uno nuovo.',
                'err_too_many' => 'Troppi tentativi: il codice e stato annullato. Invia un nuovo codice.',
                'err_wrong_code' => 'Codice sbagliato. Tentativi rimasti: %d.',
                'ok_new_code' => 'Nuovo codice inviato.',
                'err_wrong_credentials' => 'Email o password non corretti.',
                'err_locked' => 'Troppi tentativi: riprova tra %d minuti.',
                'tui_connecting' => 'connessione in corso...',
                'tui_connected' => 'connesso - inserisci username e password SSH',
                'tui_ws_error' => 'errore WebSocket (verifica inoltro Apache /ws/qdu)',
                'tui_closed' => 'sessione chiusa',
                'tui_close' => 'Chiudi',
                'tui_host_down' => 'host disconnesso',
                'btn_ok' => 'OK',
            ],
            'en' => [
                'panel_title' => 'Quelo Connection &rarr; Quelo Disk Utility &rarr; Control Panel',
                'access_as' => 'Signed in as %s',
                'logout' => 'Sign out',
                'invites_title' => 'Invitations',
                'invites_new_code' => 'New code (type it on the distro, Activation code field):',
                'invite_new' => 'INVITE (new code)',
                'invites_none' => 'No active invitations.',
                'th_code' => 'Code',
                'th_created' => 'Created',
                'th_expires' => 'Expires',
                'th_status' => 'Status',
                'th_actions' => 'Actions',
                'badge_used' => 'used',
                'badge_active' => 'active',
                'badge_expired' => 'expired',
                'cancel' => 'cancel',
                'confirm_cancel_invite' => 'Cancel invitation %s?',
                'agents_title' => 'QDU connections',
                'agents_none' => 'No connections. Create an invitation and type the code on the distro.',
                'th_name' => 'Name',
                'th_host' => 'Host',
                'th_online' => 'Online',
                'th_last' => 'Last contact',
                'th_password' => 'Password',
                'online' => 'online',
                'offline' => 'offline',
                'placeholder_name' => 'machine-name',
                'btn_approve' => 'APPROVE',
                'btn_connect' => 'CONNECT',
                'placeholder_password' => 'password',
                'btn_disconnect' => 'DISCONNECT',
                'btn_revoke' => 'REVOKE',
                'btn_delete' => 'DELETE',
                'hint_disconnect' => 'Closes the open terminal session',
                'confirm_revoke' => 'Revoke %s?',
                'confirm_delete' => 'Delete agent %s?',
                'confirm_detach' => 'Disconnect the open session of %s?',
                'footer_bridge' => 'QDU bridge: %s',
                'err_agents' => 'Agent list unavailable: %s',
                'err_invites' => 'Invitation list unavailable: %s',
                'flash_invite_created' => 'Invitation created: %s',
                'flash_invite_deleted' => 'Invitation %s deleted.',
                'confirm_delete_invite' => 'Delete used invitation %s?',
                'confirm_delete_expired' => 'Delete expired invitation %s?',
                'flash_approved' => 'Agent approved as %s.',
                'flash_revoked' => 'Machine %s revoked.',
                'flash_deleted' => 'Agent %s deleted.',
                'flash_detached' => 'Session of %s disconnected.',
                'flash_detach_none' => 'No open session for %s.',
                'err_unknown_action' => 'Unknown action.',
                'err_code_missing' => 'Missing code.',
                'err_name_invalid' => 'Invalid machine name (lowercase letters, digits and dash).',
                'err_password_missing' => 'Missing password.',
                'err_no_code' => 'Bridge response without invitation code.',
                'title_setup' => 'First run',
                'title_code' => 'Email confirmation',
                'title_login' => 'Sign in',
                'auth_setup_hint' => 'First run: set the panel password and the email for the confirmation code.',
                'label_email' => 'Email',
                'label_password_new' => 'New password (at least 10 characters)',
                'label_password_repeat' => 'Repeat the password',
                'label_code' => 'Code (6 digits)',
                'label_password' => 'Password',
                'btn_send_code' => 'Send the confirmation code',
                'btn_confirm' => 'Confirm',
                'btn_resend' => 'Send a new code',
                'btn_enter' => 'Sign in',
                'hint_code_sent' => 'Code sent to %s. Type it below.',
                'mail_subject' => 'Quelo Disk Utility - confirmation code',
                'mail_body' => "Confirmation code: %s\n\nValid for %d minutes, then it expires.\nIf you did not request this code, ignore this email.\n",
                'err_email_invalid' => 'Invalid email.',
                'err_pw_short' => 'The password must be at least 10 characters long.',
                'err_pw_mismatch' => 'The two passwords do not match.',
                'err_save' => 'Cannot save the credentials: check the data folder permissions.',
                'err_save_generic' => 'Error saving the credentials.',
                'err_mail_retry' => 'Email sending failed: retry shortly.',
                'err_mail' => 'Email sending failed: check the VPS mail server.',
                'ok_code_sent' => 'Code sent.',
                'err_code_expired' => 'Code expired: send a new one.',
                'err_code_none' => 'No active code: send a new one.',
                'err_too_many' => 'Too many attempts: the code was cancelled. Send a new code.',
                'err_wrong_code' => 'Wrong code. Attempts left: %d.',
                'ok_new_code' => 'New code sent.',
                'err_wrong_credentials' => 'Wrong email or password.',
                'err_locked' => 'Too many attempts: retry in %d minutes.',
                'tui_connecting' => 'connecting...',
                'tui_connected' => 'connected - enter SSH username and password',
                'tui_ws_error' => 'WebSocket error (check the Apache /ws/qdu forward)',
                'tui_closed' => 'session closed',
                'tui_close' => 'Close',
                'tui_host_down' => 'host disconnected',
                'btn_ok' => 'OK',
            ],
        ];
    }
    $lang = qdu_lang();
    $text = $dict[$lang][$key] ?? $dict['it'][$key] ?? $key;
    if ($args) {
        $text = vsprintf($text, $args);
    }
    return $text;
}

/** Collegamenti IT | EN (in grassetto), riusati da pannello e schermate di accesso. */
function qdu_lang_links(): string
{
    $cur = qdu_lang();
    $parts = [];
    foreach (QDU_LANGS as $l) {
        $label = strtoupper($l);
        if ($l === $cur) {
            $parts[] = '<strong>' . $label . '</strong>';
        } else {
            $parts[] = '<a href="?lang=' . h($l) . '"><strong>' . $label . '</strong></a>';
        }
    }
    return implode(' | ', $parts);
}
