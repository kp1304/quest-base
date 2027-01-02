<?php
// The Chat page. Each question goes in the same queue as the others, with the conversation so far, because
// Ollama remembers nothing itself. The conversation is only kept in the open page, not here.
declare(strict_types=1);

const CHAT = '#chat'; // the label of these jobs, so the page does not show them as tasks
const CHAT_MAX = 24000; // bytes of conversation that go along; the oldest messages drop off first
const CHAT_RULES = 'You are a helpful assistant in a chat with one person. Answer in the language they write in, in plain text, short unless they ask for more. You cannot run anything, open links or look things up, so never claim to. When you do not know something, say so instead of guessing.';

/** The newest messages that fit, starting with one from you. */
function chat_fit(array $messages): array
{
    $fit = [];
    $size = 0;
    foreach (array_reverse($messages) as $m) {
        $ok =
            is_array($m) &&
            in_array($m['role'] ?? '', ['user', 'assistant'], true) &&
            is_string($m['content'] ?? null) &&
            trim($m['content']) !== '';
        abort_unless($ok, 422, 'That is not a conversation');
        $size += strlen($m['content']);
        if ($size > CHAT_MAX) {
            break;
        }
        array_unshift($fit, ['role' => $m['role'], 'content' => $m['content']]);
    }
    while ($fit && $fit[0]['role'] !== 'user') {
        array_shift($fit);
    }
    return $fit;
}

/** Puts your message in the queue, and says under which number the answer comes. */
function chat(array $in): array
{
    $host = text_in($in, 'host');
    $model = text_in($in, 'model');
    $messages = is_array($in['messages'] ?? null) ? $in['messages'] : [];
    abort_unless(ai_on(), 422, 'Your AI is switched off. You can switch it on under Settings');
    abort_unless(in_array($model, ai_models($host), true), 422, 'That model is not on that computer');
    abort_unless((end($messages)['role'] ?? '') === 'user', 422, 'Type a message first');
    $fit = chat_fit($messages);
    abort_unless($fit, 422, 'That message is too long for your AI');
    // Answers that nobody came back for, because the page was closed.
    q("DELETE FROM jobs WHERE label = ? AND status IN ('done', 'error') AND started_at < ?", [CHAT, time() - 3600]);
    abort_unless(
        q("SELECT COUNT(*) AS n FROM jobs WHERE status IN ('queued', 'running') AND kind = ''")[0]['n'] < 20,
        422,
        'Your AI still has 20 tasks to do. Wait for those first',
    );
    return q('INSERT INTO jobs (host, model, label, request) VALUES (?, ?, ?, ?) RETURNING id', [
        $host,
        $model,
        CHAT,
        ai_request($model, '', null, 16384, 4000, chat: $fit),
    ])[0];
}

/** How far it is, and the answer once it is there. That is handed out once and then gone from here. */
function chat_answer(array $in): array
{
    $id = int_in($in, 'id');
    $done = q(
        "DELETE FROM jobs WHERE id = ? AND label = ? AND status IN ('done', 'error') RETURNING status, content, error",
        [$id, CHAT],
    );
    return $done[0] ??
        (q('SELECT status FROM jobs WHERE id = ? AND label = ?', [$id, CHAT])[0] ?? ['status' => 'gone']);
}
