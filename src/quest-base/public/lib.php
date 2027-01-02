<?php
// Loads all the code, one file per subject. A page (api.php, agent.php, files.php, ...) only needs this one.
// Loading costs next to nothing: PHP keeps the files ready in memory.
// This file keeps its name, because the installer and the checks on a standby ask for it.
declare(strict_types=1);

// The base: questions and answers, the database, requests to other servers, encryption.
require_once __DIR__ . '/http.php';
require_once __DIR__ . '/database.php';
require_once __DIR__ . '/tables.php';
require_once __DIR__ . '/web.php';
require_once __DIR__ . '/secrets.php';

// Who may come in.
require_once __DIR__ . '/login.php';
require_once __DIR__ . '/passkey.php';
require_once __DIR__ . '/sessions.php';

// Your things, and the computers and phones that report about themselves.
require_once __DIR__ . '/items.php';
require_once __DIR__ . '/computers.php';
require_once __DIR__ . '/phones.php';

// Your own AI. Everything for it goes through ai.php.
require_once __DIR__ . '/ai.php';
require_once __DIR__ . '/jobs.php';
require_once __DIR__ . '/chat.php';
require_once __DIR__ . '/sorter.php';

// My day.
require_once __DIR__ . '/day.php';
require_once __DIR__ . '/places.php';
require_once __DIR__ . '/activity.php';
require_once __DIR__ . '/videos.php';

// News.
require_once __DIR__ . '/feeds.php';
require_once __DIR__ . '/news.php';
require_once __DIR__ . '/newsfind.php';
require_once __DIR__ . '/newsround.php';
require_once __DIR__ . '/newspics.php';

// Nextcloud, and what comes from it.
require_once __DIR__ . '/nextcloud.php';
require_once __DIR__ . '/nextcloud_files.php';
require_once __DIR__ . '/nextcloud_backup.php';
require_once __DIR__ . '/contacts.php';
require_once __DIR__ . '/contact_photos.php';
require_once __DIR__ . '/calendar.php';

// Other places with files, and the lists of what is on every drive.
require_once __DIR__ . '/clouds.php';
require_once __DIR__ . '/google_dropbox.php';
require_once __DIR__ . '/drives.php';
require_once __DIR__ . '/drive_lists.php';
require_once __DIR__ . '/drive_checks.php';
require_once __DIR__ . '/video_fetch.php';

// Notifications.
require_once __DIR__ . '/push.php';
require_once __DIR__ . '/webpush.php';
