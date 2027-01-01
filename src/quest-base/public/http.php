<?php
// Reading a question and sending an answer. Everything here is small and used everywhere.
declare(strict_types=1);

const OK = ['ok' => true];

function out(int $code, mixed $body): never
{
    // Cloudflare puts a page of its own in place of a 502 or 504, and then the reason would be lost.
    http_response_code($code === 502 || $code === 504 ? 500 : $code);
    header('Content-Type: application/json');
    header('Cache-Control: no-store');
    header('X-Quest-Version: ' . (int) @file_get_contents(__DIR__ . '/../VERSION')); // so an open page notices an update
    echo json_encode($body, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit();
}

/** Stops with an error that the page shows as it is. Works like abort() in Laravel. */
function abort(int $code, string $message): never
{
    out($code, ['error' => $message]);
}

function abort_if(mixed $bad, int $code, string $message): void
{
    if ($bad) {
        abort($code, $message);
    }
}

function abort_unless(mixed $ok, int $code, string $message): void
{
    if (!$ok) {
        abort($code, $message);
    }
}

/** What was sent, as it is, cut off at a number of bytes. */
function raw_body(int $max): string
{
    return (string) file_get_contents('php://input', false, null, 0, $max);
}

/** What was sent as JSON, like $request->all() in Laravel. */
function body(int $max): array
{
    $raw = raw_body($max + 1);
    abort_if(strlen($raw) > $max, 413, 'Too large');
    $j = json_decode($raw, true, 32);
    return is_array($j) ? $j : abort(400, 'Not valid JSON');
}

/** One text from a question. Strangers can send anything, so a list or a number counts as empty. */
function text_in(array $in, string $key): string
{
    return is_string($in[$key] ?? null) ? $in[$key] : '';
}

/** The same without spaces around it, and not longer than $max letters. */
function line_in(array $in, string $key, int $max = 2000): string
{
    return mb_substr(trim(text_in($in, $key)), 0, $max);
}

/** A whole number, or 0 when it is anything else. */
function int_in(array $in, string $key): int
{
    return is_int($in[$key] ?? null) ? $in[$key] : 0;
}

/** Does this after the answer was sent, so nobody waits for it. Like dispatchAfterResponse() in Laravel. */
function after_answer(callable $work): void
{
    register_shutdown_function(function () use ($work) {
        if (function_exists('fastcgi_finish_request')) {
            fastcgi_finish_request();
        }
        $work();
    });
}

/**
 * Personal or work: the side a question is about. The page sends it with every question, api.php and
 * files.php set it once, and everything after that only reads it.
 */
function side(?string $set = null): string
{
    static $side = 'personal';
    if ($set !== null) {
        $side = $set === 'work' ? 'work' : 'personal';
    }
    return $side;
}
