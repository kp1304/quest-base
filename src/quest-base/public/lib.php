<?php
declare(strict_types=1);
require_once __DIR__ . '/drives.php';
require_once __DIR__ . '/news.php';
require_once __DIR__ . '/newsfind.php';
require_once __DIR__ . '/clouds.php';
require_once __DIR__ . '/oauth.php';
require_once __DIR__ . '/grab.php';
require_once __DIR__ . '/push.php';

function out(int $code, mixed $body): never
{
    http_response_code($code);
    header('Content-Type: application/json');
    header('Cache-Control: no-store');
    header('X-Quest-Version: ' . (int) @file_get_contents(__DIR__ . '/../VERSION')); // so an open page notices an update
    echo json_encode($body, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit();
}

/** Checks a 6-digit authenticator code. Returns its time step, or 0 when wrong. */
function totp_step(string $secret, string $code): int
{
    $bits = '';
    foreach (str_split($secret) as $c) {
        $bits .= str_pad(decbin((int) strpos('ABCDEFGHIJKLMNOPQRSTUVWXYZ234567', $c)), 5, '0', STR_PAD_LEFT);
    }
    $key = implode(
        '',
        array_map(fn($b) => chr((int) bindec($b)), array_filter(str_split($bits, 8), fn($b) => strlen($b) === 8)),
    );
    $now = intdiv(time(), 30);
    $found = 0;
    foreach ([$now - 1, $now, $now + 1] as $step) {
        $h = hash_hmac('sha1', pack('J', $step), $key, true);
        $n = (unpack('N', $h, ord($h[19]) & 15)[1] & 0x7fffffff) % 1000000;
        if (hash_equals(sprintf('%06d', $n), $code)) {
            $found = $step;
        }
    }
    return $found;
}

const COOKIE = '__Host-quest';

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

function visitor(): string
{
    // Only the tunnel can reach this server, so Cloudflare's address header can be trusted.
    $ip = substr((string) ($_SERVER['HTTP_CF_CONNECTING_IP'] ?? ($_SERVER['REMOTE_ADDR'] ?? '')), 0, 45);
    // One IPv6 customer owns a whole /64, so count that as one visitor.
    return str_contains($ip, ':') ? bin2hex(substr((string) @inet_pton($ip), 0, 8)) : $ip;
}

/** Counts a guess before checking it, so parallel guesses count too. Slows down guessing. */
function count_try(): void
{
    q('DELETE FROM login_tries WHERE at < ?', [time() - 900]);
    q('INSERT INTO login_tries (ip, at) VALUES (?, ?)', [visitor(), time()]);
    $n = q('SELECT COUNT(*) AS everyone, COALESCE(SUM(ip = ?), 0) AS mine FROM login_tries', [visitor()])[0];
    if ($n['mine'] > 5 || $n['everyone'] > 40) {
        out(429, ['error' => 'Too many tries. Wait 15 minutes, then try again']);
    }
}

function clear_tries(): void
{
    q('DELETE FROM login_tries WHERE ip = ?', [visitor()]);
}

/** Checks an authenticator code. Each one works once, even inside its 30 seconds. */
function code_ok(string $code): bool
{
    $step = totp_step((string) getenv('QUEST_TOTP'), (string) preg_replace('/\s/', '', $code));
    return $step > 0 &&
        q(
            "INSERT INTO settings VALUES ('totp_step', ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value WHERE CAST(value AS INTEGER) < CAST(excluded.value AS INTEGER) RETURNING 1",
            [(string) $step],
        );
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
            time() + ($stay ? 90 * 86400 : 43200),
            (int) $stay,
            device_name(),
            visitor(),
            time(),
        ],
    );
    set_session_cookie($token, $stay ? time() + 90 * 86400 : 0);
    out(200, ['ok' => true]);
}

/** Signs in with the name, password and code. */
function login(array $in): never
{
    $hash = (string) getenv('QUEST_PASSWORD_HASH');
    if ($hash === '' || strlen((string) getenv('QUEST_TOTP')) < 32) {
        out(503, ['error' => 'The login is not set up. Run the installer again on the server']);
    }
    count_try();
    $str = fn(string $k) => is_string($in[$k] ?? null) ? $in[$k] : '';
    $ok =
        password_verify(substr($str('password'), 0, 200), $hash) &&
        hash_equals((string) getenv('QUEST_USER'), trim($str('user')));
    if (!$ok || !code_ok($str('code'))) {
        out(401, ['error' => 'The name, password or code is wrong. If the code was just used, wait for the next one']);
    }
    clear_tries();
    start_session(($in['stay'] ?? false) === true);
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
        q('UPDATE sessions SET expires_at = ? WHERE token_hash = ?', [time() + 90 * 86400, $id]);
        set_session_cookie($token, time() + 90 * 86400);
    }
    return $id;
}

function db(): PDO
{
    static $pdo = null;
    if ($pdo) {
        return $pdo;
    }
    $pdo = new PDO('sqlite:' . (getenv('QUEST_DB') ?: '/data/quest.sqlite'));
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
    $pdo->exec('PRAGMA busy_timeout=20000');
    $pdo->exec('CREATE TABLE IF NOT EXISTS items (id TEXT PRIMARY KEY, data TEXT NOT NULL, updated_at TEXT NOT NULL)');
    // Helpers sign in with a token; only its hash is kept here. Times are Unix seconds.
    $pdo->exec(
        "CREATE TABLE IF NOT EXISTS helpers (host TEXT PRIMARY KEY, token_hash TEXT NOT NULL, models TEXT NOT NULL DEFAULT '[]', seen_at INTEGER NOT NULL DEFAULT 0, scanned_at INTEGER NOT NULL DEFAULT 0)",
    );
    $cols = array_column($pdo->query('PRAGMA table_info(helpers)')->fetchAll(), 'name');
    foreach (['version', 'paired_at', 'activity_at', 'ai_off', 'ai_open', 'ai_heat'] as $c) {
        // added later, so older installs get them here
        in_array($c, $cols, true) || $pdo->exec("ALTER TABLE helpers ADD COLUMN $c INTEGER NOT NULL DEFAULT 0");
    }
    foreach (['ai_hold', 'ai_move'] as $c) {
        in_array($c, $cols, true) || $pdo->exec("ALTER TABLE helpers ADD COLUMN $c TEXT NOT NULL DEFAULT ''");
    }
    $pdo->exec('CREATE TABLE IF NOT EXISTS pair_codes (code_hash TEXT PRIMARY KEY, expires_at INTEGER NOT NULL)');
    $pdo->exec(
        "CREATE TABLE IF NOT EXISTS jobs (id INTEGER PRIMARY KEY AUTOINCREMENT, host TEXT NOT NULL, model TEXT NOT NULL, label TEXT NOT NULL, request TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'queued', attempts INTEGER NOT NULL DEFAULT 0, started_at INTEGER, content TEXT, error TEXT)",
    );
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS sessions (token_hash TEXT PRIMARY KEY, created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL, stay INTEGER NOT NULL)',
    );
    $cols = array_column($pdo->query('PRAGMA table_info(sessions)')->fetchAll(), 'name');
    foreach (
        [
            "name TEXT NOT NULL DEFAULT ''",
            "device TEXT NOT NULL DEFAULT ''",
            "address TEXT NOT NULL DEFAULT ''",
            'seen_at INTEGER NOT NULL DEFAULT 0',
        ]
        as $c
    ) {
        in_array(strtok($c, ' '), $cols, true) || $pdo->exec("ALTER TABLE sessions ADD COLUMN $c");
    }
    $pdo->exec('CREATE TABLE IF NOT EXISTS login_tries (ip TEXT NOT NULL, at INTEGER NOT NULL)');
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS passkeys (id TEXT PRIMARY KEY, site TEXT NOT NULL, name TEXT NOT NULL, public_key TEXT NOT NULL, counter INTEGER NOT NULL, created_at INTEGER NOT NULL, used_at INTEGER NOT NULL)',
    );
    $pdo->exec('CREATE TABLE IF NOT EXISTS used_challenges (hash TEXT PRIMARY KEY, until INTEGER NOT NULL)');
    // A phone's key can only send a scan of that phone. Only its hash is kept. An iPhone sends its model and system;
    // with termux it is an Android phone, which also sends its memory, storage and public SSH keys.
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS phones (host TEXT PRIMARY KEY, token_hash TEXT NOT NULL, created_at INTEGER NOT NULL, seen_at INTEGER NOT NULL DEFAULT 0)',
    );
    $cols = array_column($pdo->query('PRAGMA table_info(phones)')->fetchAll(), 'name');
    foreach (['termux', 'asked_at'] as $c) {
        in_array($c, $cols, true) || $pdo->exec("ALTER TABLE phones ADD COLUMN $c INTEGER NOT NULL DEFAULT 0");
    }
    // A tracker is a phone that reports where it is. Its history stays after it is disconnected.
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS trackers (id TEXT PRIMARY KEY, name TEXT NOT NULL, token_hash TEXT NOT NULL, paused INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, seen_at INTEGER NOT NULL DEFAULT 0)',
    );
    // The phone in Gear it belongs to.
    in_array('asset', array_column($pdo->query('PRAGMA table_info(trackers)')->fetchAll(), 'name'), true) ||
        $pdo->exec("ALTER TABLE trackers ADD COLUMN asset TEXT NOT NULL DEFAULT ''");
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS places (device TEXT NOT NULL, at INTEGER NOT NULL, lat REAL NOT NULL, lon REAL NOT NULL, acc INTEGER, batt INTEGER, PRIMARY KEY (device, at)) WITHOUT ROWID',
    );
    $pdo->exec('CREATE INDEX IF NOT EXISTS places_at ON places (at)');
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS activity (host TEXT NOT NULL, day TEXT NOT NULL, app TEXT NOT NULL, title TEXT NOT NULL, seconds INTEGER NOT NULL, PRIMARY KEY (day, host, app, title)) WITHOUT ROWID',
    );
    // The same per quarter of an hour, 0 to 95. Names are kept once, because they repeat a lot.
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS activity_names (id INTEGER PRIMARY KEY, app TEXT NOT NULL, title TEXT NOT NULL, UNIQUE (app, title))',
    );
    // What your own AI made of a window name: the site, a few words, and a group. See sorter.php.
    $cols = array_column($pdo->query('PRAGMA table_info(activity_names)')->fetchAll(), 'name');
    foreach (
        [
            "site TEXT NOT NULL DEFAULT ''",
            "about TEXT NOT NULL DEFAULT ''",
            "grp TEXT NOT NULL DEFAULT ''",
            'tries INTEGER NOT NULL DEFAULT 0',
        ]
        as $c
    ) {
        in_array(strtok($c, ' '), $cols, true) || $pdo->exec("ALTER TABLE activity_names ADD COLUMN $c");
    }
    in_array('kind', array_column($pdo->query('PRAGMA table_info(jobs)')->fetchAll(), 'name'), true) ||
        $pdo->exec("ALTER TABLE jobs ADD COLUMN kind TEXT NOT NULL DEFAULT ''");
    in_array('hot', array_column($pdo->query('PRAGMA table_info(jobs)')->fetchAll(), 'name'), true) ||
        $pdo->exec('ALTER TABLE jobs ADD COLUMN hot INTEGER NOT NULL DEFAULT 0');
    $pdo->exec(
        "CREATE TABLE IF NOT EXISTS videos (id TEXT PRIMARY KEY, title TEXT NOT NULL, channel TEXT NOT NULL DEFAULT '', tries INTEGER NOT NULL DEFAULT 0, tried_at INTEGER NOT NULL DEFAULT 0)",
    );
    $pdo->exec('CREATE INDEX IF NOT EXISTS videos_title ON videos (title)');
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS activity_slots (day TEXT NOT NULL, host TEXT NOT NULL, slot INTEGER NOT NULL, name INTEGER NOT NULL, seconds INTEGER NOT NULL, PRIMARY KEY (day, host, slot, name)) WITHOUT ROWID',
    );
    drive_tables($pdo);
    news_tables($pdo);
    find_tables($pdo);
    cloud_tables($pdo);
    grab_tables($pdo);
    push_tables($pdo);
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS ai_log (id INTEGER PRIMARY KEY, at INTEGER NOT NULL, host TEXT NOT NULL, model TEXT NOT NULL, kind TEXT NOT NULL, seconds INTEGER NOT NULL, result TEXT NOT NULL)',
    );
    $pdo->exec('CREATE TABLE IF NOT EXISTS contacts (id TEXT PRIMARY KEY, data TEXT NOT NULL)');
    $pdo->exec('CREATE TABLE IF NOT EXISTS settings (name TEXT PRIMARY KEY, value TEXT NOT NULL)');
    return $pdo;
}

/** Runs one statement and returns its rows. */
function q(string $sql, array $args = []): array
{
    $st = db()->prepare($sql);
    $st->execute($args);
    return $st->fetchAll();
}

function save(string $id, array $data): void
{
    q(
        'INSERT INTO items VALUES (?, ?, ?) ON CONFLICT(id) DO UPDATE SET data = excluded.data, updated_at = excluded.updated_at',
        [$id, json_encode($data, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE), gmdate('c')],
    );
}

/** What a command that connects a computer or phone needs to get here, and where its updates come from. */
function for_command(): array
{
    $clean = fn(string $k) => preg_replace('/[^\w.\-]/', '', (string) getenv($k));
    $repo = (string) getenv('QUEST_REPO');
    return [
        'updates' => preg_match('~\A[\w.-]+/[\w.-]+\z~', $repo) ? $repo : '',
        'cfId' => $clean('CF_SERVICE_ID'),
        'cfSecret' => $clean('CF_SERVICE_SECRET'),
    ];
}

function body(int $max): array
{
    $raw = (string) file_get_contents('php://input', false, null, 0, $max + 1);
    if (strlen($raw) > $max) {
        out(413, ['error' => 'Too large']);
    }
    $j = json_decode($raw, true, 32);
    return is_array($j) ? $j : out(400, ['error' => 'Not valid JSON']);
}
