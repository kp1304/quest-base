<?php
// Your things: gear, quests, upkeep, services and keys. Each is a piece of JSON, and the page decides
// what is in it. See web/src/lib/model/clean.ts.
declare(strict_types=1);

const ITEM_TYPES = ['asset', 'upkeep', 'quest', 'service', 'key', 'place', 'app'];

function all_items(): object
{
    $items = [];
    foreach (q('SELECT id, data FROM items') as $row) {
        $items[$row['id']] = json_decode($row['data']);
    }
    return (object) $items; // an empty list would be [] in JSON, and the page expects {}
}

function save(string $id, array $data): void
{
    q(
        'INSERT INTO items
            VALUES (?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET data = excluded.data, updated_at = excluded.updated_at',
        [$id, json_encode($data, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE), gmdate('c')],
    );
}

/** Saves one, or deletes it when its data is null. */
function save_item(array $in): array
{
    $id = $in['id'] ?? null;
    if (!is_string($id) || !preg_match('/\A[\w-]{1,80}\z/', $id) || !array_key_exists('data', $in)) {
        abort(422, 'Needs an id and data');
    }
    $data = $in['data'];
    if ($data === null) {
        q('DELETE FROM items WHERE id = ?', [$id]);
        return OK;
    }
    abort_unless(is_array($data) && in_array($data['t'] ?? '', ITEM_TYPES, true), 422, 'Unknown item type');
    save($id, $data);
    return OK;
}
