<?php
// Passkeys (WebAuthn): sign in with a fingerprint, face or PIN. The device keeps the
// private key; the database holds only public keys, which are useless to a thief.
declare(strict_types=1);

function unb64u(mixed $s): string
{
    $b = is_string($s) ? base64url_read($s) : '';
    return $b !== '' ? $b : abort(422, 'That passkey answer is not readable');
}

function signing_key(): string
{
    q("INSERT OR IGNORE INTO settings VALUES ('passkey_challenge_key', ?)", [bin2hex(random_bytes(32))]);
    return (string) q("SELECT value FROM settings WHERE name = 'passkey_challenge_key'")[0]['value'];
}

/** A question for the device to sign: signed by us, good for 5 minutes, for one purpose. */
function new_challenge(string $for): string
{
    $body = random_bytes(16) . pack('J', time() + 300);
    return base64url($body . hash_hmac('sha256', $for . $body, signing_key(), true));
}

/** Checks our signature, the time and the purpose, and lets each challenge through only once. */
function use_challenge(string $challenge, string $for): bool
{
    $raw = base64url_read($challenge);
    if (
        strlen($raw) !== 56 ||
        !hash_equals(hash_hmac('sha256', $for . substr($raw, 0, 24), signing_key(), true), substr($raw, 24))
    ) {
        return false;
    }
    $until = unpack('J', substr($raw, 16, 8))[1];
    if ($until < time()) {
        return false;
    }
    q('DELETE FROM used_challenges WHERE until < ?', [time()]);
    return (bool) q('INSERT INTO used_challenges VALUES (?, ?) ON CONFLICT DO NOTHING RETURNING 1', [
        hash('sha256', $raw),
        $until,
    ]);
}

/**
 * Checks everything both ceremonies share: what was signed, for which site, and
 * that the person was there and verified (fingerprint, face or PIN).
 */
function check_answer(string $client, string $auth, string $type, string $for, string $site): void
{
    $no = fn() => abort(401, 'That passkey was not accepted. Try again');
    $c = json_decode($client, true);
    if (
        !is_array($c) ||
        ($c['type'] ?? '') !== $type ||
        !is_string($c['challenge'] ?? null) ||
        ($c['crossOrigin'] ?? false) !== false
    ) {
        $no();
    }
    $origin = (string) ($c['origin'] ?? '');
    $right =
        $origin === 'https://' . $site ||
        ($site === 'localhost' && preg_match('~\Ahttp://localhost(:\d+)?\z~', $origin));
    $flags = ord($auth[32] ?? "\0");
    if (
        !$right ||
        strlen($auth) < 37 ||
        !hash_equals(hash('sha256', $site, true), substr($auth, 0, 32)) ||
        ($flags & 5) !== 5
    ) {
        $no();
    }
    if (!use_challenge($c['challenge'], $for)) {
        $no();
    }
}

function passkey_list(): array
{
    return q('SELECT id, name, created_at, used_at FROM passkeys ORDER BY created_at');
}

/** The list, with what a browser needs to forget passkeys that are no longer on it. */
function show_passkeys(): array
{
    $site = site_name();
    return [
        'passkeys' => passkey_list(),
        'site' => $site,
        'user' => user_id(),
        'here' => array_column(q('SELECT id FROM passkeys WHERE site = ?', [$site]), 'id'),
    ];
}

function user_id(): string
{
    return base64url(hash('sha256', 'quest-base-user', true));
}

function site_name(): string
{
    $h = strtolower((string) preg_replace('/:\d+\z/', '', (string) ($_SERVER['HTTP_HOST'] ?? '')));
    return preg_match('/\A[a-z0-9.-]{1,253}\z/', $h) ? $h : abort(400, 'Bad address');
}

/** Step 1 of adding: needs a fresh sign-in or a code, so an unlocked laptop is not enough. */
function passkey_new(array $in, string $session): array
{
    $s = q('SELECT created_at FROM sessions WHERE token_hash = ?', [$session])[0];
    if ($s['created_at'] < time() - 600) {
        if (!is_string($in['code'] ?? null) || $in['code'] === '') {
            return ['needCode' => true];
        }
        count_try();
        abort_unless(code_ok($in['code']), 422, 'That code is wrong. If it was just used, wait for the next one');
        clear_tries();
    }
    $site = site_name();
    return [
        'challenge' => new_challenge('add' . $session),
        'rp' => ['id' => $site, 'name' => 'Quest base'],
        'user' => [
            'id' => user_id(),
            'name' => (string) getenv('QUEST_USER'),
            'displayName' => (string) getenv('QUEST_USER'),
        ],
        'have' => array_column(q('SELECT id FROM passkeys WHERE site = ?', [$site]), 'id'),
    ];
}

/** Step 2 of adding: keeps the public key the device made. */
function passkey_add(array $in, string $session): array
{
    $site = site_name();
    $auth = unb64u($in['auth'] ?? null);
    check_answer(unb64u($in['client'] ?? null), $auth, 'webauthn.create', 'add' . $session, $site);
    $id = unb64u($in['id'] ?? null);
    // The new key's id is inside what the device sent; it must be the one we were told.
    $len = unpack('n', substr($auth, 53, 2) . "\0\0")[1];
    if (!(ord($auth[32]) & 64) || $len < 1 || $len > 1023 || !hash_equals(substr($auth, 55, $len), $id)) {
        abort(422, 'That passkey is not complete. Try again');
    }
    $pem =
        "-----BEGIN PUBLIC KEY-----\n" .
        chunk_split(base64_encode(unb64u($in['key'] ?? null)), 64, "\n") .
        "-----END PUBLIC KEY-----\n";
    $k = openssl_pkey_get_public($pem);
    $d = $k ? openssl_pkey_get_details($k) : null;
    $good =
        $d &&
        (($d['type'] === OPENSSL_KEYTYPE_EC && ($d['ec']['curve_name'] ?? '') === 'prime256v1') ||
            ($d['type'] === OPENSSL_KEYTYPE_RSA && $d['bits'] >= 2048));
    abort_unless($good, 422, 'This device uses a kind of key that is not supported');
    $name = trim(mb_substr(text_in($in, 'name'), 0, 60)) ?: 'Passkey';
    q(
        'INSERT INTO passkeys (id, site, name, public_key, counter, created_at, used_at)
            VALUES (?, ?, ?, ?, ?, ?, 0)
            ON CONFLICT DO NOTHING',
        [base64url($id), $site, $name, $pem, unpack('N', substr($auth, 33, 4))[1], time()],
    );
    return show_passkeys();
}

/** Probably of a lost device, so every other device is signed out too. */
function passkey_remove(array $in, string $session): array
{
    q('DELETE FROM passkeys WHERE id = ?', [text_in($in, 'id')]);
    q('DELETE FROM sessions WHERE token_hash <> ?', [$session]);
    push_forget('session <> ?', $session);
    return show_passkeys();
}

function passkey_login(array $in): never
{
    $no = fn() => abort(401, 'That passkey is not known here. Use your password and code');
    $p =
        q('SELECT * FROM passkeys WHERE id = ?', [text_in($in, 'id')])[0] ??
        abort(404, 'That passkey was removed here. Use your password and code');
    $client = unb64u($in['client'] ?? null);
    $auth = unb64u($in['auth'] ?? null);
    // Signature first: a stranger cannot use up challenges or learn anything.
    if (
        openssl_verify(
            $auth . hash('sha256', $client, true),
            unb64u($in['signature'] ?? null),
            $p['public_key'],
            OPENSSL_ALGO_SHA256,
        ) !== 1
    ) {
        $no();
    }
    check_answer($client, $auth, 'webauthn.get', 'login', $p['site']);
    // Some keys count their uses. A count that goes back means somebody copied the key.
    $count = unpack('N', substr($auth, 33, 4))[1];
    if (($count || $p['counter']) && $count <= $p['counter']) {
        $no();
    }
    q('UPDATE passkeys SET counter = ?, used_at = ? WHERE id = ?', [$count, time(), $p['id']]);
    start_session(($in['stay'] ?? false) === true);
}
