<?php
// Everything the page itself asks. This works like routes/api.php in Laravel: the page sends {"op": "news_keep", ...},
// and the list below says which function answers. A function gets what was sent and the session, and returns
// what the page gets as JSON. Each group is in the file with that name.
declare(strict_types=1);
require __DIR__ . '/lib.php';

// Other websites cannot send this header, so they cannot act with your login.
abort_if(($_SERVER['HTTP_X_QUEST'] ?? '') !== '1', 403, 'Missing header');

$method = $_SERVER['REQUEST_METHOD'];
$in = $method === 'POST' ? body(262144) : [];
$op = text_in($in, 'op');

// The only things a stranger may do.
if ($op === 'login') {
    login($in);
}
if ($op === 'passkey_ask') {
    out(200, ['challenge' => new_challenge('login'), 'site' => site_name()]);
}
if ($op === 'passkey_login') {
    passkey_login($in);
}

// From here on it is you.
$session = need_login();
if ($method === 'GET') {
    out(200, all_items());
}
abort_if($method !== 'POST', 405, 'Use GET or POST');
side(text_in($in, 'side'));

$routes = [
    // sessions.php and passkey.php
    'logout' => logout(...),
    'logout_all' => logout_all(...),
    'sessions' => sessions(...),
    'session_name' => session_rename(...),
    'session_off' => session_off(...),
    'passkeys' => show_passkeys(...),
    'passkey_new' => passkey_new(...),
    'passkey_add' => passkey_add(...),
    'passkey_remove' => passkey_remove(...),

    // computers.php and phones.php
    'status' => status(...),
    'pair' => pair(...),
    'scan' => scan(...),
    'disconnect' => disconnect(...),
    'phone_key' => phone_key(...),
    'phone_scan' => phone_scan(...),
    'phone_off' => phone_off(...),

    // ai.php, jobs.php, chat.php and sorter.php
    'ai' => ai_state(...),
    'ai_off' => ai_off(...),
    'ai_chat' => ai_chat(...),
    'chat' => chat(...),
    'chat_answer' => chat_answer(...),
    'ask' => ask(...),
    'answer' => answer(...),
    'claim' => claim(...),
    'cancel' => cancel(...),
    'sorter' => sorter_set(...),

    // day.php and places.php
    'day' => day(...),
    'month' => month(...),
    'day_delete' => day_delete(...),
    'everywhere' => everywhere(...),
    'places_csv' => places_csv(...),
    'track_key' => track_key(...),
    'track_link' => track_link(...),
    'track_pause' => track_pause(...),
    'track_off' => track_off(...),
    'track_delete' => track_delete(...),

    // news.php
    'news' => news(...),
    'news_set' => news_set(...),
    'news_read' => news_read(...),
    'news_keep' => news_keep(...),
    'feed_add' => feed_add(...),
    'feed_off' => feed_off(...),
    'site_no' => site_no(...),
    'site_search' => site_search(...),
    'find_now' => find_now(...),

    // newsround.php
    'round_now' => round_now(...),

    // nextcloud.php, nextcloud_files.php and nextcloud_backup.php
    'nc' => nc_state(...),
    'nc_start' => nc_start(...),
    'nc_poll' => nc_poll(...),
    'nc_off' => nc_off(...),
    'nc_same' => nc_same(...),
    'nc_list' => nc_list(...),
    'nc_mkdir' => nc_mkdir(...),
    'nc_move' => nc_move(...),
    'nc_delete' => nc_delete(...),
    'nc_backup' => nc_backup(...),

    // contacts.php, contact_photos.php and calendar.php
    'contacts' => contacts(...),
    'contacts_change' => contacts_change(...),
    'contacts_follow' => contacts_follow(...),
    'contacts_followed' => contacts_followed(...),
    'contacts_nc' => contacts_nc(...),
    'contact_photo' => contact_photo(...),
    'calendar' => calendar(...),

    // clouds.php
    'clouds' => clouds(...),
    'cloud_add' => cloud_add(...),
    'cloud_sign' => cloud_sign(...),
    'cloud_why' => cloud_why(...),
    'cloud_off' => cloud_off(...),
    'cloud_list' => cloud_list(...),

    // drives.php, drive_lists.php and drive_checks.php
    'drives' => drives(...),
    'drive_open' => drive_open(...),
    'drive_find' => drive_find(...),
    'drive_mark' => drive_mark(...),
    'drive_save' => drive_save(...),
    'drive_delete' => drive_delete(...),
    'drive_back' => drive_back(...),
    'drive_cloud' => drive_cloud(...),
    'drive_check' => drive_check(...),

    // video_fetch.php
    'grab' => grab(...),
    'grab_look' => grab_look(...),
    'grab_state' => grab_state(...),

    // push.php
    'push' => push(...),
    'push_on' => push_on(...),
    'push_off' => push_off(...),
    'push_test' => push_test(...),
];
// Without an op, the page saves or deletes one of your things. See items.php.
$answer = $routes[$op] ?? save_item(...);

try {
    out(200, $answer($in, $session));
} catch (PDOException $x) {
    throw $x; // a mistake in our own code: that belongs in the log, not on the page
} catch (RuntimeException $x) {
    abort(502, $x->getMessage()); // another server did not do what was asked, in words for you
}
