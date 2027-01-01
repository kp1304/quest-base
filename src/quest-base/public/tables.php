<?php
// Every table, like the migrations of a Laravel app, but in one file and run each time the database is
// opened. That takes about a millisecond. To change a table, add a line to its add_columns(): a new
// install makes the table as it was first, and then gets the same columns as the others.
declare(strict_types=1);

/** Adds the columns that are not there yet, such as "seen_at INTEGER NOT NULL DEFAULT 0". */
function add_columns(PDO $pdo, string $table, array $columns): void
{
    $have = array_column($pdo->query("PRAGMA table_info($table)")->fetchAll(PDO::FETCH_ASSOC), 'name');
    foreach ($columns as $c) {
        if (!in_array(strtok($c, ' '), $have, true)) {
            $pdo->exec("ALTER TABLE $table ADD COLUMN $c");
        }
    }
}

/** All times are Unix seconds, and all days are written as yyyy-mm-dd. */
function make_tables(PDO $pdo): void
{
    item_tables($pdo);
    login_tables($pdo);
    computer_tables($pdo);
    day_tables($pdo);
    drive_tables($pdo);
    news_tables($pdo);
    other_tables($pdo);
}

/** Your things: gear, quests, upkeep, services and keys, each as JSON. */
function item_tables(PDO $pdo): void
{
    $pdo->exec('CREATE TABLE IF NOT EXISTS items (
        id TEXT PRIMARY KEY,
        data TEXT NOT NULL,
        updated_at TEXT NOT NULL
    )');
    $pdo->exec('CREATE TABLE IF NOT EXISTS settings (name TEXT PRIMARY KEY, value TEXT NOT NULL)');
}

/** Signing in. */
function login_tables(PDO $pdo): void
{
    $pdo->exec('CREATE TABLE IF NOT EXISTS sessions (
        token_hash TEXT PRIMARY KEY,
        created_at INTEGER NOT NULL,
        expires_at INTEGER NOT NULL,
        stay INTEGER NOT NULL
    )');
    add_columns($pdo, 'sessions', [
        "name TEXT NOT NULL DEFAULT ''",
        "device TEXT NOT NULL DEFAULT ''",
        "address TEXT NOT NULL DEFAULT ''",
        'seen_at INTEGER NOT NULL DEFAULT 0',
    ]);
    $pdo->exec('CREATE TABLE IF NOT EXISTS login_tries (ip TEXT NOT NULL, at INTEGER NOT NULL)');
    $pdo->exec('CREATE TABLE IF NOT EXISTS passkeys (
        id TEXT PRIMARY KEY,
        site TEXT NOT NULL,
        name TEXT NOT NULL,
        public_key TEXT NOT NULL,
        counter INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        used_at INTEGER NOT NULL
    )');
    $pdo->exec('CREATE TABLE IF NOT EXISTS used_challenges (hash TEXT PRIMARY KEY, until INTEGER NOT NULL)');
}

/** Computers and phones, and the work your own AI does on them. */
function computer_tables(PDO $pdo): void
{
    // Helpers sign in with a token; only its hash is kept here.
    $pdo->exec("CREATE TABLE IF NOT EXISTS helpers (
        host TEXT PRIMARY KEY,
        token_hash TEXT NOT NULL,
        models TEXT NOT NULL DEFAULT '[]',
        seen_at INTEGER NOT NULL DEFAULT 0,
        scanned_at INTEGER NOT NULL DEFAULT 0
    )");
    add_columns($pdo, 'helpers', [
        'version INTEGER NOT NULL DEFAULT 0',
        'paired_at INTEGER NOT NULL DEFAULT 0',
        'activity_at INTEGER NOT NULL DEFAULT 0',
        'ai_off INTEGER NOT NULL DEFAULT 0',
        'ai_open INTEGER NOT NULL DEFAULT 0',
        'ai_heat INTEGER NOT NULL DEFAULT 0',
        "ai_hold TEXT NOT NULL DEFAULT ''",
        "ai_move TEXT NOT NULL DEFAULT ''",
    ]);
    $pdo->exec('CREATE TABLE IF NOT EXISTS pair_codes (code_hash TEXT PRIMARY KEY, expires_at INTEGER NOT NULL)');
    // A phone's key can only send a scan of that phone. Only its hash is kept. An iPhone sends its model and system;
    // with termux it is an Android phone, which also sends its memory, storage and public SSH keys.
    $pdo->exec('CREATE TABLE IF NOT EXISTS phones (
        host TEXT PRIMARY KEY,
        token_hash TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        seen_at INTEGER NOT NULL DEFAULT 0
    )');
    add_columns($pdo, 'phones', ['termux INTEGER NOT NULL DEFAULT 0', 'asked_at INTEGER NOT NULL DEFAULT 0']);
    $pdo->exec("CREATE TABLE IF NOT EXISTS jobs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        host TEXT NOT NULL,
        model TEXT NOT NULL,
        label TEXT NOT NULL,
        request TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'queued',
        attempts INTEGER NOT NULL DEFAULT 0,
        started_at INTEGER,
        content TEXT,
        error TEXT
    )");
    add_columns($pdo, 'jobs', [
        "kind TEXT NOT NULL DEFAULT ''", // '' is a question of yours, anything else is background work
        'hot INTEGER NOT NULL DEFAULT 0', // how often that computer got too hot for it
    ]);
    $pdo->exec('CREATE TABLE IF NOT EXISTS ai_log (
        id INTEGER PRIMARY KEY,
        at INTEGER NOT NULL,
        host TEXT NOT NULL,
        model TEXT NOT NULL,
        kind TEXT NOT NULL,
        seconds INTEGER NOT NULL,
        result TEXT NOT NULL
    )');
}

/** My day: where you were, and what you used your computers for. */
function day_tables(PDO $pdo): void
{
    // A tracker is a phone that reports where it is. Its history stays after it is disconnected.
    $pdo->exec('CREATE TABLE IF NOT EXISTS trackers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        token_hash TEXT NOT NULL,
        paused INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        seen_at INTEGER NOT NULL DEFAULT 0
    )');
    add_columns($pdo, 'trackers', [
        "asset TEXT NOT NULL DEFAULT ''", // the phone in Gear it belongs to
    ]);
    $pdo->exec('CREATE TABLE IF NOT EXISTS places (
        device TEXT NOT NULL,
        at INTEGER NOT NULL,
        lat REAL NOT NULL,
        lon REAL NOT NULL,
        acc INTEGER,
        batt INTEGER,
        PRIMARY KEY (device, at)
    ) WITHOUT ROWID');
    $pdo->exec('CREATE INDEX IF NOT EXISTS places_at ON places (at)');
    $pdo->exec('CREATE TABLE IF NOT EXISTS activity (
        host TEXT NOT NULL,
        day TEXT NOT NULL,
        app TEXT NOT NULL,
        title TEXT NOT NULL,
        seconds INTEGER NOT NULL,
        PRIMARY KEY (day, host, app, title)
    ) WITHOUT ROWID');
    // The same per quarter of an hour, 0 to 95. Names are kept once, because they repeat a lot.
    $pdo->exec('CREATE TABLE IF NOT EXISTS activity_names (
        id INTEGER PRIMARY KEY,
        app TEXT NOT NULL,
        title TEXT NOT NULL,
        UNIQUE (app, title)
    )');
    add_columns($pdo, 'activity_names', [
        "site TEXT NOT NULL DEFAULT ''",
        "about TEXT NOT NULL DEFAULT ''",
        "grp TEXT NOT NULL DEFAULT ''",
        'tries INTEGER NOT NULL DEFAULT 0',
    ]);
    $pdo->exec('CREATE TABLE IF NOT EXISTS activity_slots (
        day TEXT NOT NULL,
        host TEXT NOT NULL,
        slot INTEGER NOT NULL,
        name INTEGER NOT NULL,
        seconds INTEGER NOT NULL,
        PRIMARY KEY (day, host, slot, name)
    ) WITHOUT ROWID');
    // My day adds up the time of every name to see how many still wait for your AI. With three years of data
    // that took a quarter of a second without this index, and a fifth of that with it.
    $pdo->exec('CREATE INDEX IF NOT EXISTS activity_slots_name ON activity_slots (name, seconds)');
    $pdo->exec("CREATE TABLE IF NOT EXISTS videos (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        channel TEXT NOT NULL DEFAULT '',
        tries INTEGER NOT NULL DEFAULT 0,
        tried_at INTEGER NOT NULL DEFAULT 0
    )");
    $pdo->exec('CREATE INDEX IF NOT EXISTS videos_title ON videos (title)');
}

/** The lists of what is on your drives. */
function drive_tables(PDO $pdo): void
{
    // What was last heard about a drive: the computer it was in, and where it was found there.
    $pdo->exec("CREATE TABLE IF NOT EXISTS drives (
        id TEXT PRIMARY KEY,
        vol TEXT NOT NULL,
        rel TEXT NOT NULL,
        name TEXT NOT NULL,
        kind TEXT NOT NULL,
        place TEXT NOT NULL DEFAULT '',
        offsite INTEGER NOT NULL DEFAULT 0,
        host TEXT NOT NULL DEFAULT '',
        mount TEXT NOT NULL DEFAULT '',
        listing INTEGER NOT NULL DEFAULT 0,
        files INTEGER NOT NULL DEFAULT 0,
        bytes INTEGER NOT NULL DEFAULT 0,
        total INTEGER NOT NULL DEFAULT 0,
        free INTEGER NOT NULL DEFAULT 0,
        seen_at INTEGER NOT NULL DEFAULT 0,
        listed_at INTEGER NOT NULL DEFAULT 0
    )");
    add_columns($pdo, 'drives', [
        "health TEXT NOT NULL DEFAULT ''", // what the disk says about its own health, as JSON
        'ignored INTEGER NOT NULL DEFAULT 0', // you removed it from the page
        "area TEXT NOT NULL DEFAULT ''",
        "media TEXT NOT NULL DEFAULT ''", // what the helper says it is made of
        "look TEXT NOT NULL DEFAULT ''", // what you chose instead
    ]);
    // A new list is written next to the old one, and takes its place only when it is complete.
    $pdo->exec('CREATE TABLE IF NOT EXISTS listings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        drive TEXT NOT NULL,
        host TEXT NOT NULL,
        started_at INTEGER NOT NULL,
        got INTEGER NOT NULL DEFAULT 0
    )');
    $pdo->exec('CREATE TABLE IF NOT EXISTS drive_dirs (
        id INTEGER PRIMARY KEY,
        listing INTEGER NOT NULL,
        parent INTEGER NOT NULL,
        path TEXT NOT NULL,
        files INTEGER NOT NULL DEFAULT 0,
        bytes INTEGER NOT NULL DEFAULT 0,
        todo INTEGER NOT NULL DEFAULT 0,
        UNIQUE (listing, path)
    )');
    $pdo->exec('CREATE INDEX IF NOT EXISTS drive_dirs_parent ON drive_dirs (listing, parent)');
    $pdo->exec('CREATE TABLE IF NOT EXISTS drive_files (
        listing INTEGER NOT NULL,
        dir INTEGER NOT NULL,
        name TEXT NOT NULL,
        size INTEGER NOT NULL,
        at INTEGER NOT NULL,
        type TEXT NOT NULL,
        PRIMARY KEY (listing, dir, name)
    ) WITHOUT ROWID');
    add_columns($pdo, 'drive_files', [
        'ghost INTEGER NOT NULL DEFAULT 0', // only a name on that disk, with its contents in a cloud
    ]);
    $pdo->exec('CREATE INDEX IF NOT EXISTS drive_files_same ON drive_files (size, name)');
    // What you said about a folder: "keep" is important, "skip" can be lost.
    $pdo->exec('CREATE TABLE IF NOT EXISTS marks (
        drive TEXT NOT NULL,
        path TEXT NOT NULL,
        level TEXT NOT NULL,
        PRIMARY KEY (drive, path)
    )');
}

/** News. */
function news_tables(PDO $pdo): void
{
    $pdo->exec("CREATE TABLE IF NOT EXISTS feeds (
        id INTEGER PRIMARY KEY,
        url TEXT NOT NULL,
        side TEXT NOT NULL,
        name TEXT NOT NULL,
        tried_at INTEGER NOT NULL DEFAULT 0,
        ok_at INTEGER NOT NULL DEFAULT 0,
        error TEXT NOT NULL DEFAULT '',
        UNIQUE (url, side)
    )");
    $pdo->exec("CREATE TABLE IF NOT EXISTS news (
        id INTEGER PRIMARY KEY,
        feed INTEGER NOT NULL,
        guid TEXT NOT NULL,
        title TEXT NOT NULL,
        link TEXT NOT NULL,
        text TEXT NOT NULL,
        at INTEGER NOT NULL,
        about TEXT NOT NULL DEFAULT '',
        score INTEGER NOT NULL DEFAULT -1,
        tries INTEGER NOT NULL DEFAULT 0,
        read INTEGER NOT NULL DEFAULT 0,
        kept INTEGER NOT NULL DEFAULT 0,
        UNIQUE (feed, guid)
    )");
    add_columns($pdo, 'news', [
        "topic TEXT NOT NULL DEFAULT ''", // which of your subjects it is about, says the AI
        "pic TEXT NOT NULL DEFAULT ''", // the address of its picture; see newspics.php
    ]);
    $pdo->exec('CREATE INDEX IF NOT EXISTS news_at ON news (at)');
    $pdo->exec('CREATE TABLE IF NOT EXISTS news_topics (
        side TEXT NOT NULL,
        topic TEXT NOT NULL,
        at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (side, topic)
    ) WITHOUT ROWID');
    add_columns($pdo, 'news_topics', [
        "words TEXT NOT NULL DEFAULT ''", // what the AI says to search for
    ]);
    $pdo->exec("CREATE TABLE IF NOT EXISTS news_sites (
        id INTEGER PRIMARY KEY,
        side TEXT NOT NULL,
        url TEXT NOT NULL,
        name TEXT NOT NULL,
        topic TEXT NOT NULL,
        about TEXT NOT NULL DEFAULT '',
        titles TEXT NOT NULL DEFAULT '',
        state INTEGER NOT NULL DEFAULT 0,
        score INTEGER NOT NULL DEFAULT -1,
        tries INTEGER NOT NULL DEFAULT 0,
        at INTEGER NOT NULL,
        UNIQUE (side, url)
    )");
}

/** Other places, contacts, videos and notifications. */
function other_tables(PDO $pdo): void
{
    $pdo->exec("CREATE TABLE IF NOT EXISTS clouds (
        id INTEGER PRIMARY KEY,
        side TEXT NOT NULL,
        name TEXT NOT NULL,
        url TEXT NOT NULL,
        login TEXT NOT NULL,
        pass TEXT NOT NULL,
        pin TEXT NOT NULL DEFAULT ''
    )");
    add_columns($pdo, 'clouds', ["kind TEXT NOT NULL DEFAULT 'dav'"]);
    $pdo->exec('CREATE TABLE IF NOT EXISTS contacts (id TEXT PRIMARY KEY, data TEXT NOT NULL)');
    // Small pictures of people. Empty when the browser could not open it, so that it is not tried every day.
    $pdo->exec('CREATE TABLE IF NOT EXISTS contact_photos (
        id TEXT PRIMARY KEY,
        at INTEGER NOT NULL,
        data BLOB NOT NULL
    )');
    $pdo->exec("CREATE TABLE IF NOT EXISTS grabs (
        id TEXT PRIMARY KEY,
        at INTEGER NOT NULL,
        sent INTEGER NOT NULL DEFAULT 0,
        size INTEGER NOT NULL DEFAULT 0,
        state TEXT NOT NULL DEFAULT 'waiting',
        error TEXT NOT NULL DEFAULT ''
    )");
    $pdo->exec("CREATE TABLE IF NOT EXISTS push (
        endpoint TEXT PRIMARY KEY,
        p256dh TEXT NOT NULL,
        auth TEXT NOT NULL,
        tz TEXT NOT NULL,
        session TEXT NOT NULL,
        ok_at INTEGER NOT NULL DEFAULT 0,
        error TEXT NOT NULL DEFAULT ''
    )");
    $pdo->exec('CREATE TABLE IF NOT EXISTS push_sent (
        endpoint TEXT NOT NULL,
        item TEXT NOT NULL,
        at INTEGER NOT NULL,
        PRIMARY KEY (endpoint, item)
    ) WITHOUT ROWID');
}
