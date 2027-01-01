<?php
// The page's own data. Everything here except signing in needs a signed-in device.
declare(strict_types=1);
require __DIR__ . '/lib.php';
require __DIR__ . '/passkey.php';
require __DIR__ . '/day.php';
require __DIR__ . '/ai.php';
require __DIR__ . '/sorter.php';
require __DIR__ . '/videos.php';
require __DIR__ . '/nextcloud.php';
require __DIR__ . '/contacts.php';
require __DIR__ . '/calendar.php';

// Other websites cannot send this header, so they cannot act with your login.
if (($_SERVER['HTTP_X_QUEST'] ?? '') !== '1') {
    out(403, ['error' => 'Missing header']);
}

$in = $_SERVER['REQUEST_METHOD'] === 'POST' ? body(262144) : [];
match (
    $in['op'] ?? '' // the only things a stranger may do
) {
    'login' => login($in),
    'passkey_ask' => out(200, ['challenge' => new_challenge('login'), 'site' => site_name()]),
    'passkey_login' => passkey_login($in),
    default => null,
};
$session = need_login();

if ($_SERVER['REQUEST_METHOD'] === 'GET') {
    $items = [];
    foreach (q('SELECT id, data FROM items') as $row) {
        $items[$row['id']] = json_decode($row['data']);
    }
    out(200, (object) $items);
}
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    out(405, ['error' => 'Use GET or POST']);
}

nc_side(is_string($in['side'] ?? null) ? $in['side'] : '');
day_op($in);
nc_op($in);
clouds_op($in);
grab_op($in);
contacts_op($in);
calendar_op($in);
drives_op($in);
ai_op($in);
news_op($in);
push_op($in, $session);
switch ($in['op'] ?? 'save') {
    case 'logout':
        push_forget('session = ?', $session);
        q('DELETE FROM sessions WHERE token_hash = ?', [$session]);
        set_session_cookie('', 1);
        out(200, ['ok' => true]);

    case 'logout_all': // every device, this one included
        push_forget('1 = 1');
        q('DELETE FROM sessions');
        set_session_cookie('', 1);
        out(200, ['ok' => true]);

    case 'sessions': // the devices that are signed in, this one first
    case 'session_name':
    case 'session_off':
        $which = (string) ($in['id'] ?? '');
        if (preg_match('/\A[0-9a-f]{16}\z/', $which)) {
            if ($in['op'] === 'session_name') {
                q('UPDATE sessions SET name = ? WHERE substr(token_hash, 1, 16) = ?', [
                    mb_substr(trim(is_string($in['name'] ?? null) ? $in['name'] : ''), 0, 60),
                    $which,
                ]);
            } elseif ($in['op'] === 'session_off') {
                push_forget('substr(session, 1, 16) = ? AND session <> ?', $which, $session);
                q('DELETE FROM sessions WHERE substr(token_hash, 1, 16) = ? AND token_hash <> ?', [$which, $session]);
            }
        }
        out(
            200,
            q(
                'SELECT substr(token_hash, 1, 16) AS id, name, device, address, created_at, seen_at, stay, token_hash = ? AS mine FROM sessions WHERE expires_at > ? ORDER BY mine DESC, seen_at DESC',
                [$session, time()],
            ),
        );

    case 'passkeys':
        show_passkeys();

    case 'passkey_new':
        passkey_new($in, $session);

    case 'passkey_add':
        passkey_add($in, $session);

    case 'passkey_remove': // probably a lost device, so every other device is signed out too
        q('DELETE FROM passkeys WHERE id = ?', [(string) ($in['id'] ?? '')]);
        q('DELETE FROM sessions WHERE token_hash <> ?', [$session]);
        push_forget('session <> ?', $session);
        show_passkeys();

    case 'pair': // a one-time code for connecting a computer, good for 15 minutes
        $code = bin2hex(random_bytes(12));
        q('DELETE FROM pair_codes WHERE expires_at < ?', [time()]);
        q('INSERT INTO pair_codes VALUES (?, ?)', [hash('sha256', $code), time() + 900]);
        out(200, ['now' => time(), 'code' => $code] + for_command());

    case 'status':
        nc_backup_when_due();
        news_when_due();
        $busy = array_column(q("SELECT DISTINCT host FROM jobs WHERE status = 'running'"), 'host');
        $helpers = array_map(
            fn($h) => [
                'host' => $h['host'],
                'models' => json_decode($h['models']),
                'seen' => (int) $h['seen_at'],
                'version' => (int) $h['version'],
                'hold' => $h['ai_hold'],
                'paired' => (int) $h['paired_at'],
                'online' => $h['seen_at'] > time() - 90 || in_array($h['host'], $busy, true),
            ],
            q('SELECT * FROM helpers ORDER BY host'),
        );
        out(200, [
            'contacts_due' => contacts_due(),
            'version' => (int) @file_get_contents(__DIR__ . '/../VERSION'),
            'passkeys' => count(passkeys()),
            'helpers' => $helpers,
            'phones' => q('SELECT host, seen_at AS seen, termux, asked_at AS asked FROM phones'),
            'sick' => q(
                "SELECT id, name, json_extract(health, '$.state') AS state FROM drives WHERE ignored = 0 AND health <> '' AND json_extract(health, '$.state') <> 'good'",
            ),
            'standby' =>
                json_decode(
                    (string) @file_get_contents(
                        dirname((string) (getenv('QUEST_DB') ?: '/data/quest.sqlite')) . '/standby.json',
                    ),
                    true,
                ) ?:
                null,
            'jobs' => q('SELECT id, host, model, label, status FROM jobs WHERE kind = \'\' ORDER BY id'),
        ]);

    case 'phone_key': // a new key for one phone; its old one stops working
        $host = (string) ($in['host'] ?? '');
        preg_match('/\Aphone-[0-9a-f]{8}\z/', $host) || ($host = 'phone-' . bin2hex(random_bytes(4)));
        $key = bin2hex(random_bytes(24));
        q(
            'INSERT INTO phones (host, token_hash, created_at, termux) VALUES (?, ?, ?, ?) ON CONFLICT(host) DO UPDATE SET token_hash = excluded.token_hash, created_at = excluded.created_at, termux = excluded.termux, seen_at = 0, asked_at = 0',
            [$host, hash('sha256', $key), time(), (int) (($in['termux'] ?? false) === true)],
        );
        out(200, ['host' => $host, 'key' => $key] + for_command());

    case 'phone_scan': // the phone asks for this itself, while Termux is open there
        q('UPDATE phones SET asked_at = ? WHERE host = ? AND termux = 1', [time(), (string) ($in['host'] ?? '')]);
        out(200, ['ok' => true]);

    case 'phone_off':
        q('DELETE FROM phones WHERE host = ?', [(string) ($in['host'] ?? '')]);
        out(200, ['ok' => true]);

    case 'scan':
        q('UPDATE helpers SET scanned_at = 0 WHERE host = ?', [(string) ($in['host'] ?? '')]);
        out(200, ['ok' => true]);

    case 'disconnect': // the token stops working at once
        q('DELETE FROM helpers WHERE host = ?', [(string) ($in['host'] ?? '')]);
        q('DELETE FROM jobs WHERE host = ?', [(string) ($in['host'] ?? '')]);
        out(200, ['ok' => true]);

    case 'ask':
        foreach (['host', 'model', 'label', 'prompt'] as $k) {
            if (!is_string($in[$k] ?? null) || $in[$k] === '') {
                out(422, ['error' => "Needs $k"]);
            }
        }
        ai_on() || out(422, ['error' => 'Your AI is switched off. You can switch it on under Settings']);
        in_array($in['model'], ai_models($in['host']), true) ||
            out(422, ['error' => 'That model is not on that computer']);
        q("SELECT COUNT(*) AS n FROM jobs WHERE status IN ('queued', 'running') AND kind = ''")[0]['n'] < 20 ||
            out(422, ['error' => 'Your AI still has 20 tasks to do. Wait for those first']);
        q('INSERT INTO jobs (host, model, label, request) VALUES (?, ?, ?, ?)', [
            $in['host'],
            $in['model'],
            mb_substr($in['label'], 0, 500),
            ai_request($in['model'], $in['prompt'], $in['format'] ?? 'json', 16384, 4000),
        ]);
        out(200, ['ok' => true]);

    case 'answer': // shows a finished answer without taking it, so it can be checked first
        $row = q("SELECT label, content FROM jobs WHERE id = ? AND status = 'done'", [(int) ($in['id'] ?? 0)]);
        out(200, $row[0] ?? ['gone' => true]);

    case 'claim': // hands a finished answer to exactly one open page
        $row = q("DELETE FROM jobs WHERE id = ? AND status IN ('done', 'error') RETURNING label, content, error", [
            (int) ($in['id'] ?? 0),
        ]);
        out(200, $row[0] ?? ['gone' => true]);

    case 'cancel':
        q('DELETE FROM jobs WHERE id = ?', [(int) ($in['id'] ?? 0)]);
        out(200, ['ok' => true]);
}

$id = $in['id'] ?? null;
if (!is_string($id) || !preg_match('/\A[\w-]{1,80}\z/', $id) || !array_key_exists('data', $in)) {
    out(422, ['error' => 'Needs an id and data']);
}
if ($in['data'] === null) {
    q('DELETE FROM items WHERE id = ?', [$id]);
} elseif (
    is_array($in['data']) &&
    in_array($in['data']['t'] ?? '', ['asset', 'upkeep', 'quest', 'service', 'key', 'place', 'app'], true)
) {
    save($id, $in['data']);
} else {
    out(422, ['error' => 'Unknown item type']);
}
out(200, ['ok' => true]);
