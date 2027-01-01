<?php
// Which channel a YouTube video is from. The browser extension of ActivityWatch knows the address of
// a video; the helper sends only YouTube addresses, and only the video's own code is kept here.
// YouTube is then asked once per video who made it. Other websites never get this far.
declare(strict_types=1);

const VIDEO_TITLE = '~\A\s*(?:\(\d+\+?\)\s*)?(.+?)\s+-\s+YouTube(?: Music)?(?:\s+[-–—].*)?\z~u';

/** "(2) A song - YouTube Music - Brave" as "A song", or nothing for any other window. */
function video_title(string $title): string
{
    return preg_match(VIDEO_TITLE, $title, $m) ? mb_substr($m[1], 0, 200) : '';
}

/** ActivityWatch's answer about YouTube pages, for one browser. */
function agent_videos(): never
{
    $j = json_decode(raw_body(1048576), true);
    abort_unless(is_array($j[0] ?? null), 422, 'Not an answer from ActivityWatch');
    foreach (array_slice($j[0], 0, 400) as $e) {
        [$url, $title] = [$e['data']['url'] ?? null, $e['data']['title'] ?? null];
        if (
            !is_string($url) ||
            !is_string($title) ||
            !preg_match(
                '~\Ahttps://(?:www\.|m\.|music\.)?youtube\.com/(?:watch\?(?:[^#]*&)?v=|shorts/|live/)([\w-]{11})(?![\w-])~',
                $url,
                $m,
            )
        ) {
            continue;
        }
        $name = video_title((string) preg_replace('/[\p{C}]+/u', '', $title));
        if ($name !== '') {
            q(
                'INSERT INTO videos (id, title)
                    VALUES (?, ?)
                    ON CONFLICT(id) DO UPDATE SET title = excluded.title
                    WHERE title <> excluded.title',
                [$m[1], $name],
            );
        }
    }
    videos_look_up();
    out(200, OK);
}

/** Asks YouTube about a few new videos, after the answer was sent. */
function videos_look_up(): void
{
    $new = q("SELECT id FROM videos WHERE channel = '' AND tries < 3 AND tried_at < ? ORDER BY rowid DESC LIMIT 15", [
        time() - 3600,
    ]);
    if ($new) {
        after_answer(function () use ($new) {
            foreach ($new as $v) {
                // Counted first, so two computers do not ask the same thing.
                if (
                    q('UPDATE videos SET tries = tries + 1, tried_at = ? WHERE id = ? AND tried_at < ? RETURNING 1', [
                        time(),
                        $v['id'],
                        time() - 3600,
                    ])
                ) {
                    $channel = video_channel($v['id']);
                    $channel === null
                        ? q('UPDATE videos SET tries = tries - 1 WHERE id = ?', [$v['id']])
                        : q('UPDATE videos SET channel = ? WHERE id = ?', [$channel, $v['id']]);
                    if ($channel === null) {
                        return; // no connection: leave the rest for later
                    }
                }
            }
        });
    }
}

/** The channel's name, '' when YouTube does not say (a private or removed video), null when it did not answer. */
function video_channel(string $id): ?string
{
    try {
        [$status, , $h] = nc_send(
            'GET',
            'https://www.youtube.com/oembed?format=json&url=' . rawurlencode("https://www.youtube.com/watch?v=$id"),
            [],
            null,
            10,
        );
    } catch (RuntimeException) {
        return null;
    }
    $j = json_decode(web_text($h, 65536), true);
    if ($status === 429 || $status >= 500) {
        return null;
    }
    // Songs belong to made-up channels such as "Artist - Topic".
    return is_string($j['author_name'] ?? null)
        ? mb_substr(trim((string) preg_replace(['/[\p{C}]+/u', '/ - Topic\z/'], '', $j['author_name'])), 0, 80)
        : '';
}

/** Adds the channel to rows that have a window title of a known video. */
function with_channels(array $rows): array
{
    $of = [];
    foreach (q("SELECT title, channel FROM videos WHERE channel <> ''") as $v) {
        $of[$v['title']] = $v['channel'];
    }
    return $of
        ? array_map(fn($r) => ($c = $of[video_title($r['title'])] ?? '') === '' ? $r : $r + ['channel' => $c], $rows)
        : $rows;
}
