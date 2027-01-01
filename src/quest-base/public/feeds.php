<?php
// Fetching and reading news feeds. Feeds are written by strangers, so they are read as plain text, and
// only ever fetched from public addresses.
declare(strict_types=1);

const WEB_MAX = 3145728;
const FEED_TYPES = 'application/rss+xml, application/atom+xml, application/xml, text/html;q=0.8';

/**
 * Fetches a public page or picture, at most $max bytes. Feeds are written by strangers, so this never reaches into your own
 * network: the name is looked up once, private addresses are refused, and that same address is then used.
 */
function web_get(string $url, string $accept = FEED_TYPES, int $max = WEB_MAX): array
{
    for ($hop = 0; $hop < 5; $hop++) {
        $p = parse_url($url);
        $scheme = strtolower($p['scheme'] ?? '');
        $host = strtolower($p['host'] ?? '');
        $port = $p['port'] ?? ($scheme === 'https' ? 443 : 80);
        if (
            !in_array($scheme, ['http', 'https'], true) ||
            $host === '' ||
            !in_array($port, [80, 443], true) ||
            isset($p['user']) ||
            preg_match('/[\s\x00-\x1f]/', $url)
        ) {
            throw new RuntimeException('That is not the address of a website');
        }
        $ip = filter_var($host, FILTER_VALIDATE_IP) ? $host : gethostbynamel($host)[0] ?? '';
        if ($ip === '') {
            throw new RuntimeException("$host was not found");
        }
        if (ip2long($ip) === false || is_private_ip($ip)) {
            throw new RuntimeException('That address is inside your own network. News only comes from public sites');
        }
        $answer = web_request(
            'GET',
            "$scheme://$ip:$port" . ($p['path'] ?? '/') . (isset($p['query']) ? '?' . $p['query'] : ''),
            ["Host: $host", "Accept: $accept"],
            '',
            10,
            ['peer_name' => $host], // the address is a number, but the certificate is for the name
            'Mozilla/5.0 (compatible; Quest base news reader)',
        );
        if (!$answer) {
            throw new RuntimeException("$host did not answer");
        }
        [$status, $head, $h] = $answer;
        $to = strtok($head['location'] ?? '', " \t") ?: '';
        if ($status >= 300 && $status < 400 && $to !== '') {
            fclose($h);
            $url = web_join($url, $to);
            continue;
        }
        $body = web_text($h, $max);
        if ($status !== 200) {
            throw new RuntimeException("$host answered $status");
        }
        if (str_starts_with($body, "\x1f\x8b")) {
            // some sites compress without being asked
            $body = (string) @gzdecode($body, 8388608);
        }
        return [$body, $url];
    }
    throw new RuntimeException('That address keeps sending on to another one');
}

function web_join(string $base, string $to): string
{
    $p = parse_url($base);
    return match (true) {
        (bool) preg_match('~\A[a-z][a-z0-9+.-]*:~i', $to) => $to, // also one that is refused later
        str_starts_with($to, '//') => $p['scheme'] . ':' . $to,
        str_starts_with($to, '/') => $p['scheme'] . '://' . $p['host'] . $to,
        default => $p['scheme'] . '://' . $p['host'] . preg_replace('~[^/]*\z~', '', $p['path'] ?? '/') . $to,
    };
}

/** RSS and Atom, read as plain text: nothing in a feed can make this server open anything. */
function feed_read(string $xml, string $url): ?array
{
    ini_set('pcre.backtrack_limit', '20000000'); // one very long item must not lose the whole list
    if (preg_match('~\A(\xFF\xFE|\xFE\xFF)~', $xml)) {
        $xml = (string) preg_replace(
            '~\A([^>]*encoding=["\'])[\w-]+~i',
            '$1utf-8',
            mb_convert_encoding($xml, 'UTF-8', 'UTF-16'),
        );
    }
    if (!preg_match('~<(rss|feed|rdf:RDF)[\s>]~i', substr($xml, 0, 4000))) {
        return null;
    }
    if (preg_match('~\A[^>]*encoding=["\']([\w-]+)~i', $xml, $m) && !preg_match('~\Autf-?8\z~i', $m[1])) {
        $xml = (string) (@mb_convert_encoding(
            $xml,
            'UTF-8',
            in_array(strtolower($m[1]), array_map('strtolower', mb_list_encodings()), true) ? $m[1] : 'ISO-8859-1',
        ));
    }
    $xml = mb_scrub($xml, 'UTF-8');
    $raw = fn(string $in, string $tag) => preg_match("~<$tag(?:\s[^>]*)?>(.*?)</$tag>~is", $in, $m) ? $m[1] : '';
    $plain = function (string $s, int $max): string {
        $s = (string) preg_replace_callback(
            '~<!\[CDATA\[(.*?)\]\]>~s',
            fn($m) => htmlspecialchars($m[1], ENT_QUOTES | ENT_XML1),
            $s,
        );
        $s = html_entity_decode($s, ENT_QUOTES | ENT_XML1, 'UTF-8');
        $s = (string) preg_replace(['~<(script|style)\b.*?</\1>~is', '~<[^>]*>~'], ' ', $s);
        $s = html_entity_decode($s, ENT_QUOTES | ENT_HTML5, 'UTF-8');
        return mb_substr(trim((string) preg_replace('/[\p{C}\s]+/u', ' ', $s)), 0, $max);
    };
    preg_match_all('~<(item|entry)(?:\s[^>]*)?>(.*?)</\1>~is', $xml, $m);
    $list = [];
    foreach (array_slice($m[2], 0, 60) as $e) {
        $link = $plain($raw($e, 'link'), 1000);
        if ($link === '' && preg_match_all('~<link\b[^>]*>~i', $e, $all)) {
            // Atom
            foreach ($all[0] as $l) {
                if (preg_match('~href=["\']([^"\']+)~i', $l, $x) && !preg_match('~rel=["\'](?!alternate)~i', $l)) {
                    $link = html_entity_decode($x[1], ENT_QUOTES | ENT_XML1, 'UTF-8');
                    break;
                }
            }
        }
        if (
            $link === '' &&
            !preg_match('~<guid\b[^>]*isPermaLink=["\']false~i', $e) &&
            preg_match('~\Ahttps?://~i', $id = $plain($raw($e, 'guid'), 1000))
        ) {
            $link = $id; // RSS allows this in place of a link
        }
        $link = $link === '' ? '' : str_replace(' ', '%20', web_join($url, $link));
        $title = $plain($raw($e, 'title'), 300);
        if ($title === '' || !preg_match('~\Ahttps?://[^\s"<>]+\z~i', $link)) {
            continue;
        }
        $text = $plain(
            $raw($e, 'description') ?: $raw($e, 'summary') ?: $raw($e, 'content:encoded') ?: $raw($e, 'content'),
            1200,
        );
        $at =
            feed_time(
                $plain($raw($e, 'pubDate') ?: $raw($e, 'published') ?: $raw($e, 'updated') ?: $raw($e, 'dc:date'), 60),
            ) ?:
            time();
        $list[] = [
            'guid' => hash('sha256', $plain($raw($e, 'guid') ?: $raw($e, 'id'), 1000) ?: $link),
            'title' => $title,
            'link' => $link,
            'text' => $text === $title ? '' : $text,
            'at' => min($at, time()),
            'pic' => feed_picture($e, $url),
        ];
    }
    return [
        'name' =>
            $plain($raw((string) preg_replace('~<(item|entry|image)[\s>].*~is', '', $xml), 'title'), 60) ?:
            (string) parse_url($url, PHP_URL_HOST),
        'list' => $list,
    ];
}

/** The name of the day is left out, because a wrong one moves the date. Indonesian months are read too. */
function feed_time(string $s): int
{
    $s = (string) preg_replace('~\A\s*\p{L}+,\s*~u', '', $s);
    $s = (string) preg_replace(
        [
            '~\bMei\b~i',
            '~\bAgu(stus|st)?\b~i',
            '~\bOkt(ober)?\b~i',
            '~\bDes(ember)?\b~i',
            '~\bJanuari\b~i',
            '~\bFebruari\b~i',
            '~\bMaret\b~i',
            '~\bJuni\b~i',
            '~\bJuli\b~i',
        ],
        ['May', 'Aug', 'Oct', 'Dec', 'Jan', 'Feb', 'Mar', 'Jun', 'Jul'],
        $s,
    );
    return (int) strtotime($s);
}

/** Finds the feed of a site: the address itself, or the one its page names. */
function feed_find(string $url): array
{
    $url = trim($url);
    if (!preg_match('~\A[a-z][a-z0-9+.-]*://~i', $url)) {
        $url = 'https://' . $url;
    }
    [$body, $at] = web_get($url);
    if ($f = feed_read($body, $at)) {
        return $f + ['url' => $at];
    }
    // First what the page itself names, then links that look like a feed, then the usual addresses.
    $named = [];
    $looks = [];
    preg_match_all('~<(?:link|a)\b[^>]*>~i', substr($body, 0, 1000000), $m);
    foreach ($m[0] as $l) {
        if (!preg_match('~href=(?|"([^"]+)|\'([^\']+)|([^\s"\'>]+))~i', $l, $x)) {
            continue;
        }
        $to = web_join($at, html_entity_decode($x[1], ENT_QUOTES | ENT_HTML5, 'UTF-8'));
        if (preg_match('~type=["\']?application/(rss|atom)\+xml~i', $l)) {
            $named[] = $to;
        } elseif (preg_match('~(/(rss|feed|atom)(/|\.xml|\.php)?|\.rss)\z~i', $to)) {
            $looks[] = $to;
        }
    }
    $try = [...array_slice($named, 0, 4), ...array_slice($looks, 0, 4)];
    foreach (['/feed', '/rss', '/rss.xml', '/feed.xml', '/atom.xml', '/index.xml'] as $path) {
        $try[] = web_join($at, $path);
    }
    $end = time() + 30; // you are waiting for this
    foreach (array_unique($try) as $to) {
        if (time() > $end) {
            break;
        }
        try {
            [$body, $url] = web_get($to);
        } catch (RuntimeException) {
            continue;
        }
        if ($f = feed_read($body, $url)) {
            return $f + ['url' => $url];
        }
    }
    throw new RuntimeException('That site has no news feed that this server can find. Type what it is about instead');
}
