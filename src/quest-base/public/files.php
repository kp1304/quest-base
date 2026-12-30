<?php
// Moves files between your browser and your Nextcloud, in pieces, without keeping them here.
declare(strict_types=1);
require __DIR__ . '/lib.php';
require __DIR__ . '/nextcloud.php';

need_login();
$get = fn (string $k) => is_string($_GET[$k] ?? null) ? $_GET[$k] : '';
$path = nc_path($get('path'));
$path !== '' || out(422, ['error' => 'Choose a file']);

try {
    if ($_SERVER['REQUEST_METHOD'] === 'GET') {
        $range = (string) ($_SERVER['HTTP_RANGE'] ?? '');
        [$status, $got, $h] = nc_dav(nc_need(), 'GET', $path, preg_match('~\Abytes=[\d,\- ]+\z~', $range) ? ["Range: $range"] : []);
        nc_ok($status, 'open that file');
        set_time_limit(0);
        http_response_code($status);
        // Always a download: a page or script from your files must never run as part of this site.
        header('Content-Type: application/octet-stream');
        header("Content-Disposition: attachment; filename*=UTF-8''" . basename($path));
        header('Cache-Control: no-store');
        foreach (['content-length' => 'Content-Length', 'content-range' => 'Content-Range', 'accept-ranges' => 'Accept-Ranges'] as $k => $name) {
            isset($got[$k]) && header("$name: {$got[$k]}");
        }
        while (!feof($h) && !connection_aborted()) {
            echo fread($h, 262144);
            flush();
        }
        exit;
    }
    // Other websites cannot send this header, so they cannot act with your login.
    if ($_SERVER['REQUEST_METHOD'] !== 'PUT' || ($_SERVER['HTTP_X_QUEST'] ?? '') !== '1') {
        out(403, ['error' => 'Missing header']);
    }
    $a = nc_need();
    $over = $get('replace') === '1';
    $id = $get('upload');
    if ($id === '') { // small enough for one go
        $body = (string) file_get_contents('php://input', false, null, 0, NC_CHUNK + 1);
        strlen($body) <= NC_CHUNK || out(413, ['error' => 'Too large']);
        [$status, , $h] = nc_dav($a, 'PUT', $path, $over ? [] : ['If-None-Match: *'], $body);
        fclose($h);
        nc_ok($status, 'save here');
        out(200, ['ok' => true]);
    }
    preg_match('/\A[a-z0-9]{8,40}\z/', $id) || out(422, ['error' => 'Bad upload']);
    $part = (int) $get('part');
    $size = (int) $get('size');
    $size > 0 && $part >= 0 && $part <= 10000 || out(422, ['error' => 'Too large']);
    $heads = ["Destination: {$a['base']}/remote.php/dav/files/" . rawurlencode($a['user']) . $path, "OC-Total-Length: $size"];
    if ($part === 1) {
        [$status, , $h] = nc_dav($a, 'MKCOL', "/$id", $heads, null, 'uploads');
        fclose($h);
        nc_ok($status, 'start an upload');
    }
    if ($part > 0) {
        $body = (string) file_get_contents('php://input', false, null, 0, NC_CHUNK + 1);
        strlen($body) <= NC_CHUNK || out(413, ['error' => 'Too large']);
        [$status, , $h] = nc_dav($a, 'PUT', sprintf('/%s/%05d', $id, $part), $heads, $body, 'uploads');
        fclose($h);
        nc_ok($status, 'take that piece');
        out(200, ['ok' => true]);
    }
    // Part 0 says every piece is there: Nextcloud puts them together.
    set_time_limit(300);
    [$status, , $h] = nc_dav($a, 'MOVE', "/$id/.file", [...$heads, 'Overwrite: ' . ($over ? 'T' : 'F')], null, 'uploads', 250);
    fclose($h);
    nc_ok($status, 'save here');
    out(200, ['ok' => true]);
} catch (RuntimeException $x) {
    out(502, ['error' => $x->getMessage()]);
}
