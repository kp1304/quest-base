<?php
// Sends the notifications about what runs out. quest-remind.timer runs this every hour, as the user "quest".
declare(strict_types=1);
if (PHP_SAPI !== 'cli') {
    exit();
}
if (!in_array((string) getenv('QUEST_ROLE'), ['', 'live'], true)) {
    // a standby stays quiet, or you would hear everything twice
    exit("This is not the live server.\n");
}
require __DIR__ . '/../public/lib.php';
require __DIR__ . '/../public/nextcloud.php';
echo push_remind() . " sent.\n";
foreach (q("SELECT error FROM push WHERE error <> ''") as $r) {
    echo $r['error'] . ".\n";
}
