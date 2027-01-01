<?php
// The computers that are connected.
declare(strict_types=1);

/** What a command that connects a computer or phone needs to get here, and where its updates come from. */
function for_command(): array
{
    $clean = fn(string $k) => preg_replace('/[^\w.\-]/', '', (string) getenv($k));
    $repo = (string) getenv('QUEST_REPO');
    return [
        'updates' => preg_match('~\A[\w.-]+/[\w.-]+\z~', $repo) ? $repo : '',
        'cfId' => $clean('CF_SERVICE_ID'),
        'cfSecret' => $clean('CF_SERVICE_SECRET'),
    ];
}
