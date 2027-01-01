<?php
// A list of what is on every disk, flash drive and cloud, so you can find a file while its drive
// is in a drawer, and see what has too few copies. Only names, sizes and dates are kept here.
// Two files count as the same when their name and size are the same. A ghost file is only a name on that
// disk, with its contents in a cloud, so it never counts as a copy.
declare(strict_types=1);

const DRIVE_KINDS = ['internal', 'external', 'flash', 'nas', 'cloud', 'other'];
// What it is made of, or whose cloud it is. It only chooses the picture and the words on the page.
const DRIVE_MEDIA = ['nvme', 'ssd', 'hdd', 'flash', 'nas', 'nextcloud', 'google', 'onedrive', 'dropbox', 'icloud'];
const FILE_TYPES = [
    // the same list is in web/src/lib/files.ts
    'photo' => 'jpg jpeg png gif webp heic heif avif bmp tif tiff svg raw cr2 cr3 nef arw dng psd',
    'video' => 'mp4 mov mkv avi webm m4v wmv flv mpg mpeg 3gp mts',
    'music' => 'mp3 flac wav m4a aac ogg opus wma aiff mid',
    'document' => 'pdf doc docx odt rtf txt md xls xlsx ods csv ppt pptx odp pages numbers key epub',
    'archive' => 'zip rar 7z tar gz tgz bz2 xz zst iso img dmg',
];

function drive_tables(PDO $pdo): void
{
    // What was last heard about a drive: the computer it was in, and where it was found there.
    $pdo->exec(
        "CREATE TABLE IF NOT EXISTS drives (id TEXT PRIMARY KEY, vol TEXT NOT NULL, rel TEXT NOT NULL, name TEXT NOT NULL, kind TEXT NOT NULL, place TEXT NOT NULL DEFAULT '', offsite INTEGER NOT NULL DEFAULT 0, host TEXT NOT NULL DEFAULT '', mount TEXT NOT NULL DEFAULT '', listing INTEGER NOT NULL DEFAULT 0, files INTEGER NOT NULL DEFAULT 0, bytes INTEGER NOT NULL DEFAULT 0, total INTEGER NOT NULL DEFAULT 0, free INTEGER NOT NULL DEFAULT 0, seen_at INTEGER NOT NULL DEFAULT 0, listed_at INTEGER NOT NULL DEFAULT 0)",
    );
    // A new list is written next to the old one, and takes its place only when it is complete.
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS listings (id INTEGER PRIMARY KEY AUTOINCREMENT, drive TEXT NOT NULL, host TEXT NOT NULL, started_at INTEGER NOT NULL, got INTEGER NOT NULL DEFAULT 0)',
    );
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS drive_dirs (id INTEGER PRIMARY KEY, listing INTEGER NOT NULL, parent INTEGER NOT NULL, path TEXT NOT NULL, files INTEGER NOT NULL DEFAULT 0, bytes INTEGER NOT NULL DEFAULT 0, todo INTEGER NOT NULL DEFAULT 0, UNIQUE (listing, path))',
    );
    $pdo->exec('CREATE INDEX IF NOT EXISTS drive_dirs_parent ON drive_dirs (listing, parent)');
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS drive_files (listing INTEGER NOT NULL, dir INTEGER NOT NULL, name TEXT NOT NULL, size INTEGER NOT NULL, at INTEGER NOT NULL, type TEXT NOT NULL, PRIMARY KEY (listing, dir, name)) WITHOUT ROWID',
    );
    // Added in version 32: what the disk says about its own health, drives you removed, and ghost files.
    $has = fn(string $t) => array_column($pdo->query("PRAGMA table_info($t)")->fetchAll(), 'name');
    in_array('health', $has('drives'), true) ||
        $pdo->exec("ALTER TABLE drives ADD COLUMN health TEXT NOT NULL DEFAULT ''");
    in_array('ignored', $has('drives'), true) ||
        $pdo->exec('ALTER TABLE drives ADD COLUMN ignored INTEGER NOT NULL DEFAULT 0');
    in_array('area', $has('drives'), true) || $pdo->exec("ALTER TABLE drives ADD COLUMN area TEXT NOT NULL DEFAULT ''");
    // Added later: what the helper says the drive is made of, and what you chose instead.
    in_array('media', $has('drives'), true) ||
        $pdo->exec("ALTER TABLE drives ADD COLUMN media TEXT NOT NULL DEFAULT ''");
    in_array('look', $has('drives'), true) || $pdo->exec("ALTER TABLE drives ADD COLUMN look TEXT NOT NULL DEFAULT ''");
    in_array('ghost', $has('drive_files'), true) ||
        $pdo->exec('ALTER TABLE drive_files ADD COLUMN ghost INTEGER NOT NULL DEFAULT 0');
    $pdo->exec('CREATE INDEX IF NOT EXISTS drive_files_same ON drive_files (size, name)');
    // What you said about a folder: "keep" is important, "skip" can be lost.
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS marks (drive TEXT NOT NULL, path TEXT NOT NULL, level TEXT NOT NULL, PRIMARY KEY (drive, path))',
    );
}

function file_type(string $name): string
{
    static $of = null;
    if ($of === null) {
        foreach (FILE_TYPES as $t => $l) {
            $of = ($of ?? []) + array_fill_keys(explode(' ', $l), $t);
        }
    }
    $dot = strrpos($name, '.');
    return $dot === false ? 'other' : $of[strtolower(substr($name, $dot + 1))] ?? 'other';
}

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

function drop_listing(int $id): void
{
    q('DELETE FROM drive_files WHERE listing = ?', [$id]);
    q('DELETE FROM drive_dirs WHERE listing = ?', [$id]);
    q('DELETE FROM listings WHERE id = ?', [$id]);
}

/** Keeps what a helper says a drive is made of. Nothing changes when it does not know. */
function drive_media(string $vol, string $media): void
{
    in_array($media, DRIVE_MEDIA, true) && q('UPDATE drives SET media = ? WHERE vol = ?', [$media, $vol]);
}

/** Starts a list for a drive. The drive is recognised by its own number, whatever computer it is in. */
function drive_begin(array $d, string $host): int
{
    $s = fn(string $k, int $n = 300) => is_scalar($d[$k] ?? null)
        ? mb_substr(mb_scrub(trim((string) $d[$k])), 0, $n)
        : '';
    $vol = $s('vol');
    $vol !== '' || out(422, ['error' => 'Which drive is it?']);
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
    db()->exec('BEGIN IMMEDIATE'); // waits its turn before reading, so another writer cannot get in between
    $n = $b = $up = [];
    foreach (db()->query("SELECT id, parent FROM drive_dirs WHERE listing = $listing ORDER BY id") as $r) {
        $up[$r['id']] = $r['parent'];
        $n[$r['id']] = $b[$r['id']] = 0;
    }
    foreach (
        db()->query("SELECT dir, COUNT(*) AS n, SUM(size) AS b FROM drive_files WHERE listing = $listing GROUP BY dir")
        as $r
    ) {
        $n[$r['dir']] = $r['n'];
        $b[$r['dir']] = $r['b'];
    }
    for ($ids = array_keys($up), $i = count($ids) - 1; $i >= 0; $i--) {
        // a folder always comes after the one above it
        if ($p = $up[$ids[$i]]) {
            $n[$p] += $n[$ids[$i]];
            $b[$p] += $b[$ids[$i]];
        }
    }
    $st = db()->prepare('UPDATE drive_dirs SET files = ?, bytes = ? WHERE id = ?');
    foreach ($n as $i => $x) {
        $st->execute([$x, $b[$i], $i]);
    }
    $old = (int) q('SELECT listing FROM drives WHERE id = ?', [$drive])[0]['listing'];
    $top = array_key_first($up);
    q('UPDATE drives SET listing = ?, files = ?, bytes = ?, listed_at = ? WHERE id = ?', [
        $listing,
        $top ? $n[$top] : 0,
        $top ? $b[$top] : 0,
        time(),
        $drive,
    ]);
    $old && drop_listing($old);
    q("DELETE FROM settings WHERE name = 'drive_risk'");
    db()->exec('COMMIT');
}

/** Lists from a helper: begin, then parts of a text, then end. */
function drive_step(string $host): never
{
    $step = (string) ($_GET['step'] ?? '');
    if ($step === 'now') {
        // which drives are in that computer at this moment, one per line
        foreach (explode("\n", (string) file_get_contents('php://input', false, null, 0, 65536)) as $l) {
            [$vol, $mount] = explode("\t", trim($l, "\r"), 2) + ['', ''];
            if ($vol === '' && $mount !== '') {
                // a line that starts empty says what a drive is made of; older servers skip it
                [$vol, $media] = explode("\t", $mount, 2) + ['', ''];
                drive_media($vol, $media);
                continue;
            }
            $vol !== '' &&
                q('UPDATE drives SET host = ?, mount = ?, seen_at = ? WHERE vol = ?', [
                    $host,
                    mb_scrub($mount),
                    time(),
                    $vol,
                ]);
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
        out(200, ['ok' => true]);
    }
    if ($step === 'health') {
        // drive, state, degrees, hours, damaged sectors, wear in percent, name of the disk
        foreach (explode("\n", (string) file_get_contents('php://input', false, null, 0, 65536)) as $l) {
            [$vol, $state, $temp, $hours, $sectors, $wear, $disk] =
                explode("\t", trim($l, "\r"), 7) + array_fill(0, 7, '');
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
        out(200, ['ok' => true]);
    }
    if ($step === 'begin') {
        header('Content-Type: text/plain');
        exit((string) drive_begin(body(8192), $host));
    }
    $run = (int) ($_GET['run'] ?? 0);
    q('SELECT 1 FROM listings WHERE id = ? AND host = ? AND id NOT IN (SELECT listing FROM drives)', [$run, $host]) ||
        out(409, ['error' => 'Start this list again']);
    if ($step === 'end') {
        (int) ($_GET['n'] ?? -1) === (int) q('SELECT got FROM listings WHERE id = ?', [$run])[0]['got'] ||
            out(409, ['error' => 'A part is missing']);
        drive_finish($run);
        out(200, ['ok' => true]);
    }
    $step === 'part' || out(404, ['error' => 'Unknown request']);
    $text = (string) file_get_contents('php://input', false, null, 0, 2097153);
    strlen($text) <= 2097152 || out(413, ['error' => 'Too large']);
    $known = [];
    $got = 0;
    $dir = 0;
    db()->exec('BEGIN IMMEDIATE'); // waits its turn before reading, so another writer cannot get in between
    foreach (explode("\n", $text) as $l) {
        $l = rtrim($l, "\r");
        if (str_starts_with($l, "D\t")) {
            $dir = dir_id($run, trim(str_replace('\\', '/', mb_scrub(substr($l, 2))), '/'), $known);
        } elseif (str_starts_with($l, "F\t") || str_starts_with($l, "G\t")) {
            // G is a ghost
            $got++;
            [, $size, $at, $name] = explode("\t", $l, 4) + ['', '0', '0', ''];
            $name !== '' &&
                $dir &&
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
    q('UPDATE listings SET got = got + ? WHERE id = ?', [$got, $run]);
    db()->exec('COMMIT');
    out(200, ['ok' => true]);
}

function drives_state(): array
{
    $online = array_column(q('SELECT host FROM helpers WHERE seen_at > ?', [time() - 900]), 'host');
    $list = [];
    $removed = [];
    foreach (q('SELECT * FROM drives ORDER BY name') as $d) {
        if ($d['ignored']) {
            $removed[] = ['id' => $d['id'], 'name' => $d['name']];
            continue;
        }
        $d['health'] = json_decode($d['health'], true);
        $d['here'] =
            ($d['kind'] === 'cloud' && $d['host'] === '') ||
            ($d['seen_at'] > time() - 900 && in_array($d['host'], $online, true));
        $d['offsite'] = (bool) $d['offsite'];
        $list[] = $d;
    }
    return [
        'auto' => array_keys(json_decode((string) setting('drives_auto'), true) ?: []),
        'removed' => $removed,
        'drives' => $list,
        'marks' => q('SELECT * FROM marks ORDER BY drive, path'),
    ];
}

/** Everything inside a folder: its own number and those below it. '0' is the letter after '/'. */
function drive_under(string $path): array
{
    return $path === '' ? ['1', []] : ['(d.path = ? OR (d.path > ? AND d.path < ?))', [$path, "$path/", $path . '0']];
}

/** Checks one important folder: which of its files have 3 copies, on 2 kinds of drive, 1 of them elsewhere. */
function drive_check(array $mark, array $drives, array $skips): array
{
    $d = $drives[$mark['drive']];
    [$where, $args] = drive_under($mark['path']);
    foreach ($skips as $s) {
        if (
            $s['drive'] === $mark['drive'] &&
            $s['path'] !== $mark['path'] &&
            ($mark['path'] === '' || str_starts_with($s['path'], $mark['path'] . '/'))
        ) {
            [$w, $a] = drive_under($s['path']);
            $where .= " AND NOT $w";
            $args = [...$args, ...$a];
        }
    }
    $st = db()->prepare(
        "SELECT d.path, f.name, f.size, (SELECT group_concat(DISTINCT x.listing) FROM drive_files x WHERE x.size = f.size AND x.name = f.name AND x.ghost = 0) AS at_ FROM drive_dirs d JOIN drive_files f ON f.listing = d.listing AND f.dir = d.id WHERE d.listing = ? AND f.size > 0 AND $where",
    );
    $st->execute([$d['listing'], ...$args]);
    $by = array_column($drives, null, 'listing');
    $r = [
        'drive' => $d['id'],
        'path' => $mark['path'],
        'files' => 0,
        'bytes' => 0,
        'copies' => 0,
        'kinds' => 0,
        'away' => 0,
        'good' => 0,
        'missing' => [],
        'on' => [],
    ];
    $seen = [];
    while ($f = $st->fetch()) {
        $x = $seen[$f['at_']] ??= (function () use ($f, $by) {
            $on = array_filter(array_map(fn($l) => $by[$l] ?? null, explode(',', (string) $f['at_'])));
            return [
                count(array_unique(array_column($on, 'vol'))),
                count(array_unique(array_column($on, 'kind'))),
                (int) (bool) array_filter(array_column($on, 'offsite')),
                array_values(array_column($on, 'id')),
            ];
        })();
        $r['files']++;
        $r['bytes'] += $f['size'];
        $r['copies'] += (int) ($x[0] >= 3);
        $r['kinds'] += (int) ($x[1] >= 2);
        $r['away'] += $x[2];
        foreach ($x[3] as $id) {
            $r['on'][$id] = ($r['on'][$id] ?? 0) + 1;
        }
        if ($x[0] >= 3 && $x[1] >= 2 && $x[2]) {
            $r['good']++;
        } elseif (count($r['missing']) < 100) {
            $r['missing'][] = ['path' => $f['path'], 'name' => $f['name'], 'copies' => $x[0]];
        }
    }
    $r['on'] = (object) $r['on'];
    return $r;
}

/** Folders with photos, videos and documents that are on one drive only. Kept until a list or a mark changes. */
function drive_risk(array $drives, array $marks, string $only): array
{
    $kept = json_decode((string) setting('drive_risk'), true) ?: [];
    $which = md5($only);
    if (isset($kept[$which])) {
        return $kept[$which];
    }
    $by = array_column($drives, null, 'listing');
    $sum = [];
    $st = db()
        ->query("SELECT f.listing, d.path, f.type, COUNT(*) AS n, SUM(f.size) AS b FROM drive_files f JOIN drive_dirs d ON d.id = f.dir JOIN drives g ON g.listing = f.listing
        WHERE g.id IN ($only) AND f.type IN ('photo', 'video', 'document') AND f.size > 0 AND f.ghost = 0 AND NOT EXISTS (SELECT 1 FROM drive_files x JOIN drives o ON o.listing = x.listing WHERE x.size = f.size AND x.name = f.name AND x.ghost = 0 AND o.id IN ($only) AND o.vol <> g.vol) GROUP BY f.listing, f.dir, f.type");
    while ($r = $st->fetch()) {
        $d = $by[$r['listing']];
        foreach ($marks as $m) {
            if (
                $m['drive'] === $d['id'] &&
                ($m['path'] === '' || $m['path'] === $r['path'] || str_starts_with($r['path'], $m['path'] . '/'))
            ) {
                continue 2;
            }
        }
        $top = implode('/', array_slice(explode('/', $r['path']), 0, 2));
        $x = &$sum["{$d['id']}|$top"];
        $x ??= [
            'drive' => $d['id'],
            'path' => $top,
            'files' => 0,
            'bytes' => 0,
            'photo' => 0,
            'video' => 0,
            'document' => 0,
        ];
        $x['files'] += $r['n'];
        $x['bytes'] += $r['b'];
        $x[$r['type']] += $r['n'];
        unset($x);
    }
    usort($sum, fn($a, $b) => $b['files'] <=> $a['files']);
    $sum = array_slice($sum, 0, 30);
    setting('drive_risk', json_encode([$which => $sum] + array_slice($kept, 0, 3, true), JSON_UNESCAPED_UNICODE));
    return $sum;
}

/** Reads the connected Nextcloud folder by folder, about 12 seconds at a time. The page asks again until it is done. */
function drive_cloud(int $run): never
{
    $a = nc_need();
    if (!$run) {
        $run = drive_begin(
            [
                'vol' =>
                    "nextcloud:{$a['base']}:{$a['user']}" . (nc_side() === 'work' ? ':work:' . ($a['root'] ?? '') : ''),
                'rel' => '',
                'name' => 'Nextcloud' . (nc_side() === 'work' ? ' for work' : ''),
                'kind' => 'cloud',
                'mount' => $a['base'],
            ],
            '',
        );
        q("INSERT INTO drive_dirs (listing, parent, path, todo) VALUES (?, 0, '', 1)", [$run]);
        q("UPDATE drives SET area = ? WHERE area = '' AND id = (SELECT drive FROM listings WHERE id = ?)", [
            nc_side(),
            $run,
        ]);
    }
    q("SELECT 1 FROM listings WHERE id = ? AND host = '' AND id NOT IN (SELECT listing FROM drives)", [$run]) ||
        out(409, ['error' => 'Start this list again']);
    set_time_limit(120);
    for ($end = time() + 12; time() < $end; ) {
        $dir = q('SELECT id, path FROM drive_dirs WHERE listing = ? AND todo = 1 LIMIT 1', [$run])[0] ?? null;
        if (!$dir) {
            drive_finish($run);
            out(200, ['done' => true]);
        }
        $list = nc_list($a, nc_path($dir['path']));
        db()->exec('BEGIN IMMEDIATE'); // waits its turn before reading, so another writer cannot get in between
        foreach ($list as $f) {
            if ($f['name'] === '' || $f['name'][0] === '.') {
                continue;
            }
            $f['folder']
                ? q('INSERT OR IGNORE INTO drive_dirs (listing, parent, path, todo) VALUES (?, ?, ?, 1)', [
                    $run,
                    $dir['id'],
                    ltrim("{$dir['path']}/{$f['name']}", '/'),
                ])
                : drive_put($run, (int) $dir['id'], $f['name'], $f['size'], $f['at']);
        }
        q('UPDATE drive_dirs SET todo = 0 WHERE id = ?', [$dir['id']]);
        db()->exec('COMMIT');
    }
    out(200, [
        'run' => $run,
        'left' => q('SELECT COUNT(*) AS n FROM drive_dirs WHERE listing = ? AND todo = 1', [$run])[0]['n'],
        'folders' => q('SELECT COUNT(*) AS n FROM drive_dirs WHERE listing = ?', [$run])[0]['n'],
    ]);
}

function drives_op(array $in): void
{
    $str = fn(string $k, int $n = 2000) => is_string($in[$k] ?? null) ? mb_substr(trim($in[$k]), 0, $n) : '';
    // The drives of the side you are on. The ids are made here from letters and digits only.
    $ids = array_filter(
        is_array($in['only'] ?? null) ? $in['only'] : array_column(q('SELECT id FROM drives'), 'id'),
        fn($i) => is_string($i) && preg_match('/\A[0-9a-f]{16}\z/', $i),
    );
    sort($ids);
    $only = $ids ? "'" . implode("','", $ids) . "'" : "''";
    $copies =
        '(SELECT COUNT(DISTINCT o.vol) FROM drive_files x JOIN drives o ON o.listing = x.listing WHERE x.size = f.size AND x.name = f.name AND x.ghost = 0 AND o.id IN (' .
        $only .
        ')) AS copies';
    switch ($in['op'] ?? '') {
        case 'drives':
            out(200, drives_state());

        case 'drive_check':
            set_time_limit(120);
            $s = drives_state();
            $drives = array_filter(array_column($s['drives'], null, 'id'), fn($d) => in_array($d['id'], $ids, true));
            $skips = array_filter($s['marks'], fn($m) => $m['level'] === 'skip');
            $keeps = array_filter($s['marks'], fn($m) => $m['level'] === 'keep' && isset($drives[$m['drive']]));
            out(200, [
                'checks' => array_values(array_map(fn($m) => drive_check($m, $drives, $skips), $keeps)),
                'risk' => drive_risk($s['drives'], $s['marks'], $only),
            ]);

        case 'drive_open':
            $listing = (int) (q('SELECT listing FROM drives WHERE id = ?', [$str('id')])[0]['listing'] ?? 0);
            $dir =
                q('SELECT id, files, bytes FROM drive_dirs WHERE listing = ? AND path = ?', [
                    $listing,
                    trim($str('path'), '/'),
                ])[0] ?? null;
            if (!$dir) {
                $str('path') === ''
                    ? out(200, ['folders' => [], 'files' => []])
                    : out(404, ['error' => 'That folder is not in the newest list']);
            }
            out(200, [
                'folders' => q('SELECT path, files, bytes FROM drive_dirs WHERE listing = ? AND parent = ?', [
                    $listing,
                    $dir['id'],
                ]),
                'files' => q(
                    "SELECT f.name, f.size, f.at, f.ghost, $copies FROM drive_files f WHERE f.listing = ? AND f.dir = ? ORDER BY f.name LIMIT 3000",
                    [$listing, $dir['id']],
                ),
            ]);

        case 'drive_find': // every word has to be in the name or in the folder it is in
            $words = array_slice(array_filter(preg_split('/\s+/u', $str('text', 200)), fn($w) => $w !== ''), 0, 8);
            $words || out(200, ['files' => [], 'folders' => []]);
            $like = array_map(fn($w) => '%' . addcslashes($w, '%_\\') . '%', $words);
            $and = fn(string $col) => implode(' AND ', array_fill(0, count($like), $col));
            $name = $and("f.name LIKE ? ESCAPE '\\'");
            $type = isset(FILE_TYPES[$str('type')]) ? $str('type') : '';
            $on = $str('drive') !== '' ? [$str('drive')] : [];
            $mine = " AND g.id IN ($only)";
            $files = q(
                "SELECT g.id AS drive, d.path, f.name, f.size, f.at, f.ghost, $copies FROM drives g JOIN drive_files f ON f.listing = g.listing JOIN drive_dirs d ON d.id = f.dir WHERE " .
                    $and("(f.name LIKE ? ESCAPE '\\' OR d.path LIKE ? ESCAPE '\\')") .
                    ($type ? ' AND f.type = ?' : '') .
                    $mine .
                    ($on ? ' AND g.id = ?' : '') .
                    " ORDER BY ($name) DESC, f.at DESC LIMIT 200",
                [...array_merge(...array_map(fn($l) => [$l, $l], $like)), ...$type ? [$type] : [], ...$on, ...$like],
            );
            $folders = $type
                ? []
                : q(
                    'SELECT g.id AS drive, d.path, d.files, d.bytes FROM drives g JOIN drive_dirs d ON d.listing = g.listing WHERE d.files > 0 AND ' .
                        $and("d.path LIKE ? ESCAPE '\\'") .
                        $mine .
                        ($on ? ' AND g.id = ?' : '') .
                        ' ORDER BY length(d.path) LIMIT 12',
                    [...$like, ...$on],
                );
            out(200, ['files' => $files, 'folders' => $folders]);

        case 'drive_mark':
            q("DELETE FROM settings WHERE name = 'drive_risk'");
            q('DELETE FROM marks WHERE drive = ? AND path = ?', [$str('id'), $str('path')]);
            in_array($str('level'), ['keep', 'skip'], true) &&
                q('INSERT INTO marks VALUES (?, ?, ?)', [$str('id'), $str('path'), $str('level')]);
            out(200, drives_state());

        case 'drive_save':
            (in_array($str('kind'), DRIVE_KINDS, true) && $str('name') !== '') ||
                out(422, ['error' => 'Give it a name']);
            q('UPDATE drives SET name = ?, kind = ?, place = ?, offsite = ?, area = ?, look = ? WHERE id = ?', [
                $str('name', 80),
                $str('kind'),
                $str('place', 120),
                (int) (($in['offsite'] ?? false) === true),
                in_array($str('area'), ['personal', 'work', 'both'], true) ? $str('area') : '',
                in_array($str('look'), DRIVE_MEDIA, true) ? $str('look') : '',
                $str('id'),
            ]);
            out(200, drives_state());

        case 'drive_delete':
            foreach (q('SELECT id FROM listings WHERE drive = ?', [$str('id')]) as $l) {
                drop_listing((int) $l['id']);
            }
            q('DELETE FROM marks WHERE drive = ?', [$str('id')]);
            // Remembered, so it does not come back by itself the next time it is plugged in.
            q(
                "UPDATE drives SET ignored = 1, listing = 0, files = 0, bytes = 0, listed_at = 0, health = '' WHERE id = ?",
                [$str('id')],
            );
            q("DELETE FROM settings WHERE name = 'drive_risk'");
            out(200, drives_state());

        case 'drive_back': // its computer lists it again within a day, while it is connected
            q('UPDATE drives SET ignored = 0 WHERE id = ?', [$str('id')]);
            out(200, drives_state());

        case 'drive_cloud':
            try {
                drive_cloud((int) ($in['run'] ?? 0));
            } catch (RuntimeException $x) {
                out(502, ['error' => $x->getMessage()]);
            }
    }
}
