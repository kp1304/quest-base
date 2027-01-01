<?php
// Phones that tell which phone they are: an iPhone through a shortcut, Android through Termux.
// A phone's key can only send a scan of that phone, and the database only has the key's hash.
declare(strict_types=1);

/** A new key for one phone; its old one stops working. */
function phone_key(array $in): array
{
    $host = (string) ($in['host'] ?? '');
    if (!preg_match('/\Aphone-[0-9a-f]{8}\z/', $host)) {
        $host = 'phone-' . bin2hex(random_bytes(4));
    }
    $key = bin2hex(random_bytes(24));
    q(
        'INSERT INTO phones (host, token_hash, created_at, termux)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(host) DO UPDATE SET token_hash = excluded.token_hash, created_at = excluded.created_at, termux = excluded.termux, seen_at = 0, asked_at = 0',
        [$host, hash('sha256', $key), time(), (int) (($in['termux'] ?? false) === true)],
    );
    return ['host' => $host, 'key' => $key] + for_command();
}

/** The phone asks for this itself, while Termux is open there. */
function phone_scan(array $in): array
{
    q('UPDATE phones SET asked_at = ? WHERE host = ? AND termux = 1', [time(), (string) ($in['host'] ?? '')]);
    return OK;
}

/** Its key stops working at once. */
function phone_off(array $in): array
{
    q('DELETE FROM phones WHERE host = ?', [(string) ($in['host'] ?? '')]);
    return OK;
}

// What a phone asks.

/** Is a scan wanted? Once a day, or after Scan now. */
function agent_phone_due(): never
{
    $row =
        q('SELECT seen_at, asked_at FROM phones WHERE token_hash = ? AND termux = 1', [
            hash('sha256', text_in(body(1024), 'key')),
        ])[0] ?? null;
    abort_unless($row, 401, 'This phone was disconnected. Make a new key on the website');
    out(200, ['due' => $row['asked_at'] > 0 || $row['seen_at'] < time() - 86400]);
}

/** An iPhone shortcut or an Android phone reporting on itself, and nothing else. */
function agent_phone(): never
{
    $in = body(131072);
    $text = fn(string $k) => is_scalar($in[$k] ?? null) ? mb_substr(trim((string) $in[$k]), 0, 100) : '';
    $phone =
        q('UPDATE phones SET seen_at = ?, asked_at = 0 WHERE token_hash = ? RETURNING host, termux', [
            time(),
            hash('sha256', $text('key')),
        ])[0] ?? null;
    abort_unless($phone, 401, 'This phone was disconnected. Make a new key on the website');
    $system = $text('system');
    if ($phone['termux']) {
        $patch = preg_match('/\A\d{4}-\d\d-\d\d\z/', $text('patch')) ? ', security update ' . $text('patch') : '';
        $spec = array_filter(
            [
                'model' => $text('model'),
                'code' => $text('code'),
                'os' => $system === '' ? '' : "Android $system$patch",
                'ram' => $text('ram'),
                'disk' => $text('disk'),
            ],
            fn($x) => $x !== '',
        );
        abort_unless($spec, 422, 'This phone told nothing about itself');
        $keys = [];
        foreach (array_slice(is_array($in['keys'] ?? null) ? $in['keys'] : [], 0, 20) as $k) {
            // only what is a public key for certain
            if (
                is_string($k['pub'] ?? null) &&
                is_string($k['name'] ?? null) &&
                preg_match('/\A(ssh-|ecdsa-|sk-)[\w@.-]+ [A-Za-z0-9+\/=]{40,}( [^\r\n]*)?\z/', $k['pub'])
            ) {
                $keys[] = ['name' => mb_substr($k['name'], 0, 80), 'pub' => $k['pub']];
            }
        }
        save('scan-' . $phone['host'], [
            't' => 'scan',
            'data' => [
                'scan' => 1,
                'host' => $phone['host'],
                'kind' => 'phone',
                'spec' => $spec,
                'keys' => $keys,
                'ssh' => is_array($in['ssh'] ?? null) ? $in['ssh'] : null, // the page checks what is in it, see clean.ts
            ],
        ]);
        out(200, ['ok' => 'Quest base has it']);
    }
    $spec = array_filter(
        ['model' => $text('model'), 'os' => preg_match('/\A[\d.]+\z/', $system) ? "iOS $system" : $system],
        fn($x) => $x !== '',
    );
    abort_unless($spec, 422, 'The model and system fields are empty. Check them in the shortcut');
    save('scan-' . $phone['host'], [
        't' => 'scan',
        'data' => ['scan' => 1, 'host' => $phone['host'], 'kind' => 'phone', 'spec' => $spec],
    ]);
    out(200, ['ok' => 'Quest base has it']);
}
