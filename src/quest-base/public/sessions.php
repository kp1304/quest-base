<?php
// The devices that are signed in. The cookie holds a random token; the database only has its hash.
declare(strict_types=1);

const COOKIE = '__Host-quest';
const STAY = 90 * 86400;

function set_session_cookie(string $value, int $expires): void
{
    setcookie(COOKIE, $value, [
        'expires' => $expires,
        'path' => '/',
        'secure' => true,
        'httponly' => true,
        'samesite' => 'Strict',
    ]);
}

/** Remembers this device: 90 days from its last use, or 12 hours when it should not stay signed in. */
function start_session(bool $stay): never
{
    q('DELETE FROM sessions WHERE expires_at < ?', [time()]);
    $token = bin2hex(random_bytes(32));
    q(
        'INSERT INTO sessions (token_hash, created_at, expires_at, stay, device, address, seen_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
            hash('sha256', $token),
            time(),
            time() + ($stay ? STAY : 43200),
            (int) $stay,
            device_name(),
            visitor(),
            time(),
        ],
    );
    set_session_cookie($token, $stay ? time() + STAY : 0);
    out(200, ['ok' => true]);
}

/** Lets only a signed-in device through, and returns its session. */
function need_login(): string
{
    $token = is_string($_COOKIE[COOKIE] ?? null) ? $_COOKIE[COOKIE] : '';
    $id = hash('sha256', $token);
    $s = q('SELECT * FROM sessions WHERE token_hash = ? AND expires_at > ?', [$id, time()])[0] ?? null;
    if ($token === '' || !$s) {
        out(401, ['error' => 'Sign in', 'login' => true, 'passkeys' => (bool) q('SELECT 1 FROM passkeys LIMIT 1')]);
    }
    if ($s['seen_at'] < time() - 300) {
        q('UPDATE sessions SET seen_at = ?, device = ?, address = ? WHERE token_hash = ?', [
            time(),
            device_name(),
            visitor(),
            $id,
        ]);
    }
    if ($s['stay'] && $s['expires_at'] < time() + 89 * 86400) {
        // used today: 90 more days
        q('UPDATE sessions SET expires_at = ? WHERE token_hash = ?', [time() + STAY, $id]);
        set_session_cookie($token, time() + STAY);
    }
    return $id;
}

/** What the browser says it is, such as "Chrome on Windows". */
function device_name(): string
{
    $ua = (string) ($_SERVER['HTTP_USER_AGENT'] ?? '');
    $first = function (array $l) use ($ua) {
        foreach ($l as $find => $name) {
            if (str_contains($ua, $find)) {
                return $name;
            }
        }
        return '';
    };
    $browser = $first([
        'Edg' => 'Edge',
        'OPR/' => 'Opera',
        'SamsungBrowser' => 'Samsung Internet',
        'Firefox' => 'Firefox',
        'FxiOS' => 'Firefox',
        'CriOS' => 'Chrome',
        'Chrome/' => 'Chrome',
        'Safari/' => 'Safari',
    ]);
    $system = $first([
        'iPhone' => 'iPhone',
        'iPad' => 'iPad',
        'Android' => 'Android',
        'Windows' => 'Windows',
        'CrOS' => 'a Chromebook',
        'Mac OS X' => 'Mac',
        'Linux' => 'Linux',
    ]);
    return trim(($browser ?: 'A browser') . ($system ? " on $system" : ''));
}
