<?php
// A list of what is on every disk, flash drive and cloud, so you can find a file while its drive
// is in a drawer, and see what has too few copies. Only names, sizes and dates are kept here.
// Two files count as the same when their name and size are the same. A ghost file is only a name on that
// disk, with its contents in a cloud, so it never counts as a copy.
declare(strict_types=1);

const DRIVE_KINDS = ['internal', 'external', 'flash', 'nas', 'cloud', 'other'];

// What it is made of, or whose cloud it is. It only chooses the picture and the words on the page.
const DRIVE_MEDIA = ['nvme', 'ssd', 'hdd', 'flash', 'card', 'nas', 'nextcloud', 'google', 'onedrive', 'dropbox', 'icloud'];
const FILE_TYPES = [
    // the same list is in web/src/lib/files.ts
    'photo' => 'jpg jpeg png gif webp heic heif avif bmp tif tiff svg raw cr2 cr3 nef arw dng psd',
    'video' => 'mp4 mov mkv avi webm m4v wmv flv mpg mpeg 3gp mts',
    'music' => 'mp3 flac wav m4a aac ogg opus wma aiff mid',
    'document' => 'pdf doc docx odt rtf txt md xls xlsx ods csv ppt pptx odp pages numbers key epub',
    'archive' => 'zip rar 7z tar gz tgz bz2 xz zst iso img dmg',
];

/** Every drive, with its health and whether it is connected now, and what you said about its folders. */
function drives(): array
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

/** Everything inside a folder: its own number and those below it. '0' is the letter after '/'. */
function drive_under(string $path): array
{
    return $path === '' ? ['1', []] : ['(d.path = ? OR (d.path > ? AND d.path < ?))', [$path, "$path/", $path . '0']];
}

/** Throws a list away. */
function drop_listing(int $id): void
{
    q('DELETE FROM drive_files WHERE listing = ?', [$id]);
    q('DELETE FROM drive_dirs WHERE listing = ?', [$id]);
    q('DELETE FROM listings WHERE id = ?', [$id]);
}

/**
 * The drives of the side you are on, as a list for SQL. The page names them; only ids that are made of
 * 16 letters and digits are let through, so the quotes are safe.
 */
function drives_in(array $in): array
{
    $ids = array_filter(
        is_array($in['only'] ?? null) ? $in['only'] : array_column(q('SELECT id FROM drives'), 'id'),
        fn($i) => is_string($i) && preg_match('/\A[0-9a-f]{16}\z/', $i),
    );
    sort($ids);
    return $ids;
}

function sql_list(array $ids): string
{
    return "'" . implode("','", $ids) . "'";
}

/** A column with on how many of those drives the same file is. */
function copies_column(string $only): string
{
    return "(SELECT COUNT(DISTINCT o.vol) FROM drive_files x JOIN drives o ON o.listing = x.listing WHERE x.size = f.size AND x.name = f.name AND x.ghost = 0 AND o.id IN ($only)) AS copies";
}

/** What is in one folder of a drive. */
function drive_open(array $in): array
{
    $copies = copies_column(sql_list(drives_in($in)));
    $listing = (int) (q('SELECT listing FROM drives WHERE id = ?', [line_in($in, 'id')])[0]['listing'] ?? 0);
    $dir =
        q('SELECT id, files, bytes FROM drive_dirs WHERE listing = ? AND path = ?', [
            $listing,
            trim(line_in($in, 'path'), '/'),
        ])[0] ?? null;
    if (!$dir) {
        if (line_in($in, 'path') === '') {
            return ['folders' => [], 'files' => []];
        }
        abort(404, 'That folder is not in the newest list');
    }
    return [
        'folders' => q('SELECT path, files, bytes FROM drive_dirs WHERE listing = ? AND parent = ?', [
            $listing,
            $dir['id'],
        ]),
        'files' => q(
            "SELECT f.name, f.size, f.at, f.ghost, $copies
                FROM drive_files f
                WHERE f.listing = ? AND f.dir = ?
                ORDER BY f.name LIMIT 3000",
            [$listing, $dir['id']],
        ),
    ];
}

/** Every word has to be in the name or in the folder it is in. */
function drive_find(array $in): array
{
    $only = sql_list(drives_in($in));
    $copies = copies_column($only);
    $words = array_slice(array_filter(preg_split('/\s+/u', line_in($in, 'text', 200)), fn($w) => $w !== ''), 0, 8);
    if (!$words) {
        return ['files' => [], 'folders' => []];
    }
    $like = array_map(fn($w) => '%' . addcslashes($w, '%_\\') . '%', $words);
    $and = fn(string $col) => implode(' AND ', array_fill(0, count($like), $col));
    $name = $and("f.name LIKE ? ESCAPE '\\'");
    $type = isset(FILE_TYPES[line_in($in, 'type')]) ? line_in($in, 'type') : '';
    $on = line_in($in, 'drive') !== '' ? [line_in($in, 'drive')] : [];
    $mine = " AND g.id IN ($only)";
    $files = q(
        "SELECT g.id AS drive, d.path, f.name, f.size, f.at, f.ghost, $copies
            FROM drives g
            JOIN drive_files f ON f.listing = g.listing
            JOIN drive_dirs d ON d.id = f.dir
            WHERE " .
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
            'SELECT g.id AS drive, d.path, d.files, d.bytes
                FROM drives g
                JOIN drive_dirs d ON d.listing = g.listing
                WHERE d.files > 0 AND ' .
                $and("d.path LIKE ? ESCAPE '\\'") .
                $mine .
                ($on ? ' AND g.id = ?' : '') .
                ' ORDER BY length(d.path) LIMIT 12',
            [...$like, ...$on],
        );
    return ['files' => $files, 'folders' => $folders];
}

/** Marks a folder as important or as one that may be lost, or takes that away. */
function drive_mark(array $in): array
{
    q("DELETE FROM settings WHERE name = 'drive_risk'");
    q('DELETE FROM marks WHERE drive = ? AND path = ?', [line_in($in, 'id'), line_in($in, 'path')]);
    if (in_array(line_in($in, 'level'), ['keep', 'skip'], true)) {
        q('INSERT INTO marks VALUES (?, ?, ?)', [line_in($in, 'id'), line_in($in, 'path'), line_in($in, 'level')]);
    }
    return drives();
}

/** Your own name for a drive, and where it lies. */
function drive_save(array $in): array
{
    abort_unless(
        in_array(line_in($in, 'kind'), DRIVE_KINDS, true) && line_in($in, 'name') !== '',
        422,
        'Give it a name',
    );
    q('UPDATE drives SET name = ?, kind = ?, place = ?, offsite = ?, area = ?, look = ? WHERE id = ?', [
        line_in($in, 'name', 80),
        line_in($in, 'kind'),
        line_in($in, 'place', 120),
        (int) (($in['offsite'] ?? false) === true),
        in_array(line_in($in, 'area'), ['personal', 'work', 'both'], true) ? line_in($in, 'area') : '',
        in_array(line_in($in, 'look'), DRIVE_MEDIA, true) ? line_in($in, 'look') : '',
        line_in($in, 'id'),
    ]);
    return drives();
}

/** Removes a drive from the page, with its list. */
function drive_delete(array $in): array
{
    foreach (q('SELECT id FROM listings WHERE drive = ?', [line_in($in, 'id')]) as $l) {
        drop_listing((int) $l['id']);
    }
    q('DELETE FROM marks WHERE drive = ?', [line_in($in, 'id')]);
    // Remembered, so it does not come back by itself the next time it is plugged in.
    q("UPDATE drives SET ignored = 1, listing = 0, files = 0, bytes = 0, listed_at = 0, health = '' WHERE id = ?", [
        line_in($in, 'id'),
    ]);
    q("DELETE FROM settings WHERE name = 'drive_risk'");
    return drives();
}

/** Its computer lists it again within a day, while it is connected. */
function drive_back(array $in): array
{
    q('UPDATE drives SET ignored = 0 WHERE id = ?', [line_in($in, 'id')]);
    return drives();
}
