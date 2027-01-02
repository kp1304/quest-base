<?php
// Computers that are connected. Each runs a small helper, which signs in with a token of its own.
// What a helper asks starts with agent_; the rest is what the page asks.
declare(strict_types=1);

const HELPER_FILES = ['quest-helper.sh', 'quest-helper.ps1'];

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

/** A one-time code for connecting a computer, good for 15 minutes. */
function pair(array $in): array
{
    $code = bin2hex(random_bytes(12));
    q('DELETE FROM pair_codes WHERE expires_at < ?', [time()]);
    q('INSERT INTO pair_codes VALUES (?, ?)', [hash('sha256', $code), time() + 900]);
    return ['now' => time(), 'code' => $code] + for_command();
}

/** What the page asks every few seconds: who is online, what is waiting, and what needs you. Also starts the daily work. */
function status(array $in): array
{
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
    return [
        'contacts_due' => contacts_due(),
        'version' => (int) @file_get_contents(__DIR__ . '/../VERSION'),
        'passkeys' => count(passkey_list()),
        'helpers' => $helpers,
        'phones' => q('SELECT host, seen_at AS seen, termux, asked_at AS asked FROM phones'),
        'sick' => q(
            "SELECT id, name, json_extract(health, '$.state') AS state
                FROM drives
                WHERE ignored = 0 AND health <> '' AND json_extract(health, '$.state') <> 'good'",
        ),
        'standby' => json_decode((string) @file_get_contents(dirname(db_file()) . '/standby.json'), true) ?: null,
        'chat' => (string) setting('ai_chat'),
        'jobs' => q("SELECT id, host, model, label, status FROM jobs WHERE kind = '' AND label <> ? ORDER BY id", [
            CHAT,
        ]),
    ];
}

/** Scan now: the helper does it the next time it asks for work. */
function scan(array $in): array
{
    q('UPDATE helpers SET scanned_at = 0 WHERE host = ?', [(string) ($in['host'] ?? '')]);
    return OK;
}

/** The token stops working at once. */
function disconnect(array $in): array
{
    q('DELETE FROM helpers WHERE host = ?', [(string) ($in['host'] ?? '')]);
    q('DELETE FROM jobs WHERE host = ?', [(string) ($in['host'] ?? '')]);
    return OK;
}

// What a helper asks.

/** The helper program itself, for connecting a computer. */
function agent_file(): never
{
    $name = text_in($_GET, 'name');
    abort_unless(in_array($name, HELPER_FILES, true), 404, 'No such file');
    header('Content-Type: text/plain; charset=utf-8');
    header('Cache-Control: no-store');
    readfile(__DIR__ . '/../helper/' . $name);
    exit();
}

/** The hash of the token that a helper sends with everything. */
function agent_token(): string
{
    return hash('sha256', (string) ($_SERVER['HTTP_X_QUEST_TOKEN'] ?? ''));
}

/** The name of the computer that calls. */
function agent_host(): string
{
    return q('SELECT host FROM helpers WHERE token_hash = ?', [agent_token()])[0]['host'] ??
        abort(401, 'This computer was disconnected');
}

/** Trades a code from the page for a token. From then on that computer can report. */
function agent_pair(): never
{
    $host = strtolower(trim(raw_body(100)));
    abort_unless(preg_match('/\A[a-z0-9][a-z0-9_-]{0,62}\z/', $host), 422, 'Bad computer name');
    $old = q('SELECT token_hash, seen_at FROM helpers WHERE host = ?', [$host]);
    if ($old && $old[0]['seen_at'] > time() - 90 && !hash_equals($old[0]['token_hash'], agent_token())) {
        abort(
            409,
            "Another computer named $host is connected. Add a different name at the end of the command, or disconnect the other one first",
        );
    }
    $ok = q('DELETE FROM pair_codes WHERE code_hash = ? AND expires_at >= ? RETURNING 1', [
        hash('sha256', (string) ($_SERVER['HTTP_X_QUEST_CODE'] ?? '')),
        time(),
    ]);
    abort_unless($ok, 401, 'That code was used already or has expired. Get a new command from the website');
    $token = bin2hex(random_bytes(24));
    q(
        'INSERT INTO helpers (host, token_hash, paired_at)
            VALUES (?, ?, ?)
            ON CONFLICT(host) DO UPDATE SET token_hash = excluded.token_hash, paired_at = excluded.paired_at, scanned_at = 0, seen_at = 0',
        [$host, hash('sha256', $token), time()],
    );
    header('Content-Type: text/plain');
    exit($token);
}

/** What Ollama has there, as the raw list or an empty body when it is not running, and how the AI is set there. */
function agent_models(string $host): never
{
    $j = json_decode(raw_body(262144), true);
    $names = [];
    foreach (is_array($j['models'] ?? null) ? $j['models'] : [] as $m) {
        $n = $m['name'] ?? null;
        // no model that runs at someone else's, and none that cannot talk
        if (
            is_string($n) &&
            strlen($n) < 200 &&
            !str_contains($n, 'embed') &&
            !str_contains($n, 'cloud') &&
            !isset($m['remote_host'])
        ) {
            $names[] = $n;
        }
    }
    q(
        'UPDATE helpers SET models = ?, seen_at = ?, scanned_at = CASE WHEN version < ? THEN 0 ELSE scanned_at END, version = ?, ai_off = ?, ai_open = ?, ai_heat = ?, ai_move = ?
            WHERE host = ?',
        [
            json_encode(array_slice($names, 0, 100)),
            time(),
            ($v = (int) ($_SERVER['HTTP_X_QUEST_VERSION'] ?? 1)),
            $v,
            (int) (($_SERVER['HTTP_X_QUEST_AI'] ?? '') === 'off'),
            (int) (($_SERVER['HTTP_X_QUEST_OPEN'] ?? '') === '1'),
            min(150, (int) ($_SERVER['HTTP_X_QUEST_HEAT'] ?? 0)),
            preg_match('/\A[A-Z]:\z/', $_SERVER['HTTP_X_QUEST_MOVE'] ?? '') ? $_SERVER['HTTP_X_QUEST_MOVE'] : '',
            $host,
        ],
    );
    out(200, OK);
}

/** What is in that computer: its parts, programs, services and public keys. */
function agent_scan(string $host): never
{
    $in = body(262144);
    abort_unless(($in['scan'] ?? null) === 1, 422, 'Not a scan');
    $in['host'] = $host; // a helper can only report on itself
    save('scan-' . $host, ['t' => 'scan', 'data' => $in]);
    out(200, OK);
}
