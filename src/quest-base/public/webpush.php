<?php
// Sending one notification. What is in it is encrypted for that one browser, so Google, Apple, Mozilla and
// Microsoft, who pass it on, cannot read it. This is plain Web Push (RFC 8291 and 8292), so the server needs
// no extra packages.
declare(strict_types=1);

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
    $pem = unseal((string) setting('push_key'));
    $key = $pem === '' ? false : openssl_pkey_get_private($pem);
    if (!$key) {
        $key = push_new_key();
        openssl_pkey_export($key, $pem);
        setting('push_key', seal($pem));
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
        base64url('{"typ":"JWT","alg":"ES256"}') .
        '.' .
        base64url((string) json_encode($claims, JSON_UNESCAPED_SLASHES));
    openssl_sign($text, $der, $key, OPENSSL_ALGO_SHA256) ?: throw new RuntimeException('This server could not sign');
    // OpenSSL wraps the two numbers; a token wants them as 32 bytes each.
    $r = substr($der, 4, ord($der[3]));
    $s = substr($der, 6 + strlen($r));
    $fit = fn(string $n) => str_pad(ltrim($n, "\0"), 32, "\0", STR_PAD_LEFT);
    return $text . '.' . base64url($fit($r) . $fit($s));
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
            base64url_read($to['p256dh']),
            base64url_read($to['auth']),
        );
        [$status, , $h] =
            web_request(
                'POST',
                $to['endpoint'],
                [
                    'Content-Type: application/octet-stream',
                    'Content-Encoding: aes128gcm',
                    'TTL: 86400',
                    'Urgency: normal',
                    'Authorization: vapid t=' .
                    push_token($to['endpoint'], $key) .
                    ', k=' .
                    base64url(push_point($key)),
                ],
                $body,
                15,
            ) ?? throw new RuntimeException('The notification service did not answer');
        fclose($h);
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
