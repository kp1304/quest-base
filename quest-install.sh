#!/usr/bin/env bash
# Installs Quest base directly on Ubuntu 22.04+ or Debian 12+, without Docker.
#   sudo bash quest-install.sh                         install, or update an earlier install
#   sudo bash quest-install.sh login                   new password and authenticator, removes passkeys and signs out every device
#   sudo bash quest-install.sh updates                 turn automatic updates on or off
#   sudo bash quest-install.sh remove                  remove it, keeping your data
#   bash quest-install.sh check https://quest.you.com  test the public address afterwards
#
# What it changes:
#   /opt/quest-base          the program         /var/lib/quest-base  your data
#   /etc/quest-base          password            a system user named "quest"
#   two services, quest-php and quest-web, listening on 127.0.0.1 only
# It uses its own small Apache, apart from the main one. If Apache or PHP is
# missing it installs them, without starting their default services. It does not
# change your existing Apache sites, Nextcloud,
# Docker, firewall or Cloudflare settings. An update keeps your password and data.
# Every installed file is readable further down.
VERSION=13
set -euo pipefail
export LC_ALL=C
say() { printf '\n== %s\n' "$*"; }
die() { printf '\nStopped: %s\n' "$*" >&2; exit 1; }
yes() { local a; [ "$mode" != auto ] || return 1; read -r -p "$1 [y/N] " a </dev/tty; [[ $a == [yY]* ]]; }

mode=${1:-}
if [ "$mode" = check ]; then
  u=${2:?Add the address, such as https://quest.example.com}; u=${u%/}; bad=0
  h=${u#*://}
  t() { printf '%-7s %s\n' "$1" "$2"; [ "$1" = OK ] || bad=1; }
  get() { curl -sS -H 'X-Quest: 1' -o /dev/null -w '%{http_code} %{redirect_url}' --max-time 20 "$1"; }
  r=$(get "https://$h/") || die "https://$h did not answer."
  case $r in 200*|302*cloudflareaccess.com*) t OK "the page answers";; *) t "NOT OK" "the page answered $r";; esac
  r=$(get "https://$h/api.php") || true
  case $r in 401*|403*|302*cloudflareaccess.com*) t OK "your data needs a login";; *) t "NOT OK" "your data answered $r without a login";; esac
  r=$(get "https://$h/lib.php") || true
  case $r in 403*|404*|302*cloudflareaccess.com*) t OK "internal files are closed";; *) t "NOT OK" "an internal file answered $r";; esac
  r=$(get "http://$h/") || true
  case $r in 30[1278]*https://*) t OK "unencrypted visits move to https";; *) t "NOT OK" "http:// answered $r. In Cloudflare, turn on Always Use HTTPS for this domain.";; esac
  [ $bad = 0 ] || die "fix the NOT OK lines, or remove the public hostname until then."
  echo "All good."; exit 0
fi

[ "$(id -u)" -eq 0 ] || die "run it with sudo:  sudo bash $0 ${1:-}"
echo "Quest base installer, version $VERSION"
app=/opt/quest-base; env=/etc/quest-base/quest.env

if [ "${1:-}" = remove ]; then
  systemctl disable --now quest-update.timer quest-web quest-php 2>/dev/null || true
  rm -f /etc/systemd/system/quest-update.* /etc/systemd/system/quest-web.service /etc/systemd/system/quest-php.service; systemctl daemon-reload
  rm -rf "$app"; echo "Removed. Your data is still in /var/lib/quest-base and your password in /etc/quest-base."; exit 0
fi
case ${1:-} in ''|login|updates|auto) ;; *) die "unknown word: $1";; esac

say "1. Packages"
command -v apt-get >/dev/null || die "this script is for Ubuntu or Debian."
has() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'ok installed'; }
fpm() { ls /usr/sbin/php-fpm8.* 2>/dev/null | sort -V | tail -n 1; }
need=(); fresh_apache=0; fresh_fpm=0
[ -x /usr/sbin/apache2 ] || { need+=(apache2); fresh_apache=1; }
[ -n "$(fpm)" ] || { need+=(php-fpm php-cli php-sqlite3 php-mbstring); fresh_fpm=1; }
command -v curl >/dev/null || need+=(curl)
command -v qrencode >/dev/null || need+=(qrencode)
if [ $fresh_fpm = 0 ]; then
  v=$(fpm); v=${v#/usr/sbin/php-fpm}
  for x in cli sqlite3 mbstring; do has "php$v-$x" || need+=("php$v-$x"); done
fi
if [ ${#need[@]} -gt 0 ]; then
  yes "Install ${need[*]} with apt?" || die "those packages are needed."
  # Keep a new Apache from starting its own public page on port 80.
  if [ $fresh_apache = 1 ]; then systemctl mask apache2 >/dev/null 2>&1 || true; fi
  apt-get update -q && apt-get install -y -q "${need[@]}" || { [ $fresh_apache = 0 ] || systemctl unmask apache2 >/dev/null 2>&1 || true; die "apt could not install them. The reason is above."; }
  if [ $fresh_apache = 1 ]; then systemctl unmask apache2 >/dev/null 2>&1 || true; systemctl disable --now apache2 >/dev/null 2>&1 || true; fi
fi
FPM=$(fpm); [ -n "$FPM" ] || die "PHP 8 was not found after installing."
v=${FPM#/usr/sbin/php-fpm}
if [ $fresh_fpm = 1 ]; then systemctl disable --now "php$v-fpm" >/dev/null 2>&1 || true; fi
dpkg --compare-versions "$v" ge 8.1 || die "PHP $v is too old. This needs 8.1 or newer, so Ubuntu 22.04 or Debian 12."
echo "Using PHP $v and $(/usr/sbin/apache2 -v | sed -n 's/^Server version: //p')."

say "2. Files"
id quest >/dev/null 2>&1 || useradd --system --user-group --home-dir /var/lib/quest-base --no-create-home --shell /usr/sbin/nologin quest
install -d -m 755 "$app" "$app/public" "$app/helper" "$app/system"; install -d -m 700 /etc/quest-base
dir=$app

cat > "$dir/README.md" <<'QUEST_FILE_END'
# Quest base on your homelab

A small PHP page with one SQLite file. No Laravel or Node needed.

## 1. Install it

    sudo bash quest-install.sh

It runs directly on the server as two services, `quest-php` and `quest-web`. It listens on 127.0.0.1 only, so nobody can reach it yet, not even on your LAN.

    systemctl status quest-php quest-web
    sudo journalctl -u quest-php -u quest-web -n 50

## 2. Open it

In your Cloudflare tunnel, add a public hostname such as `quest.yourdomain.com`, pointing to the `http://localhost:...` address the installer printed. Turn on **Always Use HTTPS** for the domain.

If your existing cloudflared runs in Docker, it cannot reach this address. Make a second tunnel and install cloudflared on the server as a service for it.

Do not forward a port on the router, and do not add this to a public Traefik entrypoint.

## 3. Test it

    bash quest-install.sh check https://quest.yourdomain.com

## 4. How the login works

- You need your name, password and a 6-digit code from your authenticator app. The device is then remembered for 90 days from its last use.
- A **passkey** replaces all of that with your fingerprint, face or PIN. Add one per device in **Settings**. The password and code keep working as a backup.
- Lost a device: remove its passkey there. That also signs out every other device.
- Passkeys belong to one address. After moving to another address, sign in with the password and add them again.
- Five wrong tries from one address, or 40 in total, block new sign-ins for 15 minutes. Devices that are signed in keep working.
- **Sign out on every device** is in **Settings** too.
- Lost your phone or password: `sudo bash quest-install.sh login` on the server.
- The page itself and `agent.php` can be reached by anyone, but give nothing without a login or a computer's own key. Keep the server updated with `sudo apt upgrade`.

Want a second lock in front? You can still put Cloudflare Access on the address. Give `agent.php` its own Access application with a **Service Auth** policy for a service token, add the token to `/etc/quest-base/quest.env` as `CF_SERVICE_ID=` and `CF_SERVICE_SECRET=`, and restart `quest-php`.

## 5. Connect your computers

On the website, press **Add**, then **Connect a computer**. Copy the command and run it on that computer. Do this once on each one, as your normal user, not as root or administrator.

- The computer sends its specs, services and public SSH keys, then again once a day. **Scan now** asks for a fresh one.
- If Ollama runs on it, its models appear in the AI model list. Ollama needs no changes and stays private.
- The first scan waits until you say which gear it is. Later ones update by themselves when the page is open.
- Two computers with the same name cannot both connect. Add a name at the end: a last word on Linux or Mac, or `-Name nova2` on Windows.
- On Linux, if it says so, run the `sudo loginctl enable-linger` line it prints. Without it the helper stops when you log out.
- **Disconnect** on the website makes that computer's key useless at once.

What a helper can do: list Ollama models, pass an AI task to Ollama, and send a scan. The website cannot make it run commands. To see exactly what a scan sends:

    bash ~/.local/share/quest-helper/quest-helper.sh show
    powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\QuestHelper\quest-helper.ps1" show

Use `uninstall` in place of `show` to remove it. Log on Linux: `journalctl --user -u quest-helper`.

AI answers are added while Quest base is open in a browser. If it is closed, they wait and are added when you open it.

### Phones

Phones cannot run the helper. On the phone, sign in, press **+**, then **Phone**. The browser fills in what it knows. After a system update, press **Update this phone** on the Gear page.

An iPhone can also report its model and iOS version every day. Open the phone in Gear and press **Daily iPhone updates** for the steps. Its key can only send those two things, and **Disconnect** makes it useless at once.

### On your home screen

Android: Chrome's menu, then **Add to Home screen** or **Install app**. iPhone: **Share**, then **Add to Home Screen**. It opens like an app. On an iPhone you sign in once more there, because it keeps its own login.

## Updates

If you turned them on, the server looks at GitHub every 30 minutes for a higher number in `VERSION`. It saves a copy of the program and the data first, installs, and goes back to the old version if the new one does not start. Helpers connected after that do the same for `helper/VERSION`.

    sudo systemctl start quest-update           # look for an update now
    sudo journalctl -u quest-update -n 30       # what happened
    sudo bash quest-install.sh updates          # turn it on or off

The website itself can never update or change your computers. Whoever controls the GitHub repository can, so keep 2-step login on for that account.

## Changing the website

The website is a Vue app in `web/`, built from shadcn-vue parts. The server only gets the finished files, so it never needs Node. On your own computer, with Node 22:

    cd web && npm ci
    npm run dev                 # the app, with items kept in your browser
    npm run storybook           # every component, in both themes, at http://localhost:6006
    bash ../src/build.sh        # builds quest-install.sh

- `src/theme.css` holds every colour, once per theme. Components use the names, never a colour of their own.
- `src/components/ui` are the shadcn-vue parts. House sizes and variants are set there.
- `src/components` are the parts of this app, made from those. Look in Storybook before making a new one.
- `src/lib/fields.ts` lists the fields of each kind of item. Adding, viewing and editing are all `RecordPanel.vue`, so a new field goes there once.

## Backups

This is safe while Quest base is running:

    sudo -u quest php -r '(new PDO("sqlite:/var/lib/quest-base/quest.sqlite"))->exec("VACUUM INTO \"/var/lib/quest-base/backup-".date("Ymd-His").".sqlite\"");'
    sudo ls -l /var/lib/quest-base
QUEST_FILE_END

cat > "$dir/public/lib.php" <<'QUEST_FILE_END'
<?php
declare(strict_types=1);

function out(int $code, mixed $body): never
{
    http_response_code($code);
    header('Content-Type: application/json');
    header('Cache-Control: no-store');
    echo json_encode($body, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

/** Checks a 6-digit authenticator code. Returns its time step, or 0 when wrong. */
function totp_step(string $secret, string $code): int
{
    $bits = '';
    foreach (str_split($secret) as $c) {
        $bits .= str_pad(decbin((int) strpos('ABCDEFGHIJKLMNOPQRSTUVWXYZ234567', $c)), 5, '0', STR_PAD_LEFT);
    }
    $key = implode('', array_map(fn ($b) => chr((int) bindec($b)), array_filter(str_split($bits, 8), fn ($b) => strlen($b) === 8)));
    $now = intdiv(time(), 30);
    $found = 0;
    foreach ([$now - 1, $now, $now + 1] as $step) {
        $h = hash_hmac('sha1', pack('J', $step), $key, true);
        $n = (unpack('N', $h, ord($h[19]) & 15)[1] & 0x7fffffff) % 1000000;
        if (hash_equals(sprintf('%06d', $n), $code)) {
            $found = $step;
        }
    }
    return $found;
}

const COOKIE = '__Host-quest';

function set_session_cookie(string $value, int $expires): void
{
    setcookie(COOKIE, $value, ['expires' => $expires, 'path' => '/', 'secure' => true, 'httponly' => true, 'samesite' => 'Strict']);
}

function visitor(): string
{
    // Only the tunnel can reach this server, so Cloudflare's address header can be trusted.
    $ip = substr((string) ($_SERVER['HTTP_CF_CONNECTING_IP'] ?? $_SERVER['REMOTE_ADDR'] ?? ''), 0, 45);
    // One IPv6 customer owns a whole /64, so count that as one visitor.
    return str_contains($ip, ':') ? bin2hex(substr((string) @inet_pton($ip), 0, 8)) : $ip;
}

/** Counts a guess before checking it, so parallel guesses count too. Slows down guessing. */
function count_try(): void
{
    q('DELETE FROM login_tries WHERE at < ?', [time() - 900]);
    q('INSERT INTO login_tries (ip, at) VALUES (?, ?)', [visitor(), time()]);
    $n = q('SELECT COUNT(*) AS everyone, COALESCE(SUM(ip = ?), 0) AS mine FROM login_tries', [visitor()])[0];
    if ($n['mine'] > 5 || $n['everyone'] > 40) {
        out(429, ['error' => 'Too many tries. Wait 15 minutes, then try again']);
    }
}

function clear_tries(): void
{
    q('DELETE FROM login_tries WHERE ip = ?', [visitor()]);
}

/** Checks an authenticator code. Each one works once, even inside its 30 seconds. */
function code_ok(string $code): bool
{
    $step = totp_step((string) getenv('QUEST_TOTP'), (string) preg_replace('/\s/', '', $code));
    return $step > 0 && q("INSERT INTO settings VALUES ('totp_step', ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value WHERE CAST(value AS INTEGER) < CAST(excluded.value AS INTEGER) RETURNING 1", [(string) $step]);
}

/** Remembers this device: 90 days from its last use, or 12 hours when it should not stay signed in. */
function start_session(bool $stay): never
{
    q('DELETE FROM sessions WHERE expires_at < ?', [time()]);
    $token = bin2hex(random_bytes(32));
    q('INSERT INTO sessions VALUES (?, ?, ?, ?)', [hash('sha256', $token), time(), time() + ($stay ? 90 * 86400 : 43200), (int) $stay]);
    set_session_cookie($token, $stay ? time() + 90 * 86400 : 0);
    out(200, ['ok' => true]);
}

/** Signs in with the name, password and code. */
function login(array $in): never
{
    $hash = (string) getenv('QUEST_PASSWORD_HASH');
    if ($hash === '' || strlen((string) getenv('QUEST_TOTP')) < 32) {
        out(503, ['error' => 'The login is not set up. Run the installer again on the server']);
    }
    count_try();
    $str = fn (string $k) => is_string($in[$k] ?? null) ? $in[$k] : '';
    $ok = password_verify(substr($str('password'), 0, 200), $hash) && hash_equals((string) getenv('QUEST_USER'), trim($str('user')));
    if (!$ok || !code_ok($str('code'))) {
        out(401, ['error' => 'The name, password or code is wrong. If the code was just used, wait for the next one']);
    }
    clear_tries();
    start_session(($in['stay'] ?? false) === true);
}

/** Lets only a signed-in device through, and returns its session. */
function need_login(): string
{
    $token = is_string($_COOKIE[COOKIE] ?? null) ? $_COOKIE[COOKIE] : '';
    $id = hash('sha256', $token);
    $s = q('SELECT * FROM sessions WHERE token_hash = ? AND expires_at > ?', [$id, time()])[0] ?? null;
    if ($token === '' || !$s) {
        out(401, ['error' => 'Sign in', 'login' => true, 'passkeys' => (bool) q('SELECT 1 FROM passkeys LIMIT 1')]);
    }
    if ($s['stay'] && $s['expires_at'] < time() + 89 * 86400) { // used today: 90 more days
        q('UPDATE sessions SET expires_at = ? WHERE token_hash = ?', [time() + 90 * 86400, $id]);
        set_session_cookie($token, time() + 90 * 86400);
    }
    return $id;
}

function db(): PDO
{
    static $pdo = null;
    if ($pdo) {
        return $pdo;
    }
    $pdo = new PDO('sqlite:' . (getenv('QUEST_DB') ?: '/data/quest.sqlite'));
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
    $pdo->exec('PRAGMA busy_timeout=5000');
    $pdo->exec('CREATE TABLE IF NOT EXISTS items (id TEXT PRIMARY KEY, data TEXT NOT NULL, updated_at TEXT NOT NULL)');
    // Helpers sign in with a token; only its hash is kept here. Times are Unix seconds.
    $pdo->exec("CREATE TABLE IF NOT EXISTS helpers (host TEXT PRIMARY KEY, token_hash TEXT NOT NULL, models TEXT NOT NULL DEFAULT '[]', seen_at INTEGER NOT NULL DEFAULT 0, scanned_at INTEGER NOT NULL DEFAULT 0)");
    $cols = array_column($pdo->query('PRAGMA table_info(helpers)')->fetchAll(), 'name');
    foreach (['version', 'paired_at'] as $c) { // added later, so older installs get them here
        in_array($c, $cols, true) || $pdo->exec("ALTER TABLE helpers ADD COLUMN $c INTEGER NOT NULL DEFAULT 0");
    }
    $pdo->exec('CREATE TABLE IF NOT EXISTS pair_codes (code_hash TEXT PRIMARY KEY, expires_at INTEGER NOT NULL)');
    $pdo->exec("CREATE TABLE IF NOT EXISTS jobs (id INTEGER PRIMARY KEY AUTOINCREMENT, host TEXT NOT NULL, model TEXT NOT NULL, label TEXT NOT NULL, request TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'queued', attempts INTEGER NOT NULL DEFAULT 0, started_at INTEGER, content TEXT, error TEXT)");
    $pdo->exec('CREATE TABLE IF NOT EXISTS sessions (token_hash TEXT PRIMARY KEY, created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL, stay INTEGER NOT NULL)');
    $pdo->exec('CREATE TABLE IF NOT EXISTS login_tries (ip TEXT NOT NULL, at INTEGER NOT NULL)');
    $pdo->exec('CREATE TABLE IF NOT EXISTS passkeys (id TEXT PRIMARY KEY, site TEXT NOT NULL, name TEXT NOT NULL, public_key TEXT NOT NULL, counter INTEGER NOT NULL, created_at INTEGER NOT NULL, used_at INTEGER NOT NULL)');
    $pdo->exec('CREATE TABLE IF NOT EXISTS used_challenges (hash TEXT PRIMARY KEY, until INTEGER NOT NULL)');
    // A phone's key can only send that phone's model and system. Only its hash is kept.
    $pdo->exec('CREATE TABLE IF NOT EXISTS phones (host TEXT PRIMARY KEY, token_hash TEXT NOT NULL, created_at INTEGER NOT NULL, seen_at INTEGER NOT NULL DEFAULT 0)');
    $pdo->exec('CREATE TABLE IF NOT EXISTS settings (name TEXT PRIMARY KEY, value TEXT NOT NULL)');
    return $pdo;
}

/** Runs one statement and returns its rows. */
function q(string $sql, array $args = []): array
{
    $st = db()->prepare($sql);
    $st->execute($args);
    return $st->fetchAll();
}

function save(string $id, array $data): void
{
    q('INSERT INTO items VALUES (?, ?, ?) ON CONFLICT(id) DO UPDATE SET data = excluded.data, updated_at = excluded.updated_at',
        [$id, json_encode($data, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE), gmdate('c')]);
}

function body(int $max): array
{
    $raw = (string) file_get_contents('php://input', false, null, 0, $max + 1);
    if (strlen($raw) > $max) {
        out(413, ['error' => 'Too large']);
    }
    $j = json_decode($raw, true, 32);
    return is_array($j) ? $j : out(400, ['error' => 'Not valid JSON']);
}
QUEST_FILE_END

cat > "$dir/public/api.php" <<'QUEST_FILE_END'
<?php
// The page's own data. Everything here except signing in needs a signed-in device.
declare(strict_types=1);
require __DIR__ . '/lib.php';
require __DIR__ . '/passkey.php';

// Other websites cannot send this header, so they cannot act with your login.
if (($_SERVER['HTTP_X_QUEST'] ?? '') !== '1') {
    out(403, ['error' => 'Missing header']);
}

$in = $_SERVER['REQUEST_METHOD'] === 'POST' ? body(262144) : [];
match ($in['op'] ?? '') { // the only things a stranger may do
    'login' => login($in),
    'passkey_ask' => out(200, ['challenge' => new_challenge('login'), 'site' => site_name()]),
    'passkey_login' => passkey_login($in),
    default => null,
};
$session = need_login();

if ($_SERVER['REQUEST_METHOD'] === 'GET') {
    $items = [];
    foreach (q('SELECT id, data FROM items') as $row) {
        $items[$row['id']] = json_decode($row['data']);
    }
    out(200, (object) $items);
}
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    out(405, ['error' => 'Use GET or POST']);
}

switch ($in['op'] ?? 'save') {
    case 'logout':
        q('DELETE FROM sessions WHERE token_hash = ?', [$session]);
        set_session_cookie('', 1);
        out(200, ['ok' => true]);

    case 'logout_all': // every device, this one included
        q('DELETE FROM sessions');
        set_session_cookie('', 1);
        out(200, ['ok' => true]);

    case 'passkeys':
        show_passkeys();

    case 'passkey_new':
        passkey_new($in, $session);

    case 'passkey_add':
        passkey_add($in, $session);

    case 'passkey_remove': // probably a lost device, so every other device is signed out too
        q('DELETE FROM passkeys WHERE id = ?', [(string) ($in['id'] ?? '')]);
        q('DELETE FROM sessions WHERE token_hash <> ?', [$session]);
        show_passkeys();

    case 'pair': // a one-time code for connecting a computer, good for 15 minutes
        $code = bin2hex(random_bytes(12));
        q('DELETE FROM pair_codes WHERE expires_at < ?', [time()]);
        q('INSERT INTO pair_codes VALUES (?, ?)', [hash('sha256', $code), time() + 900]);
        $clean = fn (string $k) => preg_replace('/[^\w.\-]/', '', (string) getenv($k));
        $repo = (string) getenv('QUEST_REPO');
        out(200, ['now' => time(), 'updates' => preg_match('~\A[\w.-]+/[\w.-]+\z~', $repo) ? $repo : '', 'code' => $code, 'cfId' => $clean('CF_SERVICE_ID'), 'cfSecret' => $clean('CF_SERVICE_SECRET')]);

    case 'status':
        $busy = array_column(q("SELECT DISTINCT host FROM jobs WHERE status = 'running'"), 'host');
        $helpers = array_map(fn ($h) => [
            'host' => $h['host'],
            'models' => json_decode($h['models']),
            'seen' => (int) $h['seen_at'],
            'version' => (int) $h['version'],
            'paired' => (int) $h['paired_at'],
            'online' => $h['seen_at'] > time() - 90 || in_array($h['host'], $busy, true),
        ], q('SELECT * FROM helpers ORDER BY host'));
        out(200, ['version' => (int) @file_get_contents(__DIR__ . '/../VERSION'), 'passkeys' => count(passkeys()), 'helpers' => $helpers, 'phones' => q('SELECT host, seen_at AS seen FROM phones'), 'jobs' => q('SELECT id, host, model, label, status FROM jobs ORDER BY id')]);

    case 'phone_key': // a new key for one phone; its old one stops working
        $host = (string) ($in['host'] ?? '');
        preg_match('/\Aphone-[0-9a-f]{8}\z/', $host) || $host = 'phone-' . bin2hex(random_bytes(4));
        $key = bin2hex(random_bytes(24));
        q('INSERT INTO phones (host, token_hash, created_at) VALUES (?, ?, ?) ON CONFLICT(host) DO UPDATE SET token_hash = excluded.token_hash, created_at = excluded.created_at, seen_at = 0', [$host, hash('sha256', $key), time()]);
        out(200, ['host' => $host, 'key' => $key]);

    case 'phone_off':
        q('DELETE FROM phones WHERE host = ?', [(string) ($in['host'] ?? '')]);
        out(200, ['ok' => true]);

    case 'scan':
        q('UPDATE helpers SET scanned_at = 0 WHERE host = ?', [(string) ($in['host'] ?? '')]);
        out(200, ['ok' => true]);

    case 'disconnect': // the token stops working at once
        q('DELETE FROM helpers WHERE host = ?', [(string) ($in['host'] ?? '')]);
        q('DELETE FROM jobs WHERE host = ?', [(string) ($in['host'] ?? '')]);
        out(200, ['ok' => true]);

    case 'ask':
        foreach (['host', 'model', 'label', 'prompt'] as $k) {
            if (!is_string($in[$k] ?? null) || $in[$k] === '') {
                out(422, ['error' => "Needs $k"]);
            }
        }
        if (!q('SELECT 1 FROM helpers WHERE host = ?', [$in['host']])) {
            out(422, ['error' => 'That computer is not connected']);
        }
        $request = [
            'model' => $in['model'], 'stream' => false, 'think' => false, 'format' => $in['format'] ?? 'json',
            'options' => ['temperature' => 0, 'num_ctx' => 16384],
            'messages' => [['role' => 'user', 'content' => $in['prompt']]],
        ];
        q('INSERT INTO jobs (host, model, label, request) VALUES (?, ?, ?, ?)',
            [$in['host'], $in['model'], mb_substr($in['label'], 0, 500), json_encode($request, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE)]);
        out(200, ['ok' => true]);

    case 'claim': // hands a finished answer to exactly one open page
        $row = q("DELETE FROM jobs WHERE id = ? AND status IN ('done', 'error') RETURNING label, content, error", [(int) ($in['id'] ?? 0)]);
        out(200, $row[0] ?? ['gone' => true]);

    case 'cancel':
        q('DELETE FROM jobs WHERE id = ?', [(int) ($in['id'] ?? 0)]);
        out(200, ['ok' => true]);
}

$id = $in['id'] ?? null;
if (!is_string($id) || !preg_match('/\A[\w-]{1,80}\z/', $id) || !array_key_exists('data', $in)) {
    out(422, ['error' => 'Needs an id and data']);
}
if ($in['data'] === null) {
    q('DELETE FROM items WHERE id = ?', [$id]);
} elseif (is_array($in['data']) && in_array($in['data']['t'] ?? '', ['asset', 'upkeep', 'quest', 'service', 'key'], true)) {
    save($id, $in['data']);
} else {
    out(422, ['error' => 'Unknown item type']);
}
out(200, ['ok' => true]);
QUEST_FILE_END

cat > "$dir/public/passkey.php" <<'QUEST_FILE_END'
<?php
// Passkeys (WebAuthn): sign in with a fingerprint, face or PIN. The device keeps the
// private key; the database holds only public keys, which are useless to a thief.
declare(strict_types=1);

function b64u(string $b): string
{
    return rtrim(strtr(base64_encode($b), '+/', '-_'), '=');
}

function unb64u(mixed $s): string
{
    $b = is_string($s) ? base64_decode(strtr($s, '-_', '+/'), true) : false;
    return $b === false || $b === '' ? out(422, ['error' => 'That passkey answer is not readable']) : $b;
}

function signing_key(): string
{
    q("INSERT OR IGNORE INTO settings VALUES ('passkey_challenge_key', ?)", [bin2hex(random_bytes(32))]);
    return (string) q("SELECT value FROM settings WHERE name = 'passkey_challenge_key'")[0]['value'];
}

/** A question for the device to sign: signed by us, good for 5 minutes, for one purpose. */
function new_challenge(string $for): string
{
    $body = random_bytes(16) . pack('J', time() + 300);
    return b64u($body . hash_hmac('sha256', $for . $body, signing_key(), true));
}

/** Checks our signature, the time and the purpose, and lets each challenge through only once. */
function use_challenge(string $challenge, string $for): bool
{
    $raw = (string) base64_decode(strtr($challenge, '-_', '+/'), true);
    if (strlen($raw) !== 56 || !hash_equals(hash_hmac('sha256', $for . substr($raw, 0, 24), signing_key(), true), substr($raw, 24))) {
        return false;
    }
    $until = unpack('J', substr($raw, 16, 8))[1];
    if ($until < time()) {
        return false;
    }
    q('DELETE FROM used_challenges WHERE until < ?', [time()]);
    return (bool) q('INSERT INTO used_challenges VALUES (?, ?) ON CONFLICT DO NOTHING RETURNING 1', [hash('sha256', $raw), $until]);
}

/**
 * Checks everything both ceremonies share: what was signed, for which site, and
 * that the person was there and verified (fingerprint, face or PIN).
 */
function check_answer(string $client, string $auth, string $type, string $for, string $site): void
{
    $no = fn () => out(401, ['error' => 'That passkey was not accepted. Try again']);
    $c = json_decode($client, true);
    if (!is_array($c) || ($c['type'] ?? '') !== $type || !is_string($c['challenge'] ?? null) || ($c['crossOrigin'] ?? false) !== false) {
        $no();
    }
    $origin = (string) ($c['origin'] ?? '');
    $right = $origin === 'https://' . $site || ($site === 'localhost' && preg_match('~\Ahttp://localhost(:\d+)?\z~', $origin));
    $flags = ord($auth[32] ?? "\0");
    if (!$right || strlen($auth) < 37 || !hash_equals(hash('sha256', $site, true), substr($auth, 0, 32)) || ($flags & 5) !== 5) {
        $no();
    }
    use_challenge($c['challenge'], $for) || $no();
}

function passkeys(): array
{
    return q('SELECT id, name, created_at, used_at FROM passkeys ORDER BY created_at');
}

/** The list, with what a browser needs to forget passkeys that are no longer on it. */
function show_passkeys(): never
{
    $site = site_name();
    out(200, ['passkeys' => passkeys(), 'site' => $site, 'user' => user_id(), 'here' => array_column(q('SELECT id FROM passkeys WHERE site = ?', [$site]), 'id')]);
}

function user_id(): string
{
    return b64u(hash('sha256', 'quest-base-user', true));
}

function site_name(): string
{
    $h = strtolower((string) preg_replace('/:\d+\z/', '', (string) ($_SERVER['HTTP_HOST'] ?? '')));
    return preg_match('/\A[a-z0-9.-]{1,253}\z/', $h) ? $h : out(400, ['error' => 'Bad address']);
}

/** Step 1 of adding: needs a fresh sign-in or a code, so an unlocked laptop is not enough. */
function passkey_new(array $in, string $session): never
{
    $s = q('SELECT created_at FROM sessions WHERE token_hash = ?', [$session])[0];
    if ($s['created_at'] < time() - 600) {
        if (!is_string($in['code'] ?? null) || $in['code'] === '') {
            out(200, ['needCode' => true]);
        }
        count_try();
        code_ok($in['code']) || out(422, ['error' => 'That code is wrong. If it was just used, wait for the next one']);
        clear_tries();
    }
    $site = site_name();
    out(200, [
        'challenge' => new_challenge('add' . $session), 'rp' => ['id' => $site, 'name' => 'Quest base'],
        'user' => ['id' => user_id(), 'name' => (string) getenv('QUEST_USER'), 'displayName' => (string) getenv('QUEST_USER')],
        'have' => array_column(q('SELECT id FROM passkeys WHERE site = ?', [$site]), 'id'),
    ]);
}

/** Step 2 of adding: keeps the public key the device made. */
function passkey_add(array $in, string $session): never
{
    $site = site_name();
    $auth = unb64u($in['auth'] ?? null);
    check_answer(unb64u($in['client'] ?? null), $auth, 'webauthn.create', 'add' . $session, $site);
    $id = unb64u($in['id'] ?? null);
    // The new key's id is inside what the device sent; it must be the one we were told.
    $len = unpack('n', substr($auth, 53, 2) . "\0\0")[1];
    if (!(ord($auth[32]) & 64) || $len < 1 || $len > 1023 || !hash_equals(substr($auth, 55, $len), $id)) {
        out(422, ['error' => 'That passkey is not complete. Try again']);
    }
    $pem = "-----BEGIN PUBLIC KEY-----\n" . chunk_split(base64_encode(unb64u($in['key'] ?? null)), 64, "\n") . "-----END PUBLIC KEY-----\n";
    $k = openssl_pkey_get_public($pem);
    $d = $k ? openssl_pkey_get_details($k) : null;
    $good = $d && (($d['type'] === OPENSSL_KEYTYPE_EC && ($d['ec']['curve_name'] ?? '') === 'prime256v1') || ($d['type'] === OPENSSL_KEYTYPE_RSA && $d['bits'] >= 2048));
    $good || out(422, ['error' => 'This device uses a kind of key that is not supported']);
    $name = trim(mb_substr(is_string($in['name'] ?? null) ? $in['name'] : '', 0, 60)) ?: 'Passkey';
    q('INSERT INTO passkeys (id, site, name, public_key, counter, created_at, used_at) VALUES (?, ?, ?, ?, ?, ?, 0) ON CONFLICT DO NOTHING',
        [b64u($id), $site, $name, $pem, unpack('N', substr($auth, 33, 4))[1], time()]);
    show_passkeys();
}

function passkey_login(array $in): never
{
    $no = fn () => out(401, ['error' => 'That passkey is not known here. Use your password and code']);
    $p = q('SELECT * FROM passkeys WHERE id = ?', [is_string($in['id'] ?? null) ? $in['id'] : ''])[0] ?? out(404, ['error' => 'That passkey was removed here. Use your password and code']);
    $client = unb64u($in['client'] ?? null);
    $auth = unb64u($in['auth'] ?? null);
    // Signature first: a stranger cannot use up challenges or learn anything.
    if (openssl_verify($auth . hash('sha256', $client, true), unb64u($in['signature'] ?? null), $p['public_key'], OPENSSL_ALGO_SHA256) !== 1) {
        $no();
    }
    check_answer($client, $auth, 'webauthn.get', 'login', $p['site']);
    // Some keys count their uses. A count that goes back means somebody copied the key.
    $count = unpack('N', substr($auth, 33, 4))[1];
    if (($count || $p['counter']) && $count <= $p['counter']) {
        $no();
    }
    q('UPDATE passkeys SET counter = ?, used_at = ? WHERE id = ?', [$count, time(), $p['id']]);
    start_session(($in['stay'] ?? false) === true);
}
QUEST_FILE_END

cat > "$dir/public/agent.php" <<'QUEST_FILE_END'
<?php
// Where helpers call in. A helper can fetch its own AI tasks, send answers, and
// send its own scan. It cannot read your items, and this file never sends commands.
declare(strict_types=1);
require __DIR__ . '/lib.php';

$do = (string) ($_GET['do'] ?? '');

if ($do === 'file') {
    $name = (string) ($_GET['name'] ?? '');
    in_array($name, ['quest-helper.sh', 'quest-helper.ps1'], true) || out(404, ['error' => 'No such file']);
    header('Content-Type: text/plain; charset=utf-8');
    header('Cache-Control: no-store');
    readfile(__DIR__ . '/../helper/' . $name);
    exit;
}
$_SERVER['REQUEST_METHOD'] === 'POST' || out(405, ['error' => 'Use POST']);

if ($do === 'phone') { // an iPhone shortcut reporting on itself, and nothing else
    $in = body(4096);
    $text = fn (string $k) => is_scalar($in[$k] ?? null) ? mb_substr(trim((string) $in[$k]), 0, 100) : '';
    $host = q('UPDATE phones SET seen_at = ? WHERE token_hash = ? RETURNING host', [time(), hash('sha256', $text('key'))])[0]['host'] ?? null;
    $host !== null || out(401, ['error' => 'This phone was disconnected. Make a new key on the website']);
    $system = $text('system');
    $spec = array_filter(['model' => $text('model'), 'os' => preg_match('/\A[\d.]+\z/', $system) ? "iOS $system" : $system], fn ($x) => $x !== '');
    $spec || out(422, ['error' => 'The model and system fields are empty. Check them in the shortcut']);
    save('scan-' . $host, ['t' => 'scan', 'data' => ['scan' => 1, 'host' => $host, 'kind' => 'phone', 'spec' => $spec]]);
    out(200, ['ok' => 'Quest base has it']);
}

$hash = hash('sha256', (string) ($_SERVER['HTTP_X_QUEST_TOKEN'] ?? ''));

if ($do === 'pair') {
    $host = strtolower(trim((string) file_get_contents('php://input', false, null, 0, 100)));
    preg_match('/\A[a-z0-9][a-z0-9_-]{0,62}\z/', $host) || out(422, ['error' => 'Bad computer name']);
    $old = q('SELECT token_hash, seen_at FROM helpers WHERE host = ?', [$host]);
    if ($old && $old[0]['seen_at'] > time() - 90 && !hash_equals($old[0]['token_hash'], $hash)) {
        out(409, ['error' => "Another computer named $host is connected. Add a different name at the end of the command, or disconnect the other one first"]);
    }
    $ok = q('DELETE FROM pair_codes WHERE code_hash = ? AND expires_at >= ? RETURNING 1', [hash('sha256', (string) ($_SERVER['HTTP_X_QUEST_CODE'] ?? '')), time()]);
    $ok || out(401, ['error' => 'That code was used already or has expired. Get a new command from the website']);
    $token = bin2hex(random_bytes(24));
    q('INSERT INTO helpers (host, token_hash, paired_at) VALUES (?, ?, ?) ON CONFLICT(host) DO UPDATE SET token_hash = excluded.token_hash, paired_at = excluded.paired_at, scanned_at = 0, seen_at = 0', [$host, hash('sha256', $token), time()]);
    header('Content-Type: text/plain');
    exit($token);
}

$host = q('SELECT host FROM helpers WHERE token_hash = ?', [$hash])[0]['host'] ?? null;
$host !== null || out(401, ['error' => 'This computer was disconnected']);

switch ($do) {
    case 'models': // the raw list from Ollama, or an empty body when it is not running
        $j = json_decode((string) file_get_contents('php://input', false, null, 0, 262144), true);
        $names = [];
        foreach (is_array($j['models'] ?? null) ? $j['models'] : [] as $m) {
            $n = $m['name'] ?? null;
            if (is_string($n) && strlen($n) < 200 && !str_contains($n, 'embed')) {
                $names[] = $n;
            }
        }
        q('UPDATE helpers SET models = ?, seen_at = ?, scanned_at = CASE WHEN version < ? THEN 0 ELSE scanned_at END, version = ? WHERE host = ?', [json_encode(array_slice($names, 0, 100)), time(), $v = (int) ($_SERVER['HTTP_X_QUEST_VERSION'] ?? 1), $v, $host]);
        out(200, ['ok' => true]);

    case 'next': // waits up to 25 seconds for something to do
        q('UPDATE helpers SET seen_at = ? WHERE host = ?', [time(), $host]);
        // A task whose helper vanished goes back in the queue, three tries at most.
        q("UPDATE jobs SET status = CASE WHEN attempts >= 3 THEN 'error' ELSE 'queued' END, error = 'The computer stopped answering' WHERE status = 'running' AND started_at < ?", [time() - 660]);
        for ($end = time() + 25; ; sleep(1)) {
            $job = q("UPDATE jobs SET status = 'running', attempts = attempts + 1, started_at = ? WHERE id = (SELECT id FROM jobs WHERE host = ? AND status = 'queued' ORDER BY id LIMIT 1) RETURNING id, request", [time(), $host])[0] ?? null;
            if ($job) {
                header('X-Quest-Do: ask');
                header('X-Quest-Job: ' . $job['id']);
                header('Content-Type: application/json');
                header('Cache-Control: no-store');
                exit($job['request']);
            }
            if (q('UPDATE helpers SET scanned_at = ? WHERE host = ? AND scanned_at < ? RETURNING 1', [time(), $host, time() - 86400])) {
                header('X-Quest-Do: scan');
                out(200, ['ok' => true]);
            }
            if (time() >= $end) {
                header('X-Quest-Do: wait');
                out(200, ['ok' => true]);
            }
        }

    case 'result': // the raw answer from Ollama, passed on untouched by the helper
        $j = json_decode((string) file_get_contents('php://input', false, null, 0, 1048576), true);
        $content = $j['message']['content'] ?? null;
        $error = is_string($content) ? null : (is_string($j['error'] ?? null) ? mb_substr($j['error'], 0, 300) : 'Ollama did not answer');
        q('UPDATE jobs SET status = ?, content = ?, error = ? WHERE id = ? AND host = ? AND status = ?',
            [$error ? 'error' : 'done', $error ? null : $content, $error, (int) ($_GET['job'] ?? 0), $host, 'running']);
        q('UPDATE helpers SET seen_at = ? WHERE host = ?', [time(), $host]);
        out(200, ['ok' => true]);

    case 'scan':
        $in = body(262144);
        ($in['scan'] ?? null) === 1 || out(422, ['error' => 'Not a scan']);
        $in['host'] = $host; // a helper can only report on itself
        save('scan-' . $host, ['t' => 'scan', 'data' => $in]);
        out(200, ['ok' => true]);
}
out(404, ['error' => 'Unknown request']);
QUEST_FILE_END

cat > "$dir/helper/quest-helper.sh" <<'QUEST_FILE_END'
#!/usr/bin/env bash
# Quest base helper for Linux and macOS. Needs only bash and curl.
#   install [--updates OWNER/REPO] URL CODE [CF_ID CF_SECRET] [NAME]   connect this computer (the website writes this for you)
#   show        print exactly what a scan would send
#   copy        copy a scan, to paste under "Import a scan"
#   uninstall   stop and remove the helper
# It calls out to your website and opens no ports. It does three things: list
# Ollama models, pass AI tasks to Ollama on this computer, and send a scan. It
# cannot run commands for the website. With --updates it also keeps itself up to
# date from that GitHub repository, never from the website. It never opens private SSH keys, and for
# cron jobs it reads the schedule and program name only.
VER=3
set -u
export LC_ALL=C
OLLAMA=${OLLAMA_URL:-http://127.0.0.1:11434}
conf="$HOME/.config/quest-helper"; app="$HOME/.local/share/quest-helper/quest-helper.sh"
unit="$HOME/.config/systemd/user/quest-helper.service"; plist="$HOME/Library/LaunchAgents/base.quest.helper.plist"
short() { printf %s "${1%%.*}" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9_-' '-'; }
if [ -r "$conf/name" ]; then host=$(cat "$conf/name"); else host=$(short "$(hostname -s 2>/dev/null || hostname)"); fi
q() { printf %s "$1" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g; s/^/"/; s/$/"/' ; [ -n "$1" ] || printf '""'; }
gb() { awk -v b="$1" 'BEGIN{printf "%.0f GB", b/1073741824}'; }
svc() { svcs="$svcs${svcs:+,}{\"name\":$(q "$1"),\"kind\":\"$2\",\"state\":\"$3\",\"schedule\":$(q "${4:-}")}"; }
up() { pgrep -x "$1" >/dev/null 2>&1; }


add() { eval "$1=\"\$$1\${$1:+,}\$2\""; }
num() { local n; n=$(printf %s "$1" | tr -cd '0-9.'); printf %s "${n:-0}"; }

scan() {
svcs=""; keys=""; model=""; sticks=""; gpus=""; disks=""; vols=""; screens=""; bat="null"; slots=0; most=0; bmaker=""; bmodel=""; bios=""; cores=0; threads=0
if [ "$(uname)" = Darwin ]; then
  model=$(sysctl -n hw.model); cpu=$(sysctl -n machdep.cpu.brand_string); ram=$(gb "$(sysctl -n hw.memsize)")
  gpu=$(system_profiler SPDisplaysDataType 2>/dev/null | awk -F': ' '/Chipset Model/{printf "%s%s",s,$2;s=", "}')
  disk=$(df -k / | awk 'NR==2{printf "%.0f GB",$2/1048576}'); os="macOS $(sw_vers -productVersion)"
  case $(system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Model Name/{print $2}') in *Book*) kind=laptop;; *) kind=desktop;; esac
  cores=$(sysctl -n hw.physicalcpu); threads=$(sysctl -n hw.logicalcpu)
  name=$(system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Model Name/{print $2}'); [ -n "$name" ] && model="$name ($model)"
  while IFS='|' read -r n v; do [ -n "$n" ] && add gpus "{\"name\":$(q "$n"),\"gb\":$(num "$v")}"; done < <(system_profiler SPDisplaysDataType 2>/dev/null | awk -F': ' '/Chipset Model/{if(n)print n"|"v;n=$2;v=0} /VRAM/{v=$2;if(v~/MB/)v=v/1024} END{if(n)print n"|"v}')
  while IFS='|' read -r sl gbs ty sp mk pt; do slots=$((slots + 1)); case $gbs in [0-9]*) add sticks "{\"slot\":$(q "$sl"),\"gb\":$(num "$gbs"),\"type\":$(q "$ty"),\"mhz\":$(num "$sp"),\"maker\":$(q "$mk"),\"part\":$(q "$pt")}";; esac; done < <(system_profiler SPMemoryDataType 2>/dev/null | awk -F': ' '
    function out(){ if(sz!="") print sl"|"sz"|"ty"|"sp"|"mk"|"pt; sz=ty=sp=mk=pt="" }
    /^ +(BANK|DIMM|Channel).*:$/ {out(); sl=$0; gsub(/^ +|:$/,"",sl)} /^ +(Size|Memory): /{sz=$2} /^ +Type: /{ty=$2} /^ +Speed: /{sp=$2} /^ +Manufacturer: /{mk=$2} /^ +Part Number: /{pt=$2} END{out()}')
  while IFS='|' read -r n b ss; do [ -n "$n" ] && add disks "{\"name\":$(q "$n"),\"gb\":$(num "$b"),\"type\":\"$([ "$ss" = Yes ] && echo SSD || echo Drive)\"}"; done < <(diskutil info disk0 2>/dev/null | awk -F': *' '/Device \/ Media Name/{n=$2} /Disk Size/{match($0,/\([0-9]+ Bytes/);b=int(substr($0,RSTART+1,RLENGTH-7)/1e9)} /Solid State/{s=$2} END{print n"|"b"|"s}')
  while IFS='|' read -r n w h i; do [ -n "$w" ] && add screens "{\"name\":$(q "$n"),\"w\":$(num "$w"),\"h\":$(num "$h"),\"own\":$i}"; done < <(system_profiler SPDisplaysDataType 2>/dev/null | awk '
    function out(){ if(w) print n"|"w"|"h"|"(b?"true":"false"); w=b=0 }
    /^        [^ ].*:$/ {out(); n=$0; gsub(/^ +|:$/,"",n)} /^ +Resolution: /{w=$2;h=$4} /Built-[Ii]n/{b=1} END{out()}')
  bat=$(system_profiler SPPowerDataType 2>/dev/null | awk -F': ' '/Cycle Count/{c=$2+0} /Maximum Capacity/{h=$2+0} END{if(h) printf "{\"health\":%d,\"cycles\":%d}",h,c; else print "null"}')
  read -r kb fr < <(df -kP /System/Volumes/Data 2>/dev/null | awk 'NR==2{print int($2*1024/1e9), int($4*1024/1e9)}'); [ -n "${kb:-}" ] && add vols "{\"name\":\"Macintosh HD\",\"gb\":$kb,\"free\":$fr}"
  for f in "$HOME"/Library/LaunchAgents/*.plist; do
    [ -f "$f" ] || continue; n=$(basename "$f" .plist)
    case $n in com.google.*|com.adobe.*|com.microsoft.*|com.apple.*) continue;; esac
    launchctl list "$n" >/dev/null 2>&1 && svc "$n" system running || svc "$n" system stopped
  done
else
  model=$(cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')
  cpu=$(awk -F': ' '/^model name/{print $2;exit}' /proc/cpuinfo); [ -n "$cpu" ] && cpu="$cpu, $(nproc) threads"
  ram=$(awk '/MemTotal/{printf "%.1f GB",$2/1048576}' /proc/meminfo)
  gpu=$(nvidia-smi --query-gpu=name,memory.total --format=csv,noheader 2>/dev/null | paste -sd';' -)
  [ -n "$gpu" ] || gpu=$(lspci 2>/dev/null | grep -Ei 'vga|3d controller' | sed 's/^[^:]*:[^:]*: *//' | paste -sd';' -)
  disk=$(lsblk -dno SIZE,MODEL,TYPE 2>/dev/null | awk '$NF=="disk" && $1!="0B"{$NF="";gsub(/ +/," ");sub(/ $/,"");printf "%s%s",s,$0;s=", "}')
  os=$(. /etc/os-release 2>/dev/null; printf %s "${PRETTY_NAME:-Linux}")
  kind=server; ls /sys/class/power_supply/BAT* >/dev/null 2>&1 && kind=laptop
  dmi() { cat "/sys/class/dmi/id/$1" 2>/dev/null; }
  bmaker=$(dmi board_vendor); bmodel=$(dmi board_name); bios=$(dmi bios_version); threads=$(nproc)
  cores=$(lscpu -p=core,socket 2>/dev/null | grep -v '^#' | sort -u | wc -l | tr -d ' ')
  # systemd reads the memory sticks at boot, so this needs no root.
  mem=$(udevadm info -q property -p /sys/devices/virtual/dmi/id 2>/dev/null | grep '^MEMORY_')
  mv_() { printf '%s\n' "$mem" | sed -n "s/^MEMORY_$1=//p" | head -n 1; }
  slots=$(num "$(mv_ ARRAY_NUM_DEVICES)"); most=$(awk -v b="$(num "$(mv_ ARRAY_MAX_CAPACITY)")" 'BEGIN{printf "%d",b/1073741824}')
  for i in $(printf '%s\n' "$mem" | sed -n 's/^MEMORY_DEVICE_\([0-9]*\)_SIZE=.*/\1/p' | sort -n); do
    b=$(num "$(mv_ "DEVICE_${i}_SIZE")"); [ "$b" != 0 ] || continue
    sp=$(mv_ "DEVICE_${i}_CONFIGURED_SPEED_MTS"); [ -n "$sp" ] || sp=$(mv_ "DEVICE_${i}_SPEED_MTS")
    add sticks "{\"slot\":$(q "$(mv_ "DEVICE_${i}_LOCATOR")"),\"gb\":$(awk -v b="$b" 'BEGIN{printf "%g",b/1073741824}'),\"type\":$(q "$(mv_ "DEVICE_${i}_TYPE")"),\"mhz\":$(num "$sp"),\"maker\":$(q "$(mv_ "DEVICE_${i}_MANUFACTURER")"),\"part\":$(q "$(mv_ "DEVICE_${i}_PART_NUMBER")")}"
  done
  while IFS=, read -r n v; do [ -n "$n" ] && add gpus "{\"name\":$(q "$n"),\"gb\":$(awk -v m="$(num "$v")" 'BEGIN{printf "%.1f",m/1024}')}"; done < <(nvidia-smi --query-gpu=name,memory.total --format=csv,noheader 2>/dev/null)
  while read -r ad n; do [ -n "$ad" ] || continue
    case $n in *NVIDIA*) command -v nvidia-smi >/dev/null 2>&1 && continue;; esac
    v=$(cat "/sys/bus/pci/devices/$ad/mem_info_vram_total" 2>/dev/null)
    add gpus "{\"name\":$(q "$n"),\"gb\":$(awk -v b="$(num "$v")" 'BEGIN{printf "%.1f",b/1073741824}')}"
  done < <(lspci -D 2>/dev/null | grep -Ei 'vga|3d controller|display controller' | sed 's/^\([^ ]*\) [^:]*: */\1 /; s/ (rev [^)]*)$//')
  while read -r l; do
    NAME=""; SIZE=0; ROTA=0; TRAN=""; TYPE=""; MODEL=""
    for k in NAME SIZE ROTA TRAN TYPE MODEL; do printf -v "$k" %s "$(printf %s "$l" | sed -n "s/.*\b$k=\"\([^\"]*\)\".*/\1/p")"; done
    [ "$TYPE" = disk ] && [ "$(num "$SIZE")" -gt 1000000000 ] 2>/dev/null || continue
    case $NAME in zram*|loop*|ram*) continue;; esac
    if [ "$TRAN" = nvme ]; then t="NVMe SSD"; elif [ "$TRAN" = usb ]; then t="USB drive"; elif case $NAME in vd*|xvd*) true;; *) false;; esac; then t="Virtual disk"; elif [ "$ROTA" = 1 ]; then t="Hard disk"; else t="SATA SSD"; fi
    add disks "{\"name\":$(q "${MODEL:-$NAME}"),\"gb\":$(awk -v b="$SIZE" 'BEGIN{printf "%.0f",b/1e9}'),\"type\":\"$t\"}"
  done < <(lsblk -dnbP -o NAME,SIZE,ROTA,TRAN,TYPE,MODEL 2>/dev/null)
  for b in /sys/class/power_supply/BAT*; do
    [ -d "$b" ] || continue; k=energy; [ -r "$b/energy_full" ] || k=charge
    full=$(num "$(cat "$b/${k}_full" 2>/dev/null)"); new_=$(num "$(cat "$b/${k}_full_design" 2>/dev/null)")
    [ "$new_" != 0 ] && bat=$(awk -v f="$full" -v d="$new_" -v c="$(num "$(cat "$b/cycle_count" 2>/dev/null)")" 'BEGIN{h=f*100/d; printf "{\"health\":%d,\"cycles\":%d}",(h>100?100:h+0.5),c}'); break
  done
  for d in /sys/class/drm/card*-*; do
    [ "$(cat "$d/status" 2>/dev/null)" = connected ] || continue
    IFS=x read -r w h < <(head -n 1 "$d/modes" 2>/dev/null); w=$(num "${w:-0}"); h=$(num "${h:-0}"); [ "$w" != 0 ] || continue
    read -r cw ch < <(od -An -tu1 -j21 -N2 "$d/edid" 2>/dev/null)
    n=$(tr -c '[:print:]\n' '\n' < "$d/edid" 2>/dev/null | grep -aE '^[A-Za-z][A-Za-z0-9 ._-]{4,12} *$' | head -n 1 | sed 's/ *$//')
    own=false; case $d in *eDP*|*LVDS*|*DSI*) own=true; n="";; esac
    add screens "{\"name\":$(q "$n"),\"w\":$w,\"h\":$h,\"inch\":$(awk -v a="${cw:-0}" -v b="${ch:-0}" 'BEGIN{printf "%.1f",sqrt(a*a+b*b)/2.54}'),\"own\":$own}"
  done
  while read -r kb fr mp; do add vols "{\"name\":$(q "$mp"),\"gb\":$kb,\"free\":$fr}"; done < <(df -kPT 2>/dev/null | awk 'NR>1 && $2 ~ /^(ext[234]|xfs|btrfs|zfs|f2fs|ntfs3?|fuseblk)$/ && $7 !~ /^\/(boot|snap|var\/lib\/docker)/ && !seen[$1]++ {print int($3*1024/1e9), int($5*1024/1e9), $7}' | head -n 12)
  # Services you added yourself: real files here, not the links packages make.
  for f in /etc/systemd/system/*.service; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue; n=$(basename "$f" .service)
    case $n in snap*) continue;; esac
    systemctl is-active -q "$n" 2>/dev/null && svc "$n" system running || svc "$n" system stopped
  done
fi

if command -v docker >/dev/null 2>&1; then
  while IFS='|' read -r n st; do [ -n "$n" ] || continue
    [ "$st" = running ] && svc "$n" container running || svc "$n" container stopped
  done < <(docker ps -a --format '{{.Names}}|{{.State}}' 2>/dev/null)
fi
while IFS='|' read -r when n; do [ -n "$n" ] && svc "$n" cron running "$when"; done < <(crontab -l 2>/dev/null | awk '
  /^[ \t]*(#|$)/ || /^[ \t]*[A-Za-z_]+[ \t]*=/ {next}
  { i=($1 ~ /^@/)?2:6; w=$1; for(k=2;k<i;k++) w=w" "$k
    while($i ~ /^[A-Za-z_][A-Za-z0-9_]*=/ || $i ~ /^([^ ]*\/)?(cd|sudo|bash|sh|php|python3?|env|nice)$/ ) { if($i=="cd"){while(i<=NF && $i!="&&" && $i!~/;$/) i++} i++ }
    n=$i; sub(/.*\//,"",n); if(n=="artisan") n=n" "$(i+1); if(n!="") print w"|"n }')
for a in steam:game sunshine:game ollama:system cloudflared:system; do up "${a%%:*}" && svc "${a%%:*}" "${a##*:}" running; done
[ "$(uname)" = Darwin ] && up steam_osx && svc steam game running

for f in "$HOME"/.ssh/*.pub; do
  [ -f "$f" ] || continue; IFS= read -r l < "$f" || [ -n "$l" ] || continue
  case $l in ssh-*|ecdsa-*|sk-*) keys="$keys${keys:+,}{\"name\":$(q "$host $(basename "$f" .pub)"),\"pub\":$(q "$l")}";; esac
done

json="{\"scan\":1,\"host\":$(q "$host"),\"kind\":\"$kind\",\"spec\":{\"model\":$(q "$model"),\"cpu\":$(q "$cpu"),\"ram\":$(q "$ram"),\"gpu\":$(q "$gpu"),\"disk\":$(q "$disk"),\"os\":$(q "$os")},\"hw\":{\"board\":{\"maker\":$(q "$bmaker"),\"model\":$(q "$bmodel"),\"bios\":$(q "$bios")},\"cpu\":{\"name\":$(q "${cpu%%, *}"),\"cores\":$(num "$cores"),\"threads\":$(num "$threads")},\"ram\":{\"slots\":$(num "$slots"),\"max\":$(num "$most"),\"sticks\":[$sticks]},\"gpus\":[$gpus],\"disks\":[$disks],\"vols\":[$vols],\"screens\":[$screens],\"battery\":${bat:-null}},\"services\":[$svcs],\"keys\":[$keys]}"
printf '%s\n' "$json"
}

# The curl settings file holds the secrets, so they never show up in "ps".
call() { curl -sS -K "$conf/curl" -H "X-Quest-Version: $VER" --max-time 60 "$@"; }

stop() {
  if [ "$(uname)" = Darwin ]; then launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null
  else export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"; systemctl --user disable --now quest-helper 2>/dev/null; fi
  return 0
}

install_helper() {
  repo=""; if [ "$1" = --updates ]; then repo=$2; shift 2; fi
  [ $# -ge 2 ] || { echo "Copy the full command from the website."; exit 1; }
  url=${1%/}; code=$2; shift 2; id=""; secret=""
  if [ $# -ge 2 ]; then id=$1; secret=$2; shift 2; fi
  [ $# -ge 1 ] && host=$(short "$1")
  mkdir -p "$conf" "$(dirname "$app")" && chmod 700 "$conf" || exit 1
  tmp=$(umask 077; mktemp "$conf/new.XXXXXX")
  printf 'header = "CF-Access-Client-Id: %s"\nheader = "CF-Access-Client-Secret: %s"\n' "$id" "$secret" > "$tmp"
  old=$(grep 'X-Quest-Token' "$conf/curl" 2>/dev/null)
  token=$( { cat "$tmp"; echo "$old"; printf 'header = "X-Quest-Code: %s"\n' "$code"; } | curl -sS -K - --max-time 30 --data-binary "$host" "$url/agent.php?do=pair")
  if ! printf %s "$token" | grep -Eq '^[0-9a-f]{48}$'; then rm -f "$tmp"; echo "Could not connect: $(printf %s "${token:-no answer from $url}" | head -c 300)" >&2; exit 1; fi
  printf 'header = "X-Quest-Token: %s"\n' "$token" >> "$tmp"; mv "$tmp" "$conf/curl"
  printf %s "$url" > "$conf/url"; printf %s "$host" > "$conf/name"
  rm -f "$conf/repo"; if printf %s "$repo" | grep -Eq '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'; then printf %s "$repo" > "$conf/repo"; fi
  cat "$src" > "$app.new" && chmod 700 "$app.new" && mv "$app.new" "$app"
  stop
  if [ "$(uname)" = Darwin ]; then
    mkdir -p "$(dirname "$plist")"
    cat > "$plist" <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>base.quest.helper</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>$app</string><string>run</string></array>
<key>EnvironmentVariables</key><dict><key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string></dict>
<key>RunAtLoad</key><true/><key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict></dict></plist>
X
    launchctl bootstrap "gui/$(id -u)" "$plist" || { echo "Connected, but could not start it. Run: bash $app run"; exit 1; }
  else
    mkdir -p "$(dirname "$unit")"
    printf '[Unit]\nDescription=Quest base helper\n[Service]\nExecStart=/bin/bash "%s" run\nRestart=on-failure\nRestartSec=30\nNoNewPrivileges=true\n[Install]\nWantedBy=default.target\n' "$app" > "$unit"
    systemctl --user daemon-reload && systemctl --user enable --now quest-helper || { echo "Connected, but could not start it. Run: bash $app run"; exit 1; }
    loginctl enable-linger 2>/dev/null || echo "One more step, so it also runs while you are logged out: sudo loginctl enable-linger $(id -un)"
  fi
  echo "$host is connected. It will appear on the website in a moment."
}

# Fetches a newer helper from GitHub and switches to it.
RAW=https://raw.githubusercontent.com
self_update() {
  [ -r "$conf/repo" ] || return 0
  from="$RAW/$(cat "$conf/repo")/main/helper"
  new=$(curl -fsS --max-time 20 "$from/VERSION" 2>/dev/null | tr -cd 0-9 | head -c 6); [ -n "$new" ] && [ "$new" -gt "$VER" ] || return 0
  if curl -fsS --max-time 60 "$from/quest-helper.sh" -o "$app.new" 2>/dev/null && bash -n "$app.new" 2>/dev/null && grep -qx "VER=$new" "$app.new"; then
    chmod 700 "$app.new"; mv -f "$app.new" "$app"; echo "Updated from version $VER to $new."; rm -rf "$work"; exec /bin/bash "$app" run
  fi
  rm -f "$app.new"
}

run() {
  url=$(cat "$conf/url") || exit 1; work=$(mktemp -d); trap 'rm -rf "$work"' EXIT; trap 'exit 0' TERM INT
  last=0; upd=0; wait=5
  while :; do
    now=$(date +%s)
    if [ $((now - upd)) -ge 1800 ]; then upd=$now; self_update; fi
    if [ $((now - last)) -ge 300 ]; then
      curl -fsS --max-time 5 "$OLLAMA/api/tags" > "$work/models" 2>/dev/null || : > "$work/models"
      call -o /dev/null --data-binary @"$work/models" "$url/agent.php?do=models" 2>/dev/null && last=$now
    fi
    code=$(call -o "$work/body" -D "$work/head" -w '%{http_code}' -X POST -d '' "$url/agent.php?do=next" 2>/dev/null)
    get() { tr -d '\r' < "$work/head" | awk -F': *' -v k="$1" 'tolower($1)==k{print $2;exit}'; }
    if [ "$code" = 401 ]; then echo "The website disconnected this computer."; exit 0; fi
    case "$code $(get x-quest-do)" in
      '200 wait') wait=5;;
      '200 scan') wait=5; scan > "$work/scan"; call -o /dev/null -H 'Content-Type: application/json' --data-binary @"$work/scan" "$url/agent.php?do=scan";;
      '200 ask') wait=5; job=$(get x-quest-job)
        curl -sS --max-time 600 -H 'Content-Type: application/json' --data-binary @"$work/body" -o "$work/answer" "$OLLAMA/api/chat" 2>/dev/null || printf '{"error":"Ollama is not answering on this computer, or took over 10 minutes"}' > "$work/answer"
        for i in 1 2 3; do call -f -o /dev/null --data-binary @"$work/answer" "$url/agent.php?do=result&job=$job" && break; sleep 5; done;;
      *) echo "No good answer from $url (code ${code:-none}). Trying again in ${wait}s."; sleep "$wait" & wait $!; wait=$((wait < 60 ? wait * 2 : 60));;
    esac
  done
}

src=${BASH_SOURCE[0]}
case ${1:-} in
  install) shift; [ $# -ge 2 ] || { echo "Copy the full command from the website."; exit 1; }; install_helper "$@";;
  run) run;;
  show) scan;;
  copy) json=$(scan)
    for c in pbcopy wl-copy "xclip -selection clipboard" clip.exe; do
      if command -v ${c%% *} >/dev/null 2>&1 && printf %s "$json" | $c 2>/dev/null; then echo "Copied. Paste it under Import a scan."; exit; fi; done
    printf '%s\n' "$json";;
  uninstall) stop; rm -rf "$conf" "$(dirname "$app")"; rm -f "$unit" "$plist"; echo "Removed. Also press Disconnect on the website.";;
  *) sed -n '2,13p' "$src";;
esac
QUEST_FILE_END

cat > "$dir/helper/quest-helper.ps1" <<'QUEST_FILE_END'
# Quest base helper for Windows (PowerShell 5.1 or newer, no admin rights needed).
#   install -Url ... -Code ...   connect this computer (the website writes this for you)
#   show        print exactly what a scan would send
#   copy        copy a scan, to paste under "Import a scan"
#   uninstall   stop and remove the helper
# It calls out to your website and opens no ports. It does three things: list
# Ollama models, pass AI tasks to Ollama on this computer, and send a scan. It
# cannot run commands for the website. With -Updates it also keeps itself up to
# date from that GitHub repository, never from the website. It never opens private SSH keys.
param([Parameter(Position = 0)][string]$Action = 'help', [string]$Url, [string]$Code, [string]$CfId, [string]$CfSecret, [string]$Name, [string]$Updates)
$ver = 3
$raw = 'https://raw.githubusercontent.com'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$ollama = $(if ($env:OLLAMA_URL) { $env:OLLAMA_URL } else { 'http://127.0.0.1:11434' })
$dir = Join-Path $env:LOCALAPPDATA 'QuestHelper'
$app = Join-Path $dir 'quest-helper.ps1'
$cfgFile = Join-Path $dir 'config.json'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

function Get-Scan([string]$name) {
$ErrorActionPreference = 'SilentlyContinue'
$cs = Get-CimInstance Win32_ComputerSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$os = Get-CimInstance Win32_OperatingSystem

# The registry has the real graphics memory; the usual field stops at 4 GB.
$video = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0*'
$gpus = @(Get-ItemProperty $video | Where-Object { $_.DriverDesc } | Group-Object DriverDesc | ForEach-Object {
  $m = @($_.Group | ForEach-Object { $_.'HardwareInformation.qwMemorySize' } | Where-Object { $_ })[0]
  @{ name = "$($_.Name)"; gb = [math]::Round(($m -as [double]) / 1GB, 1); virtual = [bool]($_.Name -match 'Virtual|Remote|Basic (Render|Display)|spacedesk|Citrix|IddCx|Mirror') }
})
$gpu = @($gpus | Where-Object { -not $_.virtual } | ForEach-Object { if ($_.gb -ge 1) { '{0} ({1} GB)' -f $_.name, $_.gb } else { $_.name } }) -join ', '

$board = Get-CimInstance Win32_BaseBoard | Select-Object -First 1
$bios = Get-CimInstance Win32_BIOS | Select-Object -First 1
$ddr = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 27 = 'LPDDR'; 28 = 'LPDDR2'; 29 = 'LPDDR3'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
$sticks = @(Get-CimInstance Win32_PhysicalMemory | ForEach-Object {
  $mhz = $(if ($_.ConfiguredClockSpeed) { $_.ConfiguredClockSpeed } else { $_.Speed })
  @{ slot = "$($_.DeviceLocator)".Trim(); gb = [math]::Round($_.Capacity / 1GB, 1); type = "$($ddr[[int]$_.SMBIOSMemoryType])"; mhz = [int]$mhz; maker = "$($_.Manufacturer)".Trim(); part = "$($_.PartNumber)".Trim() }
})
$bank = @(Get-CimInstance Win32_PhysicalMemoryArray | Where-Object { $_.Use -eq 3 })
$slots = [int]($bank | Measure-Object MemoryDevices -Sum).Sum
$most = [math]::Round(($bank | Measure-Object MaxCapacityEx -Sum).Sum / 1MB)
$disks = @(Get-PhysicalDisk | Where-Object { $_.Size } | ForEach-Object {
  $bus = "$($_.BusType)"; $media = "$($_.MediaType)"
  $kind = $(if ($bus -eq 'NVMe') { 'NVMe SSD' } elseif ($bus -eq 'USB') { 'USB drive' } elseif ($media -eq 'SSD') { 'SATA SSD' } elseif ($media -eq 'HDD') { 'Hard disk' } else { 'Drive' })
  @{ name = "$($_.FriendlyName)".Trim(); gb = [math]::Round($_.Size / 1e9); type = $kind }
})
$battery = $null
if (Get-CimInstance Win32_Battery) {
  $f = Join-Path $env:TEMP "quest-battery-$PID.xml"
  powercfg /batteryreport /xml /output $f 2>$null | Out-Null
  $b = @(([xml](Get-Content $f -Raw)).BatteryReport.Batteries.Battery)[0]
  Remove-Item $f
  if ([double]$b.DesignCapacity -gt 0) {
    $battery = @{ health = [math]::Min(100, [math]::Round(100 * [double]$b.FullChargeCapacity / [double]$b.DesignCapacity)); cycles = [int]$b.CycleCount }
  }
}
$text = { param($a) -join ($a | Where-Object { $_ } | ForEach-Object { [char]$_ }) }
$mode = @{}; Get-CimInstance -Namespace root/wmi -ClassName WmiMonitorListedSupportedSourceModes | ForEach-Object { $mode[$_.InstanceName] = $_.MonitorSourceModes[$_.PreferredMonitorSourceModeIndex] }
$size = @{}; Get-CimInstance -Namespace root/wmi -ClassName WmiMonitorBasicDisplayParams | ForEach-Object { $size[$_.InstanceName] = [math]::Sqrt([math]::Pow($_.MaxHorizontalImageSize, 2) + [math]::Pow($_.MaxVerticalImageSize, 2)) / 2.54 }
$link = @{}; Get-CimInstance -Namespace root/wmi -ClassName WmiMonitorConnectionParams | ForEach-Object { $link[$_.InstanceName] = [long]$_.VideoOutputTechnology }
$screens = @(Get-CimInstance -Namespace root/wmi -ClassName WmiMonitorID | ForEach-Object {
  $m = $mode[$_.InstanceName]; $t = $link[$_.InstanceName]
  @{ name = (& $text $_.UserFriendlyName); w = [int]$m.HorizontalActivePixels; h = [int]$m.VerticalActivePixels; inch = [math]::Round([double]$size[$_.InstanceName], 1); own = [bool]($t -in 6, 11, 13, 2147483648, -2147483648) }
} | Where-Object { $_.w -and $_.name -notmatch 'Parsec|Virtual' })
$vols = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Where-Object { $_.Size } | ForEach-Object {
  @{ name = "$($_.DeviceID) $($_.VolumeName)".Trim(); gb = [math]::Round($_.Size / 1e9); free = [math]::Round($_.FreeSpace / 1e9) }
})
$disk = @(Get-CimInstance Win32_DiskDrive | Where-Object { $_.Size } | ForEach-Object { '{0:N0} GB {1}' -f ($_.Size / 1GB), $_.Model }) -join ', '

$services = @()
if (Get-Command docker) {
  foreach ($l in @(docker ps -a --format '{{.Names}}|{{.State}}' 2>$null)) {
    $p = "$l".Split('|')
    if ($p.Count -eq 2) { $services += @{ name = $p[0]; kind = 'container'; state = $(if ($p[1] -eq 'running') { 'running' } else { 'stopped' }) } }
  }
}
foreach ($a in @(@('steam','game'), @('sunshine','game'), @('ollama','system'), @('cloudflared','system'), @('laragon','system'))) {
  if (Get-Process -Name $a[0]) { $services += @{ name = $a[0]; kind = $a[1]; state = 'running' } }
}
# Scheduled tasks in the top folder that you made yourself.
Get-ScheduledTask -TaskPath '\' | Where-Object { $_.Author -like "*\$env:USERNAME" } | ForEach-Object {
  $services += @{ name = $_.TaskName; kind = 'cron'; state = $(if ($_.State -eq 'Disabled') { 'stopped' } else { 'running' }); schedule = 'Windows scheduled task' }
}

$keys = @(Get-ChildItem "$env:USERPROFILE\.ssh\*.pub" | ForEach-Object {
  $l = "$(Get-Content $_.FullName -TotalCount 1)"
  if ($l -match '^(ssh-|ecdsa-|sk-)') { @{ name = "$name $($_.BaseName)"; pub = $l } }
})

$scan = [ordered]@{
  scan = 1; host = $name
  kind = $(if ($cs.PCSystemType -eq 2) { 'laptop' } else { 'desktop' })
  spec = [ordered]@{
    model = "$($cs.Manufacturer) $($cs.Model)".Trim()
    cpu = "$($cpu.Name)".Trim() + ", $($cpu.NumberOfLogicalProcessors) threads"
    ram = '{0:N0} GB' -f ($cs.TotalPhysicalMemory / 1GB)
    gpu = $gpu; disk = $disk
    os = "$($os.Caption) $($os.Version)".Trim()
  }
  hw = [ordered]@{
    board = @{ maker = "$($board.Manufacturer)".Trim(); model = "$($board.Product)".Trim(); bios = "$($bios.SMBIOSBIOSVersion)".Trim() }
    cpu = @{ name = "$($cpu.Name)".Trim(); cores = [int]$cpu.NumberOfCores; threads = [int]$cpu.NumberOfLogicalProcessors; socket = "$($cpu.SocketDesignation)".Trim() }
    ram = @{ slots = $slots; max = $most; sticks = @($sticks) }
    gpus = @($gpus); disks = @($disks); vols = @($vols); screens = @($screens); battery = $battery
  }
  services = @($services); keys = @($keys)
}
$scan | ConvertTo-Json -Depth 7 -Compress
}

# Secrets are stored encrypted for your Windows account.
function Protect([string]$s) { if ($s) { ConvertTo-SecureString $s -AsPlainText -Force | ConvertFrom-SecureString } else { '' } }
function Unprotect([string]$s) { if ($s) { (New-Object Net.NetworkCredential('', (ConvertTo-SecureString $s))).Password } else { '' } }
function Get-Config {
  if (-not (Test-Path $cfgFile)) { return $null }
  $c = Get-Content $cfgFile -Raw | ConvertFrom-Json
  $h = @{ 'X-Quest-Token' = (Unprotect $c.token); 'X-Quest-Version' = "$ver" }
  if ($c.cfId) { $h['CF-Access-Client-Id'] = $c.cfId; $h['CF-Access-Client-Secret'] = (Unprotect $c.cfSecret) }
  @{ url = $c.url; name = $c.name; headers = $h; repo = "$($c.repo)" }
}
function Get-Status($err) { try { [int]$err.Exception.Response.StatusCode } catch { 0 } }
function Stop-Helper {
  Remove-ItemProperty $runKey -Name QuestHelper -ErrorAction SilentlyContinue
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like "*$app*run*" } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
function Install-Helper {
  if (-not $Url -or -not $Code) { throw 'Copy the full command from the website.' }
  $base = $Url.TrimEnd('/')
  $n = $(if ($Name) { $Name } else { $env:COMPUTERNAME }).ToLower() -replace '[^a-z0-9_-]', '-'
  $h = @{ 'X-Quest-Code' = $Code }
  $old = Get-Config
  if ($old) { $h['X-Quest-Token'] = $old.headers['X-Quest-Token'] }
  if ($CfId) { $h['CF-Access-Client-Id'] = $CfId; $h['CF-Access-Client-Secret'] = $CfSecret }
  try { $token = "$(Invoke-RestMethod -Method Post -Uri "$base/agent.php?do=pair" -Headers $h -Body $n -ContentType 'text/plain')" }
  catch { throw "Could not connect: $($_.Exception.Message) $($_.ErrorDetails.Message)" }
  if ($token -notmatch '^[0-9a-f]{48}$') { throw 'Could not connect: that was not an answer from Quest base. Check the Cloudflare Access rule for agent.php.' }
  New-Item -ItemType Directory -Force $dir | Out-Null
  @{ url = $base; name = $n; token = (Protect $token); cfId = $CfId; cfSecret = (Protect $CfSecret); repo = $(if ($Updates -match '^[\w.-]+/[\w.-]+$') { $Updates } else { '' }) } | ConvertTo-Json | Set-Content $cfgFile -Encoding UTF8
  if ($PSCommandPath -ne $app) { Copy-Item $PSCommandPath $app -Force }
  Stop-Helper
  $line = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$app`" run"
  Set-ItemProperty $runKey -Name QuestHelper -Value "powershell.exe $line"
  Start-Process powershell.exe -ArgumentList $line -WindowStyle Hidden
  "$n is connected. It will appear on the website in a moment."
}
function Send-Text($c, [string]$do, [string]$text) {
  Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($c.url)/agent.php?do=$do" -Headers $c.headers -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($text)) -TimeoutSec 60 | Out-Null
}
# Fetches a newer helper from GitHub. Returns $true when there is one to switch to.
function Update-Self($c) {
  if (-not $c.repo) { return $false }
  $from = "$raw/$($c.repo)/main/helper"; $fresh = "$app.new"
  try {
    $t = (Invoke-WebRequest -UseBasicParsing "$from/VERSION" -TimeoutSec 20).Content
    if ($t -is [byte[]]) { $t = [Text.Encoding]::ASCII.GetString($t) }
    $new = [int]("$t" -replace '\D', '')
    if ($new -le $ver) { return $false }
    Invoke-WebRequest -UseBasicParsing "$from/quest-helper.ps1" -OutFile $fresh -TimeoutSec 60
    $bad = $null
    [void][Management.Automation.Language.Parser]::ParseFile($fresh, [ref]$null, [ref]$bad)
    if ($bad.Count -or -not (Select-String -Path $fresh -Pattern "^\`$ver = $new\s*$" -Quiet)) { throw 'Not a usable helper.' }
    Move-Item $fresh $app -Force
    return $true
  } catch { Remove-Item $fresh -ErrorAction SilentlyContinue; return $false }
}
function Start-Loop {
  $one = New-Object Threading.Mutex($false, 'QuestBaseHelper')
  try { if (-not $one.WaitOne(0)) { return } } catch [Threading.AbandonedMutexException] { }
  $c = Get-Config
  if (-not $c) { throw 'Not connected yet.' }
  $body = Join-Path $dir 'task.tmp'; $answer = Join-Path $dir 'answer.tmp'
  $last = [datetime]::MinValue; $checked = [datetime]::MinValue; $wait = 5
  while ($true) {
    if (((Get-Date) - $checked).TotalSeconds -ge 1800) {
      $checked = Get-Date
      if (Update-Self $c) {
        $one.ReleaseMutex()
        Start-Process powershell.exe -ArgumentList "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$app`" run" -WindowStyle Hidden
        return
      }
    }
    try {
      if (((Get-Date) - $last).TotalSeconds -ge 300) {
        $tags = ''
        try { $tags = (Invoke-WebRequest -UseBasicParsing "$ollama/api/tags" -TimeoutSec 5).Content } catch { }
        Send-Text $c 'models' $tags
        $last = Get-Date
      }
      # Tasks and answers go through files as raw bytes, so no text gets garbled.
      $r = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($c.url)/agent.php?do=next" -Headers $c.headers -Body '' -OutFile $body -PassThru -TimeoutSec 60
      switch ("$($r.Headers['X-Quest-Do'])") {
        'wait' { }
        'scan' { Send-Text $c 'scan' (Get-Scan $c.name) }
        'ask' {
          $job = "$($r.Headers['X-Quest-Job'])"
          try { Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$ollama/api/chat" -InFile $body -ContentType 'application/json' -OutFile $answer -TimeoutSec 600 }
          catch {
            $why = "$($_.ErrorDetails.Message)"
            if ($why -notmatch '^\s*\{') { $why = '{"error":"Ollama is not answering on this computer, or took over 10 minutes"}' }
            [IO.File]::WriteAllText($answer, $why)
          }
          foreach ($try in 1..3) {
            try { Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($c.url)/agent.php?do=result&job=$job" -Headers $c.headers -InFile $answer -ContentType 'application/json' -TimeoutSec 60 | Out-Null; break }
            catch { Start-Sleep 5 }
          }
          Remove-Item $body, $answer -ErrorAction SilentlyContinue
        }
        default { throw 'That was not an answer from Quest base.' }
      }
      $wait = 5
    }
    catch {
      if ((Get-Status $_) -eq 401) { Remove-ItemProperty $runKey -Name QuestHelper -ErrorAction SilentlyContinue; return }
      Start-Sleep $wait
      $wait = [Math]::Min($wait * 2, 60)
    }
  }
}

$me = $env:COMPUTERNAME.ToLower()
switch ($Action) {
  'install' { Install-Helper }
  'run' { Start-Loop }
  'show' { Get-Scan $me }
  'copy' { Set-Clipboard -Value (Get-Scan $me); 'Copied. Paste it under Import a scan.' }
  'uninstall' { Stop-Helper; Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue; 'Removed. Also press Disconnect on the website.' }
  default { Get-Content $PSCommandPath -TotalCount 10 }
}
QUEST_FILE_END

cat > "$dir/system/apache.conf" <<'QUEST_FILE_END'
# Quest base's own Apache. It is separate from the main Apache on this server,
# so nothing here changes your other sites. It runs as the user "quest".
# Only this machine can reach it. Do not remove 127.0.0.1.
Listen 127.0.0.1:__PORT__
ServerName localhost
ServerRoot /etc/apache2
DefaultRuntimeDir /run/quest-web
PidFile /run/quest-web/apache.pid
Mutex file:/run/quest-web default
ErrorLog "syslog:daemon:quest-web"
LogLevel warn

LoadModule mpm_event_module /usr/lib/apache2/modules/mod_mpm_event.so
LoadModule authz_core_module /usr/lib/apache2/modules/mod_authz_core.so
LoadModule dir_module /usr/lib/apache2/modules/mod_dir.so
LoadModule mime_module /usr/lib/apache2/modules/mod_mime.so
LoadModule headers_module /usr/lib/apache2/modules/mod_headers.so
LoadModule rewrite_module /usr/lib/apache2/modules/mod_rewrite.so
LoadModule proxy_module /usr/lib/apache2/modules/mod_proxy.so
LoadModule proxy_fcgi_module /usr/lib/apache2/modules/mod_proxy_fcgi.so

StartServers 1
ServerLimit 2
ThreadsPerChild 25
MaxRequestWorkers 50
Timeout 60
ProxyTimeout 60
LimitRequestBody 2097152
ServerTokens Prod
ServerSignature Off
TraceEnable Off
TypesConfig /etc/mime.types
AddType application/manifest+json .webmanifest
AddDefaultCharset utf-8

DocumentRoot /opt/quest-base/public
Header always set X-Frame-Options DENY
Header always set X-Content-Type-Options nosniff
Header always set Referrer-Policy no-referrer
Header always set Strict-Transport-Security "max-age=31536000"
# Only the page's own scripts may run, and it may talk only to this server.
Header always set Content-Security-Policy "default-src 'none'; script-src 'self' 'sha256-GKFkl5Tk/WN25DogXLaXVO8kR1b5gZCS6hOMOVvw/1E='; style-src 'self' 'unsafe-inline'; font-src 'self'; connect-src 'self'; img-src 'self' data:; manifest-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'"
# Never let a password travel without encryption.
RewriteEngine On
RewriteCond %{HTTP:X-Forwarded-Proto} =http
RewriteRule ^ https://%{HTTP_HOST}%{REQUEST_URI} [R=301,L]

<Directory />
  AllowOverride None
  Options None
  Require all denied
</Directory>
<Directory /opt/quest-base/public>
  DirectoryIndex index.html
  AcceptPathInfo Off
  <FilesMatch "^(|index\.html|api\.php|agent\.php|app\.(js|webmanifest)|index\.css|icon-(180|192|512)\.png|comic-relief-latin-(400|700)-normal\.woff2)$">
    Require all granted
  </FilesMatch>
  # File names stay the same between versions, so browsers and Cloudflare must ask each time.
  <FilesMatch "\.(html|js|css|webmanifest|png|woff2)$">
    Header set Cache-Control no-cache
  </FilesMatch>
  <FilesMatch "^(api|agent)\.php$">
    SetHandler "proxy:unix:/run/quest-php/php.sock|fcgi://localhost"
  </FilesMatch>
</Directory>
QUEST_FILE_END

cat > "$dir/system/php-fpm.conf" <<'QUEST_FILE_END'
; Quest base's own PHP. It is separate from any other PHP pool on this server.
[global]
error_log = syslog
syslog.ident = quest-php
daemonize = no
[quest]
listen = /run/quest-php/php.sock
listen.mode = 0660
pm = ondemand
; Each connected computer keeps one waiting, so this is room for about 15.
pm.max_children = 20
pm.process_idle_timeout = 30s
; Passes the settings from /etc/quest-base/quest.env to PHP.
clear_env = no
catch_workers_output = yes
php_admin_flag[expose_php] = off
php_admin_flag[display_errors] = off
php_admin_flag[log_errors] = on
php_admin_value[open_basedir] = /opt/quest-base:/var/lib/quest-base:/tmp
QUEST_FILE_END

cat > "$dir/system/quest-php.service" <<'QUEST_FILE_END'
[Unit]
Description=Quest base PHP
After=network.target

[Service]
User=quest
Group=quest
ExecStart=__FPM__ --nodaemonize --fpm-config /opt/quest-base/system/php-fpm.conf
EnvironmentFile=/etc/quest-base/quest.env
Environment=QUEST_DB=/var/lib/quest-base/quest.sqlite
StateDirectory=quest-base
StateDirectoryMode=0700
RuntimeDirectory=quest-php
RuntimeDirectoryMode=0750
Restart=on-failure
RestartSec=5
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
PrivateDevices=true
ProtectKernelTunables=true
ProtectControlGroups=true
RestrictSUIDSGID=true
CapabilityBoundingSet=

[Install]
WantedBy=multi-user.target
QUEST_FILE_END

cat > "$dir/system/quest-web.service" <<'QUEST_FILE_END'
[Unit]
Description=Quest base web server
After=network.target quest-php.service
Requires=quest-php.service

[Service]
User=quest
Group=quest
ExecStart=/usr/sbin/apache2 -f /opt/quest-base/system/apache.conf -DFOREGROUND

RuntimeDirectory=quest-web
RuntimeDirectoryMode=0750
Restart=on-failure
RestartSec=5
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
PrivateDevices=true
ProtectKernelTunables=true
ProtectControlGroups=true
RestrictSUIDSGID=true
CapabilityBoundingSet=

[Install]
WantedBy=multi-user.target
QUEST_FILE_END

cat > "$dir/system/update.sh" <<'QUEST_FILE_END'
#!/usr/bin/env bash
# Updates Quest base from GitHub. quest-update.timer runs this as root.
RAW=https://raw.githubusercontent.com
main() {
  set -euo pipefail
  app=/opt/quest-base; keep=/var/lib/quest-update
  repo=$(sed -n 's/^QUEST_REPO=//p' /etc/quest-base/quest.env | tail -n 1)
  [[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || { echo "Automatic updates are off."; return 0; }
  from="$RAW/$repo/main"; have=$(cat "$app/VERSION")
  new=$(curl -fsS --max-time 20 "$from/VERSION" | tr -d '\r\n ') || { echo "Could not reach GitHub. Trying again later."; return 0; }
  [[ $new =~ ^[0-9]{1,6}$ ]] || { echo "VERSION on GitHub is not a number."; return 0; }
  [ "$new" -gt "$have" ] || { echo "Version $have is the newest."; return 0; }
  mkdir -p -m 700 "$keep"
  [ "$(cat "$keep/failed" 2>/dev/null)" != "$new" ] || { echo "Version $new did not work before. Waiting for the next one."; return 0; }

  work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
  curl -fsS --max-time 120 "$from/quest-install.sh" -o "$work/install.sh"
  # GitHub can serve a mix of old and new for a few minutes. Then just wait.
  bash -n "$work/install.sh" && grep -qx "VERSION=$new" "$work/install.sh" || { echo "Version $new is not complete yet. Trying again later."; return 0; }

  echo "Updating from version $have to $new."
  rm -rf "$keep/app" "$keep/units"; cp -a "$app" "$keep/app"; mkdir "$keep/units"; cp -a /etc/systemd/system/quest-* "$keep/units/"
  rm -f /var/lib/quest-base/before-update.sqlite
  runuser -u quest -- php -r '(new PDO("sqlite:/var/lib/quest-base/quest.sqlite"))->exec("VACUUM INTO \"/var/lib/quest-base/before-update.sqlite\"");'
  if bash "$work/install.sh" auto; then rm -f "$keep/failed"; echo "Updated to version $new."; return 0; fi

  echo "Version $new did not work. Going back to version $have."
  echo "$new" > "$keep/failed"
  rm -rf "$app"; cp -a "$keep/app" "$app"; cp -a "$keep"/units/. /etc/systemd/system/
  systemctl daemon-reload; systemctl restart quest-php; systemctl restart quest-web
  return 1
}
# Read to the end before starting, because an update replaces this file.
main "$@"; exit
QUEST_FILE_END

cat > "$dir/system/quest-update.service" <<'QUEST_FILE_END'
[Unit]
Description=Update Quest base from GitHub
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/bin/bash /opt/quest-base/system/update.sh
QUEST_FILE_END

cat > "$dir/system/quest-update.timer" <<'QUEST_FILE_END'
[Unit]
Description=Look for Quest base updates

[Timer]
OnBootSec=5min
OnUnitActiveSec=30min
RandomizedDelaySec=3min

[Install]
WantedBy=timers.target
QUEST_FILE_END

base64 -d <<QUEST_FILE_END | tar -xzm --no-same-owner -C "$dir/public"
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
nv+qn3P1Fdz3z07l15ku8hhvMxrub5NyAlZ2XfPtMJ+zVtln3BYc/nbu4YSdq6Z8O+pXy/Xm2dMfyc8Getw0Gb7h9rM2XaLexZna5XXrl5qyZjD18AwPMBnE
TvbrFN2H4/2uaKTJjz37XgzN65EXS7kYG+e77PfB8tjqfRbTHrVDcyyW/X6sDQXMjW4319jM/yn9Ud+9JutF32I77CRQJbpXUoOa7plb3zGqM89l6IU+lYt7
LU14+en3/k9v+EfUPUIuT95cdGfDtbi7hxXWnDuFR+tqygtUSvGjbSuKOnrkMvwX3lkb03Ni8qcr61MHrRheaFbIeLlv+dL8Ngt2hb2vzSzcVUzN2+YyHuzu
B1ZXx8fMR19arr1UW3uxfSf/F3ePHk1Pj1X4T03em3YosSB0ddvEly/v33k45viR4onTO1l/+LEqv/T1kRHs82kLa6hwi78+C8YGwDj8qhrs99iBqxZtWxFl
GjkxRHxE3rl82xYXsKRNCOGZrzePs66s31u8e75/qxWZf/zZD7810M3jScz17EAPm6kObczuH23jse+K+f3z791ujpxGSUqL7mpzaxRYfp5m7q/qWTphV9C2
JTnFvqk1bx5fLd9yy39sHS2/YJ4X/7b07qlRgwL3Lnoz50nZ1bLa4GvX87JOil6J4u3u3UqT7I+LftHvd+nAV4v3BZej76SLXcZb+n2/2JSSPb300i+TlIcn
j3BL3FHV7TfhkpOVPPnFfj1Pmh3y2rUoc4DbnEmcsSmnp7p+iHhz9/75V/aHrW/JSrljdjAj3y3KyHRUqSXZoJPUrWFvlxbed6+7ZzehrbVgNOW3iTPNVvMZ
Vu2qS15XfvzeNO7P+Cc8s7Xj67cO+bk9q65vSN5+q81mH/MWli0eGzb5gWjuAvPqIy6XbUUzNuW1f/fvEbzaF757r348lxKQ+UflQifkyA9jw6IuOfbKmPLd
sZnz59lHbFj4KbZqSew0sOOnbvZbXG9bnT/Db8b4g2NDQk+9ex47uebslQvtj2Y1nAxsqDl4Yc6sjFP0zYO375ya0rA6WOzfdvfQ5YXOPdta/LzmvjvPf2DA
2xU7FiY9mB/7+7otK+3Y8+tKrA5tKQh8Wz4p5DSv8tJmz63lFPuRo4VVcWf2XYiwz0vuuSKhYq9nev32bTJxzI4zVdNr/migze8me14ybPIm/0fjRw3rH5h1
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
QUEST_FILE_END
chown -R root:root "$app"; chmod 644 "$app"/public/* "$app"/helper/* "$app"/system/*
printf "%s\n" "$VERSION" > "$app/VERSION"
echo "Written to $app"

say "3. Settings"
[ -f "$env" ] || (umask 077; printf 'QUEST_USER=%s\nQUEST_PORT=\n' "$(printf %s "${SUDO_USER:-kp}" | tr -cd 'a-zA-Z0-9_-')" > "$env")
chmod 600 "$env"
val() { sed -n "s/^$1=//p" "$env" | tail -n 1; }
put() { local t; t=$(umask 077; mktemp "$env.XXXXXX"); { grep -v "^$1=" "$env" || true; printf '%s=%s\n' "$1" "$2"; } > "$t"; mv "$t" "$env"; }
drop() { local t; t=$(umask 077; mktemp "$env.XXXXXX"); { grep -v "^$1=" "$env" || true; } > "$t"; mv "$t" "$env"; }
me=$(val QUEST_USER); shown=""
if [ "$mode" = auto ] && { [ -z "$(val QUEST_PASSWORD_HASH)" ] || [ -z "$(val QUEST_TOTP)" ]; }; then die "the login is not set up yet, so this needs a person."; fi
 reset=0
[ "${1:-}" != login ] || reset=1
hash() { printf %s "$1" | php -r 'echo password_hash(stream_get_contents(STDIN), PASSWORD_BCRYPT, ["cost" => 12]);'; }
# Older installs kept the password itself. Keep only a hash of it from now on.
if [ -n "$(val QUEST_PASSWORD)" ]; then put QUEST_PASSWORD_HASH "$(hash "$(val QUEST_PASSWORD)")"; drop QUEST_PASSWORD; echo "Your earlier password still works."; fi
if [ $reset = 1 ] || [ -z "$(val QUEST_PASSWORD_HASH)" ]; then
  while :; do
    echo "Choose a password with at least 12 characters, or press Enter to get a random one."
    read -r -s -p "Password (hidden while you type): " a </dev/tty; echo
    if [ -z "$a" ]; then a=$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n'); shown=$a; break; fi
    if [ ${#a} -lt 12 ] || [ ${#a} -gt 72 ]; then echo "That needs 12 to 72 characters."; continue; fi
    read -r -s -p "Once more: " b </dev/tty; echo
    [ "$a" = "$b" ] && break; echo "Those were different. Try again."
  done
  put QUEST_PASSWORD_HASH "$(hash "$a")"; unset a b
fi
if [ $reset = 1 ] || [ -z "$(val QUEST_TOTP)" ]; then
  s=$(php -r '$a="ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"; for($i=0;$i<32;$i++) echo $a[random_int(0,31)];')
  echo; echo "Scan this with an authenticator app (Google Authenticator, Aegis, 2FAS, Bitwarden...):"; echo
  printf 'otpauth://totp/Quest%%20base:%s?secret=%s&issuer=Quest%%20base' "$me" "$s" | qrencode -t ANSIUTF8 || true
  echo "Or type this key into the app by hand: $s"; echo
  while :; do
    read -r -p "Now enter the 6-digit code it shows: " a </dev/tty
    a=$(printf %s "$a" | tr -cd 0-9)
    if printf '%s %s' "$s" "$a" | php -r '[$s,$c]=explode(" ",stream_get_contents(STDIN)); require "/opt/quest-base/public/lib.php"; exit(totp_step($s,$c)>0?0:1);'; then break; fi
    echo "That code is not right. Wait for the next one. If it keeps failing, check the clock on this server (now $(date)) and on your phone."
  done
  put QUEST_TOTP "$s"; unset s
fi
repo=kp1304/quest-base
if [ "$mode" = updates ] || [ -z "$(val QUEST_REPO)" ]; then
  [ "$mode" != auto ] || die "updates are not turned on."
  echo; echo "Quest base can update itself from https://github.com/$repo, and so can the helpers you connect."
  echo "Whoever controls that GitHub account then decides what runs here, so keep 2-step login on for it."
  if yes "Turn on automatic updates?"; then put QUEST_REPO "$repo"; else put QUEST_REPO off; fi
fi
systemctl stop quest-web 2>/dev/null || true
port=$(val QUEST_PORT); port=${port:-8088}; sleep 0.5
if [ "$mode" = auto ] && (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then die "port $port is taken by something else."; fi
while (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; do port=$((port + 1)); done
put QUEST_PORT "$port"
echo "Saved in $env. Port $port."

say "4. Start"
sed -i "s|__PORT__|$port|" "$app/system/apache.conf"
for u in quest-php quest-web; do
  sed "s|__FPM__|$FPM|" "$app/system/$u.service" > "/etc/systemd/system/$u.service"
done
install -d -o quest -g quest -m 750 /run/quest-web
/usr/sbin/apache2 -t -f "$app/system/apache.conf" 2>&1 | grep -v '^Syntax OK' || true
cp "$app/system/quest-update.service" "$app/system/quest-update.timer" /etc/systemd/system/
systemctl daemon-reload
systemctl enable quest-php quest-web >/dev/null 2>&1
systemctl restart quest-php && systemctl restart quest-web || { journalctl -u quest-php -u quest-web -n 30 --no-pager; die "a service did not start. The log is above."; }
code=000; for i in $(seq 20); do code=$(curl -s -H 'X-Quest: 1' -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/api.php" || true); [ "$code" = 401 ] && break; sleep 0.5; done
[ "$code" = 401 ] || { journalctl -u quest-php -u quest-web -n 30 --no-pager; die "Quest base did not start properly (answer: $code). The log is above."; }
if [ $reset = 1 ]; then runuser -u quest -- php -r '(new PDO("sqlite:/var/lib/quest-base/quest.sqlite"))->exec("DELETE FROM sessions; DELETE FROM passkeys; DELETE FROM settings WHERE name = \"totp_step\"; DELETE FROM login_tries");'; echo "Every device is signed out and all passkeys are removed."; fi
if [ "$(val QUEST_REPO)" != off ]; then systemctl enable --now quest-update.timer >/dev/null 2>&1; echo "Automatic updates are on."; else systemctl disable --now quest-update.timer >/dev/null 2>&1 || true; echo "Automatic updates are off."; fi
[ "$mode" != auto ] || { echo "Now running version $VERSION."; exit 0; }
echo "Quest base is running, asks for a login, and starts by itself after a reboot."

say "5. Your Cloudflare tunnel"
c=""; if command -v docker >/dev/null; then c=$(docker ps --format '{{.Names}}|{{.Image}}|{{.Networks}}' 2>/dev/null | awk -F'|' '$2 ~ /cloudflared/ && $3 != "host"{print $1; exit}' || true); fi
if systemctl is-active -q cloudflared 2>/dev/null; then echo "Found cloudflared running as a service here."
elif [ -n "$c" ]; then
  echo "cloudflared runs in the Docker container \"$c\", which cannot reach this address."
  echo "Easiest fix: make a second tunnel in Cloudflare and install it here as a service, just for Quest base."
elif pgrep -x cloudflared >/dev/null; then echo "Found cloudflared running here."
else echo "No cloudflared found running here. Set up a tunnel on this server first."; fi

say "Installed. What is left, in this order"
cat <<X
1. In Cloudflare, add a public hostname to your tunnel, pointing to:  http://localhost:$port
2. Test it:  bash quest-install.sh check https://your-address
3. Open it, sign in, go to Homelab, and press Connect a computer.

User:      $me
X
if [ -n "$shown" ]; then echo "Password:  $shown"; echo "Save it in your password manager now. It is not shown again."; fi
echo "Lost your phone or password? Run:  sudo bash quest-install.sh login"
