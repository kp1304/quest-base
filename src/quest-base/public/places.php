<?php
// Where your phones were. Kept until you delete it.
declare(strict_types=1);

/** One point from the OwnTracks app on a phone. The key can only add points for that phone. */
function agent_where(): never
{
    $key = text_in($_GET, 'key');
    $t = q('SELECT id, paused FROM trackers WHERE token_hash = ?', [hash('sha256', $key)])[0] ?? null;
    if (!$t) {
        abort(401, 'This phone was disconnected. Make a new address on the website');
    }
    $j = json_decode(raw_body(65536), true);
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

/** The phones that report where they are, or did before. */
function trackers(): array
{
    // A phone from Gear goes by the name it has there now.
    return q(
        'SELECT t.id, COALESCE(json_extract(i.data, \'$.name\'), t.name) AS name, CASE WHEN i.id IS NULL THEN \'\' ELSE t.asset END AS asset, t.paused, t.seen_at AS seen, t.token_hash <> \'\' AS linked, (SELECT COUNT(*) FROM places p WHERE p.device = t.id) AS points
            FROM trackers t
            LEFT JOIN items i ON i.id = t.asset
            ORDER BY 2',
    );
}

/** A piece of SQL for only the phones or computers that the page named, or nothing when it named none. */
function only_these(array $in, string $key, string $column): string
{
    if (!is_array($in[$key] ?? null)) {
        return '';
    }
    $names = array_filter($in[$key], fn($x) => is_string($x) && preg_match('/\A[\w.-]{1,80}\z/', $x)); // so the quotes are safe
    return " AND $column IN ('" . implode("','", $names) . "')";
}

/** About 100 m wide squares, busiest first. */
function everywhere(array $in): array
{
    return q(
        'SELECT ROUND(lat, 3) AS lat, ROUND(lon, 3) AS lon, COUNT(*) AS n, MIN(at) AS first, MAX(at) AS last
            FROM places
            WHERE (acc IS NULL OR acc <= 1000)' .
            only_these($in, 'devices', 'device') .
            ' GROUP BY 1, 2 ORDER BY n DESC LIMIT 3000',
    );
}

/** A new address for one phone; its old one stops working. */
function track_key(array $in): array
{
    $id = text_in($in, 'id');
    $key = bin2hex(random_bytes(24));
    // A phone from Gear. If it reported before, it goes on where it was.
    $gear =
        q(
            "SELECT id, json_extract(data, '$.name') AS name
                FROM items
                WHERE id = ? AND json_extract(data, '$.t') = 'asset' AND json_extract(data, '$.kind') IN ('phone', 'tablet')",
            [(string) ($in['asset'] ?? '')],
        )[0] ?? null;
    if ($gear) {
        $id = q('SELECT id FROM trackers WHERE asset = ?', [$gear['id']])[0]['id'] ?? '';
    }
    if (!q('UPDATE trackers SET token_hash = ? WHERE id = ? RETURNING 1', [hash('sha256', $key), $id])) {
        abort_unless($gear, 422, 'Choose a phone from Gear');
        q('INSERT INTO trackers (id, name, token_hash, created_at, asset) VALUES (?, ?, ?, ?, ?)', [
            ($id = 't' . bin2hex(random_bytes(5))),
            $gear['name'],
            hash('sha256', $key),
            time(),
            $gear['id'],
        ]);
    }
    return ['id' => $id, 'key' => $key, 'trackers' => trackers()];
}

/** One that was added by name before belongs to this phone in Gear. */
function track_link(array $in): array
{
    $id = text_in($in, 'id');
    $asset = (string) ($in['asset'] ?? '');
    q('UPDATE trackers SET asset = ? WHERE id = ? AND NOT EXISTS (SELECT 1 FROM trackers WHERE asset = ?)', [
        $asset,
        $id,
        $asset,
    ]);
    return trackers();
}

/** Pauses it, or goes on. */
function track_pause(array $in): array
{
    $id = text_in($in, 'id');
    q('UPDATE trackers SET paused = ? WHERE id = ?', [(int) (($in['on'] ?? false) === true), $id]);
    return trackers();
}

/** Its history stays. */
function track_off(array $in): array
{
    $id = text_in($in, 'id');
    q("UPDATE trackers SET token_hash = '' WHERE id = ?", [$id]);
    return trackers();
}

/** The phone and everything it sent. */
function track_delete(array $in): array
{
    $id = text_in($in, 'id');
    q('DELETE FROM places WHERE device = ?', [$id]);
    q('DELETE FROM trackers WHERE id = ?', [$id]);
    return trackers();
}

/** Everything as a file for a spreadsheet. */
function places_csv(array $in): array
{
    $rows = ['phone,time_utc,latitude,longitude,accuracy_m,battery'];
    foreach (
        q(
            'SELECT COALESCE(json_extract(i.data, \'$.name\'), t.name) AS name, p.*
                FROM places p
                LEFT JOIN trackers t ON t.id = p.device
                LEFT JOIN items i ON i.id = t.asset
                WHERE 1' .
                only_these($in, 'devices', 'p.device') .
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
    return ['csv' => implode("\n", $rows) . "\n"];
}
