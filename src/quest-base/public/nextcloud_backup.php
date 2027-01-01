<?php
// A copy of the data in your own Nextcloud, once a day.
declare(strict_types=1);

const NC_BACKUPS = '/Quest base backups';

/** Sends the database to Nextcloud. Sign-ins and this login are taken out of the copy first, and so are
 *  the lists of files on your drives: they are large, and the drives still have them. */
function nc_send_copy(array $a): void
{
    $file = dirname(db_file()) . '/to-nextcloud.sqlite';
    @unlink($file);
    try {
        db()->exec('VACUUM INTO ' . db()->quote($file));
        $copy = new PDO('sqlite:' . $file);
        $copy->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
        $copy->exec(
            "DELETE FROM sessions; DELETE
                FROM pair_codes; DELETE
                FROM settings
                WHERE name LIKE 'nextcloud%'; DELETE
                FROM drive_files; DELETE
                FROM drive_dirs; DELETE
                FROM listings; UPDATE clouds
                SET pass = ''; UPDATE drives
                SET listing = 0, listed_at = 0; VACUUM",
        );
        $copy = null;
        fclose(nc_dav($a, 'MKCOL', nc_path(NC_BACKUPS))[2]);
        $to = nc_path(NC_BACKUPS . '/quest-' . gmdate('Y-m-d') . '.sqlite');
        $size = (int) filesize($file);
        $in = fopen($file, 'rb');
        if ($size <= NC_CHUNK) {
            [$status, , $h] = nc_dav($a, 'PUT', $to, [], (string) stream_get_contents($in));
            fclose($h);
        } else {
            $dir = '/quest-' . bin2hex(random_bytes(8));
            $dest = nc_dest($a, $to);
            fclose(nc_dav($a, 'MKCOL', $dir, [$dest], null, 'uploads')[2]);
            for ($n = 1; !feof($in) && ($part = stream_get_contents($in, NC_CHUNK)) !== '' && $part !== false; $n++) {
                [$status, , $h] = nc_dav(
                    $a,
                    'PUT',
                    sprintf('%s/%05d', $dir, $n),
                    [$dest, "OC-Total-Length: $size"],
                    $part,
                    'uploads',
                );
                fclose($h);
                if ($status >= 300) {
                    throw new RuntimeException("Nextcloud answered $status");
                }
            }
            [$status, , $h] = nc_dav(
                $a,
                'MOVE',
                "$dir/.file",
                [$dest, 'Overwrite: T', "OC-Total-Length: $size"],
                null,
                'uploads',
                250,
            );
            fclose($h);
        }
        fclose($in);
        if ($status < 200 || $status >= 300) {
            throw new RuntimeException(
                $status === 507
                    ? 'Nextcloud is full'
                    : ($status === 401
                        ? 'Nextcloud no longer accepts this login'
                        : "Nextcloud answered $status"),
            );
        }
        // Keep the last 14 days, and the first copy of each month.
        [$status, , $h] = nc_dav($a, 'PROPFIND', nc_path(NC_BACKUPS), ['Depth: 1']);
        preg_match_all('~quest-(\d{4}-\d\d)-(\d\d)\.sqlite</d:href>~', web_text($h), $m, PREG_SET_ORDER);
        sort($m);
        $month = [];
        foreach ($m as [, $ym, $d]) {
            if (isset($month[$ym]) && "$ym-$d" < gmdate('Y-m-d', time() - 14 * 86400)) {
                fclose(nc_dav($a, 'DELETE', nc_path(NC_BACKUPS . "/quest-$ym-$d.sqlite"))[2]);
            }
            $month[$ym] ??= $d;
        }
    } finally {
        @unlink($file);
    }
}

/** Once a day, after an answer was sent, so nobody waits for it. A failed one is tried again after an hour. */
function nc_backup_when_due(): void
{
    $b = json_decode((string) setting('nextcloud_backup'), true) ?: [];
    if (
        ($b['on'] ?? true) !== true ||
        ($b['try'] ?? 0) > time() - 3600 ||
        ($b['at'] ?? 0) > time() - 86400 ||
        !setting('nextcloud')
    ) {
        return;
    }
    after_answer(fn() => nc_backup_now($b));
}

function nc_backup_now(array $b): void
{
    $was = setting('nextcloud_backup');
    $b['try'] = time();
    // Only one request may start it.
    if (
        !q(
            'INSERT INTO settings
                VALUES (\'nextcloud_backup\', ?)
                ON CONFLICT(name) DO UPDATE SET value = excluded.value
                WHERE value IS ?
                RETURNING 1',
            [json_encode($b), $was],
        )
    ) {
        return;
    }
    set_time_limit(600);
    try {
        nc_send_copy(nc_account('personal') ?? throw new RuntimeException('Nextcloud is not connected'));
        $b['at'] = time();
        $b['error'] = '';
    } catch (Throwable $x) {
        $b['error'] = mb_substr($x->getMessage(), 0, 200);
    }
    setting('nextcloud_backup', json_encode($b));
}

/** Switches the daily copy on or off, or makes one now. */
function nc_backup(array $in): array
{
    abort_unless(side() === 'personal', 409, 'The daily copy goes to the personal Nextcloud');
    $b = json_decode((string) setting('nextcloud_backup'), true) ?: [];
    if (is_bool($in['on'] ?? null)) {
        setting('nextcloud_backup', json_encode(['on' => $in['on'], 'try' => 0] + $b));
    } else {
        nc_need();
        nc_backup_now($b);
    }
    return nc_state();
}
