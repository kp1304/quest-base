<?php
// Contacts from all your phones and accounts, together in one place. See web/src/lib/contacts/
// for how files are read and duplicates are found; this only keeps them.
declare(strict_types=1);

/** How this side follows its Nextcloud. A work side that is a folder of the personal one has no contacts of its own. */
function contacts_state(string $side): array
{
    $a = json_decode((string) setting(nc_name('nextcloud', $side)), true);
    $s = json_decode((string) setting(nc_name('contacts_follow', $side)), true) ?: [];
    return [
        'can' => isset($a['pass']) && !($a['shared'] ?? false),
        'on' => ($s['on'] ?? true) === true,
        'at' => (int) ($s['at'] ?? 0),
        'try' => (int) ($s['try'] ?? 0),
        'trouble' => (string) ($s['trouble'] ?? ''),
    ];
}

/** The sides whose Nextcloud was not read for a day. The open page then does it, because it knows how to read cards. */
function contacts_due(): array
{
    return array_values(
        array_filter(['personal', 'work'], function ($side) {
            $s = contacts_state($side);
            return $s['can'] && $s['on'] && $s['at'] < time() - 86400 && $s['try'] < time() - 3600;
        }),
    );
}

/** All cards in an answer. Pictures are large, so each is put aside and only its number stays. Half an answer is refused, or people would seem to be gone. */
function contacts_cards($h, array $head, array &$photos): string
{
    $text = '';
    $skip = false;
    $photo = ''; // the picture that is being read
    $got = 0;
    while (($l = fgets($h)) !== false) {
        $got += strlen($l);
        if ($l[0] !== ' ' && $l[0] !== "\t") {
            $text .= contact_photo_aside($photo, $photos);
            $photo = '';
            $skip = preg_match('/\A(?:[\w-]+\.)?(PHOTO|LOGO|SOUND|KEY)[;:]/i', $l, $m) ? strtoupper($m[1]) : false;
        }
        if (!$skip) {
            $text .= $l;
        } elseif ($skip === 'PHOTO' && strlen($photo) < 16777216) {
            $photo .= trim($l);
        }
        if (strlen($text) > 16777216) {
            throw new RuntimeException('There are too many contacts in Nextcloud to read');
        }
    }
    $cut =
        stream_get_meta_data($h)['timed_out'] ||
        (isset($head['content-length']) && !isset($head['content-encoding']) && $got < (int) $head['content-length']);
    fclose($h);
    if ($cut || preg_match_all('/^BEGIN:VCARD/mi', $text) !== preg_match_all('/^END:VCARD/mi', $text)) {
        throw new RuntimeException('Nextcloud stopped in the middle of the contacts');
    }
    return $text;
}

function contacts(array $in): object
{
    $all = [];
    foreach (q('SELECT id, data FROM contacts') as $r) {
        $all[$r['id']] = json_decode($r['data']);
    }
    return (object) $all;
}

/** A merge saves one and drops the others, so it happens completely or not at all. */
function contacts_change(array $in): array
{
    $save = is_array($in['save'] ?? null) ? $in['save'] : [];
    $drop = is_array($in['drop'] ?? null) ? $in['drop'] : [];
    foreach ([...array_keys($save), ...$drop] as $id) {
        abort_unless(is_scalar($id) && preg_match('/\A[\w-]{1,60}\z/', (string) $id), 422, 'Bad contact');
    }
    transaction(function () use ($save, $drop) {
        foreach ($save as $id => $c) {
            abort_unless(is_array($c) && is_string($c['name'] ?? null), 422, 'A contact needs a name');
            q('INSERT INTO contacts VALUES (?, ?) ON CONFLICT(id) DO UPDATE SET data = excluded.data', [
                (string) $id,
                json_encode($c, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE),
            ]);
        }
        foreach ($drop as $id) {
            q('DELETE FROM contacts WHERE id = ?', [(string) $id]);
        }
    });
    return OK;
}

/** How it follows Nextcloud, and switching that on or off. */
function contacts_follow(array $in): array
{
    if (is_bool($in['on'] ?? null)) {
        setting(nc_name('contacts_follow'), json_encode(['on' => $in['on'], 'try' => 0] + contacts_state(side())));
    }
    return contacts_state(side());
}

/** The page has saved what it read, or could not. */
function contacts_followed(array $in): array
{
    $e = mb_substr(text_in($in, 'error'), 0, 200);
    setting(
        nc_name('contacts_follow'),
        json_encode(['trouble' => $e] + ($e === '' ? ['at' => time()] : []) + contacts_state(side())),
    );
    contact_photos_clean();
    return OK;
}

/** Every address book in your Nextcloud, as vCard text. */
function contacts_nc(array $in): array
{
    $a = nc_need();
    if (($in['due'] ?? false) === true) {
        // two open pages do not both do it
        $mine = false;
        transaction(function () use (&$mine) {
            $mine = in_array(side(), contacts_due(), true);
            if ($mine) {
                setting(nc_name('contacts_follow'), json_encode(['try' => time()] + contacts_state(side())));
            }
        });
        if (!$mine) {
            return ['skip' => true];
        }
    }
    [$status, , $h] = nc_dav(
        $a,
        'PROPFIND',
        '/',
        ['Depth: 1', 'Content-Type: application/xml'],
        '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>',
        'addressbooks/users',
    );
    $xml = web_text($h);
    nc_ok($status, 'open the contacts');
    $text = '';
    $photos = [];
    foreach (array_slice(explode('<d:response>', $xml), 1) as $r) {
        // The list of everybody who uses that Nextcloud is not an address book of yours.
        if (
            !str_contains($r, 'addressbook/>') ||
            !preg_match('~<d:href>[^<]*/([^/<]+)/</d:href>~', $r, $m) ||
            str_starts_with($m[1], 'z-')
        ) {
            continue;
        }
        [$status, $head, $h] = nc_dav($a, 'GET', "/{$m[1]}?export", [], null, 'addressbooks/users');
        nc_ok($status, 'read the contacts');
        $text .= contacts_cards($h, $head, $photos) . "\r\n";
    }
    return ['text' => $text, 'photos' => array_values(array_unique($photos))];
}
