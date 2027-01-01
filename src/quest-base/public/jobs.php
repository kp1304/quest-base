<?php
// Questions for your own AI. The page puts one in the queue, the helper on that computer takes it,
// and the page collects the answer. Jobs with a kind are background work; see sorter.php, news.php, newsfind.php and newsround.php.
declare(strict_types=1);

/** Puts a question in the queue for one computer. */
function ask(array $in): array
{
    foreach (['host', 'model', 'label', 'prompt'] as $k) {
        if (!is_string($in[$k] ?? null) || $in[$k] === '') {
            abort(422, "Needs $k");
        }
    }
    abort_unless(ai_on(), 422, 'Your AI is switched off. You can switch it on under Settings');
    abort_unless(in_array($in['model'], ai_models($in['host']), true), 422, 'That model is not on that computer');
    abort_unless(
        q("SELECT COUNT(*) AS n FROM jobs WHERE status IN ('queued', 'running') AND kind = ''")[0]['n'] < 20,
        422,
        'Your AI still has 20 tasks to do. Wait for those first',
    );
    q('INSERT INTO jobs (host, model, label, request) VALUES (?, ?, ?, ?)', [
        $in['host'],
        $in['model'],
        mb_substr($in['label'], 0, 500),
        ai_request($in['model'], $in['prompt'], $in['format'] ?? 'json', 16384, 4000),
    ]);
    return OK;
}

/** Shows a finished answer without taking it, so it can be checked first. */
function answer(array $in): array
{
    $row = q("SELECT label, content FROM jobs WHERE id = ? AND status = 'done'", [(int) ($in['id'] ?? 0)]);
    return $row[0] ?? ['gone' => true];
}

/** Hands a finished answer to exactly one open page. */
function claim(array $in): array
{
    $row = q("DELETE FROM jobs WHERE id = ? AND status IN ('done', 'error') RETURNING label, content, error", [
        (int) ($in['id'] ?? 0),
    ]);
    return $row[0] ?? ['gone' => true];
}

/** A question that is waiting or being answered: its answer is no longer wanted. */
function cancel(array $in): array
{
    q('DELETE FROM jobs WHERE id = ?', [(int) ($in['id'] ?? 0)]);
    return OK;
}

// What a helper asks.

/** The next job for that computer. Waits up to 25 seconds for something to do, so a question starts at once. */
function agent_next(string $host): never
{
    nc_backup_when_due();
    news_when_due();
    // A game is open there, or it is too hot: then it gets no AI work at all.
    $hold = in_array($_SERVER['HTTP_X_QUEST_HOLD'] ?? '', ['game', 'hot'], true) ? $_SERVER['HTTP_X_QUEST_HOLD'] : '';
    q('UPDATE helpers SET seen_at = ?, ai_hold = ? WHERE host = ?', [time(), $hold, $host]);
    // A task whose helper vanished goes back in the queue, three tries at most.
    q(
        "UPDATE jobs SET status = CASE WHEN attempts >= 3 THEN 'error' ELSE 'queued' END, error = 'The computer stopped answering'
            WHERE status = 'running' AND kind = '' AND started_at < ?",
        [time() - 660],
    );
    $free = $idle = ($_SERVER['HTTP_X_QUEST_IDLE'] ?? '') === '1'; // nobody has used it for 5 minutes, and no game runs
    for ($end = time() + 25; ; sleep(1)) {
        $job =
            $hold !== ''
                ? null
                : q(
                        "UPDATE jobs SET status = 'running', attempts = attempts + 1, started_at = ?
                            WHERE id = (SELECT id FROM jobs WHERE host = ? AND status = 'queued' ORDER BY id LIMIT 1)
                            RETURNING id, request, kind, hot",
                        [time(), $host],
                    )[0] ?? null;
        $own = ($job['kind'] ?? '') === ''; // you asked for it, so it does not wait until you are away
        if (!$job && $hold === '') {
            $job = round_next($host, true);
        }
        if (!$job && $hold === '' && find_asked()) {
            $job = find_words_next($host) ?? find_next($host);
        }
        if (!$job && $idle && $hold === '') {
            $own = false;
            $idle = false;
            $job =
                find_words_next($host) ??
                (find_next($host) ?? (round_next($host, false) ?? (news_next($host) ?? sorter_next($host))));
        }
        if ($job) {
            header('X-Quest-Do: ask');
            header('X-Quest-Job: ' . $job['id']);
            if (!$own) {
                header('X-Quest-Rest: 1'); // stops as soon as you are back
            }
            header('Content-Type: application/json');
            header('Cache-Control: no-store');
            // While you use that computer, or after it got too hot, it may use half of its processor.
            exit(
                $own && (!$free || ($job['hot'] ?? 0) > 0)
                    ? ai_gently($job['request'], (int) ($_SERVER['HTTP_X_QUEST_THREADS'] ?? 0))
                    : $job['request']
            );
        }
        if (
            q('UPDATE helpers SET scanned_at = ? WHERE host = ? AND scanned_at < ? RETURNING 1', [
                time(),
                $host,
                time() - 86400,
            ])
        ) {
            header('X-Quest-Do: scan');
            out(200, OK);
        }
        if (time() >= $end) {
            header('X-Quest-Do: wait');
            out(200, OK);
        }
    }
}

/** The raw answer from Ollama, passed on untouched by the helper. */
function agent_result(string $host): never
{
    $j = json_decode(raw_body(1048576), true);
    $content = $j['message']['content'] ?? null;
    $error = is_string($content)
        ? null
        : (is_string($j['error'] ?? null)
            ? mb_substr($j['error'], 0, 300)
            : 'Ollama did not answer');
    $job =
        q(
            "SELECT id, host, model, label, kind, started_at FROM jobs WHERE id = ? AND host = ? AND status = 'running'",
            [(int) ($_GET['job'] ?? 0), $host],
        )[0] ?? null;
    if ($job) {
        ai_note($job, $error ?? '');
    }
    $later = $_GET['later'] ?? '';
    if ($job && $job['kind'] === '' && in_array($later, ['game', 'hot'], true)) {
        // what you typed is not lost: it goes on afterwards
        q(
            "UPDATE jobs SET status = CASE WHEN hot + ? >= 3 THEN 'error' ELSE 'queued' END, error = 'That computer gets too hot with this model. Choose a smaller one', attempts = attempts - 1, hot = hot + ?
                WHERE id = ?",
            [(int) ($later === 'hot'), (int) ($later === 'hot'), $job['id']],
        );
        q('UPDATE helpers SET seen_at = ?, ai_hold = ? WHERE host = ?', [time(), $later, $host]);
        out(200, OK);
    }
    if ($job && $job['kind'] !== '') {
        q('DELETE FROM jobs WHERE id = ?', [$job['id']]);
        $done =
            [
                'news' => news_result(...),
                'sites' => find_result(...),
                'words' => find_words_result(...),
                'round_sort' => round_sort_result(...),
                'round_write' => round_write_result(...),
            ][$job['kind']] ?? sorter_result(...);
        $done($job, $error ? null : $content);
        out(200, OK);
    }
    q('UPDATE jobs SET status = ?, content = ?, error = ? WHERE id = ? AND host = ? AND status = ?', [
        $error ? 'error' : 'done',
        $error ? null : $content,
        $error,
        (int) ($_GET['job'] ?? 0),
        $host,
        'running',
    ]);
    q('UPDATE helpers SET seen_at = ? WHERE host = ?', [time(), $host]);
    out(200, OK);
}
