<?php
// What My day shows: one day, or a few weeks at a glance. places.php and activity.php collect it.
declare(strict_types=1);

/** Everything about one day. $from and $to are when it began and ended where you are. */
function day(array $in): array
{
    $day = (string) ($in['day'] ?? '');
    $from = (int) ($in['from'] ?? 0);
    $to = (int) ($in['to'] ?? 0);
    abort_unless(preg_match('/\A\d{4}-\d\d-\d\d\z/', $day) && $to > $from && $to - $from <= 90000, 422, 'Needs a day');
    // Also the points just before and after, because you slept somewhere.
    $points = q('SELECT device, at, lat, lon, acc, batt FROM places WHERE at >= ? AND at < ? ORDER BY at', [
        $from,
        $to,
    ]);
    foreach (q('SELECT id FROM trackers') as $t) {
        array_push(
            $points,
            ...q(
                'SELECT device, at, lat, lon, acc, batt
                    FROM places
                    WHERE device = ? AND at < ? AND at > ?
                    ORDER BY at DESC LIMIT 1',
                [$t['id'], $from, $from - 14 * 86400],
            ),
        );
        array_push(
            $points,
            ...q(
                'SELECT device, at, lat, lon, acc, batt FROM places WHERE device = ? AND at >= ? ORDER BY at LIMIT 1',
                [$t['id'], $to],
            ),
        );
    }
    return [
        'points' => $points,
        'trackers' => trackers(),
        'apps' => with_channels(
            q(
                'SELECT a.host, a.app, a.title, a.seconds, n.site, n.about, n.grp
                    FROM activity a
                    LEFT JOIN activity_names n ON n.app = a.app AND n.title = a.title
                    WHERE a.day = ?
                    ORDER BY a.seconds DESC',
                [$day],
            ),
        ),
        'days' => q(
            'SELECT a.day, a.host, a.app, a.title, SUM(a.seconds) AS seconds, n.site, n.grp
                FROM activity a
                LEFT JOIN activity_names n ON n.app = a.app AND n.title = a.title
                WHERE a.day > date(?, \'-14 days\') AND a.day <= ?
                GROUP BY a.day, a.host, a.app, a.title',
            [$day, $day],
        ),
        'slots' => q(
            'SELECT s.host, s.slot, n.app, n.title, n.site, n.grp, s.seconds
                FROM activity_slots s
                JOIN activity_names n ON n.id = s.name
                WHERE s.day = ?
                ORDER BY s.slot, s.seconds DESC',
            [$day],
        ),
        'videos' => (int) q('SELECT COUNT(*) AS n FROM videos')[0]['n'],
        'sorter' => sorter_state(),
        'hosts' => q('SELECT host, activity_at AS seen FROM helpers ORDER BY host'),
    ];
}

/** A few weeks at a glance, for the calendar. `starts` is when each day begins where you are, and when the last one ends. */
function month(array $in): array
{
    $day = (string) ($in['day'] ?? '');
    $starts = is_array($in['starts'] ?? null) ? array_values(array_filter($in['starts'], 'is_int')) : [];
    $n = count($starts) - 1;
    abort_unless(preg_match('/\A\d{4}-\d\d-\d\d\z/', $day) && $n >= 1 && $n <= 42, 422, 'Needs a month');
    $days = array_map(fn($i) => date('Y-m-d', strtotime("$day 12:00 +$i days")), range(0, $n - 1));
    $phones = [];
    foreach ($days as $i => $d) {
        foreach (
            q(
                'SELECT t.id
                    FROM trackers t
                    WHERE EXISTS (SELECT 1 FROM places p WHERE p.device = t.id AND p.at >= ? AND p.at < ?)',
                [$starts[$i], $starts[$i + 1]],
            )
            as $t
        ) {
            $phones[] = ['day' => $d, 'device' => $t['id']];
        }
    }
    $range = [$days[0], $days[$n - 1]];
    return [
        'days' => q(
            'SELECT day, host, SUM(seconds) AS seconds FROM activity WHERE day >= ? AND day <= ? GROUP BY day, host',
            $range,
        ),
        // Each name once, because the same window comes back in many hours.
        'names' => q(
            'SELECT id, app, title, site, grp
                FROM activity_names
                WHERE id IN (SELECT name FROM activity_slots WHERE day >= ? AND day <= ?)',
            $range,
        ),
        'hours' => array_map(
            array_values(...),
            q(
                'SELECT day, host, slot / 4 AS hour, name, SUM(seconds) AS seconds
                    FROM activity_slots
                    WHERE day >= ? AND day <= ?
                    GROUP BY day, host, slot / 4, name',
                $range,
            ),
        ),
        'phones' => $phones,
        'first' => [
            'hosts' => q('SELECT host, MIN(day) AS day FROM activity GROUP BY host'),
            'devices' => q(
                'SELECT t.id AS device, (SELECT MIN(at) FROM places p WHERE p.device = t.id) AS at FROM trackers t',
            ),
        ],
    ];
}

/** One day, or one computer's or phone's part of it. */
function day_delete(array $in): array
{
    q('DELETE FROM places WHERE at >= ? AND at < ?' . only_these($in, 'devices', 'device'), [
        (int) ($in['from'] ?? 0),
        (int) ($in['to'] ?? 0),
    ]);
    q('DELETE FROM activity WHERE day = ?' . only_these($in, 'hosts', 'host'), [(string) ($in['day'] ?? '')]);
    q('DELETE FROM activity_slots WHERE day = ?' . only_these($in, 'hosts', 'host'), [(string) ($in['day'] ?? '')]);
    q('DELETE FROM activity_names WHERE id NOT IN (SELECT name FROM activity_slots)');
    return OK;
}
