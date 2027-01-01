<?php
// Google Drive and Dropbox, read only. You sign in at Google or Dropbox itself, with a free "app" that you
// make there once. Quest base gets a key that can look and download, and nothing else.
declare(strict_types=1);
require_once __DIR__ . '/lib.php';

const OAUTH = [
    'google' => [
        'name' => 'Google Drive',
        'sign' => 'https://accounts.google.com/o/oauth2/v2/auth',
        'token' => 'https://oauth2.googleapis.com/token',
        'ask' => [
            'scope' => 'https://www.googleapis.com/auth/drive.readonly',
            'access_type' => 'offline',
            'prompt' => 'consent select_account',
        ],
    ],
    'dropbox' => [
        'name' => 'Dropbox',
        'sign' => 'https://www.dropbox.com/oauth2/authorize',
        'token' => 'https://api.dropboxapi.com/oauth2/token',
        'ask' => [
            'scope' => 'account_info.read files.metadata.read files.content.read',
            'token_access_type' => 'offline',
            'force_reapprove' => 'true',
        ],
    ],
];
// Google's own documents have no file of their own. They are downloaded as these.
const GOOGLE_AS = [
    'application/vnd.google-apps.document' => [
        'docx',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    ],
    'application/vnd.google-apps.spreadsheet' => [
        'xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    ],
    'application/vnd.google-apps.presentation' => [
        'pptx',
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    ],
    'application/vnd.google-apps.drawing' => ['pdf', 'application/pdf'],
];
const GOOGLE_FOLDER = 'application/vnd.google-apps.folder';

/** The address Google and Dropbox send you back to. It has to be the same there and here. */
function oauth_back(): string
{
    return 'https://' . preg_replace('/[^a-zA-Z0-9.:-]/', '', (string) ($_SERVER['HTTP_HOST'] ?? '')) . '/oauth.php';
}

function web_send(string $method, string $url, array $headers = [], string $body = '', int $timeout = 30): array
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
                'content' => $body,
                'ignore_errors' => true,
                'follow_location' => 0,
                'timeout' => $timeout,
                'protocol_version' => 1.1,
            ],
        ]),
    );
    $h || throw new RuntimeException(parse_url($url, PHP_URL_HOST) . ' does not answer');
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

function web_json(array $r, int $max = 16777216): array
{
    $j = json_decode((string) stream_get_contents($r[2], $max), true);
    fclose($r[2]);
    return is_array($j) ? $j : [];
}

/** Trades a code or an older key for a key that works for an hour or so. */
function oauth_token(string $kind, array $app, array $with): array
{
    $r = web_send(
        'POST',
        OAUTH[$kind]['token'],
        ['Content-Type: application/x-www-form-urlencoded'],
        http_build_query(['client_id' => $app['client'], 'client_secret' => $app['secret'], ...$with]),
    );
    $j = web_json($r, 262144);
    if ($r[0] !== 200 || !is_string($j['access_token'] ?? null)) {
        $why = (string) ($j['error'] ?? '');
        throw new RuntimeException(
            match ($why) {
                'invalid_grant' => OAUTH[$kind]['name'] .
                    ' no longer accepts this sign-in. Disconnect it here and connect it again',
                'invalid_client', 'unauthorized_client', 'invalid_client_id' => 'That app key or secret is not right',
                'redirect_uri_mismatch' => 'The return address there is not the same as the one shown here',
                default => OAUTH[$kind]['name'] . ' refused: ' . mb_substr($why ?: (string) $r[0], 0, 80),
            },
        );
    }
    return ['access' => $j['access_token'], 'until' => time() + max(60, (int) ($j['expires_in'] ?? 3600)) - 120] +
        (is_string($j['refresh_token'] ?? null) ? ['refresh' => $j['refresh_token']] : []);
}

/** A key that works now. $c comes from cloud_need: its pass holds the app and the keys. */
function oauth_key(array $c, bool $fresh = false): string
{
    $k = json_decode($c['pass'], true);
    if ($fresh || ($k['until'] ?? 0) < time()) {
        $k =
            oauth_token($c['kind'], $k, ['grant_type' => 'refresh_token', 'refresh_token' => (string) $k['refresh']]) +
            $k;
        q('UPDATE clouds SET pass = ? WHERE id = ?', [nc_seal(json_encode($k)), $c['id']]);
    }
    return $k['access'];
}

/** One reading request to Google or Dropbox. A key that ran out early is renewed once. */
function oauth_send(array $c, string $method, string $url, array $headers = [], string $body = ''): array
{
    foreach ([false, true] as $fresh) {
        $r = web_send($method, $url, ['Authorization: Bearer ' . oauth_key($c, $fresh), ...$headers], $body);
        if ($r[0] !== 401 || $fresh) {
            break;
        }
        fclose($r[2]);
    }
    if ($r[0] >= 400) {
        $j = web_json($r, 65536);
        $why = is_array($j['error'] ?? null)
            ? (string) ($j['error']['message'] ?? '')
            : (string) ($j['error_summary'] ?? '');
        throw new RuntimeException(
            match (true) {
                $r[0] === 401 => "{$c['name']} no longer accepts this sign-in. Disconnect it and connect it again",
                str_contains($why, 'has not been used in project') || str_contains($why, 'disabled')
                    => 'The Google Drive API is not switched on yet for your Google app. Do step 2 again, and wait a few minutes',
                str_contains($why, 'too large to be exported')
                    => 'Google does not hand out a document this large. Open it in Google Drive',
                $r[0] === 404 || str_contains($why, 'not_found') => 'That is no longer there',
                $r[0] === 429 || str_contains(strtolower($why), 'rate')
                    => "{$c['name']} asks for a short break. Try again in a minute",
                default => "{$c['name']} answered {$r[0]}" . ($why === '' ? '' : ': ' . mb_substr($why, 0, 120)),
            },
        );
    }
    return $r;
}

function google_id(string $path): string
{
    $id = basename($path);
    preg_match('/\A[\w-]{5,200}\z/', $id) || throw new RuntimeException('That is no longer there');
    return $id;
}

/** A folder in Google Drive. Names can be there twice, so each entry carries its own id as its place. */
function google_list(array $c, string $path): array
{
    $q = match ($path) {
        '' => "'root' in parents and trashed = false",
        '/shared' => 'sharedWithMe = true and trashed = false',
        default => "'" . google_id($path) . "' in parents and trashed = false",
    };
    $list =
        $path === ''
            ? [
                [
                    'name' => 'Shared with me',
                    'at' => 0,
                    'size' => 0,
                    'folder' => true,
                    'thumb' => false,
                    'path' => '/shared',
                ],
            ]
            : [];
    for ($page = '', $n = 0; $n < 5; $n++) {
        $j = web_json(
            oauth_send(
                $c,
                'GET',
                'https://www.googleapis.com/drive/v3/files?' .
                    http_build_query(
                        [
                            'q' => $q,
                            'pageSize' => 1000,
                            'orderBy' => 'folder,name_natural',
                            'supportsAllDrives' => 'true',
                            'includeItemsFromAllDrives' => 'true',
                            'fields' => 'nextPageToken,files(id,name,mimeType,size,modifiedTime,shortcutDetails)',
                        ] + ($page === '' ? [] : ['pageToken' => $page]),
                    ),
            ),
        );
        foreach ($j['files'] ?? [] as $f) {
            $type = $f['shortcutDetails']['targetMimeType'] ?? $f['mimeType'];
            $id = $f['shortcutDetails']['targetId'] ?? $f['id'];
            if (
                str_starts_with($type, 'application/vnd.google-apps.') &&
                $type !== GOOGLE_FOLDER &&
                !isset(GOOGLE_AS[$type])
            ) {
                continue; // a form, a map or a site: there is nothing to download
            }
            $list[] = [
                'name' => $f['name'] . (isset(GOOGLE_AS[$type]) ? '.' . GOOGLE_AS[$type][0] : ''),
                'folder' => $type === GOOGLE_FOLDER,
                'size' => (int) ($f['size'] ?? 0),
                'at' => (int) strtotime($f['modifiedTime'] ?? ''),
                'thumb' => false,
                'path' => "/$id",
            ];
        }
        if (($page = (string) ($j['nextPageToken'] ?? '')) === '') {
            break;
        }
    }
    return $list;
}

function google_file(array $c, string $path, array $headers): array
{
    $id = google_id($path);
    $f = web_json(
        oauth_send(
            $c,
            'GET',
            "https://www.googleapis.com/drive/v3/files/$id?supportsAllDrives=true&fields=name,mimeType",
        ),
    );
    $as = GOOGLE_AS[$f['mimeType'] ?? ''] ?? null;
    $r = $as
        ? oauth_send($c, 'GET', "https://www.googleapis.com/drive/v3/files/$id/export?mimeType=" . rawurlencode($as[1]))
        : oauth_send(
            $c,
            'GET',
            "https://www.googleapis.com/drive/v3/files/$id?alt=media&supportsAllDrives=true&acknowledgeAbuse=false",
            $headers,
        );
    return [...$r, ($f['name'] ?? 'file') . ($as ? ".{$as[0]}" : '')];
}

/** Dropbox wants everything outside plain letters written as \uXXXX in a header. */
function dropbox_arg(array $x): string
{
    return str_replace("\x7f", '\u007f', json_encode($x, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES));
}

function dropbox_list(array $c, string $path): array
{
    $list = [];
    $ask = ['path' => $path, 'limit' => 2000];
    for ($n = 0, $to = 'list_folder'; $n < 10; $n++) {
        $j = web_json(
            oauth_send(
                $c,
                'POST',
                "https://api.dropboxapi.com/2/files/$to",
                ['Content-Type: application/json'],
                json_encode($ask, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES),
            ),
        );
        foreach ($j['entries'] ?? [] as $f) {
            if (($f['is_downloadable'] ?? true) !== false) {
                $list[] = [
                    'name' => $f['name'],
                    'folder' => $f['.tag'] === 'folder',
                    'size' => (int) ($f['size'] ?? 0),
                    'at' => (int) strtotime($f['client_modified'] ?? ''),
                    'thumb' => false,
                ];
            }
        }
        if (($j['has_more'] ?? false) !== true) {
            break;
        }
        [$to, $ask] = ['list_folder/continue', ['cursor' => $j['cursor']]];
    }
    return $list;
}

function dropbox_file(array $c, string $path, array $headers): array
{
    return [
        ...oauth_send($c, 'POST', 'https://content.dropboxapi.com/2/files/download', [
            'Dropbox-API-Arg: ' . dropbox_arg(['path' => $path]),
            'Content-Type: application/octet-stream',
            ...$headers,
        ]),
        basename($path),
    ];
}

/** Takes the key back at Google or Dropbox, as far as they answer. */
function oauth_forget(array $c): void
{
    try {
        $k = json_decode($c['pass'], true);
        fclose(
            $c['kind'] === 'google'
                ? web_send(
                    'POST',
                    'https://oauth2.googleapis.com/revoke',
                    ['Content-Type: application/x-www-form-urlencoded'],
                    'token=' . rawurlencode((string) $k['refresh']),
                    8,
                )[2]
                : web_send(
                    'POST',
                    'https://api.dropboxapi.com/2/auth/token/revoke',
                    ['Authorization: Bearer ' . oauth_key($c)],
                    '',
                    8,
                )[2],
        );
    } catch (Throwable) {
    }
}

/** Starts signing in: remembers what was asked, and gives the address at Google or Dropbox. */
function oauth_start(array $in): never
{
    $kind = isset(OAUTH[$in['kind'] ?? '']) ? $in['kind'] : out(422, ['error' => 'Choose Google Drive or Dropbox']);
    $str = fn(string $k) => is_string($in[$k] ?? null) ? trim(mb_substr($in[$k], 0, 300)) : '';
    $app = ['client' => $str('client'), 'secret' => $str('secret')];
    if (
        $app['client'] === '' &&
        ($had =
            q('SELECT pass FROM clouds WHERE kind = ? AND pass <> \'\' ORDER BY id DESC LIMIT 1', [$kind])[0] ?? null)
    ) {
        $app =
            array_intersect_key(json_decode(nc_open($had['pass']), true) ?: [], ['client' => 1, 'secret' => 1]) + $app; // the same app, for another account
    }
    (preg_match('/\A[\w.-]{5,200}\z/', $app['client']) && preg_match('/\A[\w.-]{5,200}\z/', $app['secret'])) ||
        out(422, ['error' => 'Fill in the key and the secret of your app']);
    $state = bin2hex(random_bytes(24));
    $proof = rtrim(strtr(base64_encode(random_bytes(48)), '+/', '-_'), '=');
    setting(
        'oauth',
        json_encode([
            'state' => hash('sha256', $state),
            'until' => time() + 900,
            'kind' => $kind,
            'side' => nc_side(),
            'name' => mb_substr($str('name'), 0, 40) ?: OAUTH[$kind]['name'],
            'back' => oauth_back(),
            'app' => nc_seal(json_encode($app + ['proof' => $proof])),
        ]),
    );
    out(200, [
        'to' =>
            OAUTH[$kind]['sign'] .
            '?' .
            http_build_query([
                'client_id' => $app['client'],
                'redirect_uri' => oauth_back(),
                'response_type' => 'code',
                'state' => $state,
                'code_challenge_method' => 'S256',
                'code_challenge' => rtrim(strtr(base64_encode(hash('sha256', $proof, true)), '+/', '-_'), '='),
                ...OAUTH[$kind]['ask'],
            ]),
    ]);
}

if (realpath((string) ($_SERVER['SCRIPT_FILENAME'] ?? '')) !== __FILE__) {
    return; // only its functions were wanted
}

// Google or Dropbox sends your browser back here. Your sign-in cookie does not come along from another site,
// so the long random word that only your signed-in page got has to be right, once, within 15 minutes.
require_once __DIR__ . '/nextcloud.php';
$get = fn(string $k) => is_string($_GET[$k] ?? null) ? $_GET[$k] : '';
$p = json_decode((string) setting('oauth'), true);
$back = function (string $side, string $how) use (&$back): never {
    header("Location: /$side/files?$how", true, 303);
    exit();
};
if (!is_array($p) || $p['until'] < time() || !hash_equals($p['state'], hash('sha256', $get('state')))) {
    $back('personal', 'cloud=old');
}
q("DELETE FROM settings WHERE name = 'oauth'");
if ($get('code') === '') {
    $back($p['side'], 'cloud=no'); // you pressed Cancel there
}
try {
    $app = json_decode(nc_open($p['app']), true);
    $k = oauth_token($p['kind'], $app, [
        'grant_type' => 'authorization_code',
        'code' => $get('code'),
        'redirect_uri' => $p['back'],
        'code_verifier' => $app['proof'],
    ]);
    isset($k['refresh']) ||
        throw new RuntimeException('It gave no lasting key. Take away the access of this app there, and try again');
    unset($app['proof']);
    $id = q('INSERT INTO clouds (side, name, url, login, pass, kind) VALUES (?, ?, ?, ?, ?, ?) RETURNING id', [
        $p['side'],
        $p['name'],
        $p['kind'] === 'google' ? 'https://drive.google.com' : 'https://www.dropbox.com/home',
        '',
        nc_seal(json_encode($k + $app)),
        $p['kind'],
    ])[0]['id'];
} catch (RuntimeException $x) {
    setting('oauth_error', mb_substr($x->getMessage(), 0, 300));
    $back($p['side'], 'cloud=error');
}
$back($p['side'], "cloud=$id");
