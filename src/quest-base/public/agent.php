<?php
// Where helpers call in. A helper can fetch its own AI tasks, send answers, and
// send its own scan, app time and lists of files. It cannot read your items, and this file never sends commands.
declare(strict_types=1);
require __DIR__ . '/lib.php';
require __DIR__ . '/day.php';
require __DIR__ . '/ai.php';
require __DIR__ . '/sorter.php';
require __DIR__ . '/videos.php';
require __DIR__ . '/nextcloud.php';

$do = (string) ($_GET['do'] ?? '');

if ($do === 'file') {
    $name = (string) ($_GET['name'] ?? '');
    in_array($name, ['quest-helper.sh', 'quest-helper.ps1'], true) || out(404, ['error' => 'No such file']);
    header('Content-Type: text/plain; charset=utf-8');
    header('Cache-Control: no-store');
    readfile(__DIR__ . '/../helper/' . $name);
    exit();
}
$_SERVER['REQUEST_METHOD'] === 'POST' || out(405, ['error' => 'Use POST']);

if ($do === 'where') {
    // a phone's OwnTracks app reporting where it is
    track();
}
if ($do === 'phone_due') {
    // Termux on an Android phone asking whether a scan is wanted: once a day, or after Scan now
    $row =
        q('SELECT seen_at, asked_at FROM phones WHERE token_hash = ? AND termux = 1', [
            hash('sha256', is_string($k = body(1024)['key'] ?? null) ? $k : ''),
        ])[0] ?? null;
    $row || out(401, ['error' => 'This phone was disconnected. Make a new key on the website']);
    out(200, ['due' => $row['asked_at'] > 0 || $row['seen_at'] < time() - 86400]);
}
if ($do === 'phone') {
    // an iPhone shortcut or an Android phone reporting on itself, and nothing else
    $in = body(32768);
    $text = fn(string $k) => is_scalar($in[$k] ?? null) ? mb_substr(trim((string) $in[$k]), 0, 100) : '';
    $phone =
        q('UPDATE phones SET seen_at = ?, asked_at = 0 WHERE token_hash = ? RETURNING host, termux', [
            time(),
            hash('sha256', $text('key')),
        ])[0] ?? null;
    $phone || out(401, ['error' => 'This phone was disconnected. Make a new key on the website']);
    $system = $text('system');
    if ($phone['termux']) {
        $patch = preg_match('/\A\d{4}-\d\d-\d\d\z/', $text('patch')) ? ', security update ' . $text('patch') : '';
        $spec = array_filter(
            [
                'model' => $text('model'),
                'code' => $text('code'),
                'os' => $system === '' ? '' : "Android $system$patch",
                'ram' => $text('ram'),
                'disk' => $text('disk'),
            ],
            fn($x) => $x !== '',
        );
        $spec || out(422, ['error' => 'This phone told nothing about itself']);
        $keys = [];
        foreach (array_slice(is_array($in['keys'] ?? null) ? $in['keys'] : [], 0, 20) as $k) {
            // only what is a public key for certain
            is_string($k['pub'] ?? null) &&
                is_string($k['name'] ?? null) &&
                preg_match('/\A(ssh-|ecdsa-|sk-)[\w@.-]+ [A-Za-z0-9+\/=]{40,}( [^\r\n]*)?\z/', $k['pub']) &&
                ($keys[] = ['name' => mb_substr($k['name'], 0, 80), 'pub' => $k['pub']]);
        }
        save('scan-' . $phone['host'], [
            't' => 'scan',
            'data' => ['scan' => 1, 'host' => $phone['host'], 'kind' => 'phone', 'spec' => $spec, 'keys' => $keys],
        ]);
        out(200, ['ok' => 'Quest base has it']);
    }
    $spec = array_filter(
        ['model' => $text('model'), 'os' => preg_match('/\A[\d.]+\z/', $system) ? "iOS $system" : $system],
        fn($x) => $x !== '',
    );
    $spec || out(422, ['error' => 'The model and system fields are empty. Check them in the shortcut']);
    save('scan-' . $phone['host'], [
        't' => 'scan',
        'data' => ['scan' => 1, 'host' => $phone['host'], 'kind' => 'phone', 'spec' => $spec],
    ]);
    out(200, ['ok' => 'Quest base has it']);
}

$hash = hash('sha256', (string) ($_SERVER['HTTP_X_QUEST_TOKEN'] ?? ''));

if ($do === 'pair') {
    $host = strtolower(trim((string) file_get_contents('php://input', false, null, 0, 100)));
    preg_match('/\A[a-z0-9][a-z0-9_-]{0,62}\z/', $host) || out(422, ['error' => 'Bad computer name']);
    $old = q('SELECT token_hash, seen_at FROM helpers WHERE host = ?', [$host]);
    if ($old && $old[0]['seen_at'] > time() - 90 && !hash_equals($old[0]['token_hash'], $hash)) {
        out(409, [
            'error' => "Another computer named $host is connected. Add a different name at the end of the command, or disconnect the other one first",
        ]);
    }
    $ok = q('DELETE FROM pair_codes WHERE code_hash = ? AND expires_at >= ? RETURNING 1', [
        hash('sha256', (string) ($_SERVER['HTTP_X_QUEST_CODE'] ?? '')),
        time(),
    ]);
    $ok || out(401, ['error' => 'That code was used already or has expired. Get a new command from the website']);
    $token = bin2hex(random_bytes(24));
    q(
        'INSERT INTO helpers (host, token_hash, paired_at) VALUES (?, ?, ?) ON CONFLICT(host) DO UPDATE SET token_hash = excluded.token_hash, paired_at = excluded.paired_at, scanned_at = 0, seen_at = 0',
        [$host, hash('sha256', $token), time()],
    );
    header('Content-Type: text/plain');
    exit($token);
}

$host = q('SELECT host FROM helpers WHERE token_hash = ?', [$hash])[0]['host'] ?? null;
$host !== null || out(401, ['error' => 'This computer was disconnected']);

switch ($do) {
    case 'models': // the raw list from Ollama, or an empty body when it is not running
        $j = json_decode((string) file_get_contents('php://input', false, null, 0, 262144), true);
        $names = [];
        foreach (is_array($j['models'] ?? null) ? $j['models'] : [] as $m) {
            $n = $m['name'] ?? null;
            if (
                is_string($n) &&
                strlen($n) < 200 &&
                !str_contains($n, 'embed') &&
                !str_contains($n, 'cloud') &&
                !isset($m['remote_host'])
            ) {
                // no model that runs at someone else's
                $names[] = $n;
            }
        }
        q(
            'UPDATE helpers SET models = ?, seen_at = ?, scanned_at = CASE WHEN version < ? THEN 0 ELSE scanned_at END, version = ?, ai_off = ?, ai_open = ?, ai_heat = ?, ai_move = ? WHERE host = ?',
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
        out(200, ['ok' => true]);

    case 'next': // waits up to 25 seconds for something to do
        nc_backup_when_due();
        news_when_due();
        // A game is open there, or it is too hot: then it gets no AI work at all.
        $hold = in_array($_SERVER['HTTP_X_QUEST_HOLD'] ?? '', ['game', 'hot'], true)
            ? $_SERVER['HTTP_X_QUEST_HOLD']
            : '';
        q('UPDATE helpers SET seen_at = ?, ai_hold = ? WHERE host = ?', [time(), $hold, $host]);
        // A task whose helper vanished goes back in the queue, three tries at most.
        q(
            "UPDATE jobs SET status = CASE WHEN attempts >= 3 THEN 'error' ELSE 'queued' END, error = 'The computer stopped answering' WHERE status = 'running' AND kind = '' AND started_at < ?",
            [time() - 660],
        );
        $free = $idle = ($_SERVER['HTTP_X_QUEST_IDLE'] ?? '') === '1'; // nobody has used it for 5 minutes, and no game runs
        for ($end = time() + 25; ; sleep(1)) {
            $job =
                $hold !== ''
                    ? null
                    : q(
                            "UPDATE jobs SET status = 'running', attempts = attempts + 1, started_at = ? WHERE id = (SELECT id FROM jobs WHERE host = ? AND status = 'queued' ORDER BY id LIMIT 1) RETURNING id, request, kind, hot",
                            [time(), $host],
                        )[0] ?? null;
            if (!$job && $idle && $hold === '') {
                $idle = false;
                $job = find_next($host) ?? (news_next($host) ?? sorter_next($host));
            }
            if ($job) {
                header('X-Quest-Do: ask');
                header('X-Quest-Job: ' . $job['id']);
                $job['kind'] === '' || header('X-Quest-Rest: 1'); // stops as soon as you are back
                header('Content-Type: application/json');
                header('Cache-Control: no-store');
                // While you use that computer, or after it got too hot, it may use half of its processor.
                exit(
                    $job['kind'] === '' && (!$free || ($job['hot'] ?? 0) > 0)
                        ? ai_gently($job['request'], (int) ($_SERVER['HTTP_X_QUEST_THREADS'] ?? 0))
                        : $job['request']
                );
            }
            if (
                q('UPDATE helpers SET scanned_at = ? WHERE host = ? AND scanned_at < ? RETURNING 1', [
                    time(),
                    $host,
                    time() - 86400,
                ])
            ) {
                header('X-Quest-Do: scan');
                out(200, ['ok' => true]);
            }
            if (time() >= $end) {
                header('X-Quest-Do: wait');
                out(200, ['ok' => true]);
            }
        }

    case 'result': // the raw answer from Ollama, passed on untouched by the helper
        $j = json_decode((string) file_get_contents('php://input', false, null, 0, 1048576), true);
        $content = $j['message']['content'] ?? null;
        $error = is_string($content)
            ? null
            : (is_string($j['error'] ?? null)
                ? mb_substr($j['error'], 0, 300)
                : 'Ollama did not answer');
        $job =
            q(
                "SELECT id, host, model, label, kind, started_at FROM jobs WHERE id = ? AND host = ? AND status = 'running'",
                [(int) ($_GET['job'] ?? 0), $host],
            )[0] ?? null;
        $job && ai_note($job, $error ?? '');
        $later = $_GET['later'] ?? '';
        if ($job && $job['kind'] === '' && in_array($later, ['game', 'hot'], true)) {
            // what you typed is not lost: it goes on afterwards
            q(
                "UPDATE jobs SET status = CASE WHEN hot + ? >= 3 THEN 'error' ELSE 'queued' END, error = 'That computer gets too hot with this model. Choose a smaller one', attempts = attempts - 1, hot = hot + ? WHERE id = ?",
                [(int) ($later === 'hot'), (int) ($later === 'hot'), $job['id']],
            );
            q('UPDATE helpers SET seen_at = ?, ai_hold = ? WHERE host = ?', [time(), $later, $host]);
            out(200, ['ok' => true]);
        }
        if ($job && $job['kind'] !== '') {
            q('DELETE FROM jobs WHERE id = ?', [$job['id']]);
            $done = ['news' => news_result(...), 'sites' => find_result(...)][$job['kind']] ?? sorter_result(...);
            $done($job, $error ? null : $content);
            out(200, ['ok' => true]);
        }
        q('UPDATE jobs SET status = ?, content = ?, error = ? WHERE id = ? AND host = ? AND status = ?', [
            $error ? 'error' : 'done',
            $error ? null : $content,
            $error,
            (int) ($_GET['job'] ?? 0),
            $host,
            'running',
        ]);
        q('UPDATE helpers SET seen_at = ? WHERE host = ?', [time(), $host]);
        out(200, ['ok' => true]);

    case 'videos': // YouTube pages from the browser extension, to find the channel
        videos();

    case 'quarters': // the same, by quarter of an hour
    case 'activity': // app time, only from a computer where you turned it on
        activity($host);

    case 'drive': // names, sizes and dates of the files in a folder you chose there
        drive_step($host);

    case 'scan':
        $in = body(262144);
        ($in['scan'] ?? null) === 1 || out(422, ['error' => 'Not a scan']);
        $in['host'] = $host; // a helper can only report on itself
        save('scan-' . $host, ['t' => 'scan', 'data' => $in]);
        out(200, ['ok' => true]);
}
out(404, ['error' => 'Unknown request']);
