<?php
// Moves files between your browser and your Nextcloud, in pieces, without keeping them here. Also shows the
// pictures of your contacts, and the ones with the news.
declare(strict_types=1);
require __DIR__ . '/lib.php';

/** Always a download: a page or script from your files must never run as part of this site. */
function send_file(int $status, array $got, $h, string $name): never
{
    set_time_limit(0);
    http_response_code($status);
    header('Content-Type: application/octet-stream');
    header("Content-Disposition: attachment; filename*=UTF-8''$name");
    header('Cache-Control: no-store');
    foreach (
        ['content-length' => 'Content-Length', 'content-range' => 'Content-Range', 'accept-ranges' => 'Accept-Ranges']
        as $k => $title
    ) {
        if (isset($got[$k])) {
            header("$title: {$got[$k]}");
        }
    }
    while (!feof($h) && !connection_aborted()) {
        echo fread($h, 262144);
        flush();
    }
    exit();
}

need_login();
side(text_in($_GET, 'side'));
$get = fn(string $k) => text_in($_GET, $k);
if ($_SERVER['REQUEST_METHOD'] === 'GET' && $get('photo') !== '') {
    contact_photo_show($get('photo'), $get('raw') === '1');
}
if ($_SERVER['REQUEST_METHOD'] === 'GET' && $get('news') !== '') {
    news_picture((int) $get('news'));
}
$path = nc_path($get('path'));
abort_unless($path !== '', 422, 'Choose a file');

try {
    if ($_SERVER['REQUEST_METHOD'] === 'GET') {
        if (($cloud = (int) $get('cloud')) > 0) {
            $range = (string) ($_SERVER['HTTP_RANGE'] ?? '');
            $c = cloud_need($cloud);
            $part = preg_match('~\Abytes=[\d,\- ]+\z~', $range) ? ["Range: $range"] : [];
            if ($c['kind'] !== 'dav') {
                [$status, $got, $h, $name] =
                    $c['kind'] === 'google'
                        ? google_file($c, $get('path'), $part)
                        : dropbox_file($c, cloud_raw($get('path')), $part);
                send_file($status, $got, $h, rawurlencode(str_replace('/', '-', $name)));
            }
            [$status, $got, $h] = cloud_send($c, 'GET', $path, $part);
            cloud_ok($c, $status);
            send_file($status, $got, $h, basename($path));
        }
        if ($get('thumb') === '1') {
            // a small picture of it, made by Nextcloud
            $a = nc_need();
            [$status, $got, $h] = nc_send(
                'GET',
                "{$a['base']}/index.php/core/preview.png?file=" .
                    rawurlencode(rawurldecode(nc_in($a, $path))) .
                    '&x=256&y=256&a=1',
                [basic_auth($a['login'], $a['pass'])],
                null,
                20,
            );
            $type = strtolower(strtok((string) ($got['content-type'] ?? ''), ';'));
            // Only plain pictures. An SVG could carry a script.
            abort_unless(
                $status === 200 && in_array($type, ['image/png', 'image/jpeg', 'image/webp', 'image/gif'], true),
                404,
                'No picture',
            );
            header("Content-Type: $type");
            header('Cache-Control: private, max-age=86400');
            header("Content-Security-Policy: default-src 'none'; sandbox");
            echo web_text($h, 2097152);
            exit();
        }
        $folder = $get('folder') === '1'; // Nextcloud packs a folder into one zip file
        $range = (string) ($_SERVER['HTTP_RANGE'] ?? '');
        [$status, $got, $h] = nc_dav(
            nc_need(),
            'GET',
            $path . ($folder ? '/' : ''),
            $folder
                ? ['Accept: application/zip']
                : (preg_match('~\Abytes=[\d,\- ]+\z~', $range)
                    ? ["Range: $range"]
                    : []),
        );
        nc_ok($status, 'open that file');
        abort_if(
            $folder && !str_contains((string) ($got['content-type'] ?? ''), 'zip'),
            502,
            'Your Nextcloud is too old to pack a folder. Open it in Nextcloud and download it there',
        );
        send_file($status, $got, $h, basename($path) . ($folder ? '.zip' : ''));
    }
    // Other websites cannot send this header, so they cannot act with your login.
    if ($_SERVER['REQUEST_METHOD'] !== 'PUT' || ($_SERVER['HTTP_X_QUEST'] ?? '') !== '1') {
        abort(403, 'Missing header');
    }
    $a = nc_need();
    $over = $get('replace') === '1';
    $id = $get('upload');
    if ($id === '') {
        // small enough for one go
        $body = raw_body(NC_CHUNK + 1);
        abort_unless(strlen($body) <= NC_CHUNK, 413, 'Too large');
        [$status, , $h] = nc_dav($a, 'PUT', $path, $over ? [] : ['If-None-Match: *'], $body);
        fclose($h);
        nc_ok($status, 'save here');
        out(200, OK);
    }
    abort_unless(preg_match('/\A[a-z0-9]{8,40}\z/', $id), 422, 'Bad upload');
    $part = (int) $get('part');
    $size = (int) $get('size');
    abort_unless($size > 0 && $part >= 0 && $part <= 10000, 422, 'Too large');
    $heads = [nc_dest($a, $path), "OC-Total-Length: $size"];
    if ($part === 1) {
        [$status, , $h] = nc_dav($a, 'MKCOL', "/$id", $heads, null, 'uploads');
        fclose($h);
        nc_ok($status, 'start an upload');
    }
    if ($part > 0) {
        $body = raw_body(NC_CHUNK + 1);
        abort_unless(strlen($body) <= NC_CHUNK, 413, 'Too large');
        [$status, , $h] = nc_dav($a, 'PUT', sprintf('/%s/%05d', $id, $part), $heads, $body, 'uploads');
        fclose($h);
        nc_ok($status, 'take that piece');
        out(200, OK);
    }
    // Part 0 says every piece is there: Nextcloud puts them together.
    set_time_limit(300);
    [$status, , $h] = nc_dav(
        $a,
        'MOVE',
        "/$id/.file",
        [...$heads, 'Overwrite: ' . ($over ? 'T' : 'F')],
        null,
        'uploads',
        250,
    );
    fclose($h);
    nc_ok($status, 'save here');
    out(200, OK);
} catch (RuntimeException $x) {
    abort(502, $x->getMessage());
}
