<?php
// The events in your Nextcloud calendars, for the dashboard. It only reads them, and keeps nothing.
declare(strict_types=1);

const CALDAV = 'xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:a="http://apple.com/ns/ical/"';

/** One question to your calendars. Returns the answers in it, one per calendar or event. */
function cal_ask(array $a, string $method, string $path, string $body): array
{
    // The header also gives the calendars of others that you follow, such as holidays.
    [$status, $head, $h] = nc_dav(
        $a,
        $method,
        $path,
        ['Depth: 1', 'Content-Type: application/xml', 'X-NC-CalDAV-Webcal-Caching: On'],
        '<?xml version="1.0"?>' . $body,
        'calendars',
        20,
    );
    $xml = web_text($h);
    nc_ok($status, 'read the calendar');
    if (!str_contains($xml, '</d:multistatus>')) {
        throw new RuntimeException('Nextcloud stopped in the middle of the calendar');
    }
    return array_slice(explode('<d:response>', $xml), 1);
}

function cal_text(string $s): string
{
    return html_entity_decode($s, ENT_QUOTES | ENT_XML1, 'UTF-8');
}

/** A moment in a calendar: a day as 2026-12-31, or a time in Unix seconds. */
function cal_when(string $params, string $v): string|int|null
{
    if (preg_match('/\A(\d{4})(\d\d)(\d\d)\z/', $v, $m)) {
        return "$m[1]-$m[2]-$m[3]";
    }
    if (!preg_match('/\A\d{8}T\d{6}(Z?)\z/', $v, $m)) {
        return null;
    }
    // Nextcloud answers in UTC. Another time zone is only there when it did not work the event out.
    try {
        $zone = new DateTimeZone($m[1] === '' && preg_match('/TZID="?([^";]+)/i', $params, $z) ? $z[1] : 'UTC');
    } catch (Exception) {
        $zone = new DateTimeZone('UTC');
    }
    return (DateTimeImmutable::createFromFormat('Ymd\THis', rtrim($v, 'Z'), $zone) ?: null)?->getTimestamp();
}

/** The events in one piece of iCalendar text. The last day of an event counts as part of it. */
function cal_events(string $ics): array
{
    $list = [];
    $e = null;
    $in = ''; // alarms inside an event have lines with the same names
    foreach (preg_split('/\r\n|\n|\r/', (string) preg_replace('/(\r\n|\n|\r)[ \t]/', '', $ics)) as $l) {
        if (!preg_match('/\A([\w-]+)((?:;(?:"[^"]*"|[^":])*)?):(.*)\z/s', $l, $m)) {
            continue;
        }
        [, $name, $params, $v] = $m;
        $name = strtoupper($name);
        if ($name === 'BEGIN' && $e === null) {
            $e = strtoupper($v) === 'VEVENT' ? [] : null;
        } elseif ($name === 'BEGIN') {
            $in = $in ?: strtoupper($v);
        } elseif ($name === 'END' && $in !== '') {
            $in = strtoupper($v) === $in ? '' : $in;
        } elseif ($name === 'END' && $e !== null) {
            $from = $e['DTSTART'] ?? null;
            if ($from !== null && ($e['STATUS'] ?? '') !== 'CANCELLED') {
                $to = $e['DTEND'] ?? null;
                if ($to === null && isset($e['DURATION'])) {
                    try {
                        $at = (new DateTimeImmutable(is_int($from) ? "@$from" : "$from UTC"))->add(
                            new DateInterval($e['DURATION']),
                        );
                        $to = is_int($from) ? $at->getTimestamp() : $at->format('Y-m-d');
                    } catch (Exception) {
                    }
                }
                if (is_string($from)) {
                    // a whole day ends at the start of the next one
                    $to = is_string($to) && $to > $from ? date('Y-m-d', strtotime("$to 12:00 -1 day")) : $from;
                }
                $list[] = [
                    'name' => $e['SUMMARY'] ?? '',
                    'place' => $e['LOCATION'] ?? '',
                    'from' => $from,
                    'to' => gettype($to) === gettype($from) && $to >= $from ? $to : $from,
                ];
            }
            $e = null;
        } elseif ($e !== null && $in === '') {
            if ($name === 'DTSTART' || $name === 'DTEND') {
                $e[$name] = cal_when($params, $v);
            } elseif ($name === 'SUMMARY' || $name === 'LOCATION') {
                $e[$name] = mb_substr(
                    trim(
                        (string) preg_replace_callback(
                            '/\\\\(.)/su',
                            fn($x) => strtolower($x[1]) === 'n' ? ' ' : $x[1],
                            $v,
                        ),
                    ),
                    0,
                    300,
                );
            } elseif ($name === 'STATUS' || $name === 'DURATION') {
                $e[$name] = strtoupper(trim($v));
            }
        }
    }
    return $list;
}

function calendar_op(array $in): void
{
    if (($in['op'] ?? '') !== 'calendar') {
        return;
    }
    $a = nc_account();
    // A work side that is a folder of the personal Nextcloud has no calendars of its own.
    if (!($a && !($a['shared'] ?? false))) {
        out(200, ['on' => false, 'shared' => (bool) $a]);
    }
    $a = nc_need();
    $from = (int) ($in['from'] ?? 0);
    $to = (int) ($in['to'] ?? 0);
    abort_unless($from > 0 && $to > $from && $to - $from <= 62 * 86400, 422, 'Needs a few weeks');
    $range = 'start="' . gmdate('Ymd\THis\Z', $from) . '" end="' . gmdate('Ymd\THis\Z', $to) . '"';
    try {
        $events = $calendars = [];
        foreach (
            cal_ask(
                $a,
                'PROPFIND',
                '/',
                '<d:propfind ' .
                    CALDAV .
                    '><d:prop><d:resourcetype/><d:displayname/><a:calendar-color/></d:prop></d:propfind>',
            )
            as $r
        ) {
            $kind = preg_match('~<d:resourcetype>(.*?)</d:resourcetype>~s', $r, $m) ? $m[1] : '';
            if (
                !preg_match('~<(?:\w+:)?(?:calendar|subscribed)(?: [^>]*)?/>~', $kind) ||
                !preg_match('~<d:href>[^<]*/([^/<]+)/</d:href>~', $r, $m)
            ) {
                continue;
            }
            $path = $m[1]; // still encoded, as Nextcloud wrote it
            $name = preg_match('~<d:displayname>([^<]*)</d:displayname>~', $r, $m)
                ? cal_text($m[1])
                : rawurldecode($path);
            $n = count($calendars);
            $calendars[] = [
                'name' => $name,
                'colour' => preg_match('~calendar-color[^>]*>(#[0-9a-f]{6})~i', $r, $m) ? $m[1] : '',
            ];
            // Nextcloud works out events that repeat, and leaves out the times that were removed.
            foreach (
                cal_ask(
                    $a,
                    'REPORT',
                    "/$path/",
                    '<c:calendar-query ' .
                        CALDAV .
                        "><d:prop><c:calendar-data><c:expand $range/></c:calendar-data></d:prop><c:filter><c:comp-filter name=\"VCALENDAR\"><c:comp-filter name=\"VEVENT\"><c:time-range $range/></c:comp-filter></c:comp-filter></c:filter></c:calendar-query>",
                )
                as $x
            ) {
                if (preg_match('~calendar-data[^>]*>([^<]*)<~', $x, $m)) {
                    foreach (cal_events(cal_text($m[1])) as $e) {
                        $events[] = $e + ['cal' => $n];
                    }
                }
            }
        }
        out(200, [
            'on' => true,
            'base' => $a['base'],
            'user' => $a['user'],
            'calendars' => $calendars,
            'events' => array_slice($events, 0, 2000),
        ]);
    } catch (RuntimeException $x) {
        abort(502, $x->getMessage());
    }
}
