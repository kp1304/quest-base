<?php
// Notifications on your phones and computers when something runs out. system/remind.php sends them.
declare(strict_types=1);

const PUSH_HOSTS = '~\A(fcm\.googleapis\.com|([a-z0-9-]+\.)*(push\.services\.mozilla\.com|push\.apple\.com|notify\.windows\.com))\z~';
const PUSH_STEPS = [1, 5, 7, 30]; // days before; the same as NUDGES in web/src/lib/model/terms.ts
const PUSH_FROM = 8; // never at night, by the clock of the device itself
const PUSH_UNTIL = 21;

/** What runs out, by the same rules as nudgeOf() in web/src/lib/model/terms.ts, except that nothing is sent after the end. */
function push_due(array $items, string $today): array
{
    $due = [];
    foreach ($items as $id => $v) {
        $is = fn(string $k) => is_string($v[$k] ?? null) ? $v[$k] : '';
        $asset =
            $is('t') === 'asset' &&
            (in_array($is('kind'), ['domain', 'license'], true) || $is('term') !== '') &&
            !in_array($is('term'), ['auto', 'perpetual'], true);
        $task = $is('t') === 'upkeep' && $is('kind') === 'renewal' && $is('closed') === '';
        $date = $asset ? $is('expires') : ($task ? $is('due') : '');
        if (!preg_match('/\A\d{4}-\d\d-\d\d\z/', $date) || !strtotime("$date UTC")) {
            continue;
        }
        $left = (int) round((strtotime("$date UTC") - strtotime("$today UTC")) / 86400);
        $step = array_values(array_filter(PUSH_STEPS, fn($n) => $left <= $n))[0] ?? 0;
        if ($left < 0 || !$step || $is('later') === "$date:$step") {
            continue;
        }
        $when = $left === 0 ? 'today' : ($left === 1 ? 'tomorrow' : "in $left days");
        $on = $items[$is('asset')]['area'] ?? '';
        $due[] = [
            'key' => "$id:$date:$step",
            'left' => $left,
            'date' => $date,
            'work' => ($is('area') ?: $on) === 'work',
            'text' => mb_substr($is('name'), 0, 80) . ($task ? ", $when" : " ends $when"),
        ];
    }
    usort($due, fn($a, $b) => $a['left'] <=> $b['left']);
    return $due;
}

/** One message for everything that is new, so a busy day is still one notification. */
function push_message(array $new): array
{
    $many = count($new) > 1;
    $lines = array_column(array_slice($new, 0, 5), 'text');
    if (count($new) > 5) {
        $lines[] = 'and ' . (count($new) - 5) . ' more';
    }
    return [
        'title' => $many ? count($new) . ' things run out soon' : $new[0]['text'],
        'body' => $many ? implode("\n", $lines) : $new[0]['date'],
        'url' => array_filter($new, fn($x) => !$x['work']) ? '/personal/upkeep' : '/work/upkeep',
    ];
}

/** Sends each device what it has not heard yet. Returns how many notifications went out. */
function push_remind(?int $now = null): int
{
    $now ??= time();
    $items = [];
    foreach (q('SELECT id, data FROM items') as $r) {
        $items[$r['id']] = json_decode($r['data'], true) ?: [];
    }
    push_key(); // when the login was changed, this forgets the devices from before
    $n = 0;
    foreach (q('SELECT * FROM push') as $to) {
        $at = (new DateTime("@$now"))->setTimezone(new DateTimeZone($to['tz']));
        if ((int) $at->format('G') < PUSH_FROM || (int) $at->format('G') >= PUSH_UNTIL) {
            continue;
        }
        $had = array_column(q('SELECT item FROM push_sent WHERE endpoint = ?', [$to['endpoint']]), 'item');
        $new = array_values(
            array_filter(push_due($items, $at->format('Y-m-d')), fn($x) => !in_array($x['key'], $had, true)),
        );
        if (!$new || push_send($to, push_message($new)) !== '') {
            continue; // one that failed is tried again within the hour
        }
        foreach ($new as $x) {
            q('INSERT OR IGNORE INTO push_sent VALUES (?, ?, ?)', [$to['endpoint'], $x['key'], $now]);
        }
        $n++;
    }
    q('DELETE FROM push_sent WHERE at < ?', [$now - 90 * 86400]);
    return $n;
}

/** Stops sending to some browsers: one that turned it off, or that was signed out. */
function push_forget(string $where, string ...$args): void
{
    q("DELETE FROM push WHERE $where", $args);
    q('DELETE FROM push_sent WHERE endpoint NOT IN (SELECT endpoint FROM push)');
}

/** How it is on this browser. Every button on the panel gets this as its answer. */
function push(array $in): array
{
    $mine = q('SELECT ok_at, error FROM push WHERE endpoint = ?', [text_in($in, 'endpoint')])[0] ?? null;
    return [
        'key' => base64url(push_point(push_key())),
        'on' => $mine !== null,
        'error' => $mine['error'] ?? '',
        'devices' => q('SELECT COUNT(*) AS n FROM push')[0]['n'],
    ];
}

/** Turns it on for this browser. */
function push_on(array $in, string $session): array
{
    $end = text_in($in, 'endpoint');
    $u = parse_url($end) ?: [];
    if (
        strlen($end) > 1000 ||
        preg_match('/[^\x21-\x7e]/', $end) ||
        ($u['scheme'] ?? '') !== 'https' ||
        isset($u['port']) ||
        isset($u['user']) ||
        !preg_match(PUSH_HOSTS, strtolower($u['host'] ?? ''))
    ) {
        abort(422, 'The notification service of this browser is not known here');
    }
    $key = base64url_read(text_in($in, 'p256dh'));
    if (strlen($key) !== 65 || $key[0] !== "\x04" || strlen(base64url_read(text_in($in, 'auth'))) !== 16) {
        abort(422, 'The key of this browser is not right');
    }
    push_key();
    $tz = in_array(text_in($in, 'tz'), timezone_identifiers_list(DateTimeZone::ALL_WITH_BC), true)
        ? text_in($in, 'tz')
        : 'UTC';
    q(
        'INSERT INTO push (endpoint, p256dh, auth, tz, session)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(endpoint) DO UPDATE SET p256dh = excluded.p256dh, auth = excluded.auth, tz = excluded.tz, session = excluded.session',
        [$end, text_in($in, 'p256dh'), text_in($in, 'auth'), $tz, $session],
    );
    return push($in);
}

/** Turns it off for this browser. */
function push_off(array $in): array
{
    $end = text_in($in, 'endpoint');
    push_forget('endpoint = ?', $end);
    return push($in);
}

/** Sends one now, to try it. */
function push_test(array $in): array
{
    $end = text_in($in, 'endpoint');
    $to = q('SELECT * FROM push WHERE endpoint = ?', [$end])[0] ?? abort(422, 'Turn notifications on first');
    $bad = push_send($to, [
        'title' => 'Quest base can reach you here',
        'body' => 'You hear about it when something runs out.',
        'url' => '/personal/upkeep',
    ]);
    if ($bad !== '') {
        abort(502, $bad);
    }
    return push($in);
}
