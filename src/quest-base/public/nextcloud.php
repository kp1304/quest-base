<?php
// Your own Nextcloud, seen through this website. It signs in with an app password that Nextcloud
// makes after you press "Grant access" there. This site never sees your Nextcloud password.
// Uses PHP's own web client and no XML extension, so the server needs no extra packages.
declare(strict_types=1);

const NC_CHUNK = 8388608; // the page sends large files in pieces of this size

/** The name of a setting for a side. The personal one keeps the name it had before there were two. */
function nc_name(string $name, ?string $side = null): string
{
    return $name . (($side ?? side()) === 'work' ? '-work' : '');
}

function nc_account(?string $side = null): ?array
{
    $a = json_decode((string) setting(nc_name('nextcloud', $side)), true);
    if (!is_array($a) || !isset($a['pass'])) {
        return null;
    }
    $a['pass'] = unseal($a['pass']);
    return $a;
}

function nc_need(): array
{
    $a = nc_account() ?? abort(409, 'Connect Nextcloud first');
    return $a['pass'] !== '' ? $a : abort(409, 'The saved Nextcloud login can no longer be read. Connect it again');
}

/** One request to a Nextcloud. Returns the status, the headers in small letters, and the open answer. */
function nc_send(string $method, string $url, array $headers = [], ?string $body = null, int $timeout = 50): array
{
    return web_request($method, $url, $headers, $body ?? '', $timeout) ??
        throw new RuntimeException('Nextcloud did not answer');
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
        [basic_auth($a['login'], $a['pass']), ...$headers],
        $body,
        $timeout,
    );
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
        abort(422, 'That name cannot be used');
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

/** Turns a status into words, or lets a good one through. */
function nc_ok(int $status, string $what): void
{
    if ($status >= 200 && $status < 300) {
        return;
    }
    abort(
        $status === 401 ? 409 : 502,
        match ($status) {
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
    );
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
        abort(422, 'Write the address as https://cloud.example.com');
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
        'can_backup' => side() === 'personal',
        'root' => $a['root'] ?? '',
        'other' => side() === 'work' && setting('nextcloud') !== null,
    ];
}

/** Nextcloud makes a page where you press "Grant access". */
function nc_start(array $in): array
{
    $base = nc_base(text_in($in, 'url'));
    [$status, , $h] = nc_send(
        'POST',
        "$base/index.php/login/v2",
        ['Content-Type: application/x-www-form-urlencoded'],
        '',
        20,
    );
    $j = json_decode(web_text($h, 65536), true);
    $token = $j['poll']['token'] ?? null;
    $path = is_string($j['login'] ?? null) ? parse_url($j['login'], PHP_URL_PATH) : null;
    if (
        !($status === 200 && is_string($token) && is_string($path) && preg_match('~/login/v2/flow/[\w]+\z~', $path, $m))
    ) {
        abort(
            502,
            $status >= 300 && $status < 400
                ? 'That address sends you somewhere else. Use the one you end up on'
                : 'There is no Nextcloud at that address',
        );
    }
    setting(
        nc_name('nextcloud_pending'),
        json_encode(['base' => $base, 'token' => seal($token), 'until' => time() + 1200]),
    );
    return ['login' => "$base/index.php{$m[0]}"];
}

/** Did you press it? The page asks this every few seconds. */
function nc_poll(array $in): array
{
    $p = json_decode((string) setting(nc_name('nextcloud_pending')), true);
    abort_unless(is_array($p) && $p['until'] > time(), 410, 'That took too long. Start again');
    [$status, , $h] = nc_send(
        'POST',
        "{$p['base']}/index.php/login/v2/poll",
        ['Content-Type: application/x-www-form-urlencoded'],
        'token=' . rawurlencode(unseal($p['token'])),
        20,
    );
    $j = json_decode(web_text($h, 65536), true);
    if (!($status === 200 && is_string($j['loginName'] ?? null) && is_string($j['appPassword'] ?? null))) {
        return ['waiting' => true];
    }
    // The name you sign in with can be a mail address. Files are kept under the real one.
    [$status, , $h] = nc_send(
        'GET',
        "{$p['base']}/ocs/v2.php/cloud/user?format=json",
        ['OCS-APIRequest: true', basic_auth($j['loginName'], $j['appPassword'])],
        null,
        20,
    );
    $user = json_decode(web_text($h, 65536), true)['ocs']['data']['id'] ?? $j['loginName'];
    setting(
        nc_name('nextcloud'),
        json_encode([
            'base' => $p['base'],
            'login' => $j['loginName'],
            'user' => $user,
            'pass' => seal($j['appPassword']),
        ]),
    );
    q('DELETE FROM settings WHERE name IN (?, ?)', [nc_name('nextcloud_pending'), nc_name('nextcloud_backup')]);
    return nc_state();
}

/** Also tells Nextcloud to forget the app password. */
function nc_off(array $in): array
{
    $a = nc_account();
    if ($a && !($a['shared'] ?? false)) {
        try {
            fclose(
                nc_send(
                    'DELETE',
                    "{$a['base']}/ocs/v2.php/core/apppassword",
                    ['OCS-APIRequest: true', basic_auth($a['login'], $a['pass'])],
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
    if (side() === 'personal' && (nc_account('work')['shared'] ?? false)) {
        q("DELETE FROM settings WHERE name = 'nextcloud-work'"); // it used the login that was just taken back
    }
    return nc_state();
}

/** The work side in a folder of the personal Nextcloud. */
function nc_same(array $in): array
{
    $a = nc_account('personal') ?? abort(409, 'Connect Nextcloud on the personal side first');
    abort_unless(side() === 'work', 422, 'This is for the work side');
    $folder = nc_path(text_in($in, 'path')) ?: abort(422, 'Give the folder a name');
    [$status, , $h] = nc_dav($a, 'PROPFIND', $folder, ['Depth: 0']);
    fclose($h);
    if ($status === 404) {
        [$status, , $h] = nc_dav($a, 'MKCOL', $folder);
        fclose($h);
    }
    nc_ok($status, 'make that folder');
    $a['root'] = trim(($a['root'] ?? '') . '/' . trim(text_in($in, 'path'), '/'), '/');
    $a['pass'] = seal($a['pass']);
    setting('nextcloud-work', json_encode(['shared' => true] + $a));
    return nc_state();
}
