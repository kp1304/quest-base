<?php
// Where you were, and what you used your computers for. Kept until you delete it.
declare(strict_types=1);

/** One point from the OwnTracks app on a phone. The key can only add points for that phone. */
function track(): never
{
    $key = is_string($_GET['key'] ?? null) ? $_GET['key'] : '';
    $t = q('SELECT id, paused FROM trackers WHERE token_hash = ?', [hash('sha256', $key)])[0] ?? null;
    if (!$t) {
        out(401, ['error' => 'This phone was disconnected. Make a new address on the website']);
    }
    $j = json_decode((string) file_get_contents('php://input', false, null, 0, 65536), true);
    $num = fn(string $k) => is_int($j[$k] ?? null) || is_float($j[$k] ?? null) ? $j[$k] : null;
    [$lat, $lon, $at] = [$num('lat'), $num('lon'), (int) $num('tst')];
    // The app also sends other messages. Those get the same friendly answer, or it would keep retrying.
    if (
        is_array($j) &&
        ($j['_type'] ?? '') === 'location' &&
        !$t['paused'] &&
        $lat !== null &&
        $lon !== null &&
        abs($lat) <= 90 &&
        abs($lon) <= 180 &&
        $at > 1262304000 &&
        $at < time() + 86400
    ) {
        $acc = $num('acc');
        $batt = $num('batt');
        q('INSERT OR IGNORE INTO places VALUES (?, ?, ?, ?, ?, ?)', [
            $t['id'],
            $at,
            round($lat, 6),
            round($lon, 6),
            $acc === null ? null : (int) max(0, min(100000, $acc)),
            $batt === null ? null : (int) max(0, min(100, $batt)),
        ]);
        q('UPDATE trackers SET seen_at = ? WHERE id = ?', [time(), $t['id']]);
    }
    out(200, []);
}

/**
 * One day of app time, as ActivityWatch on that computer answered it: a list of 96 quarters of an
 * hour, or a single list for the whole day from an older helper. Replaces what was there for that day.
 */
function activity(string $host): never
{
    $day = (string) ($_GET['day'] ?? '');
    preg_match('/\A20\d\d-\d\d-\d\d\z/', $day) || out(422, ['error' => 'Needs a day']);
    $j = json_decode((string) file_get_contents('php://input', false, null, 0, 2097152), true);
    (is_array($j) && array_is_list($j) && in_array(count($j), [1, 96], true)) ||
        out(422, ['error' => 'Not an answer from ActivityWatch']);
    $text = fn(mixed $s) => is_string($s) ? mb_substr(trim((string) preg_replace('/[\p{C}]+/u', '', $s)), 0, 200) : '';
    $sum = $slots = [];
    foreach ($j as $slot => $events) {
        foreach (is_array($events) ? $events : [] as $e) {
            $s = $e['duration'] ?? 0;
            if (!is_array($e['data'] ?? null) || !is_numeric($s) || $s <= 0) {
                continue;
            }
            [$app, $title] = [$text($e['data']['app'] ?? '') ?: 'Unknown', $text($e['data']['title'] ?? '')];
            // Private windows count as browser time, but what was in them is not kept.
            if (preg_match('/incognito|inprivate|private browsing|penyamaran|samaran/i', $title)) {
                $title = '';
            }
            $sum[$app][$title] = ($sum[$app][$title] ?? 0) + $s;
            $slots[$slot][$app][$title] = ($slots[$slot][$app][$title] ?? 0) + $s;
        }
    }
    db()->exec('BEGIN IMMEDIATE'); // waits its turn before reading, so another writer cannot get in between
    q('DELETE FROM activity WHERE host = ? AND day = ?', [$host, $day]);
    foreach ($sum as $app => $titles) {
        foreach ($titles as $title => $s) {
            $s >= 5 &&
                q('INSERT INTO activity VALUES (?, ?, ?, ?, ?)', [
                    $host,
                    $day,
                    (string) $app,
                    (string) $title,
                    (int) min(86400, $s),
                ]);
        }
    }
    if (count($j) === 96) {
        q('DELETE FROM activity_slots WHERE host = ? AND day = ?', [$host, $day]);
        foreach ($slots as $slot => $apps) {
            foreach ($apps as $app => $titles) {
                foreach ($titles as $title => $s) {
                    if ($s < 5) {
                        continue;
                    }
                    q('INSERT OR IGNORE INTO activity_names (app, title) VALUES (?, ?)', [
                        (string) $app,
                        (string) $title,
                    ]);
                    q(
                        'INSERT INTO activity_slots SELECT ?, ?, ?, id, ? FROM activity_names WHERE app = ? AND title = ?',
                        [$day, $host, $slot, (int) min(900, round($s)), (string) $app, (string) $title],
                    );
                }
            }
        }
    }
    db()->exec('COMMIT');
    q('UPDATE helpers SET activity_at = ? WHERE host = ?', [time(), $host]);
    out(200, ['ok' => true]);
}

function trackers(): array
{
    // A phone from Gear goes by the name it has there now.
    return q(
        'SELECT t.id, COALESCE(json_extract(i.data, \'$.name\'), t.name) AS name, CASE WHEN i.id IS NULL THEN \'\' ELSE t.asset END AS asset, t.paused, t.seen_at AS seen, t.token_hash <> \'\' AS linked, (SELECT COUNT(*) FROM places p WHERE p.device = t.id) AS points FROM trackers t LEFT JOIN items i ON i.id = t.asset ORDER BY 2',
    );
}

/** Everything the page asks about this. Returns only when the question was not for here. */
function day_op(array $in): void
{
    // Only the phones and computers of the side you are on, when the page names them.
    $some = function (string $k, string $col) use ($in) {
        $l = is_array($in[$k] ?? null)
            ? array_values(array_filter($in[$k], fn($x) => is_string($x) && preg_match('/\A[\w.-]{1,80}\z/', $x)))
            : null;
        return $l === null ? '' : " AND $col IN ('" . implode("','", $l) . "')";
    };
    $id = is_string($in['id'] ?? null) ? $in['id'] : '';
    switch ($in['op'] ?? '') {
        case 'day':
            $day = (string) ($in['day'] ?? '');
            $from = (int) ($in['from'] ?? 0);
            $to = (int) ($in['to'] ?? 0);
            (preg_match('/\A\d{4}-\d\d-\d\d\z/', $day) && $to > $from && $to - $from <= 90000) ||
                out(422, ['error' => 'Needs a day']);
            // Also the points just before and after, because you slept somewhere.
            $points = q('SELECT device, at, lat, lon, acc, batt FROM places WHERE at >= ? AND at < ? ORDER BY at', [
                $from,
                $to,
            ]);
            foreach (q('SELECT id FROM trackers') as $t) {
                array_push(
                    $points,
                    ...q(
                        'SELECT device, at, lat, lon, acc, batt FROM places WHERE device = ? AND at < ? AND at > ? ORDER BY at DESC LIMIT 1',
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
            out(200, [
                'points' => $points,
                'trackers' => trackers(),
                'apps' => with_channels(
                    q(
                        'SELECT a.host, a.app, a.title, a.seconds, n.site, n.about, n.grp FROM activity a LEFT JOIN activity_names n ON n.app = a.app AND n.title = a.title WHERE a.day = ? ORDER BY a.seconds DESC',
                        [$day],
                    ),
                ),
                'days' => q(
                    'SELECT a.day, a.host, a.app, a.title, SUM(a.seconds) AS seconds, n.site, n.grp FROM activity a LEFT JOIN activity_names n ON n.app = a.app AND n.title = a.title WHERE a.day > date(?, \'-14 days\') AND a.day <= ? GROUP BY a.day, a.host, a.app, a.title',
                    [$day, $day],
                ),
                'slots' => q(
                    'SELECT s.host, s.slot, n.app, n.title, n.site, n.grp, s.seconds FROM activity_slots s JOIN activity_names n ON n.id = s.name WHERE s.day = ? ORDER BY s.slot, s.seconds DESC',
                    [$day],
                ),
                'videos' => (int) q('SELECT COUNT(*) AS n FROM videos')[0]['n'],
                'sorter' => sorter_state(),
                'hosts' => q('SELECT host, activity_at AS seen FROM helpers ORDER BY host'),
            ]);

        case 'month': // a few weeks at a glance, for the calendar. `starts` is when each day begins where you are, and when the last one ends.
            $day = (string) ($in['day'] ?? '');
            $starts = is_array($in['starts'] ?? null) ? array_values(array_filter($in['starts'], 'is_int')) : [];
            $n = count($starts) - 1;
            (preg_match('/\A\d{4}-\d\d-\d\d\z/', $day) && $n >= 1 && $n <= 42) ||
                out(422, ['error' => 'Needs a month']);
            $days = array_map(fn($i) => date('Y-m-d', strtotime("$day 12:00 +$i days")), range(0, $n - 1));
            $phones = [];
            foreach ($days as $i => $d) {
                foreach (
                    q(
                        'SELECT t.id FROM trackers t WHERE EXISTS (SELECT 1 FROM places p WHERE p.device = t.id AND p.at >= ? AND p.at < ?)',
                        [$starts[$i], $starts[$i + 1]],
                    )
                    as $t
                ) {
                    $phones[] = ['day' => $d, 'device' => $t['id']];
                }
            }
            $range = [$days[0], $days[$n - 1]];
            out(200, [
                'days' => q(
                    'SELECT day, host, SUM(seconds) AS seconds FROM activity WHERE day >= ? AND day <= ? GROUP BY day, host',
                    $range,
                ),
                // Each name once, because the same window comes back in many hours.
                'names' => q(
                    'SELECT id, app, title, site, grp FROM activity_names WHERE id IN (SELECT name FROM activity_slots WHERE day >= ? AND day <= ?)',
                    $range,
                ),
                'hours' => array_map(
                    array_values(...),
                    q(
                        'SELECT day, host, slot / 4 AS hour, name, SUM(seconds) AS seconds FROM activity_slots WHERE day >= ? AND day <= ? GROUP BY day, host, slot / 4, name',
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
            ]);

        case 'sorter': // which computer and model may sort window names; empty turns it off
            ai_choose('sorter', $in);
            if (($in['again'] ?? false) === true) {
                q("UPDATE activity_names SET site = '', about = '', grp = '', tries = 0");
            }
            out(200, sorter_state());

        case 'everywhere': // about 100 m wide squares, busiest first
            out(
                200,
                q(
                    'SELECT ROUND(lat, 3) AS lat, ROUND(lon, 3) AS lon, COUNT(*) AS n, MIN(at) AS first, MAX(at) AS last FROM places WHERE (acc IS NULL OR acc <= 1000)' .
                        $some('devices', 'device') .
                        ' GROUP BY 1, 2 ORDER BY n DESC LIMIT 3000',
                ),
            );

        case 'track_key': // a new address for one phone; its old one stops working
            $key = bin2hex(random_bytes(24));
            // A phone from Gear. If it reported before, it goes on where it was.
            $gear =
                q(
                    "SELECT id, json_extract(data, '$.name') AS name FROM items WHERE id = ? AND json_extract(data, '$.t') = 'asset' AND json_extract(data, '$.kind') = 'phone'",
                    [(string) ($in['asset'] ?? '')],
                )[0] ?? null;
            if ($gear) {
                $id = q('SELECT id FROM trackers WHERE asset = ?', [$gear['id']])[0]['id'] ?? '';
            }
            if (!q('UPDATE trackers SET token_hash = ? WHERE id = ? RETURNING 1', [hash('sha256', $key), $id])) {
                $gear || out(422, ['error' => 'Choose a phone from Gear']);
                q('INSERT INTO trackers (id, name, token_hash, created_at, asset) VALUES (?, ?, ?, ?, ?)', [
                    ($id = 't' . bin2hex(random_bytes(5))),
                    $gear['name'],
                    hash('sha256', $key),
                    time(),
                    $gear['id'],
                ]);
            }
            out(200, ['id' => $id, 'key' => $key, 'trackers' => trackers()]);

        case 'track_link': // one that was added by name before belongs to this phone in Gear
            $asset = (string) ($in['asset'] ?? '');
            q('UPDATE trackers SET asset = ? WHERE id = ? AND NOT EXISTS (SELECT 1 FROM trackers WHERE asset = ?)', [
                $asset,
                $id,
                $asset,
            ]);
            out(200, trackers());

        case 'track_pause':
            q('UPDATE trackers SET paused = ? WHERE id = ?', [(int) (($in['on'] ?? false) === true), $id]);
            out(200, trackers());

        case 'track_off': // its history stays
            q("UPDATE trackers SET token_hash = '' WHERE id = ?", [$id]);
            out(200, trackers());

        case 'track_delete': // the phone and everything it sent
            q('DELETE FROM places WHERE device = ?', [$id]);
            q('DELETE FROM trackers WHERE id = ?', [$id]);
            out(200, trackers());

        case 'day_delete': // one day, or one computer's or phone's part of it
            q('DELETE FROM places WHERE at >= ? AND at < ?' . $some('devices', 'device'), [
                (int) ($in['from'] ?? 0),
                (int) ($in['to'] ?? 0),
            ]);
            q('DELETE FROM activity WHERE day = ?' . $some('hosts', 'host'), [(string) ($in['day'] ?? '')]);
            q('DELETE FROM activity_slots WHERE day = ?' . $some('hosts', 'host'), [(string) ($in['day'] ?? '')]);
            q('DELETE FROM activity_names WHERE id NOT IN (SELECT name FROM activity_slots)');
            out(200, ['ok' => true]);

        case 'places_csv':
            $rows = ['phone,time_utc,latitude,longitude,accuracy_m,battery'];
            foreach (
                q(
                    'SELECT COALESCE(json_extract(i.data, \'$.name\'), t.name) AS name, p.* FROM places p LEFT JOIN trackers t ON t.id = p.device LEFT JOIN items i ON i.id = t.asset WHERE 1' .
                        $some('devices', 'p.device') .
                        ' ORDER BY p.at',
                )
                as $p
            ) {
                // A leading quote stops spreadsheets from running a name as a formula.
                $name = preg_replace('/\A([=+\-@])/', "'$1", (string) $p['name']);
                $rows[] =
                    '"' .
                    str_replace('"', '""', $name) .
                    '",' .
                    gmdate('Y-m-d\TH:i:s\Z', $p['at']) .
                    ",{$p['lat']},{$p['lon']},{$p['acc']},{$p['batt']}";
            }
            out(200, ['csv' => implode("\n", $rows) . "\n"]);
    }
}
