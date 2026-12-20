<?php

declare(strict_types=1);

if (!defined('QDU_APP')) {
    http_response_code(404);
    exit;
}

/** Base URL e token del ponte QDU (token separato, fallback su admin_token). */
function qdu_bridge_cfg(array $cfg): array
{
    $url = rtrim(trim((string) ($cfg['qdu_api_url'] ?? 'http://127.0.0.1:8082')), '/');
    $token = trim((string) ($cfg['qdu_admin_token'] ?? ''));
    if ($token === '') {
        $token = trim((string) ($cfg['admin_token'] ?? ''));
    }
    return [$url, $token];
}

/** Errore leggibile da una risposta API. */
function qdu_api_error(int $status, $data): string
{
    if (is_array($data)) {
        foreach (['error', 'message'] as $k) {
            if (!empty($data[$k]) && is_string($data[$k])) {
                return $data[$k];
            }
        }
        if (!empty($data['raw']) && is_string($data['raw'])) {
            return trim(substr($data['raw'], 0, 200));
        }
    }
    return 'Errore API (HTTP ' . $status . ')';
}

/**
 * Chiamata all'API del ponte QDU.
 * Ritorna [status, data, error]: error null = successo.
 */
function qdu_api(array $cfg, string $method, string $path, ?array $body = null): array
{
    [$base, $token] = qdu_bridge_cfg($cfg);
    if (!function_exists('curl_init')) {
        return [0, null, 'Estensione PHP curl non disponibile'];
    }
    $ch = curl_init($base . $path);
    if ($ch === false) {
        return [0, null, 'Impossibile inizializzare curl'];
    }
    $headers = ['Accept: application/json'];
    if ($token !== '') {
        $headers[] = 'Authorization: Bearer ' . $token;
    }
    $opts = [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_TIMEOUT => 10,
        CURLOPT_CONNECTTIMEOUT => 3,
        CURLOPT_HTTPHEADER => $headers,
    ];
    if ($body !== null) {
        $headers[] = 'Content-Type: application/json';
        $opts[CURLOPT_HTTPHEADER] = $headers;
        $opts[CURLOPT_POSTFIELDS] = json_encode($body, JSON_UNESCAPED_UNICODE);
    }
    curl_setopt_array($ch, $opts);
    $raw = curl_exec($ch);
    $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
    $curlErr = curl_error($ch);
    curl_close($ch);

    if ($raw === false) {
        $msg = 'Ponte QDU non raggiungibile';
        if ($curlErr !== '') {
            $msg .= ': ' . $curlErr;
        }
        return [0, null, $msg];
    }
    $data = null;
    if ($raw !== '' && $raw !== 'null') {
        $data = json_decode($raw, true);
        if (!is_array($data) && $data !== null) {
            $data = ['raw' => $raw];
        }
    }
    if ($status >= 300) {
        return [$status, $data, qdu_api_error($status, $data)];
    }
    return [$status, $data, null];
}

function qdu_agents(array $cfg): array
{
    return qdu_api($cfg, 'GET', '/api/qdu/agents');
}

function qdu_invites(array $cfg): array
{
    return qdu_api($cfg, 'GET', '/api/qdu/invites');
}

// Gli inviti USATI non restano in elenco: si cancellano dal ponte (DELETE) e si
// tolgono dalla lista. Restano solo i non usati (in attesa/validi) e gli scaduti.
function qdu_invites_clean(array $cfg, array $invites): array
{
    $out = [];
    foreach ($invites as $inv) {
        if (!is_array($inv)) {
            continue;
        }
        if (!empty($inv['used'])) {
            $code = (string) ($inv['code'] ?? '');
            if ($code !== '') {
                qdu_invite_cancel($cfg, $code);
            }
            continue;
        }
        $out[] = $inv;
    }
    return $out;
}

function qdu_invite_create(array $cfg): array
{
    return qdu_api($cfg, 'POST', '/api/qdu/invites', []);
}

function qdu_invite_cancel(array $cfg, string $code): array
{
    return qdu_api($cfg, 'DELETE', '/api/qdu/invites/' . rawurlencode($code));
}

function qdu_approve(array $cfg, string $code, string $name): array
{
    return qdu_api($cfg, 'POST', '/api/agents/' . rawurlencode($code) . '/name', ['name' => $name]);
}

function qdu_revoke(array $cfg, string $name): array
{
    return qdu_api($cfg, 'POST', '/api/revoke', ['name' => $name]);
}

function qdu_delete(array $cfg, string $code): array
{
    return qdu_api($cfg, 'DELETE', '/api/agents/' . rawurlencode($code));
}

// Chiude le sessioni terminale aperte per l'agente (pulsante DISCONNETTI).
function qdu_detach(array $cfg, string $code): array
{
    return qdu_api($cfg, 'POST', '/api/qdu/agents/' . rawurlencode($code) . '/detach');
}

// Consegna la password al ponte per il prossimo CONNECT (una volta, TTL 60s).
function qdu_set_password(array $cfg, string $code, string $password): array
{
    return qdu_api($cfg, 'POST', '/api/qdu/agents/' . rawurlencode($code) . '/password',
        ['password' => $password]);
}
