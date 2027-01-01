<?php
// The download of a video from another site. See video_fetch.php for how it is fetched.
declare(strict_types=1);
require __DIR__ . '/lib.php';

need_login();
// Another website must not be able to start a download here.
abort_unless(
    in_array($_SERVER['HTTP_SEC_FETCH_SITE'] ?? 'same-origin', ['same-origin', 'none'], true),
    403,
    'Start it from the page itself',
);
$get = fn(string $k) => text_in($_GET, $k);
$id = $get('id');
abort_unless(
    preg_match('/\A[a-z0-9]{8,40}\z/', $id) && preg_match('/\A(v\d{1,5}|mp3|m4a)\z/', $get('want')),
    422,
    'Choose a quality first',
);
q('DELETE FROM grabs WHERE at < ?', [time() - 86400]);
q(
    'INSERT INTO grabs (id, at)
        VALUES (?, ?)
        ON CONFLICT(id) DO UPDATE SET at = excluded.at, sent = 0, size = 0, state = \'waiting\', error = \'\'',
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
    $why = $x->getMessage();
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
if ($size > 0) {
    header("Content-Length: $size");
}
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
if ($gone) {
    $note('stopped', $sent);
} elseif ($held === "\x01") {
    $note('done', $sent);
} else {
    $note('failed', $sent, 'The video broke off halfway. Remove that file and try again');
}
