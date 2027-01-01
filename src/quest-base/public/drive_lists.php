<?php
// Taking in a list of what is on a drive: from a helper in parts, or from your Nextcloud folder by folder.
// A new list is written next to the old one, and takes its place only when it is complete.
declare(strict_types=1);

/** The number of a folder in a list. Makes it, and the folders above it, when they are new. */
function dir_id(int $listing, string $path, array &$known, int $todo = 0): int
{
    if (isset($known[$path])) {
        return $known[$path];
    }
    if ($got = q('SELECT id FROM drive_dirs WHERE listing = ? AND path = ?', [$listing, $path])[0]['id'] ?? null) {
        return $known[$path] = (int) $got;
    }
    $parent =
        $path === ''
            ? 0
            : dir_id($listing, str_contains($path, '/') ? substr($path, 0, (int) strrpos($path, '/')) : '', $known);
    q('INSERT INTO drive_dirs (listing, parent, path, todo) VALUES (?, ?, ?, ?)', [$listing, $parent, $path, $todo]);
    return $known[$path] = (int) db()->lastInsertId();
}

/** Keeps what a helper says a drive is made of. Nothing changes when it does not know. */
function drive_media(string $vol, string $media): void
{
    if (in_array($media, DRIVE_MEDIA, true)) {
        q('UPDATE drives SET media = ? WHERE vol = ?', [$media, $vol]);
    }
}

/** Starts a list for a drive. The drive is recognised by its own number, whatever computer it is in. */
function drive_begin(array $d, string $host): int
{
    $s = fn(string $k, int $n = 300) => is_scalar($d[$k] ?? null)
        ? mb_substr(mb_scrub(trim((string) $d[$k])), 0, $n)
        : '';
    $vol = $s('vol');
    abort_unless($vol !== '', 422, 'Which drive is it?');
    $rel = trim(str_replace('\\', '/', $s('rel', 1000)), '/');
    $id = substr(hash('sha256', "$vol|$rel"), 0, 16);
    $kind = in_array($s('kind'), DRIVE_KINDS, true) ? $s('kind') : 'other';
    if (($d['auto'] ?? 0) && q('SELECT 1 FROM drives WHERE id = ? AND ignored = 1', [$id])) {
        header('Content-Type: text/plain');
        exit('ignored'); // you removed it from the page, so it is not listed again by itself
    }
    q('INSERT INTO drives (id, vol, rel, name, kind, offsite) VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO NOTHING', [
        $id,
        $vol,
        $rel,
        $s('name', 80) ?: 'Drive',
        $kind,
        (int) ($d['offsite'] ?? 0),
    ]);
    q('UPDATE drives SET host = ?, mount = ?, total = ?, free = ?, seen_at = ?, ignored = 0 WHERE id = ?', [
        $host,
        $s('mount', 1000),
        (int) $s('total'),
        (int) $s('free'),
        time(),
        $id,
    ]);
    drive_media($vol, $s('media'));
    foreach (
        q('SELECT id FROM listings WHERE drive = ? AND id <> (SELECT listing FROM drives WHERE id = ?)', [$id, $id])
        as $old
    ) {
        drop_listing((int) $old['id']); // one that never finished
    }
    q('INSERT INTO listings (drive, host, started_at) VALUES (?, ?, ?)', [$id, $host, time()]);
    return (int) db()->lastInsertId();
}

function drive_put(int $listing, int $dir, string $name, int $size, int $at, int $ghost = 0): void
{
    static $st = null;
    $st ??= db()->prepare(
        'INSERT OR REPLACE INTO drive_files (listing, dir, name, size, at, type, ghost) VALUES (?, ?, ?, ?, ?, ?, ?)',
    );
    $st->execute([$listing, $dir, $name, $size, $at, file_type($name), $ghost]);
}

/** The list is complete: adds up the folders, and lets it take the place of the old one. */
function drive_finish(int $listing): void
{
    set_time_limit(300);
    $drive = q('SELECT drive FROM listings WHERE id = ?', [$listing])[0]['drive'];
    transaction(function () use ($listing, $drive) {
        // By the number of a folder: the one above it, and how many files and bytes are in it.
        $parent = $files = $bytes = [];
        foreach (db()->query("SELECT id, parent FROM drive_dirs WHERE listing = $listing ORDER BY id") as $r) {
            $parent[$r['id']] = $r['parent'];
            $files[$r['id']] = $bytes[$r['id']] = 0;
        }
        foreach (
            db()->query(
                "SELECT dir, COUNT(*) AS n, SUM(size) AS b FROM drive_files WHERE listing = $listing GROUP BY dir",
            )
            as $r
        ) {
            $files[$r['dir']] = $r['n'];
            $bytes[$r['dir']] = $r['b'];
        }
        // A folder always comes after the one above it, so from the end back every sum is complete in time.
        foreach (array_reverse(array_keys($parent)) as $id) {
            if ($up = $parent[$id]) {
                $files[$up] += $files[$id];
                $bytes[$up] += $bytes[$id];
            }
        }
        $save = db()->prepare('UPDATE drive_dirs SET files = ?, bytes = ? WHERE id = ?');
        foreach ($files as $id => $n) {
            $save->execute([$n, $bytes[$id], $id]);
        }
        $old = (int) q('SELECT listing FROM drives WHERE id = ?', [$drive])[0]['listing'];
        $top = array_key_first($parent);
        q('UPDATE drives SET listing = ?, files = ?, bytes = ?, listed_at = ? WHERE id = ?', [
            $listing,
            $top ? $files[$top] : 0,
            $top ? $bytes[$top] : 0,
            time(),
            $drive,
        ]);
        if ($old) {
            drop_listing($old);
        }
        q("DELETE FROM settings WHERE name = 'drive_risk'");
    });
}

/**
 * What a helper tells about drives. A list comes as begin (which gives it a number), parts of a text, and end.
 * "now" and "health" are small reports in between.
 */
function agent_drive(string $host): never
{
    $step = (string) ($_GET['step'] ?? '');
    if ($step === 'now') {
        drives_now($host);
        out(200, OK);
    }
    if ($step === 'health') {
        drives_health();
        out(200, OK);
    }
    if ($step === 'begin') {
        header('Content-Type: text/plain');
        exit((string) drive_begin(body(8192), $host));
    }
    $run = (int) ($_GET['run'] ?? 0);
    abort_unless(
        q('SELECT 1 FROM listings WHERE id = ? AND host = ? AND id NOT IN (SELECT listing FROM drives)', [$run, $host]),
        409,
        'Start this list again',
    );
    if ($step === 'end') {
        abort_unless(
            (int) ($_GET['n'] ?? -1) === (int) q('SELECT got FROM listings WHERE id = ?', [$run])[0]['got'],
            409,
            'A part is missing',
        );
        drive_finish($run);
        out(200, OK);
    }
    abort_unless($step === 'part', 404, 'Unknown request');
    drive_part($run);
    out(200, OK);
}

/** Which drives are in that computer at this moment, one per line. */
function drives_now(string $host): void
{
    foreach (explode("\n", raw_body(65536)) as $l) {
        [$vol, $mount] = explode("\t", trim($l, "\r"), 2) + ['', ''];
        if ($vol === '' && $mount !== '') {
            // a line that starts empty says what a drive is made of; older servers skip it
            [$vol, $media] = explode("\t", $mount, 2) + ['', ''];
            drive_media($vol, $media);
            continue;
        }
        if ($vol !== '') {
            q('UPDATE drives SET host = ?, mount = ?, seen_at = ? WHERE vol = ?', [
                $host,
                mb_scrub($mount),
                time(),
                $vol,
            ]);
        }
    }
    // Which computers list new drives by themselves.
    $auto = json_decode((string) setting('drives_auto'), true) ?: [];
    if (isset($auto[$host]) !== (($_GET['auto'] ?? '') === '1')) {
        if (isset($auto[$host])) {
            unset($auto[$host]);
        } else {
            $auto[$host] = time();
        }
        setting('drives_auto', json_encode((object) $auto));
    }
}

/** One line per drive: its number, state, degrees, hours, damaged sectors, wear in percent, and the name of the disk. */
function drives_health(): void
{
    foreach (explode("\n", raw_body(65536)) as $l) {
        [$vol, $state, $temp, $hours, $sectors, $wear, $disk] = explode("\t", trim($l, "\r"), 7) + array_fill(0, 7, '');
        if ($vol === '' || !in_array($state, ['good', 'warn', 'bad'], true)) {
            continue;
        }
        $n = fn(string $x, int $max) => is_numeric($x) ? max(0, min($max, (int) $x)) : null;
        q('UPDATE drives SET health = ? WHERE vol = ?', [
            json_encode(
                [
                    'state' => $state,
                    'temp' => $n($temp, 200),
                    'hours' => $n($hours, 10000000),
                    'sectors' => $n($sectors, 1000000000),
                    'wear' => $n($wear, 1000),
                    'disk' => mb_substr(mb_scrub($disk), 0, 80),
                    'at' => time(),
                ],
                JSON_UNESCAPED_UNICODE,
            ),
            $vol,
        ]);
    }
}

/** A piece of a list: a line with D is a folder, and the lines with F or G after it are the files in it. */
function drive_part(int $run): void
{
    $text = raw_body(2097153);
    abort_unless(strlen($text) <= 2097152, 413, 'Too large');
    transaction(function () use ($run, $text) {
        $known = [];
        $got = 0;
        $dir = 0;
        foreach (explode("\n", $text) as $l) {
            $l = rtrim($l, "\r");
            if (str_starts_with($l, "D\t")) {
                $dir = dir_id($run, trim(str_replace('\\', '/', mb_scrub(substr($l, 2))), '/'), $known);
            } elseif (str_starts_with($l, "F\t") || str_starts_with($l, "G\t")) {
                // a file, or a ghost file
                $got++;
                [, $size, $at, $name] = explode("\t", $l, 4) + ['', '0', '0', ''];
                if ($name !== '' && $dir) {
                    drive_put(
                        $run,
                        $dir,
                        mb_scrub($name),
                        max(0, (int) $size),
                        ctype_digit($at) ? (int) $at : (int) strtotime($at),
                        (int) ($l[0] === 'G'),
                    );
                }
            }
        }
        q('UPDATE listings SET got = got + ? WHERE id = ?', [$got, $run]);
    });
}

/** Reads the connected Nextcloud folder by folder, about 12 seconds at a time. The page asks again until it is done. */
function drive_cloud(array $in): array
{
    $run = (int) ($in['run'] ?? 0);
    $a = nc_need();
    if (!$run) {
        $run = drive_begin(
            [
                'vol' =>
                    "nextcloud:{$a['base']}:{$a['user']}" . (side() === 'work' ? ':work:' . ($a['root'] ?? '') : ''),
                'rel' => '',
                'name' => 'Nextcloud' . (side() === 'work' ? ' for work' : ''),
                'kind' => 'cloud',
                'mount' => $a['base'],
            ],
            '',
        );
        q("INSERT INTO drive_dirs (listing, parent, path, todo) VALUES (?, 0, '', 1)", [$run]);
        q("UPDATE drives SET area = ? WHERE area = '' AND id = (SELECT drive FROM listings WHERE id = ?)", [
            side(),
            $run,
        ]);
    }
    abort_unless(
        q("SELECT 1 FROM listings WHERE id = ? AND host = '' AND id NOT IN (SELECT listing FROM drives)", [$run]),
        409,
        'Start this list again',
    );
    set_time_limit(120);
    for ($end = time() + 12; time() < $end; ) {
        $dir = q('SELECT id, path FROM drive_dirs WHERE listing = ? AND todo = 1 LIMIT 1', [$run])[0] ?? null;
        if (!$dir) {
            drive_finish($run);
            return ['done' => true];
        }
        $list = nc_folder($a, nc_path($dir['path']));
        transaction(function () use ($run, $dir, $list) {
            foreach ($list as $f) {
                if ($f['name'] === '' || $f['name'][0] === '.') {
                    continue;
                }
                if ($f['folder']) {
                    q('INSERT OR IGNORE INTO drive_dirs (listing, parent, path, todo) VALUES (?, ?, ?, 1)', [
                        $run,
                        $dir['id'],
                        ltrim("{$dir['path']}/{$f['name']}", '/'),
                    ]);
                } else {
                    drive_put($run, (int) $dir['id'], $f['name'], $f['size'], $f['at']);
                }
            }
            q('UPDATE drive_dirs SET todo = 0 WHERE id = ?', [$dir['id']]);
        });
    }
    return [
        'run' => $run,
        'left' => q('SELECT COUNT(*) AS n FROM drive_dirs WHERE listing = ? AND todo = 1', [$run])[0]['n'],
        'folders' => q('SELECT COUNT(*) AS n FROM drive_dirs WHERE listing = ?', [$run])[0]['n'],
    ];
}
