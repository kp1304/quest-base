<?php
// Your things: gear, quests, upkeep, services and keys. The page decides what is in them.
declare(strict_types=1);

function save(string $id, array $data): void
{
    q(
        'INSERT INTO items VALUES (?, ?, ?) ON CONFLICT(id) DO UPDATE SET data = excluded.data, updated_at = excluded.updated_at',
        [$id, json_encode($data, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE), gmdate('c')],
    );
}
