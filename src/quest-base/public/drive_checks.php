<?php
// Which important files have too few copies: 3 copies, on 2 kinds of drive, 1 of them somewhere else.
declare(strict_types=1);

/** Checks one important folder: which of its files have 3 copies, on 2 kinds of drive, 1 of them elsewhere. */
function check_folder(array $mark, array $drives, array $skips): array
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
        "SELECT d.path, f.name, f.size, (SELECT group_concat(DISTINCT x.listing) FROM drive_files x WHERE x.size = f.size AND x.name = f.name AND x.ghost = 0) AS at_
            FROM drive_dirs d
            JOIN drive_files f ON f.listing = d.listing AND f.dir = d.id
            WHERE d.listing = ? AND f.size > 0 AND $where",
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

/** The folders you marked as important, and what else has only one copy. */
function drive_check(array $in): array
{
    $ids = drives_in($in);
    $only = sql_list($ids);
    set_time_limit(120);
    $s = drives();
    $drives = array_filter(array_column($s['drives'], null, 'id'), fn($d) => in_array($d['id'], $ids, true));
    $skips = array_filter($s['marks'], fn($m) => $m['level'] === 'skip');
    $keeps = array_filter($s['marks'], fn($m) => $m['level'] === 'keep' && isset($drives[$m['drive']]));
    return [
        'checks' => array_values(array_map(fn($m) => check_folder($m, $drives, $skips), $keeps)),
        'risk' => drive_risk($s['drives'], $s['marks'], $only),
    ];
}
