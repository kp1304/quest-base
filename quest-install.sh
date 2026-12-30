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
VERSION=17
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

### What runs where

**Homelab** groups services by purpose: websites and apps, AI, games, scheduled jobs, databases, network, and what runs behind the scenes. **By computer** shows the same list per machine. Each one says what it is for first, then where it runs and its address.

- Known programs are described by themselves. For your own, open it and fill in **What it is for**. Scans never overwrite that.
- `192.168.1.10:8080` can be opened from your network. "That machine only" means the port is closed to everything else.
- On Linux, programs that listen on a port are listed too, such as Apache or a database. Known descriptions are in `web/src/lib/purpose.ts`.

### Phones

Phones cannot run the helper. On the phone, sign in, press **+**, then **Phone**. The browser fills in what it knows. After a system update, press **Update this phone** on the Gear page.

An iPhone can also report its model and iOS version every day. Open the phone in Gear and press **Daily iPhone updates** for the steps. Its key can only send those two things, and **Disconnect** makes it useless at once.

### Licences and domains

Licences, domains and rented servers have their own page. Each has a term: you renew it, it renews by itself, it ends on a date, or it is perpetual. They show up on the dashboard 30 days before their date, and **Renewed** moves the date on. Dates are always yyyy-mm-dd.

### SSH between your devices

Fill in the **SSH address** of each computer or server in Gear, then open **SSH keys** and press **Connect devices**. Choose a device and who may connect to it, and paste the command there. The website only writes the command. It never runs it, and never sees a private key.

On Linux and Mac it keeps a list between two `# quest-base` lines in `~/.ssh/authorized_keys`, and short names in `~/.ssh/quest-base.conf`, so `ssh nova` works. The file from before is kept as `authorized_keys.before-quest`. On Windows it only writes the short names.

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
# It calls out to your website and opens no ports. It lists Ollama
# models, passes AI tasks to Ollama on this computer, and sends a scan. It cannot run
# commands for the website. With --updates it keeps itself up to date from that GitHub
# repository, never from the website. It never sends private SSH keys, and for cron
# jobs it reads the schedule and program name only.
VER=6
set -u
export LC_ALL=C
OLLAMA=${OLLAMA_URL:-http://127.0.0.1:11434}
conf="$HOME/.config/quest-helper"; app="$HOME/.local/share/quest-helper/quest-helper.sh"
unit="$HOME/.config/systemd/user/quest-helper.service"; plist="$HOME/Library/LaunchAgents/base.quest.helper.plist"
short() { printf %s "${1%%.*}" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9_-' '-'; }
if [ -r "$conf/name" ]; then host=$(cat "$conf/name"); else host=$(short "$(hostname -s 2>/dev/null || hostname)"); fi
q() { printf %s "$1" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g; s/^/"/; s/$/"/' ; [ -n "$1" ] || printf '""'; }
gb() { awk -v b="$1" 'BEGIN{printf "%.0f GB", b/1073741824}'; }
svc() { svcs="$svcs${svcs:+,}{\"name\":$(q "$1"),\"kind\":\"$2\",\"state\":\"$3\",\"schedule\":$(q "${4:-}"),\"image\":$(q "${5:-}"),\"ports\":[$(ports "${6:-}")],\"about\":$(q "${7:-}")}"; }
# Ports from any text: "8080" when others can reach it, "127.0.0.1:8080" when only this machine can.
ports() { printf %s "$1" | tr ', ' '\n\n' | sed 's/->.*//; s/\(:[0-9]*\)-[0-9]*$/\1/; s/%[^:]*:/:/' | awk -F: 'NF>1&&$NF~/^[0-9]+$/{p=$NF;h=substr($0,1,length($0)-length(p)-1); if(h~/^127\.|^\[?::1\]?$/){if(!(p in l)){l[p]=1;o[++n]=p}} else {if(!(p in l))o[++n]=p;l[p]=2}} END{for(i=1;i<=n&&i<=12;i++)printf "%s\"%s%s\"",(i>1?",":""),(l[o[i]]==1?"127.0.0.1:":""),o[i]}'; }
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
  # Which service listens where. Needs no root.
  listen=$(ss -ltnH --cgroup 2>/dev/null | awk '{u=$NF; if(u!~/\.service$/)next; sub(/.*\//,"",u); sub(/\.service$/,"",u); print u, $4}')
  about() { systemctl show -p Description --value "$1.service" 2>/dev/null; }
  # Services you added yourself: real files here, not the links packages make.
  done_=' '
  for f in /etc/systemd/system/*.service; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue; n=$(basename "$f" .service)
    case $n in snap*|*@) continue;; esac
    done_="$done_$n "; p=$(printf '%s\n' "$listen" | awk -v n="$n" '$1==n{print $2}')
    # A job that runs on a timer is not broken when it is idle.
    if systemctl is-active -q "$n" 2>/dev/null; then svc "$n" system running "" "" "$p" "$(about "$n")"
    elif systemctl is-active -q "$n.timer" 2>/dev/null; then svc "$n" cron running "On a timer" "" "" "$(about "$n")"
    else svc "$n" system stopped "" "" "" "$(about "$n")"; fi
  done
  # Installed programs that others can talk to, such as Apache or a database.
  for n in $(printf '%s\n' "$listen" | awk '!s[$1]++{print $1}'); do
    case "$done_" in *" $n "*) continue;; esac
    case $n in systemd-*|cups*|avahi*|rpcbind|chrony*|docker|containerd|user@*|*[!A-Za-z0-9@._-]*) continue;; esac
    svc "$n" system running "" "" "$(printf '%s\n' "$listen" | awk -v n="$n" '$1==n{print $2}')" "$(about "$n")"
  done
fi

if command -v docker >/dev/null 2>&1; then
  while IFS='|' read -r n st im po; do [ -n "$n" ] || continue
    [ "$st" = running ] || st=stopped
    svc "$n" container "$st" "" "$im" "$(printf %s "$po" | tr ',' '\n' | grep -e '->')"
  done < <(docker ps -a --format '{{.Names}}|{{.State}}|{{.Image}}|{{.Ports}}' 2>/dev/null)
fi
while IFS='|' read -r when n; do [ -n "$n" ] && svc "$n" cron running "$when"; done < <(crontab -l 2>/dev/null | awk '
  /^[ \t]*(#|$)/ || /^[ \t]*[A-Za-z_]+[ \t]*=/ {next}
  { i=($1 ~ /^@/)?2:6; w=$1; for(k=2;k<i;k++) w=w" "$k
    while($i ~ /^[A-Za-z_][A-Za-z0-9_]*=/ || $i ~ /^([^ ]*\/)?(cd|sudo|bash|sh|php|python3?|env|nice)$/ ) { if($i=="cd"){while(i<=NF && $i!="&&" && $i!~/;$/) i++} i++ }
    n=$i; sub(/.*\//,"",n); if(n=="artisan") n=n" "$(i+1); if(n!="") print w"|"n }')
for a in steam:game sunshine:game ollama:system cloudflared:system; do case "$svcs" in *"\"name\":\"${a%%:*}\""*) continue;; esac; up "${a%%:*}" && svc "${a%%:*}" "${a##*:}" running; done
[ "$(uname)" = Darwin ] && up steam_osx && svc steam game running

for f in "$HOME"/.ssh/*.pub; do
  [ -f "$f" ] || continue; IFS= read -r l < "$f" || [ -n "$l" ] || continue
  case $l in ssh-*|ecdsa-*|sk-*) keys="$keys${keys:+,}{\"name\":$(q "$host $(basename "$f" .pub)"),\"pub\":$(q "$l")}";; esac
done

json="{\"scan\":1,\"host\":$(q "$host"),\"addr\":$(q "$(my_address)"),\"kind\":\"$kind\",\"spec\":{\"model\":$(q "$model"),\"cpu\":$(q "$cpu"),\"ram\":$(q "$ram"),\"gpu\":$(q "$gpu"),\"disk\":$(q "$disk"),\"os\":$(q "$os")},\"hw\":{\"board\":{\"maker\":$(q "$bmaker"),\"model\":$(q "$bmodel"),\"bios\":$(q "$bios")},\"cpu\":{\"name\":$(q "${cpu%%, *}"),\"cores\":$(num "$cores"),\"threads\":$(num "$threads")},\"ram\":{\"slots\":$(num "$slots"),\"max\":$(num "$most"),\"sticks\":[$sticks]},\"gpus\":[$gpus],\"disks\":[$disks],\"vols\":[$vols],\"screens\":[$screens],\"battery\":${bat:-null}},\"services\":[$svcs],\"keys\":[$keys]}"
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
  repo=""; while :; do case ${1:-} in --updates) repo=${2:-}; shift 2 || exit 1;; --ssh) shift;; *) break;; esac; done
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

my_address() { # ZeroTier first, because it works away from home too
  if [ "$(uname)" = Darwin ]; then
    a=$(ifconfig 2>/dev/null | awk '/^[a-z]/{i=$1} /inet /&&i~/^(feth|zt)/{print $2;exit}')
    [ -n "$a" ] || a=$(ipconfig getifaddr "$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')" 2>/dev/null)
  else
    a=$(ip -4 -o addr show 2>/dev/null | awk '$2~/^zt/{sub(/\/.*/,"",$4);print $4;exit}')
    [ -n "$a" ] || a=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p' | head -n 1)
  fi
  printf %s "$a"
}
# Versions 4 and 5 could share SSH keys. That is gone, so take its lines out again.
others_lines() { [ ! -f "$1" ] || awk '$0=="# quest-base start"{if(b!="")printf "%s",b;b=$0"\n";on=1;next} on{b=b $0"\n";if($0=="# quest-base end"){b="";on=0}next} {print} END{printf "%s",b}' "$1"; }
swap() { if cmp -s "$1" "$2"; then rm -f "$2"; elif [ -L "$1" ]; then cat "$2" > "$1"; rm -f "$2"; else chmod 600 "$2"; mv -f "$2" "$1"; fi; }
ssh_remove() (
  umask 077; cd "$HOME/.ssh" 2>/dev/null || return 0
  [ ! -f authorized_keys ] || { others_lines authorized_keys > .quest.new && swap authorized_keys .quest.new; }
  [ ! -f config ] || { grep -vx 'Include quest-base.conf' config > .quest.new; swap config .quest.new; }
  rm -f quest-base.conf quest-base.known .quest.new
)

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
  [ ! -f "$conf/ssh" ] || { ssh_remove; rm -f "$conf/ssh"; }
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
  uninstall) [ ! -f "$conf/ssh" ] || ssh_remove; stop; rm -rf "$conf" "$(dirname "$app")"; rm -f "$unit" "$plist"; echo "Removed. Also press Disconnect on the website.";;
  *) sed -n '2,11p' "$src";;
esac
QUEST_FILE_END

cat > "$dir/helper/quest-helper.ps1" <<'QUEST_FILE_END'
# Quest base helper for Windows (PowerShell 5.1 or newer, no admin rights needed).
#   install -Url ... -Code ...   connect this computer (the website writes this for you)
#   show        print exactly what a scan would send
#   copy        copy a scan, to paste under "Import a scan"
#   uninstall   stop and remove the helper
# It calls out to your website and opens no ports. It lists Ollama
# models, passes AI tasks to Ollama on this computer, and sends a scan. It cannot run
# commands for the website. With -Updates it keeps itself up to date from that GitHub
# repository, never from the website. It never sends private SSH keys.
param([Parameter(Position = 0)][string]$Action = 'help', [string]$Url, [string]$Code, [string]$CfId, [string]$CfSecret, [string]$Name, [string]$Updates, [switch]$Ssh)
$ver = 6
$raw = 'https://raw.githubusercontent.com'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$ollama = $(if ($env:OLLAMA_URL) { $env:OLLAMA_URL } else { 'http://127.0.0.1:11434' })
$dir = Join-Path $env:LOCALAPPDATA 'QuestHelper'
$app = Join-Path $dir 'quest-helper.ps1'
$cfgFile = Join-Path $dir 'config.json'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

# "8080" when others can reach it, "127.0.0.1:8080" when only this machine can.
function Get-Ports([string]$text) {
  $open = [ordered]@{}
  foreach ($m in [regex]::Matches($text, '([^\s,]+):(\d+)(?:-\d+)?->')) { $p = $m.Groups[2].Value; $here = $m.Groups[1].Value -match '^(127\.|\[?::1\]?$)'; if (-not $open.Contains($p) -or -not $here) { $open[$p] = -not $here } }
  @($open.Keys | Select-Object -First 12 | ForEach-Object { if ($open[$_]) { $_ } else { "127.0.0.1:$_" } })
}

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
  foreach ($l in @(docker ps -a --format '{{.Names}}|{{.State}}|{{.Image}}|{{.Ports}}' 2>$null)) {
    $p = "$l".Split('|')
    if ($p.Count -ge 4) { $services += @{ name = $p[0]; kind = 'container'; state = $(if ($p[1] -eq 'running') { 'running' } else { 'stopped' }); image = $p[2]; ports = @(Get-Ports $p[3]) } }
  }
}
foreach ($a in @(@('steam','game'), @('sunshine','game'), @('ollama','system'), @('cloudflared','system'), @('laragon','system'))) {
  $ps = @(Get-Process -Name $a[0])
  if ($ps) { $services += @{ name = $a[0]; kind = $a[1]; state = 'running'; ports = @(Get-Ports ((Get-NetTCPConnection -State Listen | Where-Object { $ps.Id -contains $_.OwningProcess } | ForEach-Object { "$($_.LocalAddress):$($_.LocalPort)->" }) -join ',')) } }
}
# Scheduled tasks in the top folder that you made yourself.
Get-ScheduledTask -TaskPath '\' | Where-Object { $_.Author -like "*\$env:USERNAME" } | ForEach-Object {
  $services += @{ name = $_.TaskName; kind = 'cron'; state = $(if ($_.State -eq 'Disabled') { 'stopped' } else { 'running' }); schedule = 'Windows scheduled task'; about = "$($_.Description)" }
}

$keys = @(Get-ChildItem "$env:USERPROFILE\.ssh\*.pub" | ForEach-Object {
  $l = "$(Get-Content $_.FullName -TotalCount 1)"
  if ($l -match '^(ssh-|ecdsa-|sk-)') { @{ name = "$name $($_.BaseName)"; pub = $l } }
})

$scan = [ordered]@{
  scan = 1; host = $name; addr = "$(Get-Address)"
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
function Get-Address { # ZeroTier first, because it works away from home too
  $all = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notmatch '^(127|169\.254)\.' })
  $zt = @($all | Where-Object { $_.InterfaceAlias -like 'ZeroTier*' })
  if ($zt) { return $zt[0].IPAddress }
  $r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1
  "$(@($all | Where-Object { $_.InterfaceIndex -eq $r.InterfaceIndex })[0].IPAddress)"
}
# Versions 4 and 5 could share SSH keys. That is gone, so take its lines out again.
$sshOn = Join-Path $dir 'ssh-on'
function Read-Lines([string]$f) { if (Test-Path $f) { @([IO.File]::ReadAllLines($f)) } else { @() } }
function Write-Lines([string]$f, $lines) { if ((@(Read-Lines $f) -join "`n") -cne (@($lines) -join "`n") -or -not (Test-Path $f)) { [IO.File]::WriteAllLines($f, [string[]]@($lines)) } }
# Everything except what Quest base put there. An unfinished block is left alone.
function Get-OtherLines([string]$f) {
  $all = @(Read-Lines $f); $a = [array]::IndexOf($all, '# quest-base start'); $b = [array]::IndexOf($all, '# quest-base end')
  for ($i = 0; $i -lt $all.Count; $i++) { if ($a -lt 0 -or $b -lt $a -or $i -lt $a -or $i -gt $b) { $all[$i] } }
}
function Remove-SshList {
  $d = Join-Path $env:USERPROFILE '.ssh'; $auth = Join-Path $d 'authorized_keys'; $cfg = Join-Path $d 'config'
  if (Test-Path $auth) { Write-Lines $auth @(Get-OtherLines $auth) }
  if (Test-Path $cfg) { Write-Lines $cfg @(Read-Lines $cfg | Where-Object { $_ -ne 'Include quest-base.conf' }) }
  Remove-Item (Join-Path $d 'quest-base.conf'), (Join-Path $d 'quest-base.known'), $sshOn -ErrorAction SilentlyContinue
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
  if (Test-Path $sshOn) { Remove-SshList }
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
  'uninstall' { Stop-Helper; if (Test-Path $sshOn) { Remove-SshList } Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue; 'Removed. Also press Disconnect on the website.' }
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
G1751SnzEqNbvbTXTn/8LmFfp89oOPugC8e/8sNb9j3/g712T8z4y5LzZxx+2bXfOjXV0/bwQbm79uv7xXWXvLrlK+knv7bmpT/8tfq1p1pO3T915w33zNij
Mz022XDT2yO3bH3vJ3aZdclLwzuVdtx+x+T4lTt/5YqP9i6++NTcP1623z/m/Omvxy4KXX/t5x8pPnl5729vf2ruqg3z3imcuvC9RVusfuejtQ2PNe9/bOOl
P9VPbrjhnLZnzv6PcxY+9aePPvnS2hM+eOxXf3rojI8+/Pt9p248cnLVnzqv22/sN0nz1sfT625/YO4D5UV37hhY9+HPL3n9zWceuHuPfbL/bX6w9rY9nzth
+TXzPvrq2DYnv/fw5PDbv//es481PfHKhyvfeeHF20Z7P/e37fbb5YUT3jt347W7j7x30QfPvr6xeWjPX+7Q2Zf4xxbPr9bjJ/z0kLGxH7+zy7WHz3sttOu8
jpnnrmrcZv3JjXPKG67c8vO7nrL8zLvawqFd5t56zRaPpdaNfq/yyS0bt7pMv/GzEy0jZ93zzVk/eHGPtpu/s6jz5WseTVVe6TngxO2/cdNPNt75YcMe5/15
i09+/amzx1/Zed3q4/fYbeDKi3e96+pZB31mm0Pu+ET4ndJZd7z/8l7rfvl0+vDrTjtyzzveevynTS0vrfvLX/5xyaKTSgfceuEhK1ekD//PS1d/Rr9eK513
dNeb4Z17r+kcWr6yI3LVo3Pev/RHPW9/88p3R3c64gcbtvvLw7vv/NpIf2H9Ed985rfH/uT6Xy97ao+m81/se/z69A3xxX+zYtcuCOdPn3n9rFuvvC9zwMDY
35bcc+Ljl5Q+vf/neg+LXfbEzUvnHPNoywvPnrP0ifNa7t/QdmCt8a27P3pZ37hmn2MvO/rAtqP+eNy84T3XnDKR3adwz7X7DS7/jx+9MvalyO7znrxj910e
7+7+9fgRdy+0DvthYUZhh/vWnJJ78K6XNj6xvPfcc7omjlsUv/Pg8789WcruFBrPXnzSsuWRz/cce9j1Fx7xi51uvK10zYxvW080zTnAvH5Jcqe+vt74Ty77
69KGJ/c9bv12z+9/2aVb33j/u4+c+/tHb01vfdJpX33deuni43/zqZ/dWMmf/do9n71Oi73x8PXrVz8cTJ763dU7hN9teeXE1OI7brng7sBxt134/P5XvPWf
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
