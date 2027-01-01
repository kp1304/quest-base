<?php
// Pictures of your contacts. They come from Nextcloud, from a file or from you, and the page makes them small,
// because this server may have no program for pictures. See web/src/lib/contacts/photo.ts.
declare(strict_types=1);

/** Where a picture from Nextcloud waits until the page has made it small. */
function contact_photo_file(string $id): string
{
    return dirname(db_file()) . "/contact-photos/$id";
}

function contact_photo_id(string $id): string
{
    abort_unless(preg_match('/\A[\w-]{1,60}\z/', $id), 422, 'Bad photo');
    return $id;
}

/**
 * Takes the PHOTO line of a card and returns the line that stays in its place. The number is made from the picture,
 * so another picture gets another number. In $photos come the ones that are new here.
 */
function contact_photo_aside(string $line, array &$photos): string
{
    // Only pictures that are in the card itself. One that is somewhere on the internet is not fetched.
    if (!preg_match('/\A[^:]*:(?:data:image\/[\w.+-]+;base64,)?(?=[A-Za-z0-9+\/=]{100})/i', $line, $m)) {
        return '';
    }
    $data = base64_decode(substr($line, strlen($m[0])), true);
    if ($data === false) {
        return '';
    }
    $id = 'n' . substr(sha1($data), 0, 24);
    if (!q('SELECT 1 FROM contact_photos WHERE id = ?', [$id])) {
        $file = contact_photo_file($id);
        @mkdir(dirname($file), 0700);
        if (!is_file($file) && @file_put_contents($file, $data) !== strlen($data)) {
            @unlink($file);
            throw new RuntimeException('There is no room here for the photos');
        }
        $photos[] = $id;
    }
    return "X-QUEST-PHOTO:$id\r\n";
}

/** Shows a picture, or gives the page one that is still as it came. */
function contact_photo_show(string $id, bool $raw): never
{
    contact_photo_id($id);
    header("Content-Security-Policy: default-src 'none'; sandbox");
    if ($raw) {
        $file = contact_photo_file($id);
        abort_unless(is_file($file), 404, 'No picture');
        header('Content-Type: application/octet-stream');
        header('Cache-Control: no-store');
        readfile($file);
        exit();
    }
    $data = q('SELECT data FROM contact_photos WHERE id = ?', [$id])[0]['data'] ?? '';
    abort_unless($data !== '', 404, 'No picture');
    header('Content-Type: image/jpeg');
    header('Cache-Control: private, max-age=31536000, immutable'); // another picture has another number
    echo $data;
    exit();
}

/** Keeps a small picture that the page made. */
function contact_photo(array $in): array
{
    $id = contact_photo_id(text_in($in, 'id'));
    $data = (string) base64_decode(text_in($in, 'data'), true);
    abort_unless($data === '' || str_starts_with($data, "\xFF\xD8\xFF"), 422, 'That is not a picture');
    $st = db()->prepare(
        'INSERT INTO contact_photos VALUES (?, ?, ?) ON CONFLICT(id) DO UPDATE SET at = excluded.at, data = excluded.data',
    );
    $st->bindValue(1, $id);
    $st->bindValue(2, time(), PDO::PARAM_INT);
    $st->bindValue(3, $data, PDO::PARAM_LOB);
    $st->execute();
    @unlink(contact_photo_file($id));
    return OK;
}

/** Forgets pictures that nobody has any more. New ones get a day, because their contact is saved after them. */
function contact_photos_clean(): void
{
    $used = [];
    foreach (q('SELECT data FROM contacts') as $r) {
        $c = json_decode($r['data'], true);
        foreach ([$c, ...$c['nc'] ?? []] as $x) {
            $used[$x['photo'] ?? ''] = true;
        }
    }
    foreach (q('SELECT id FROM contact_photos WHERE at < ?', [time() - 86400]) as $r) {
        if (!isset($used[$r['id']])) {
            q('DELETE FROM contact_photos WHERE id = ?', [$r['id']]);
        }
    }
    foreach (glob(contact_photo_file('*')) ?: [] as $f) {
        if (filemtime($f) < time() - 86400) {
            unlink($f);
        }
    }
}
