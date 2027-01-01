<?php
// Videos from other sites, passed on to the device that asks. This server keeps none of them.
// The work is done by a service of its own (system/video.py), so nothing here ever runs a program.
declare(strict_types=1);
require_once __DIR__ . '/lib.php';

const GRAB_SOCKET = '/run/quest-video.sock';

function grab_tables(PDO $pdo): void
{
    $pdo->exec(
        "CREATE TABLE IF NOT EXISTS grabs (id TEXT PRIMARY KEY, at INTEGER NOT NULL, sent INTEGER NOT NULL DEFAULT 0, size INTEGER NOT NULL DEFAULT 0, state TEXT NOT NULL DEFAULT 'waiting', error TEXT NOT NULL DEFAULT '')",
    );
}

/** Asks one question. Returns the open connection and the first line of the answer. */
function grab_ask(array $ask, int $wait): array
{
    $s =
        @stream_socket_client('unix://' . (getenv('QUEST_VIDEO') ?: GRAB_SOCKET), $no, $why, 5) ?:
        throw new RuntimeException('off');
    fwrite($s, json_encode($ask, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES) . "\n");
    stream_set_timeout($s, $wait);
    $a = json_decode((string) fgets($s, 4194304), true);
    is_array($a) ||
        throw new RuntimeException(
            stream_get_meta_data($s)['timed_out']
                ? 'That site took too long to answer'
                : 'Three videos are being fetched already. Wait for one of them',
        );
    isset($a['error']) && throw new RuntimeException((string) $a['error']);
    return [$s, $a];
}

function grab_op(array $in): void
{
    $id = is_string($in['id'] ?? null) && preg_match('/\A[a-z0-9]{8,40}\z/', $in['id']) ? $in['id'] : '';
    try {
        switch ($in['op'] ?? '') {
            case 'grab': // is it switched on, and how new is yt-dlp
                try {
                    out(200, [
                        'on' => true,
                        'version' => (string) (grab_ask(['do' => 'hello'], 30)[1]['version'] ?? ''),
                    ]);
                } catch (RuntimeException $x) {
                    out(200, ['on' => $x->getMessage() !== 'off', 'version' => '']);
                }

            case 'grab_look':
                set_time_limit(120);
                out(
                    200,
                    grab_ask(
                        [
                            'do' => 'look',
                            'url' => is_string($in['url'] ?? null) ? mb_substr(trim($in['url']), 0, 2000) : '',
                        ],
                        100,
                    )[1],
                );

            case 'grab_state':
                out(
                    200,
                    q('SELECT sent, size, state, error FROM grabs WHERE id = ?', [$id])[0] ?? [
                        'sent' => 0,
                        'size' => 0,
                        'state' => 'waiting',
                        'error' => '',
                    ],
                );
        }
    } catch (RuntimeException $x) {
        out(502, ['error' => $x->getMessage() === 'off' ? 'Videos are not switched on yet' : $x->getMessage()]);
    }
}

if (realpath((string) ($_SERVER['SCRIPT_FILENAME'] ?? '')) !== __FILE__) {
    return; // only its functions were wanted
}

need_login();
// Another website must not be able to start a download here.
in_array($_SERVER['HTTP_SEC_FETCH_SITE'] ?? 'same-origin', ['same-origin', 'none'], true) ||
    out(403, ['error' => 'Start it from the page itself']);
$get = fn(string $k) => is_string($_GET[$k] ?? null) ? $_GET[$k] : '';
$id = $get('id');
(preg_match('/\A[a-z0-9]{8,40}\z/', $id) && preg_match('/\A(v\d{1,5}|mp3|m4a)\z/', $get('want'))) ||
    out(422, ['error' => 'Choose a quality first']);
q('DELETE FROM grabs WHERE at < ?', [time() - 86400]);
q(
    'INSERT INTO grabs (id, at) VALUES (?, ?) ON CONFLICT(id) DO UPDATE SET at = excluded.at, sent = 0, size = 0, state = \'waiting\', error = \'\'',
    [$id, time()],
);
$note = fn(string $state, int $sent, string $error = '') => q(
    'UPDATE grabs SET state = ?, sent = ?, error = ? WHERE id = ?',
    [$state, $sent, $error, $id],
);
try {
    set_time_limit(0);
    ignore_user_abort(true); // to write down that it stopped
    [$s, $a] = grab_ask(['do' => 'get', 'url' => mb_substr($get('url'), 0, 2000), 'want' => $get('want')], 180);
} catch (RuntimeException $x) {
    $why = $x->getMessage() === 'off' ? 'Videos are not switched on yet' : $x->getMessage();
    $note('failed', 0, $why);
    http_response_code(204); // the page tells what went wrong; the browser has nothing to open
    exit();
}
$size = (int) $a['size'];
q('UPDATE grabs SET size = ? WHERE id = ?', [$size, $id]);
header('Content-Type: application/octet-stream');
header("Content-Disposition: attachment; filename*=UTF-8''" . rawurlencode((string) $a['name']));
header('Cache-Control: no-store');
header('X-Accel-Buffering: no');
$size > 0 && header("Content-Length: $size");
$sent = 0;
$told = 0;
$held = ''; // the last byte is not part of the video: it says whether all of it came
stream_set_timeout($s, 120);
while (!feof($s) && !connection_aborted()) {
    $piece = fread($s, 262144);
    if ($piece === false || $piece === '') {
        if (stream_get_meta_data($s)['timed_out']) {
            break;
        }
        continue;
    }
    $held .= $piece;
    echo substr($held, 0, -1);
    $sent += strlen($held) - 1;
    $held = $held[-1];
    flush();
    if ($told < time() - 1) {
        $told = time();
        $note('running', $sent);
    }
}
$gone = connection_aborted() === 1;
fclose($s);
$gone
    ? $note('stopped', $sent)
    : ($held === "\x01"
        ? $note('done', $sent)
        : $note('failed', $sent, 'The video broke off halfway. Remove that file and try again'));
