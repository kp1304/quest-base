<?php
// Videos from other sites, passed on to the device that asks. This server keeps none of them.
// The work is done by a service of its own (system/video.py), so nothing here ever runs a program.
declare(strict_types=1);

const GRAB_OFF = 'Videos are not switched on yet';
const GRAB_SOCKET = '/run/quest-video.sock';

/** Asks one question. Returns the open connection and the first line of the answer. */
function grab_ask(array $ask, int $wait): array
{
    $s =
        @stream_socket_client('unix://' . (getenv('QUEST_VIDEO') ?: GRAB_SOCKET), $no, $why, 5) ?:
        throw new RuntimeException(GRAB_OFF);
    fwrite($s, json_encode($ask, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES) . "\n");
    stream_set_timeout($s, $wait);
    $a = json_decode((string) fgets($s, 4194304), true);
    if (!is_array($a)) {
        throw new RuntimeException(
            stream_get_meta_data($s)['timed_out']
                ? 'That site took too long to answer'
                : 'Three videos are being fetched already. Wait for one of them',
        );
    }
    if (isset($a['error'])) {
        throw new RuntimeException((string) $a['error']);
    }
    return [$s, $a];
}

/** Is it switched on, and how new is yt-dlp. */
function grab(array $in): array
{
    try {
        return [
            'on' => true,
            'version' => (string) (grab_ask(['do' => 'hello'], 30)[1]['version'] ?? ''),
        ];
    } catch (RuntimeException $x) {
        return ['on' => $x->getMessage() !== GRAB_OFF, 'version' => ''];
    }
}

/** Which qualities there are of a video. */
function grab_look(array $in): array
{
    set_time_limit(120);
    return grab_ask(
        [
            'do' => 'look',
            'url' => line_in($in, 'url', 2000),
        ],
        100,
    )[1];
}

/** How far a download is. */
function grab_state(array $in): array
{
    $id = text_in($in, 'id');
    return q('SELECT sent, size, state, error FROM grabs WHERE id = ?', [$id])[0] ?? [
        'sent' => 0,
        'size' => 0,
        'state' => 'waiting',
        'error' => '',
    ];
}
