<?php
// Where helpers and phones call in, as agent.php?do=... A helper can fetch its own AI tasks, send answers, and
// send its own scan, app time and lists of files. It cannot read your items, and this file never sends commands.
declare(strict_types=1);
require __DIR__ . '/lib.php';

$do = (string) ($_GET['do'] ?? '');

if ($do === 'file') {
    agent_file();
}
abort_unless($_SERVER['REQUEST_METHOD'] === 'POST', 405, 'Use POST');

// Phones and new computers have no helper token. Each of these checks a key or a code of its own.
match ($do) {
    'where' => agent_where(),
    'phone_due' => agent_phone_due(),
    'phone' => agent_phone(),
    'pair' => agent_pair(),
    default => null,
};

// The rest only for a computer that is connected, and only about that computer.
$host = agent_host();
match ($do) {
    'models' => agent_models($host),
    'next' => agent_next($host),
    'result' => agent_result($host),
    'scan' => agent_scan($host),
    'quarters', 'activity' => agent_activity($host), // the first is by quarter of an hour
    'videos' => agent_videos(),
    'drive' => agent_drive($host),
    default => abort(404, 'Unknown request'),
};
