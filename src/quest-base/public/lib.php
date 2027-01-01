<?php
// Loads what every page shares. Each file below is about one subject.
// This file keeps its name, because the installer and the checks on a standby ask for it.
declare(strict_types=1);

// The base: answers, the database, requests to other servers, encryption and signing in.
require_once __DIR__ . '/http.php';
require_once __DIR__ . '/database.php';
require_once __DIR__ . '/tables.php';
require_once __DIR__ . '/web.php';
require_once __DIR__ . '/secrets.php';
require_once __DIR__ . '/login.php';
require_once __DIR__ . '/sessions.php';

// The subjects.
require_once __DIR__ . '/items.php';
require_once __DIR__ . '/computers.php';
require_once __DIR__ . '/drives.php';
require_once __DIR__ . '/news.php';
require_once __DIR__ . '/newsfind.php';
require_once __DIR__ . '/clouds.php';
require_once __DIR__ . '/oauth.php';
require_once __DIR__ . '/grab.php';
require_once __DIR__ . '/push.php';
