<?php
// Google or Dropbox sends your browser back here. Your sign-in cookie does not come along from another site,
// so the long random word that only your signed-in page got has to be right, once, within 15 minutes.
declare(strict_types=1);
require __DIR__ . '/lib.php';

$get = fn(string $k) => text_in($_GET, $k);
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
    $app = json_decode(unseal($p['app']), true);
    $k = oauth_token($p['kind'], $app, [
        'grant_type' => 'authorization_code',
        'code' => $get('code'),
        'redirect_uri' => $p['back'],
        'code_verifier' => $app['proof'],
    ]);
    if (!isset($k['refresh'])) {
        throw new RuntimeException('It gave no lasting key. Take away the access of this app there, and try again');
    }
    unset($app['proof']);
    $id = q('INSERT INTO clouds (side, name, url, login, pass, kind) VALUES (?, ?, ?, ?, ?, ?) RETURNING id', [
        $p['side'],
        $p['name'],
        $p['kind'] === 'google' ? 'https://drive.google.com' : 'https://www.dropbox.com/home',
        '',
        seal(json_encode($k + $app)),
        $p['kind'],
    ])[0]['id'];
} catch (RuntimeException $x) {
    setting('oauth_error', mb_substr($x->getMessage(), 0, 300));
    $back($p['side'], 'cloud=error');
}
$back($p['side'], "cloud=$id");
