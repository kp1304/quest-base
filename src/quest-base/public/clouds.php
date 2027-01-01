<?php
// Other places with files: a Synology over WebDAV, and Google Drive and Dropbox (oauth.php). It can only list and download:
// there is no code here that writes, moves or deletes anything.
declare(strict_types=1);

const CLOUD_ASK = '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getlastmodified/><d:getcontentlength/></d:prop></d:propfind>';

function cloud_tables(PDO $pdo): void
{
    $pdo->exec(
        "CREATE TABLE IF NOT EXISTS clouds (id INTEGER PRIMARY KEY, side TEXT NOT NULL, name TEXT NOT NULL, url TEXT NOT NULL, login TEXT NOT NULL, pass TEXT NOT NULL, pin TEXT NOT NULL DEFAULT '')",
    );
    in_array('kind', array_column($pdo->query('PRAGMA table_info(clouds)')->fetchAll(), 'name'), true) ||
        $pdo->exec("ALTER TABLE clouds ADD COLUMN kind TEXT NOT NULL DEFAULT 'dav'");
}

/** Is this address inside your own network? Only there may a login go without a public certificate. */
function cloud_near(string $host): bool
{
    $ip = filter_var($host, FILTER_VALIDATE_IP) ? $host : gethostbynamel($host)[0] ?? '';
    $n = ip2long($ip);
    return $n !== false &&
        (!filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE) ||
            ($n & 0xffc00000) === ip2long('100.64.0.0'));
}

/** The addresses worth trying for what somebody typed: Synology listens on 5006, and on 5005 without encryption. */
function cloud_guesses(string $url): array
{
    $url = trim($url);
    $full = (bool) preg_match('~\Ahttps?://~i', $url);
    $u = parse_url($full ? $url : "https://$url") ?: [];
    $host = strtolower((string) ($u['host'] ?? ''));
    if (!preg_match('~\A[a-z0-9][a-z0-9.-]*\z~', $host) || isset($u['user']) || isset($u['query'])) {
        out(422, ['error' => 'Write the address of your NAS, such as 192.168.1.5']);
    }
    $path = rtrim((string) ($u['path'] ?? ''), '/');
    $port = $u['port'] ?? 0;
    $list = match (true) {
        $full => [strtolower($u['scheme']) . "://$host" . ($port ? ":$port" : '')],
        $port > 0 => ["https://$host:$port", "http://$host:$port"],
        default => ["https://$host:5006", "http://$host:5005", "https://$host"],
    };
    $near = cloud_near($host);
    $list = array_values(array_filter($list, fn($x) => $near || str_starts_with($x, 'https:')));
    $list || out(422, ['error' => 'Outside your own network the address has to start with https']);
    return array_map(fn($x) => $x . $path, $list);
}

/** One reading request. A NAS makes its own certificate; the one seen when you connected is the only one accepted later. */
function cloud_send(
    array $c,
    string $method,
    string $path,
    array $headers = [],
    string $body = '',
    int $timeout = 30,
): array {
    in_array($method, ['GET', 'PROPFIND'], true) || throw new LogicException('Only reading is possible here');
    $host = (string) parse_url($c['url'], PHP_URL_HOST);
    $ssl =
        $c['pin'] === ''
            ? []
            : [
                'verify_peer' => false,
                'verify_peer_name' => false,
                'allow_self_signed' => true,
                'peer_fingerprint' => ['sha256' => $c['pin']],
            ];
    $http_response_header = [];
    $h = @fopen(
        $c['url'] . $path,
        'rb',
        false,
        stream_context_create([
            'http' => [
                'method' => $method,
                'header' => [
                    'User-Agent: Quest base',
                    'Connection: close',
                    ...$c['login'] === ''
                        ? []
                        : ['Authorization: Basic ' . base64_encode("{$c['login']}:{$c['pass']}")],
                    ...$headers,
                ],
                'content' => $body,
                'ignore_errors' => true,
                'follow_location' => 0,
                'timeout' => $timeout,
                'protocol_version' => 1.1,
            ],
            'ssl' => $ssl,
        ]),
    );
    $h || throw new RuntimeException("$host does not answer");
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

/** The fingerprint of the certificate a computer in your own network shows, or '' when it is a normal one or there is none. */
function cloud_pin(string $url): string
{
    $u = parse_url($url);
    if ($u['scheme'] !== 'https') {
        return '';
    }
    $to = "ssl://{$u['host']}:" . ($u['port'] ?? 443);
    $s = @stream_socket_client($to, $no, $why, 6);
    if ($s) {
        fclose($s);
        return '';
    }
    if (!cloud_near($u['host'])) {
        return '';
    }
    $s = @stream_socket_client(
        $to,
        $no,
        $why,
        6,
        STREAM_CLIENT_CONNECT,
        stream_context_create([
            'ssl' => [
                'verify_peer' => false,
                'verify_peer_name' => false,
                'allow_self_signed' => true,
                'capture_peer_cert' => true,
            ],
        ]),
    );
    $cert = $s ? stream_context_get_params($s)['options']['ssl']['peer_certificate'] ?? null : null;
    return $cert ? (string) openssl_x509_fingerprint($cert, 'sha256') : '';
}

function cloud_ok(array $c, int $status): void
{
    if ($status >= 200 && $status < 300) {
        return;
    }
    out($status === 401 ? 409 : 502, [
        'error' => match (true) {
            $status === 401 => "{$c['name']} does not accept that name and password",
            $status === 403 => "{$c['name']} does not let this user in here",
            $status === 404 => 'That is no longer there',
            in_array($status, [301, 302, 307, 308, 405, 501], true)
                => 'There is no WebDAV at that address. Turn on WebDAV Server on it first',
            default => "{$c['name']} answered $status",
        },
    ]);
}

/** What is in a folder. Every program writes this answer a little differently, so only the names of the fields count. */
function cloud_list(array $c, string $path): array
{
    [$status, , $h] = cloud_send($c, 'PROPFIND', $path . '/', ['Depth: 1', 'Content-Type: application/xml'], CLOUD_ASK);
    $xml = (string) stream_get_contents($h, 33554432);
    fclose($h);
    $status === 200 && ($status = 405); // an ordinary web page, not a list of files
    cloud_ok($c, $status);
    $here = trim(rawurldecode((string) parse_url($c['url'], PHP_URL_PATH) . $path), '/');
    $list = [];
    foreach (array_slice(preg_split('~<(?:[\w-]+:)?response[\s>]~i', $xml) ?: [], 1) as $r) {
        $get = fn(string $tag) => preg_match("~<(?:[\w-]+:)?$tag(?:\s[^>]*)?>\s*([^<]*)</~i", $r, $m)
            ? html_entity_decode(trim($m[1]), ENT_QUOTES | ENT_XML1, 'UTF-8')
            : '';
        $at = trim(rawurldecode((string) preg_replace('~\Ahttps?://[^/]+~i', '', $get('href'))), '/');
        $name = basename('/' . $at);
        if ($at === $here || $name === '' || in_array($name, ['#recycle', '@eaDir'], true)) {
            continue;
        }
        $list[] = [
            'name' => mb_scrub($name, 'UTF-8'),
            'folder' => (bool) preg_match('~<(?:[\w-]+:)?collection\b~i', $r),
            'size' => (int) $get('getcontentlength'),
            'at' => (int) strtotime($get('getlastmodified')),
            'thumb' => false,
        ];
    }
    return $list;
}

/** A path as it is, without the tricks that lead somewhere else. */
function cloud_raw(string $path): string
{
    return rawurldecode(nc_path($path));
}

function cloud_need(int $id): array
{
    $c =
        q('SELECT * FROM clouds WHERE id = ? AND side = ?', [$id, nc_side()])[0] ??
        out(404, ['error' => 'That place is no longer connected']);
    if ($c['pass'] !== '') {
        $c['pass'] = nc_open($c['pass']);
        $c['pass'] !== '' ||
            out(409, ['error' => 'The saved login can no longer be read. Remove this place and add it again']);
    }
    return $c;
}

function clouds_state(): array
{
    return q(
        "SELECT id, name, url, login, kind, pin <> '' AS own FROM clouds WHERE side = ? ORDER BY name COLLATE NOCASE",
        [nc_side()],
    );
}

function clouds_op(array $in): void
{
    $str = fn(string $k, int $max = 300) => is_string($in[$k] ?? null) ? mb_substr($in[$k], 0, $max) : '';
    $id = is_int($in['id'] ?? null) ? $in['id'] : 0;
    try {
        switch ($in['op'] ?? '') {
            case 'clouds':
                out(200, clouds_state());

            case 'cloud_add':
                q('SELECT COUNT(*) AS n FROM clouds')[0]['n'] < 20 ||
                    out(422, ['error' => 'That is a lot of places. Remove one first']);
                $c = [
                    'name' => trim($str('name', 40)) ?: 'Synology',
                    'login' => trim($str('login', 100)),
                    'pass' => $str('pass'),
                ];
                $why = null;
                foreach (cloud_guesses($str('url')) as $url) {
                    $try = $c + ['url' => $url, 'pin' => cloud_pin($url)];
                    try {
                        [$status, , $h] = cloud_send(
                            $try,
                            'PROPFIND',
                            '/',
                            ['Depth: 0', 'Content-Type: application/xml'],
                            CLOUD_ASK,
                            8,
                        );
                        fclose($h);
                    } catch (RuntimeException $x) {
                        $why ??= $x;
                        continue;
                    }
                    $status === 200 && ($status = 405);
                    cloud_ok($try, $status);
                    $new = q(
                        'INSERT INTO clouds (side, name, url, login, pass, pin) VALUES (?, ?, ?, ?, ?, ?) RETURNING id',
                        [
                            nc_side(),
                            $c['name'],
                            $url,
                            $c['login'],
                            $c['pass'] === '' ? '' : nc_seal($c['pass']),
                            $try['pin'],
                        ],
                    )[0]['id'];
                    out(200, ['id' => $new, 'clouds' => clouds_state()]);
                }
                throw new RuntimeException(
                    $why->getMessage() . '. Is WebDAV Server on, and can your server reach that address?',
                );

            case 'cloud_sign': // Google Drive or Dropbox: gives the address where you sign in
                oauth_start($in);

            case 'cloud_why': // what went wrong there, said once
                $why = (string) setting('oauth_error');
                q("DELETE FROM settings WHERE name = 'oauth_error'");
                $had = array_column(q("SELECT DISTINCT kind FROM clouds WHERE kind <> 'dav' AND pass <> ''"), 'kind');
                out(200, ['error' => $why, 'apps' => $had, 'back' => oauth_back()]);

            case 'cloud_off':
                $c = q('SELECT * FROM clouds WHERE id = ? AND side = ?', [$id, nc_side()])[0] ?? null;
                $c && $c['kind'] !== 'dav' && $c['pass'] !== '' && oauth_forget(['pass' => nc_open($c['pass'])] + $c);
                q('DELETE FROM clouds WHERE id = ? AND side = ?', [$id, nc_side()]);
                out(200, clouds_state());

            case 'cloud_list':
                $c = cloud_need($id);
                $path = $str('path', 4000);
                out(
                    200,
                    match ($c['kind']) {
                        'google' => google_list($c, $path),
                        'dropbox' => dropbox_list($c, cloud_raw($path)),
                        default => cloud_list($c, nc_path($path)),
                    },
                );
        }
    } catch (RuntimeException $x) {
        out(502, ['error' => $x->getMessage()]);
    }
}
