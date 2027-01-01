<?php
// Your own Nextcloud, seen through this website. It signs in with an app password that Nextcloud
// makes after you press "Grant access" there. This site never sees your Nextcloud password.
// Uses PHP's own web client and no XML extension, so the server needs no extra packages.
declare(strict_types=1);

const NC_CHUNK = 8388608; // the page sends large files in pieces of this size
const NC_BACKUPS = '/Quest base backups';

function setting(string $name, ?string $value = null): ?string
{
    if ($value !== null) {
        q('INSERT INTO settings VALUES (?, ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value', [$name, $value]);
        return $value;
    }
    return q('SELECT value FROM settings WHERE name = ?', [$name])[0]['value'] ?? null;
}

/** The app password is kept encrypted, with a key made from the login settings outside the database. */
function nc_key(): string
{
    return hash_hkdf('sha256', (string) getenv('QUEST_TOTP'), 32, 'quest-base nextcloud');
}

function nc_seal(string $s): string
{
    $iv = random_bytes(12);
    $out = openssl_encrypt($s, 'aes-256-gcm', nc_key(), OPENSSL_RAW_DATA, $iv, $tag);
    return base64_encode($iv . $tag . $out);
}

function nc_open(string $s): string
{
    $b = (string) base64_decode($s, true);
    $p =
        strlen($b) > 28
            ? openssl_decrypt(
                substr($b, 28),
                'aes-256-gcm',
                nc_key(),
                OPENSSL_RAW_DATA,
                substr($b, 0, 12),
                substr($b, 12, 16),
            )
            : false;
    return is_string($p) ? $p : '';
}

/** Personal and work each have their own Nextcloud, or their own folder in one. This is the side a request is about. */
function nc_side(?string $set = null): string
{
    static $side = 'personal';
    return $side = $set === null ? $side : ($set === 'work' ? 'work' : 'personal');
}

/** The name of a setting for a side. The personal one keeps the name it had before there were two. */
function nc_name(string $name, ?string $side = null): string
{
    return $name . (($side ?? nc_side()) === 'work' ? '-work' : '');
}

function nc_account(?string $side = null): ?array
{
    $a = json_decode((string) setting(nc_name('nextcloud', $side)), true);
    if (!is_array($a) || !isset($a['pass'])) {
        return null;
    }
    $a['pass'] = nc_open($a['pass']);
    return $a;
}

/** One request. Returns the status, the headers in small letters, and the open answer. */
function nc_send(string $method, string $url, array $headers = [], ?string $body = null, int $timeout = 50): array
{
    $http_response_header = [];
    $h = @fopen(
        $url,
        'rb',
        false,
        stream_context_create([
            'http' => [
                'method' => $method,
                'header' => ['User-Agent: Quest base', 'Connection: close', ...$headers],
                'content' => $body ?? '',
                'ignore_errors' => true,
                'follow_location' => 0,
                'timeout' => $timeout,
                'protocol_version' => 1.1,
            ],
        ]),
    );
    if (!$h) {
        throw new RuntimeException('Nextcloud did not answer');
    }
    $status = 0;
    $got = [];
    foreach (stream_get_meta_data($h)['wrapper_data'] ?? [] as $l) {
        if (preg_match('~\AHTTP/\S+ (\d{3})~', $l, $m)) {
            [$status, $got] = [(int) $m[1], []];
        } elseif (str_contains($l, ':')) {
            [$k, $v] = explode(':', $l, 2);
            $got[strtolower($k)] = trim($v);
        }
    }
    return [$status, $got, $h];
}

function nc_text($h, int $max = 16777216): string
{
    $s = (string) stream_get_contents($h, $max);
    fclose($h);
    return $s;
}

/** A path inside your files, with every name encoded. */
function nc_path(string $p): string
{
    $parts = array_values(array_filter(explode('/', $p), fn($x) => $x !== ''));
    if (
        strlen($p) > 2000 ||
        !mb_check_encoding($p, 'UTF-8') ||
        preg_match('/[\x00-\x1f\\\\]/', $p) ||
        array_intersect($parts, ['.', '..'])
    ) {
        out(422, ['error' => 'That name cannot be used']);
    }
    return $parts ? '/' . implode('/', array_map('rawurlencode', $parts)) : '';
}

/** A path in your files, counted from the folder this side is limited to. */
function nc_in(array $a, string $path): string
{
    return (($a['root'] ?? '') === '' ? '' : nc_path($a['root'])) . $path;
}

function nc_dest(array $a, string $path): string
{
    return "Destination: {$a['base']}/remote.php/dav/files/" . rawurlencode($a['user']) . nc_in($a, $path);
}

/** One request to your files, signed in. $where is "files" or "uploads". */
function nc_dav(
    array $a,
    string $method,
    string $path,
    array $headers = [],
    ?string $body = null,
    string $where = 'files',
    int $timeout = 50,
): array {
    return nc_send(
        $method,
        "{$a['base']}/remote.php/dav/$where/" .
            rawurlencode($a['user']) .
            ($where === 'files' ? nc_in($a, $path) : $path),
        ['Authorization: Basic ' . base64_encode("{$a['login']}:{$a['pass']}"), ...$headers],
        $body,
        $timeout,
    );
}

function nc_need(): array
{
    $a = nc_account() ?? out(409, ['error' => 'Connect Nextcloud first']);
    return $a['pass'] !== ''
        ? $a
        : out(409, ['error' => 'The saved Nextcloud login can no longer be read. Connect it again']);
}

/** Turns a status into words, or lets a good one through. */
function nc_ok(int $status, string $what): void
{
    if ($status >= 200 && $status < 300) {
        return;
    }
    out($status === 401 ? 409 : 502, [
        'error' => match ($status) {
            401 => 'Nextcloud no longer accepts this login. Connect it again',
            403 => "Nextcloud does not allow that: $what",
            404 => 'That is no longer there',
            405, 412 => 'Something with that name is already there',
            409 => 'The folder for it does not exist',
            413 => 'Nextcloud says it is too large',
            423 => 'Nextcloud is still busy with that file. Try again in a moment',
            507 => 'Nextcloud is full',
            default => "Nextcloud answered $status",
        },
    ]);
}

/** What is in a folder. The folder itself comes first in Nextcloud's answer, and is left out. */
function nc_list(array $a, string $path): array
{
    $ask =
        '<?xml version="1.0"?><d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns"><d:prop><d:resourcetype/><d:getlastmodified/><oc:size/><nc:has-preview/></d:prop></d:propfind>';
    [$status, , $h] = nc_dav($a, 'PROPFIND', $path, ['Depth: 1', 'Content-Type: application/xml'], $ask);
    $xml = nc_text($h);
    nc_ok($status, 'open that folder');
    $list = [];
    foreach (array_slice(explode('<d:response>', $xml), 2) as $r) {
        $get = fn(string $tag) => preg_match("~<$tag>([^<]*)</$tag>~", $r, $m)
            ? html_entity_decode($m[1], ENT_QUOTES | ENT_XML1, 'UTF-8')
            : '';
        $list[] = [
            'name' => rawurldecode(basename(rtrim($get('d:href'), '/'))),
            'folder' => str_contains($r, '<d:collection/>'),
            'size' => (int) $get('oc:size'),
            'at' => (int) strtotime($get('d:getlastmodified')),
            'thumb' => $get('nc:has-preview') === 'true',
        ];
    }
    return $list;
}

function nc_base(string $url): string
{
    $url = trim($url);
    $url = preg_match('~\Ahttps?://~i', $url) ? $url : "https://$url";
    $u = parse_url($url);
    $host = strtolower((string) ($u['host'] ?? ''));
    $near =
        in_array($host, ['localhost', '127.0.0.1'], true) ||
        (filter_var($host, FILTER_VALIDATE_IP) && !filter_var($host, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE));
    if (
        $host === '' ||
        isset($u['user']) ||
        !preg_match('~\A[a-z0-9.-]+\z~', $host) ||
        (strtolower($u['scheme']) !== 'https' && !$near)
    ) {
        out(422, ['error' => 'Write the address as https://cloud.example.com']);
    }
    $path = preg_replace('~/(index\.php|login|apps|remote\.php).*\z~', '', rtrim((string) ($u['path'] ?? ''), '/'));
    return strtolower($u['scheme']) . "://$host" . (isset($u['port']) ? ":{$u['port']}" : '') . $path;
}

function nc_state(): array
{
    $a = nc_account();
    $b = json_decode((string) setting('nextcloud_backup'), true) ?: [];
    return [
        'base' => $a['base'] ?? '',
        'user' => $a['user'] ?? '',
        'backup' => ($b['on'] ?? true) === true,
        'backed' => (int) ($b['at'] ?? 0),
        'trouble' => (string) ($b['error'] ?? ''),
        // The daily copy holds both sides, so it only goes to the personal one.
        'can_backup' => nc_side() === 'personal',
        'root' => $a['root'] ?? '',
        'other' => nc_side() === 'work' && setting('nextcloud') !== null,
    ];
}

/** Sends the database to Nextcloud. Sign-ins and this login are taken out of the copy first, and so are
 *  the lists of files on your drives: they are large, and the drives still have them. */
function nc_backup(array $a): void
{
    $file = dirname((string) (getenv('QUEST_DB') ?: '/data/quest.sqlite')) . '/to-nextcloud.sqlite';
    @unlink($file);
    try {
        db()->exec('VACUUM INTO ' . db()->quote($file));
        $copy = new PDO('sqlite:' . $file);
        $copy->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
        $copy->exec(
            "DELETE FROM sessions; DELETE FROM pair_codes; DELETE FROM settings WHERE name LIKE 'nextcloud%'; DELETE FROM drive_files; DELETE FROM drive_dirs; DELETE FROM listings; UPDATE clouds SET pass = ''; UPDATE drives SET listing = 0, listed_at = 0; VACUUM",
        );
        $copy = null;
        fclose(nc_dav($a, 'MKCOL', nc_path(NC_BACKUPS))[2]);
        $to = nc_path(NC_BACKUPS . '/quest-' . gmdate('Y-m-d') . '.sqlite');
        $size = (int) filesize($file);
        $in = fopen($file, 'rb');
        if ($size <= NC_CHUNK) {
            [$status, , $h] = nc_dav($a, 'PUT', $to, [], (string) stream_get_contents($in));
            fclose($h);
        } else {
            $dir = '/quest-' . bin2hex(random_bytes(8));
            $dest = nc_dest($a, $to);
            fclose(nc_dav($a, 'MKCOL', $dir, [$dest], null, 'uploads')[2]);
            for ($n = 1; !feof($in) && ($part = stream_get_contents($in, NC_CHUNK)) !== '' && $part !== false; $n++) {
                [$status, , $h] = nc_dav(
                    $a,
                    'PUT',
                    sprintf('%s/%05d', $dir, $n),
                    [$dest, "OC-Total-Length: $size"],
                    $part,
                    'uploads',
                );
                fclose($h);
                if ($status >= 300) {
                    throw new RuntimeException("Nextcloud answered $status");
                }
            }
            [$status, , $h] = nc_dav(
                $a,
                'MOVE',
                "$dir/.file",
                [$dest, 'Overwrite: T', "OC-Total-Length: $size"],
                null,
                'uploads',
                250,
            );
            fclose($h);
        }
        fclose($in);
        if ($status < 200 || $status >= 300) {
            throw new RuntimeException(
                $status === 507
                    ? 'Nextcloud is full'
                    : ($status === 401
                        ? 'Nextcloud no longer accepts this login'
                        : "Nextcloud answered $status"),
            );
        }
        // Keep the last 14 days, and the first copy of each month.
        [$status, , $h] = nc_dav($a, 'PROPFIND', nc_path(NC_BACKUPS), ['Depth: 1']);
        preg_match_all('~quest-(\d{4}-\d\d)-(\d\d)\.sqlite</d:href>~', nc_text($h), $m, PREG_SET_ORDER);
        sort($m);
        $month = [];
        foreach ($m as [, $ym, $d]) {
            if (isset($month[$ym]) && "$ym-$d" < gmdate('Y-m-d', time() - 14 * 86400)) {
                fclose(nc_dav($a, 'DELETE', nc_path(NC_BACKUPS . "/quest-$ym-$d.sqlite"))[2]);
            }
            $month[$ym] ??= $d;
        }
    } finally {
        @unlink($file);
    }
}

/** Once a day, after an answer was sent, so nobody waits for it. A failed one is tried again after an hour. */
function nc_backup_when_due(): void
{
    $b = json_decode((string) setting('nextcloud_backup'), true) ?: [];
    if (
        ($b['on'] ?? true) !== true ||
        ($b['try'] ?? 0) > time() - 3600 ||
        ($b['at'] ?? 0) > time() - 86400 ||
        !setting('nextcloud')
    ) {
        return;
    }
    register_shutdown_function(function () use ($b) {
        function_exists('fastcgi_finish_request') && fastcgi_finish_request();
        nc_backup_now($b);
    });
}

function nc_backup_now(array $b): void
{
    $was = setting('nextcloud_backup');
    $b['try'] = time();
    // Only one request may start it.
    if (
        !q(
            'INSERT INTO settings VALUES (\'nextcloud_backup\', ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value WHERE value IS ? RETURNING 1',
            [json_encode($b), $was],
        )
    ) {
        return;
    }
    set_time_limit(600);
    try {
        nc_backup(nc_account('personal') ?? throw new RuntimeException('Nextcloud is not connected'));
        $b['at'] = time();
        $b['error'] = '';
    } catch (Throwable $x) {
        $b['error'] = mb_substr($x->getMessage(), 0, 200);
    }
    setting('nextcloud_backup', json_encode($b));
}

/** Everything the Files page asks. Returns only when the question was not for here. */
function nc_op(array $in): void
{
    $str = fn(string $k) => is_string($in[$k] ?? null) ? $in[$k] : '';
    try {
        switch ($in['op'] ?? '') {
            case 'nc':
                out(200, nc_state());

            case 'nc_start': // Nextcloud makes a page where you press "Grant access"
                $base = nc_base($str('url'));
                [$status, , $h] = nc_send(
                    'POST',
                    "$base/index.php/login/v2",
                    ['Content-Type: application/x-www-form-urlencoded'],
                    '',
                    20,
                );
                $j = json_decode(nc_text($h, 65536), true);
                $token = $j['poll']['token'] ?? null;
                $path = is_string($j['login'] ?? null) ? parse_url($j['login'], PHP_URL_PATH) : null;
                ($status === 200 &&
                    is_string($token) &&
                    is_string($path) &&
                    preg_match('~/login/v2/flow/[\w]+\z~', $path, $m)) ||
                    out(502, [
                        'error' =>
                            $status >= 300 && $status < 400
                                ? 'That address sends you somewhere else. Use the one you end up on'
                                : 'There is no Nextcloud at that address',
                    ]);
                setting(
                    nc_name('nextcloud_pending'),
                    json_encode(['base' => $base, 'token' => nc_seal($token), 'until' => time() + 1200]),
                );
                out(200, ['login' => "$base/index.php{$m[0]}"]);

            case 'nc_poll':
                $p = json_decode((string) setting(nc_name('nextcloud_pending')), true);
                (is_array($p) && $p['until'] > time()) || out(410, ['error' => 'That took too long. Start again']);
                [$status, , $h] = nc_send(
                    'POST',
                    "{$p['base']}/index.php/login/v2/poll",
                    ['Content-Type: application/x-www-form-urlencoded'],
                    'token=' . rawurlencode(nc_open($p['token'])),
                    20,
                );
                $j = json_decode(nc_text($h, 65536), true);
                ($status === 200 && is_string($j['loginName'] ?? null) && is_string($j['appPassword'] ?? null)) ||
                    out(200, ['waiting' => true]);
                // The name you sign in with can be a mail address. Files are kept under the real one.
                [$status, , $h] = nc_send(
                    'GET',
                    "{$p['base']}/ocs/v2.php/cloud/user?format=json",
                    [
                        'OCS-APIRequest: true',
                        'Authorization: Basic ' . base64_encode("{$j['loginName']}:{$j['appPassword']}"),
                    ],
                    null,
                    20,
                );
                $user = json_decode(nc_text($h, 65536), true)['ocs']['data']['id'] ?? $j['loginName'];
                setting(
                    nc_name('nextcloud'),
                    json_encode([
                        'base' => $p['base'],
                        'login' => $j['loginName'],
                        'user' => $user,
                        'pass' => nc_seal($j['appPassword']),
                    ]),
                );
                q('DELETE FROM settings WHERE name IN (?, ?)', [
                    nc_name('nextcloud_pending'),
                    nc_name('nextcloud_backup'),
                ]);
                out(200, nc_state());

            case 'nc_off': // also tells Nextcloud to forget the app password
                $a = nc_account();
                if ($a && !($a['shared'] ?? false)) {
                    try {
                        fclose(
                            nc_send(
                                'DELETE',
                                "{$a['base']}/ocs/v2.php/core/apppassword",
                                [
                                    'OCS-APIRequest: true',
                                    'Authorization: Basic ' . base64_encode("{$a['login']}:{$a['pass']}"),
                                ],
                                null,
                                15,
                            )[2],
                        );
                    } catch (RuntimeException) {
                    }
                }
                q('DELETE FROM settings WHERE name IN (?, ?, ?)', [
                    nc_name('nextcloud'),
                    nc_name('nextcloud_pending'),
                    nc_name('nextcloud_backup'),
                ]);
                if (nc_side() === 'personal' && (nc_account('work')['shared'] ?? false)) {
                    q("DELETE FROM settings WHERE name = 'nextcloud-work'"); // it used the login that was just taken back
                }
                out(200, nc_state());

            case 'nc_same': // the work side in a folder of the personal Nextcloud
                $a = nc_account('personal') ?? out(409, ['error' => 'Connect Nextcloud on the personal side first']);
                nc_side() === 'work' || out(422, ['error' => 'This is for the work side']);
                $folder = nc_path($str('path')) ?: out(422, ['error' => 'Give the folder a name']);
                [$status, , $h] = nc_dav($a, 'PROPFIND', $folder, ['Depth: 0']);
                fclose($h);
                if ($status === 404) {
                    [$status, , $h] = nc_dav($a, 'MKCOL', $folder);
                    fclose($h);
                }
                nc_ok($status, 'make that folder');
                $a['root'] = trim(($a['root'] ?? '') . '/' . trim($str('path'), '/'), '/');
                $a['pass'] = nc_seal($a['pass']);
                setting('nextcloud-work', json_encode(['shared' => true] + $a));
                out(200, nc_state());

            case 'nc_backup':
                nc_side() === 'personal' || out(409, ['error' => 'The daily copy goes to the personal Nextcloud']);
                $b = json_decode((string) setting('nextcloud_backup'), true) ?: [];
                if (is_bool($in['on'] ?? null)) {
                    setting('nextcloud_backup', json_encode(['on' => $in['on'], 'try' => 0] + $b));
                } else {
                    nc_need();
                    nc_backup_now($b);
                }
                out(200, nc_state());

            case 'nc_list':
                out(200, nc_list(nc_need(), nc_path($str('path'))));

            case 'nc_mkdir':
                [$status, , $h] = nc_dav(
                    nc_need(),
                    'MKCOL',
                    nc_path($str('path')) ?: out(422, ['error' => 'Give it a name']),
                );
                fclose($h);
                nc_ok($status, 'make a folder here');
                out(200, ['ok' => true]);

            case 'nc_move': // also renames
                $a = nc_need();
                [$from, $to] = [nc_path($str('path')), nc_path($str('to'))];
                ($from !== '' && $to !== '') || out(422, ['error' => 'Give it a name']);
                [$status, , $h] = nc_dav($a, 'MOVE', $from, [nc_dest($a, $to), 'Overwrite: F']);
                fclose($h);
                nc_ok($status, 'move that');
                out(200, ['ok' => true]);

            case 'nc_delete': // goes to the bin in Nextcloud
                [$status, , $h] = nc_dav(
                    nc_need(),
                    'DELETE',
                    nc_path($str('path')) ?: out(422, ['error' => 'Choose something to delete']),
                );
                fclose($h);
                nc_ok($status, 'delete that');
                out(200, ['ok' => true]);
        }
    } catch (RuntimeException $x) {
        out(502, ['error' => $x->getMessage()]);
    }
}
