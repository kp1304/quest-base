<?php
// What you used your computers for, from ActivityWatch. Kept until you delete it.
declare(strict_types=1);

/**
 * One day of app time, as ActivityWatch on that computer answered it: a list of 96 quarters of an
 * hour, or a single list for the whole day from an older helper. Replaces what was there for that day.
 */
function agent_activity(string $host): never
{
    $day = (string) ($_GET['day'] ?? '');
    abort_unless(preg_match('/\A20\d\d-\d\d-\d\d\z/', $day), 422, 'Needs a day');
    $j = json_decode(raw_body(2097152), true);
    abort_unless(
        is_array($j) && array_is_list($j) && in_array(count($j), [1, 96], true),
        422,
        'Not an answer from ActivityWatch',
    );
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
    transaction(function () use ($host, $day, $sum, $slots, $j) {
        q('DELETE FROM activity WHERE host = ? AND day = ?', [$host, $day]);
        foreach ($sum as $app => $titles) {
            foreach ($titles as $title => $s) {
                if ($s >= 5) {
                    q('INSERT INTO activity VALUES (?, ?, ?, ?, ?)', [
                        $host,
                        $day,
                        (string) $app,
                        (string) $title,
                        (int) min(86400, $s),
                    ]);
                }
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
    });
    q('UPDATE helpers SET activity_at = ? WHERE host = ?', [time(), $host]);
    out(200, OK);
}
