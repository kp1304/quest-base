<?php
// Logins for other places are kept encrypted. The key is made from the login settings in
// /etc/quest-base, so somebody who has only the database cannot read them.
declare(strict_types=1);

function seal_key(): string
{
    return hash_hkdf('sha256', (string) getenv('QUEST_TOTP'), 32, 'quest-base nextcloud'); // the name from when only Nextcloud used it
}

function seal(string $s): string
{
    $iv = random_bytes(12);
    $out = openssl_encrypt($s, 'aes-256-gcm', seal_key(), OPENSSL_RAW_DATA, $iv, $tag);
    return base64_encode($iv . $tag . $out);
}

/** Empty when it cannot be read, such as after the login was made anew. */
function unseal(string $s): string
{
    $b = (string) base64_decode($s, true);
    if (strlen($b) <= 28) {
        return '';
    }
    // The first 12 bytes are the nonce, the next 16 prove that nothing was changed.
    $text = openssl_decrypt(
        substr($b, 28),
        'aes-256-gcm',
        seal_key(),
        OPENSSL_RAW_DATA,
        substr($b, 0, 12),
        substr($b, 12, 16),
    );
    return is_string($text) ? $text : '';
}
