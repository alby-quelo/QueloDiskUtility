<?php

declare(strict_types=1);

if (!defined('QDU_APP')) {
    http_response_code(404);
    exit;
}

function qdu_view_head(string $title): void
{
    echo '<!doctype html><html lang="' . h(qdu_lang()) . '"><head><meta charset="utf-8">';
    echo '<meta name="viewport" content="width=device-width, initial-scale=1">';
    echo '<title>' . h($title) . '</title>';
    echo '<style>body{font-family:system-ui,sans-serif;background:#0d1117;color:#e6edf3;margin:0}'
       . '.box{max-width:460px;margin:8vh auto;background:#161b22;border:1px solid #30363d;'
       . 'border-radius:10px;padding:24px}label{display:block;margin:12px 0 4px}'
       . 'input{width:100%;padding:10px;border-radius:6px;border:1px solid #30363d;'
       . 'background:#0d1117;color:#e6edf3;font-size:15px;box-sizing:border-box}'
       . 'button{margin-top:18px;width:100%;padding:11px;border:0;border-radius:6px;'
       . 'background:#238636;color:#fff;font-size:15px;cursor:pointer}'
       . '.err{background:#3d1d1d;border:1px solid #f85149;color:#ffb3b3;padding:10px;'
       . 'border-radius:6px;margin:10px 0}.ok{background:#12261a;border:1px solid #3fb950;'
       . 'color:#b7f7c8;padding:10px;border-radius:6px;margin:10px 0}'
       . 'h1{font-size:19px;margin:0 0 4px}p.hint{color:#8b949e;font-size:13px;margin:4px 0 12px}'
       . 'a{color:#58a6ff}.langbar{text-align:right;margin:2px 0 10px;font-size:13px}'
       . '.langbar a,.langbar strong{font-weight:700}</style>';
    echo '</head><body><div class="box"><h1>Quelo Connection &rarr; Quelo Disk Utility</h1>';
    echo '<p class="langbar">' . qdu_lang_links() . '</p>';
}

function qdu_view_foot(): void
{
    echo '</div></body></html>';
}

function qdu_view_msg(string $kind, string $text): void
{
    $cls = ($kind === 'ok') ? 'ok' : 'err';
    echo '<div class="' . $cls . '">' . h($text) . '</div>';
}

function qdu_view_setup(string $error = '', string $email = ''): void
{
    qdu_view_head(t('title_setup'));
    echo '<p class="hint">' . h(t('auth_setup_hint')) . '</p>';
    if ($error !== '') {
        qdu_view_msg('err', $error);
    }
    echo '<form method="post">';
    echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
    echo '<input type="hidden" name="step" value="setup">';
    echo '<label for="email">' . h(t('label_email')) . '</label>';
    echo '<input id="email" name="email" type="email" value="' . h($email) . '" required>';
    echo '<label for="pw1">' . h(t('label_password_new')) . '</label>';
    echo '<input id="pw1" name="pw1" type="password" required>';
    echo '<label for="pw2">' . h(t('label_password_repeat')) . '</label>';
    echo '<input id="pw2" name="pw2" type="password" required>';
    echo '<button type="submit">' . h(t('btn_send_code')) . '</button>';
    echo '</form>';
    qdu_view_foot();
}

function qdu_view_code(string $email, string $message = '', string $error = ''): void
{
    qdu_view_head(t('title_code'));
    echo '<p class="hint">' . h(t('hint_code_sent', $email)) . '</p>';
    if ($message !== '') {
        qdu_view_msg('ok', $message);
    }
    if ($error !== '') {
        qdu_view_msg('err', $error);
    }
    echo '<form method="post">';
    echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
    echo '<input type="hidden" name="step" value="code">';
    echo '<label for="code">' . h(t('label_code')) . '</label>';
    echo '<input id="code" name="code" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" autocomplete="one-time-code" required>';
    echo '<button type="submit">' . h(t('btn_confirm')) . '</button>';
    echo '</form>';
    echo '<form method="post" style="margin-top:10px">';
    echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
    echo '<input type="hidden" name="step" value="resend">';
    echo '<button type="submit" style="background:#21262d">' . h(t('btn_resend')) . '</button>';
    echo '</form>';
    qdu_view_foot();
}

function qdu_view_login(string $error = '', string $email = ''): void
{
    qdu_view_head(t('title_login'));
    if ($error !== '') {
        qdu_view_msg('err', $error);
    }
    echo '<form method="post">';
    echo '<input type="hidden" name="csrf" value="' . h(csrf_token()) . '">';
    echo '<input type="hidden" name="step" value="login">';
    echo '<label for="email">' . h(t('label_email')) . '</label>';
    echo '<input id="email" name="email" type="email" value="' . h($email) . '" required>';
    echo '<label for="pw">' . h(t('label_password')) . '</label>';
    echo '<input id="pw" name="pw" type="password" required>';
    echo '<button type="submit">' . h(t('btn_enter')) . '</button>';
    echo '</form>';
    qdu_view_foot();
}
