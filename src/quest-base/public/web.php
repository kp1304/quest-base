<?php
// Requests from this server to others: Nextcloud, a NAS, Google, news sites. PHP's own web client
// does it, so the server needs no cURL and no Composer packages.
declare(strict_types=1);

/**
 * One request. Returns the status, the headers with small letters, and the answer, still open, so a
 * large file can be passed on piece by piece. Null when the other side did not answer at all.
 * It never follows a redirect: whoever asks decides whether the next address may be trusted.
 */
function web_request(
    string $method,
    string $url,
    array $headers = [],
    string $body = '',
    int $timeout = 30,
    array $ssl = [],
    string $agent = 'Quest base',
): ?array {
    $h = @fopen(
        $url,
        'rb',
        false,
        stream_context_create([
            'http' => [
                'method' => $method,
                'header' => ["User-Agent: $agent", 'Connection: close', ...$headers],
                'content' => $body,
                'ignore_errors' => true, // a 404 is an answer too
                'follow_location' => 0,
                'timeout' => $timeout,
                'protocol_version' => 1.1,
            ],
            'ssl' => $ssl,
        ]),
    );
    if (!$h) {
        return null;
    }
    $status = 0;
    $got = [];
    foreach (stream_get_meta_data($h)['wrapper_data'] ?? [] as $line) {
        if (preg_match('~\AHTTP/\S+ (\d{3})~', $line, $m)) {
            [$status, $got] = [(int) $m[1], []];
        } elseif (str_contains($line, ':')) {
            [$k, $v] = explode(':', $line, 2);
            $got[strtolower($k)] = trim($v);
        }
    }
    return [$status, $got, $h];
}

/** The rest of an open answer, which is then closed. */
function web_text($h, int $max = 16777216): string
{
    $s = (string) stream_get_contents($h, $max);
    fclose($h);
    return $s;
}

/** An answer that should be JSON. Anything else counts as empty. */
function web_json($h, int $max = 16777216): array
{
    $j = json_decode(web_text($h, $max), true);
    return is_array($j) ? $j : [];
}

function basic_auth(string $login, string $password): string
{
    return 'Authorization: Basic ' . base64_encode("$login:$password");
}

/** base64 without the three signs that mean something in an address. */
function base64url(string $s): string
{
    return rtrim(strtr(base64_encode($s), '+/', '-_'), '=');
}

/** Empty when it is not readable. */
function base64url_read(string $s): string
{
    return (string) base64_decode(strtr($s, '-_', '+/'), true);
}

/** Is this address inside your own network? 100.64.0.0/10 is what Tailscale uses. */
function is_private_ip(string $ip): bool
{
    $n = ip2long($ip);
    return ($n !== false && ($n & 0xffc00000) === ip2long('100.64.0.0')) ||
        !filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE);
}
