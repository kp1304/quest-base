<?php
// The SQLite database. Its tables are in tables.php.
declare(strict_types=1);

function db_file(): string
{
    return getenv('QUEST_DB') ?: '/data/quest.sqlite';
}

/** The connection, opened once per request. New tables and columns are added at the same time. */
function db(): PDO
{
    static $pdo = null;
    if ($pdo) {
        return $pdo;
    }
    $pdo = new PDO('sqlite:' . db_file());
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
    $pdo->exec('PRAGMA busy_timeout=20000'); // wait for another writer instead of giving up
    make_tables($pdo);
    return $pdo;
}

/** Runs one statement and returns its rows. */
function q(string $sql, array $args = []): array
{
    $st = db()->prepare($sql);
    $st->execute($args);
    return $st->fetchAll();
}

/**
 * All of it or nothing, like DB::transaction() in Laravel. IMMEDIATE takes the write lock before the
 * first read, so another writer cannot get in between.
 */
function transaction(callable $work): void
{
    db()->exec('BEGIN IMMEDIATE');
    try {
        $work();
        db()->exec('COMMIT');
    } catch (Throwable $x) {
        db()->exec('ROLLBACK');
        throw $x;
    }
}

function setting(string $name, ?string $value = null): ?string
{
    if ($value !== null) {
        q('INSERT INTO settings VALUES (?, ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value', [$name, $value]);
        return $value;
    }
    return q('SELECT value FROM settings WHERE name = ?', [$name])[0]['value'] ?? null;
}
