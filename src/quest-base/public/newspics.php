<?php
// Pictures with the news. This server fetches them, so a site does not learn who reads what, and hands them on
// without keeping them. Your browser keeps them for a month.
declare(strict_types=1);

const PIC_MAX = 4194304;
const PIC_NONE = '-'; // looked, and there is none

/** The picture of one item in a feed, or nothing. Small ones first: it is shown small. */
function feed_picture(string $item, string $url): string
{
    $found = [];
    preg_match_all('~<(media:thumbnail|media:content|enclosure|itunes:image)\b([^>]*)>~i', $item, $all, PREG_SET_ORDER);
    foreach ($all as [, $tag, $rest]) {
        $tag = strtolower($tag);
        if (
            preg_match('~\b(?:url|href)=["\']([^"\']+)~i', $rest, $m) &&
            ($tag === 'media:thumbnail' ||
                $tag === 'itunes:image' ||
                preg_match('~(type=["\']image/|medium=["\']image|\.(jpe?g|png|webp|avif)\b)~i', $rest))
        ) {
            $found[$tag] ??= html_entity_decode($m[1], ENT_QUOTES | ENT_XML1, 'UTF-8');
        }
    }
    $first = $found['media:thumbnail'] ?? ($found['media:content'] ?? ($found['enclosure'] ?? null));
    if ($first === null) {
        // In the text itself, which is often written as &lt;img ...&gt;.
        $html = str_contains($item, '&lt;img') ? html_entity_decode($item, ENT_QUOTES | ENT_XML1, 'UTF-8') : $item;
        preg_match_all('~<img\b[^>]*>~i', $html, $all);
        foreach (array_slice($all[0], 0, 10) as $img) {
            if (
                preg_match('~\ssrc=["\']([^"\']+)~i', $img, $m) &&
                !preg_match('~\b(width|height)=["\']?[0-3]\b~i', $img) && // those only count readers
                !preg_match('~emoji|gravatar|feedburner|doubleclick|pixel|/stats~i', $m[1])
            ) {
                $first = html_entity_decode($m[1], ENT_QUOTES | ENT_HTML5, 'UTF-8');
                break;
            }
        }
    }
    return picture_address($first ?? ($found['itunes:image'] ?? ''), $url);
}

/** The picture that a page gives for when it is shared. */
function page_picture(string $html, string $url): string
{
    preg_match_all('~<meta\b[^>]*>~i', substr($html, 0, 500000), $all);
    foreach ($all[0] as $meta) {
        if (
            preg_match('~(?:property|name)=["\']?(?:og:image(?::secure_url|:url)?|twitter:image)["\'\s]~i', $meta) &&
            preg_match('~content=(?|"([^"]+)|\'([^\']+))~i', $meta, $m)
        ) {
            return picture_address(html_entity_decode($m[1], ENT_QUOTES | ENT_HTML5, 'UTF-8'), $url);
        }
    }
    return '';
}

function picture_address(string $to, string $base): string
{
    $to = trim($to);
    $to = $to === '' ? '' : str_replace(' ', '%20', web_join($base, $to));
    return strlen($to) <= 1000 && preg_match('~\Ahttps?://[^\s"<>]+\z~i', $to) ? $to : '';
}

/** Only real pictures, by how they start. An SVG could carry a script, so it does not count. */
function picture_type(string $data): string
{
    return match (true) {
        str_starts_with($data, "\xFF\xD8\xFF") => 'image/jpeg',
        str_starts_with($data, "\x89PNG\r\n\x1a\n") => 'image/png',
        str_starts_with($data, 'GIF8') => 'image/gif',
        str_starts_with($data, 'RIFF') && substr($data, 8, 4) === 'WEBP' => 'image/webp',
        in_array(substr($data, 4, 8), ['ftypavif', 'ftypavis'], true) => 'image/avif',
        default => '',
    };
}

/** Shows the picture of one item. When its feed named none, the page of the item is asked, once. */
function news_picture(int $id): never
{
    $n = q('SELECT pic, link FROM news WHERE id = ?', [$id])[0] ?? null;
    $pic = $n['pic'] ?? PIC_NONE;
    $data = '';
    try {
        if ($pic === '') {
            [$html, $at] = web_get($n['link']);
            $pic = page_picture($html, $at) ?: PIC_NONE;
        }
        if ($pic !== PIC_NONE) {
            $data = web_get($pic, 'image/avif,image/webp,image/png,image/jpeg,image/gif', PIC_MAX)[0];
        }
    } catch (RuntimeException) {
        $pic = PIC_NONE;
    }
    $type = strlen($data) < PIC_MAX ? picture_type($data) : '';
    if ($n && ($type === '' || $pic !== $n['pic'])) {
        q('UPDATE news SET pic = ? WHERE id = ?', [$type === '' ? PIC_NONE : $pic, $id]);
    }
    abort_unless($type !== '', 404, 'No picture');
    header("Content-Security-Policy: default-src 'none'; sandbox");
    header("Content-Type: $type");
    header('Cache-Control: private, max-age=2592000, immutable');
    echo $data;
    exit();
}
