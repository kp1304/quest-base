<?php
// Notifications on your phones and computers when something runs out. system/remind.php sends them.
// What is in one is encrypted for that one browser, so Google, Apple, Mozilla and Microsoft, who pass
// it on, cannot read it. This is plain Web Push (RFC 8291 and 8292), so the server needs no extra packages.
declare(strict_types=1);

const PUSH_HOSTS = '~\A(fcm\.googleapis\.com|([a-z0-9-]+\.)*(push\.services\.mozilla\.com|push\.apple\.com|notify\.windows\.com))\z~';
const PUSH_STEPS = [1, 5, 7, 30]; // days before; the same as NUDGES in web/src/lib/model.ts
const PUSH_FROM = 8; // never at night, by the clock of the device itself
const PUSH_UNTIL = 21;

function push_tables(PDO $pdo): void
{
    $pdo->exec(
        "CREATE TABLE IF NOT EXISTS push (endpoint TEXT PRIMARY KEY, p256dh TEXT NOT NULL, auth TEXT NOT NULL, tz TEXT NOT NULL, session TEXT NOT NULL, ok_at INTEGER NOT NULL DEFAULT 0, error TEXT NOT NULL DEFAULT '')",
    );
    $pdo->exec(
        'CREATE TABLE IF NOT EXISTS push_sent (endpoint TEXT NOT NULL, item TEXT NOT NULL, at INTEGER NOT NULL, PRIMARY KEY (endpoint, item)) WITHOUT ROWID',
    );
}

function push_text(string $s): string
{
    return rtrim(strtr(base64_encode($s), '+/', '-_'), '=');
}

function push_raw(string $s): string
{
    return (string) base64_decode(strtr($s, '-_', '+/'), true);
}

/** The 65 bytes that browsers use for a public key. */
function push_point(OpenSSLAsymmetricKey $key): string
{
    $ec = openssl_pkey_get_details($key)['ec'];
    return "\x04" . str_pad($ec['x'], 32, "\0", STR_PAD_LEFT) . str_pad($ec['y'], 32, "\0", STR_PAD_LEFT);
}

function push_new_key(): OpenSSLAsymmetricKey
{
    return openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'prime256v1']) ?:
        throw new RuntimeException('This server could not make a key');
}

/** The key this server signs with. Made once. After a new login it cannot be read any more, and a new one is made. */
function push_key(): OpenSSLAsymmetricKey
{
    $pem = nc_open((string) setting('push_key'));
    $key = $pem === '' ? false : openssl_pkey_get_private($pem);
    if (!$key) {
        $key = push_new_key();
        openssl_pkey_export($key, $pem);
        setting('push_key', nc_seal($pem));
        q('DELETE FROM push'); // those were made for the key before
        q('DELETE FROM push_sent');
    }
    return $key;
}

/** Encrypts a text so that only one browser can read it. */
function push_seal(string $text, string $theirs, string $auth): string
{
    $pem =
        "-----BEGIN PUBLIC KEY-----\n" .
        chunk_split(
            base64_encode(hex2bin('3059301306072a8648ce3d020106082a8648ce3d030107034200') . $theirs),
            64,
            "\n",
        ) .
        "-----END PUBLIC KEY-----\n";
    $own = push_new_key();
    $mine = push_point($own);
    $shared = openssl_pkey_derive($pem, $own) ?: throw new RuntimeException('The key of that browser is not right');
    $ikm = hash_hkdf('sha256', $shared, 32, "WebPush: info\0" . $theirs . $mine, $auth);
    $salt = random_bytes(16);
    $out = openssl_encrypt(
        $text . "\x02",
        'aes-128-gcm',
        hash_hkdf('sha256', $ikm, 16, "Content-Encoding: aes128gcm\0", $salt),
        OPENSSL_RAW_DATA,
        hash_hkdf('sha256', $ikm, 12, "Content-Encoding: nonce\0", $salt),
        $tag,
    );
    return $salt . pack('N', 4096) . chr(65) . $mine . $out . $tag;
}

/** Shows the push service who sends this, without a name in it. */
function push_token(string $endpoint, OpenSSLAsymmetricKey $key): string
{
    $u = parse_url($endpoint);
    $claims = [
        'aud' => $u['scheme'] . '://' . $u['host'] . (isset($u['port']) ? ':' . $u['port'] : ''),
        'exp' => time() + 43200,
        'sub' => 'mailto:quest-base@example.com',
    ];
    $text =
        push_text('{"typ":"JWT","alg":"ES256"}') .
        '.' .
        push_text((string) json_encode($claims, JSON_UNESCAPED_SLASHES));
    openssl_sign($text, $der, $key, OPENSSL_ALGO_SHA256) ?: throw new RuntimeException('This server could not sign');
    // OpenSSL wraps the two numbers; a token wants them as 32 bytes each.
    $r = substr($der, 4, ord($der[3]));
    $s = substr($der, 6 + strlen($r));
    $fit = fn(string $n) => str_pad(ltrim($n, "\0"), 32, "\0", STR_PAD_LEFT);
    return $text . '.' . push_text($fit($r) . $fit($s));
}

/** Sends one notification. Returns what went wrong, or an empty text. A browser that is gone is forgotten. */
function push_send(array $to, array $message): string
{
    try {
        $key = push_key();
        $body = push_seal(
            (string) json_encode(
                $message,
                JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE,
            ),
            push_raw($to['p256dh']),
            push_raw($to['auth']),
        );
        $http_response_header = [];
        $h = @fopen(
            $to['endpoint'],
            'rb',
            false,
            stream_context_create([
                'http' => [
                    'method' => 'POST',
                    'content' => $body,
                    'ignore_errors' => true,
                    'follow_location' => 0,
                    'timeout' => 15,
                    'protocol_version' => 1.1,
                    'header' => [
                        'User-Agent: Quest base',
                        'Connection: close',
                        'Content-Type: application/octet-stream',
                        'Content-Encoding: aes128gcm',
                        'TTL: 86400',
                        'Urgency: normal',
                        'Authorization: vapid t=' .
                        push_token($to['endpoint'], $key) .
                        ', k=' .
                        push_text(push_point($key)),
                    ],
                ],
            ]),
        );
        if (!$h) {
            throw new RuntimeException('The notification service did not answer');
        }
        preg_match('~\AHTTP/\S+ (\d{3})~', (string) (stream_get_meta_data($h)['wrapper_data'][0] ?? ''), $m);
        fclose($h);
        $status = (int) ($m[1] ?? 0);
        if ($status === 404 || $status === 410) {
            push_forget('endpoint = ?', $to['endpoint']);
            return 'That browser no longer takes notifications. Turn them on there again';
        }
        if ($status < 200 || $status > 299) {
            throw new RuntimeException("The notification service answered $status");
        }
    } catch (RuntimeException $e) {
        q('UPDATE push SET error = ? WHERE endpoint = ?', [$e->getMessage(), $to['endpoint']]);
        return $e->getMessage();
    }
    q("UPDATE push SET ok_at = ?, error = '' WHERE endpoint = ?", [time(), $to['endpoint']]);
    return '';
}

/** Stops sending to some browsers: one that turned it off, or that was signed out. */
function push_forget(string $where, string ...$args): void
{
    q("DELETE FROM push WHERE $where", $args);
    q('DELETE FROM push_sent WHERE endpoint NOT IN (SELECT endpoint FROM push)');
}

/** What runs out, by the same rules as nudgeOf() in web/src/lib/model.ts, except that nothing is sent after the end. */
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
    count($new) > 5 && ($lines[] = 'and ' . (count($new) - 5) . ' more');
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

function push_op(array $in, string $session): void
{
    $str = fn(string $k) => is_string($in[$k] ?? null) ? $in[$k] : '';
    $end = $str('endpoint');
    switch ($in['op'] ?? '') {
        case 'push_on':
            $u = parse_url($end) ?: [];
            if (
                strlen($end) > 1000 ||
                preg_match('/[^\x21-\x7e]/', $end) ||
                ($u['scheme'] ?? '') !== 'https' ||
                isset($u['port']) ||
                isset($u['user']) ||
                !preg_match(PUSH_HOSTS, strtolower($u['host'] ?? ''))
            ) {
                out(422, ['error' => 'The notification service of this browser is not known here']);
            }
            $key = push_raw($str('p256dh'));
            if (strlen($key) !== 65 || $key[0] !== "\x04" || strlen(push_raw($str('auth'))) !== 16) {
                out(422, ['error' => 'The key of this browser is not right']);
            }
            push_key();
            $tz = in_array($str('tz'), timezone_identifiers_list(DateTimeZone::ALL_WITH_BC), true) ? $str('tz') : 'UTC';
            q(
                'INSERT INTO push (endpoint, p256dh, auth, tz, session) VALUES (?, ?, ?, ?, ?) ON CONFLICT(endpoint) DO UPDATE SET p256dh = excluded.p256dh, auth = excluded.auth, tz = excluded.tz, session = excluded.session',
                [$end, $str('p256dh'), $str('auth'), $tz, $session],
            );
            break;

        case 'push_off':
            push_forget('endpoint = ?', $end);
            break;

        case 'push_test':
            $to =
                q('SELECT * FROM push WHERE endpoint = ?', [$end])[0] ??
                out(422, ['error' => 'Turn notifications on first']);
            $bad = push_send($to, [
                'title' => 'Quest base can reach you here',
                'body' => 'You hear about it when something runs out.',
                'url' => '/personal/upkeep',
            ]);
            $bad === '' || out(502, ['error' => $bad]);
            break;

        case 'push':
            break;

        default:
            return;
    }
    $mine = q('SELECT ok_at, error FROM push WHERE endpoint = ?', [$end])[0] ?? null;
    out(200, [
        'key' => push_text(push_point(push_key())),
        'on' => $mine !== null,
        'error' => $mine['error'] ?? '',
        'devices' => q('SELECT COUNT(*) AS n FROM push')[0]['n'],
    ]);
}
