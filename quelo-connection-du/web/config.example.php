<?php
/**
 * Copia in config.php e adatta i valori.
 * Nessun valore reale (token, email, dominio, percorso) va committato.
 */
return [
    // API admin del ponte QDU (solo localhost sul server ponte).
    'qdu_api_url' => 'http://127.0.0.1:8082',

    // Token admin del ponte QDU (stesso valore di admin_token in /etc/nossh-qdu/server.yaml).
    'qdu_admin_token' => 'CAMBIA_ME',

    // Percorso URL della sotto-cartella (es. https://TUO-DOMINIO/CARTELLA/).
    'base_path' => '/CARTELLA',

    // Griglia della TUI nel browser (default 170x54).
    'qdu_tui_cols' => 170,
    'qdu_tui_rows' => 54,

    // Mittente delle email di conferma (deve essere accettato dal server SMTP).
    'mail_from' => 'tuo-indirizzo@example.org',

    // Validita e tentativi del codice di conferma.
    'qdu_code_ttl' => 900,
    'qdu_code_tries' => 3,

    'app_name' => 'Quelo Connection DU — Admin',

    // true = errori a schermo e log in logs/ (disattivare in produzione stabile con debug => false).
    'debug' => true,
];
