<?php
// Checks a copy of the data on the standby: is it whole, is nothing missing, and does the login fit it?
// standby.sh runs this as the user "quest". It only prints something when the copy is not good.
declare(strict_types=1);
require '/opt/quest-base/public/lib.php';
require_once '/opt/quest-base/public/nextcloud.php';

try {
    $whole = array_column(db()->query('PRAGMA integrity_check(1)')->fetchAll(), 'integrity_check')[0] ?? '';
    if ($whole !== 'ok') {
        exit("the data is damaged: $whole");
    }
    $n = (int) q('SELECT COUNT(*) AS n FROM items')[0]['n'];
    if ($n !== (int) $argv[1]) {
        exit("it has $n items instead of $argv[1]");
    }
    // The Nextcloud login can only be opened with the login settings that belong to this data.
    if (setting('nextcloud') !== null && nc_account('personal')['pass'] ?? '' === '') {
        exit('the login settings do not fit the data');
    }
} catch (Throwable $x) {
    exit(strtr(mb_substr($x->getMessage(), 0, 200), "\r\n", '  '));
}
