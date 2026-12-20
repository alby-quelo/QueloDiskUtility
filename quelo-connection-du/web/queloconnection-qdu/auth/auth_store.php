<?php

declare(strict_types=1);

if (!defined('QDU_APP')) {
    http_response_code(404);
    exit;
}

/** Percorso del file delle credenziali (override con config qdu_auth_file). */
function qdu_auth_file(array $cfg): string
{
    $custom = trim((string) ($cfg['qdu_auth_file'] ?? ''));
    if ($custom !== '') {
        return $custom;
    }
    return __DIR__ . '/data/auth.json';
}

function qdu_auth_load(array $cfg): ?array
{
    $file = qdu_auth_file($cfg);
    if (!is_file($file)) {
        return null;
    }
    $raw = @file_get_contents($file);
    if ($raw === false || $raw === '') {
        return null;
    }
    $data = json_decode($raw, true);
    return is_array($data) ? $data : null;
}

/** Scrittura atomica: tmp + rename, permessi 0600. */
function qdu_auth_save(array $cfg, array $data): bool
{
    $file = qdu_auth_file($cfg);
    $dir = dirname($file);
    if (!is_dir($dir) && !@mkdir($dir, 0750, true) && !is_dir($dir)) {
        return false;
    }
    $tmp = $file . '.tmp.' . getmypid();
    $json = json_encode($data, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES) . "\n";
    if (@file_put_contents($tmp, $json, LOCK_EX) === false) {
        return false;
    }
    @chmod($tmp, 0600);
    if (!@rename($tmp, $file)) {
        @unlink($tmp);
        return false;
    }
    @chmod($file, 0600);
    return true;
}

function qdu_auth_delete(array $cfg): void
{
    $file = qdu_auth_file($cfg);
    if (is_file($file)) {
        @unlink($file);
    }
}

function qdu_auth_is_active(?array $data): bool
{
    return is_array($data) && (($data['status'] ?? '') === 'active');
}

function qdu_auth_is_pending(?array $data): bool
{
    return is_array($data) && (($data['status'] ?? '') === 'pending');
}

/** Nuovo codice di 6 cifre (in chiaro solo in memoria: su disco va l'hash). */
function qdu_auth_new_code(): string
{
    return (string) random_int(100000, 999999);
}
