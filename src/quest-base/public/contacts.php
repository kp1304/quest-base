<?php
// Contacts from all your phones and accounts, together in one place. See web/src/lib/contacts.ts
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

/** All cards in an answer, without pictures, which are large and not used. Half an answer is refused, or people would seem to be gone. */
function contacts_cards($h, array $head): string
{
    $text = '';
    $skip = false;
    $got = 0;
    while (($l = fgets($h)) !== false) {
        $got += strlen($l);
        if ($l[0] !== ' ' && $l[0] !== "\t") {
            $skip = (bool) preg_match('/\A(?:[\w-]+\.)?(?:PHOTO|LOGO|SOUND|KEY)[;:]/i', $l);
        }
        if (!$skip) {
            $text .= $l;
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

function contacts_op(array $in): void
{
    switch ($in['op'] ?? '') {
        case 'contacts':
            $all = [];
            foreach (q('SELECT id, data FROM contacts') as $r) {
                $all[$r['id']] = json_decode($r['data']);
            }
            out(200, (object) $all);

        case 'contacts_change': // a merge saves one and drops the others, so it happens completely or not at all
            $save = is_array($in['save'] ?? null) ? $in['save'] : [];
            $drop = is_array($in['drop'] ?? null) ? $in['drop'] : [];
            foreach ([...array_keys($save), ...$drop] as $id) {
                abort_unless(is_scalar($id) && preg_match('/\A[\w-]{1,60}\z/', (string) $id), 422, 'Bad contact');
            }
            db()->exec('BEGIN IMMEDIATE'); // waits its turn before reading, so another writer cannot get in between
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
            db()->exec('COMMIT');
            out(200, ['ok' => true]);

        case 'contacts_follow': // how it follows Nextcloud, and switching that on or off
            if (is_bool($in['on'] ?? null)) {
                setting(
                    nc_name('contacts_follow'),
                    json_encode(['on' => $in['on'], 'try' => 0] + contacts_state(side())),
                );
            }
            out(200, contacts_state(side()));

        case 'contacts_followed': // the page has saved what it read, or could not
            $e = is_string($in['error'] ?? null) ? mb_substr($in['error'], 0, 200) : '';
            setting(
                nc_name('contacts_follow'),
                json_encode(['trouble' => $e] + ($e === '' ? ['at' => time()] : []) + contacts_state(side())),
            );
            out(200, ['ok' => true]);

        case 'contacts_nc': // every address book in your Nextcloud, as vCard text
            $a = nc_need();
            if (($in['due'] ?? false) === true) {
                // two open pages do not both do it
                db()->exec('BEGIN IMMEDIATE');
                $mine = in_array(side(), contacts_due(), true);
                if ($mine) {
                    setting(nc_name('contacts_follow'), json_encode(['try' => time()] + contacts_state(side())));
                }
                db()->exec('COMMIT');
                if (!$mine) {
                    out(200, ['skip' => true]);
                }
            }
            try {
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
                    $text .= contacts_cards($h, $head) . "\r\n";
                }
                out(200, ['text' => $text]);
            } catch (RuntimeException $x) {
                abort(502, $x->getMessage());
            }
    }
}
