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
VERSION=19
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

What a helper can do: list Ollama models, pass an AI task to Ollama, send a scan and, if you turned that on, send app time. The website cannot make it run commands. To see exactly what a scan sends:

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

### My day

Where you were and what your computers were used for, one day at a time. It is all kept in this server's own database, for good, until you delete it.

**Places** come from [OwnTracks](https://owntracks.org), a free app for iPhone and Android. Press **Phones** on that page, add the phone, and paste the address it gives you into the app with its mode on **HTTP**. It then reports after you moved about 500 m, at most once every 5 minutes. A phone's address can only add places. **Pause** stops saving them.

- A stay lasts until the first report from somewhere else, so the end can be a few minutes off.
- Name a place once, and every visit gets that name.
- The map pictures come from OpenStreetMap. It can see your address on the internet and which area you look at, not your points or visits.

**App time** needs [ActivityWatch](https://activitywatch.net) on the computer. It keeps the record there, and the helper sends a total per day, starting with the last 30 days. Turn it on at the computer itself:

    bash ~/.local/share/quest-helper/quest-helper.sh activity titles      # or: activity on, without window names
    powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\QuestHelper\quest-helper.ps1" activity-titles

- Apps and windows are sorted into work, learning and so on by themselves. Open an app in the list to change that, for the whole app or one window.
- Names of private browser windows are not kept. Other window names can still be personal, such as the subject of a mail.
- iPhones do not let any app read their screen time, so only computers are counted.

### Files, from your Nextcloud

Open **Files** and press **Connect Nextcloud**. You sign in at Nextcloud itself and press **Grant access** there. Quest base only gets its own app password, kept encrypted, which you can remove in Nextcloud under **Settings**, **Security**.

- Look, search a folder, download, upload, rename and delete. Deleted files go to Nextcloud's own bin.
- Large uploads go in pieces of 8 MB, so Cloudflare's limit per request does not matter.
- Files pass through this server and are not kept on it.
- Quest base saves a copy of its own database in **Quest base backups** every day, places and app time included. It keeps 14 days, and one from each month.

To go back to such a copy, download it, then on the server:

    sudo systemctl stop quest-web quest-php
    sudo install -o quest -g quest -m 600 quest-2026-12-31.sqlite /var/lib/quest-base/quest.sqlite
    sudo rm -f /var/lib/quest-base/quest.sqlite-wal /var/lib/quest-base/quest.sqlite-shm
    sudo systemctl start quest-php quest-web

After `quest-install.sh login` makes a new authenticator, connect Nextcloud again.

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
    foreach (['version', 'paired_at', 'activity_at'] as $c) { // added later, so older installs get them here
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
    // A tracker is a phone that reports where it is. Its history stays after it is disconnected.
    $pdo->exec("CREATE TABLE IF NOT EXISTS trackers (id TEXT PRIMARY KEY, name TEXT NOT NULL, token_hash TEXT NOT NULL, paused INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, seen_at INTEGER NOT NULL DEFAULT 0)");
    $pdo->exec('CREATE TABLE IF NOT EXISTS places (device TEXT NOT NULL, at INTEGER NOT NULL, lat REAL NOT NULL, lon REAL NOT NULL, acc INTEGER, batt INTEGER, PRIMARY KEY (device, at)) WITHOUT ROWID');
    $pdo->exec('CREATE INDEX IF NOT EXISTS places_at ON places (at)');
    $pdo->exec('CREATE TABLE IF NOT EXISTS activity (host TEXT NOT NULL, day TEXT NOT NULL, app TEXT NOT NULL, title TEXT NOT NULL, seconds INTEGER NOT NULL, PRIMARY KEY (day, host, app, title)) WITHOUT ROWID');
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
require __DIR__ . '/day.php';
require __DIR__ . '/nextcloud.php';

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

day_op($in);
nc_op($in);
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
        nc_backup_when_due();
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
} elseif (is_array($in['data']) && in_array($in['data']['t'] ?? '', ['asset', 'upkeep', 'quest', 'service', 'key', 'place', 'app'], true)) {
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

cat > "$dir/public/day.php" <<'QUEST_FILE_END'
<?php
// Where you were, and what you used your computers for. Kept until you delete it.
declare(strict_types=1);

/** One point from the OwnTracks app on a phone. The key can only add points for that phone. */
function track(): never
{
    $key = is_string($_GET['key'] ?? null) ? $_GET['key'] : '';
    $t = q('SELECT id, paused FROM trackers WHERE token_hash = ?', [hash('sha256', $key)])[0] ?? null;
    if (!$t) {
        out(401, ['error' => 'This phone was disconnected. Make a new address on the website']);
    }
    $j = json_decode((string) file_get_contents('php://input', false, null, 0, 65536), true);
    $num = fn (string $k) => is_int($j[$k] ?? null) || is_float($j[$k] ?? null) ? $j[$k] : null;
    [$lat, $lon, $at] = [$num('lat'), $num('lon'), (int) $num('tst')];
    // The app also sends other messages. Those get the same friendly answer, or it would keep retrying.
    if (is_array($j) && ($j['_type'] ?? '') === 'location' && !$t['paused'] && $lat !== null && $lon !== null
        && abs($lat) <= 90 && abs($lon) <= 180 && $at > 1262304000 && $at < time() + 86400) {
        $acc = $num('acc');
        $batt = $num('batt');
        q('INSERT OR IGNORE INTO places VALUES (?, ?, ?, ?, ?, ?)', [$t['id'], $at, round($lat, 6), round($lon, 6),
            $acc === null ? null : (int) max(0, min(100000, $acc)), $batt === null ? null : (int) max(0, min(100, $batt))]);
        q('UPDATE trackers SET seen_at = ? WHERE id = ?', [time(), $t['id']]);
    }
    out(200, []);
}

/** One day of app time, as ActivityWatch on that computer answered it. Replaces what was there for that day. */
function activity(string $host): never
{
    $day = (string) ($_GET['day'] ?? '');
    preg_match('/\A20\d\d-\d\d-\d\d\z/', $day) || out(422, ['error' => 'Needs a day']);
    $j = json_decode((string) file_get_contents('php://input', false, null, 0, 1048576), true);
    is_array($j) && array_is_list($j) && is_array($j[0] ?? null) || out(422, ['error' => 'Not an answer from ActivityWatch']);
    $sum = [];
    foreach ($j[0] as $e) {
        $s = $e['duration'] ?? 0;
        if (!is_array($e['data'] ?? null) || !is_numeric($s) || $s < 5) {
            continue;
        }
        $text = fn (string $k) => is_string($e['data'][$k] ?? null) ? mb_substr(trim((string) preg_replace('/[\p{C}]+/u', '', $e['data'][$k])), 0, 200) : '';
        [$app, $title] = [$text('app') ?: 'Unknown', $text('title')];
        // Private windows count as browser time, but what was in them is not kept.
        if (preg_match('/incognito|inprivate|private browsing|penyamaran|samaran/i', $title)) {
            $title = '';
        }
        $sum[$app][$title] = ($sum[$app][$title] ?? 0) + $s;
    }
    db()->beginTransaction();
    q('DELETE FROM activity WHERE host = ? AND day = ?', [$host, $day]);
    foreach ($sum as $app => $titles) {
        foreach ($titles as $title => $s) {
            q('INSERT INTO activity VALUES (?, ?, ?, ?, ?)', [$host, $day, (string) $app, (string) $title, (int) min(86400, $s)]);
        }
    }
    db()->commit();
    q('UPDATE helpers SET activity_at = ? WHERE host = ?', [time(), $host]);
    out(200, ['ok' => true]);
}

function trackers(): array
{
    return q('SELECT t.id, t.name, t.paused, t.seen_at AS seen, t.token_hash <> \'\' AS linked, (SELECT COUNT(*) FROM places p WHERE p.device = t.id) AS points FROM trackers t ORDER BY t.name');
}

/** Everything the page asks about this. Returns only when the question was not for here. */
function day_op(array $in): void
{
    $id = is_string($in['id'] ?? null) ? $in['id'] : '';
    switch ($in['op'] ?? '') {
        case 'day':
            $day = (string) ($in['day'] ?? '');
            $from = (int) ($in['from'] ?? 0);
            $to = (int) ($in['to'] ?? 0);
            preg_match('/\A\d{4}-\d\d-\d\d\z/', $day) && $to > $from && $to - $from <= 90000 || out(422, ['error' => 'Needs a day']);
            // Also the points just before and after, because you slept somewhere.
            $points = q('SELECT device, at, lat, lon, acc, batt FROM places WHERE at >= ? AND at < ? ORDER BY at', [$from, $to]);
            foreach (q('SELECT id FROM trackers') as $t) {
                array_push($points, ...q('SELECT device, at, lat, lon, acc, batt FROM places WHERE device = ? AND at < ? AND at > ? ORDER BY at DESC LIMIT 1', [$t['id'], $from, $from - 14 * 86400]));
                array_push($points, ...q('SELECT device, at, lat, lon, acc, batt FROM places WHERE device = ? AND at >= ? ORDER BY at LIMIT 1', [$t['id'], $to]));
            }
            out(200, [
                'points' => $points,
                'trackers' => trackers(),
                'apps' => q('SELECT host, app, title, seconds FROM activity WHERE day = ? ORDER BY seconds DESC', [$day]),
                'days' => q('SELECT day, app, title, SUM(seconds) AS seconds FROM activity WHERE day > date(?, \'-14 days\') AND day <= ? GROUP BY day, app, title', [$day, $day]),
                'hosts' => q('SELECT host, activity_at AS seen FROM helpers ORDER BY host'),
            ]);

        case 'everywhere': // about 100 m wide squares, busiest first
            out(200, q('SELECT ROUND(lat, 3) AS lat, ROUND(lon, 3) AS lon, COUNT(*) AS n, MIN(at) AS first, MAX(at) AS last FROM places WHERE acc IS NULL OR acc <= 1000 GROUP BY 1, 2 ORDER BY n DESC LIMIT 3000'));

        case 'track_key': // a new address for one phone; its old one stops working
            $key = bin2hex(random_bytes(24));
            $name = mb_substr(trim((string) ($in['name'] ?? '')), 0, 60);
            if (!q('UPDATE trackers SET token_hash = ? WHERE id = ? RETURNING 1', [hash('sha256', $key), $id])) {
                $name !== '' || out(422, ['error' => 'Give the phone a name']);
                q('INSERT INTO trackers (id, name, token_hash, created_at) VALUES (?, ?, ?, ?)', [$id = 't' . bin2hex(random_bytes(5)), $name, hash('sha256', $key), time()]);
            }
            out(200, ['id' => $id, 'key' => $key, 'trackers' => trackers()]);

        case 'track_pause':
            q('UPDATE trackers SET paused = ? WHERE id = ?', [(int) (($in['on'] ?? false) === true), $id]);
            out(200, trackers());

        case 'track_off': // its history stays
            q("UPDATE trackers SET token_hash = '' WHERE id = ?", [$id]);
            out(200, trackers());

        case 'track_delete': // the phone and everything it sent
            q('DELETE FROM places WHERE device = ?', [$id]);
            q('DELETE FROM trackers WHERE id = ?', [$id]);
            out(200, trackers());

        case 'day_delete': // one day, or one computer's or phone's part of it
            q('DELETE FROM places WHERE at >= ? AND at < ?', [(int) ($in['from'] ?? 0), (int) ($in['to'] ?? 0)]);
            q('DELETE FROM activity WHERE day = ?', [(string) ($in['day'] ?? '')]);
            out(200, ['ok' => true]);

        case 'places_csv':
            $rows = ["phone,time_utc,latitude,longitude,accuracy_m,battery"];
            foreach (q('SELECT t.name, p.* FROM places p LEFT JOIN trackers t ON t.id = p.device ORDER BY p.at') as $p) {
                // A leading quote stops spreadsheets from running a name as a formula.
                $name = preg_replace('/\A([=+\-@])/', "'$1", (string) $p['name']);
                $rows[] = '"' . str_replace('"', '""', $name) . '",' . gmdate('Y-m-d\TH:i:s\Z', $p['at']) . ",{$p['lat']},{$p['lon']},{$p['acc']},{$p['batt']}";
            }
            out(200, ['csv' => implode("\n", $rows) . "\n"]);
    }
}
QUEST_FILE_END

cat > "$dir/public/nextcloud.php" <<'QUEST_FILE_END'
<?php
// Your own Nextcloud, seen through this website. It signs in with an app password that Nextcloud
// makes after you press "Grant access" there. This site never sees your Nextcloud password.
// Uses PHP's own web client and no XML extension, so the server needs no extra packages.
declare(strict_types=1);

const NC_CHUNK = 8388608; // the page sends large files in pieces of this size
const NC_BACKUPS = '/Quest base backups';

function setting(string $name, ?string $value = null): ?string
{
    if ($value !== null) {
        q('INSERT INTO settings VALUES (?, ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value', [$name, $value]);
        return $value;
    }
    return q('SELECT value FROM settings WHERE name = ?', [$name])[0]['value'] ?? null;
}

/** The app password is kept encrypted, with a key made from the login settings outside the database. */
function nc_key(): string
{
    return hash_hkdf('sha256', (string) getenv('QUEST_TOTP'), 32, 'quest-base nextcloud');
}

function nc_seal(string $s): string
{
    $iv = random_bytes(12);
    $out = openssl_encrypt($s, 'aes-256-gcm', nc_key(), OPENSSL_RAW_DATA, $iv, $tag);
    return base64_encode($iv . $tag . $out);
}

function nc_open(string $s): string
{
    $b = (string) base64_decode($s, true);
    $p = strlen($b) > 28 ? openssl_decrypt(substr($b, 28), 'aes-256-gcm', nc_key(), OPENSSL_RAW_DATA, substr($b, 0, 12), substr($b, 12, 16)) : false;
    return is_string($p) ? $p : '';
}

function nc_account(): ?array
{
    $a = json_decode((string) setting('nextcloud'), true);
    if (!is_array($a) || !isset($a['pass'])) {
        return null;
    }
    $a['pass'] = nc_open($a['pass']);
    return $a;
}

/** One request. Returns the status, the headers in small letters, and the open answer. */
function nc_send(string $method, string $url, array $headers = [], ?string $body = null, int $timeout = 50): array
{
    $http_response_header = [];
    $h = @fopen($url, 'rb', false, stream_context_create(['http' => [
        'method' => $method, 'header' => ['User-Agent: Quest base', 'Connection: close', ...$headers], 'content' => $body ?? '',
        'ignore_errors' => true, 'follow_location' => 0, 'timeout' => $timeout, 'protocol_version' => 1.1,
    ]]));
    if (!$h) {
        throw new RuntimeException('Nextcloud did not answer');
    }
    $status = 0;
    $got = [];
    foreach (stream_get_meta_data($h)['wrapper_data'] ?? [] as $l) {
        if (preg_match('~\AHTTP/\S+ (\d{3})~', $l, $m)) {
            [$status, $got] = [(int) $m[1], []];
        } elseif (str_contains($l, ':')) {
            [$k, $v] = explode(':', $l, 2);
            $got[strtolower($k)] = trim($v);
        }
    }
    return [$status, $got, $h];
}

function nc_text($h, int $max = 16777216): string
{
    $s = (string) stream_get_contents($h, $max);
    fclose($h);
    return $s;
}

/** A path inside your files, with every name encoded. */
function nc_path(string $p): string
{
    $parts = array_values(array_filter(explode('/', $p), fn ($x) => $x !== ''));
    if (strlen($p) > 2000 || !mb_check_encoding($p, 'UTF-8') || preg_match('/[\x00-\x1f\\\\]/', $p) || array_intersect($parts, ['.', '..'])) {
        out(422, ['error' => 'That name cannot be used']);
    }
    return $parts ? '/' . implode('/', array_map('rawurlencode', $parts)) : '';
}

/** One request to your files, signed in. $where is "files" or "uploads". */
function nc_dav(array $a, string $method, string $path, array $headers = [], ?string $body = null, string $where = 'files', int $timeout = 50): array
{
    return nc_send($method, "{$a['base']}/remote.php/dav/$where/" . rawurlencode($a['user']) . $path,
        ['Authorization: Basic ' . base64_encode("{$a['login']}:{$a['pass']}"), ...$headers], $body, $timeout);
}

function nc_need(): array
{
    $a = nc_account() ?? out(409, ['error' => 'Connect Nextcloud first']);
    return $a['pass'] !== '' ? $a : out(409, ['error' => 'The saved Nextcloud login can no longer be read. Connect it again']);
}

/** Turns a status into words, or lets a good one through. */
function nc_ok(int $status, string $what): void
{
    if ($status >= 200 && $status < 300) {
        return;
    }
    out($status === 401 ? 409 : 502, ['error' => match ($status) {
        401 => 'Nextcloud no longer accepts this login. Connect it again',
        403 => "Nextcloud does not allow that: $what",
        404 => 'That is no longer there',
        405, 412 => 'Something with that name is already there',
        409 => 'The folder for it does not exist',
        413 => 'Nextcloud says it is too large',
        423 => 'Nextcloud is still busy with that file. Try again in a moment',
        507 => 'Nextcloud is full',
        default => "Nextcloud answered $status",
    }]);
}

/** What is in a folder. The folder itself comes first in Nextcloud's answer, and is left out. */
function nc_list(array $a, string $path): array
{
    $ask = '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getcontentlength/><d:getlastmodified/></d:prop></d:propfind>';
    [$status, , $h] = nc_dav($a, 'PROPFIND', $path, ['Depth: 1', 'Content-Type: application/xml'], $ask);
    $xml = nc_text($h);
    nc_ok($status, 'open that folder');
    $list = [];
    foreach (array_slice(explode('<d:response>', $xml), 2) as $r) {
        $get = fn (string $tag) => preg_match("~<d:$tag>([^<]*)</d:$tag>~", $r, $m) ? html_entity_decode($m[1], ENT_QUOTES | ENT_XML1, 'UTF-8') : '';
        $list[] = ['name' => rawurldecode(basename(rtrim($get('href'), '/'))), 'folder' => str_contains($r, '<d:collection/>'), 'size' => (int) $get('getcontentlength'), 'at' => (int) strtotime($get('getlastmodified'))];
    }
    return $list;
}

function nc_base(string $url): string
{
    $url = trim($url);
    $url = preg_match('~\Ahttps?://~i', $url) ? $url : "https://$url";
    $u = parse_url($url);
    $host = strtolower((string) ($u['host'] ?? ''));
    $near = in_array($host, ['localhost', '127.0.0.1'], true) || (filter_var($host, FILTER_VALIDATE_IP) && !filter_var($host, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE));
    if ($host === '' || isset($u['user']) || !preg_match('~\A[a-z0-9.-]+\z~', $host) || (strtolower($u['scheme']) !== 'https' && !$near)) {
        out(422, ['error' => 'Write the address as https://cloud.example.com']);
    }
    $path = preg_replace('~/(index\.php|login|apps|remote\.php).*\z~', '', rtrim((string) ($u['path'] ?? ''), '/'));
    return strtolower($u['scheme']) . "://$host" . (isset($u['port']) ? ":{$u['port']}" : '') . $path;
}

function nc_state(): array
{
    $a = nc_account();
    $b = json_decode((string) setting('nextcloud_backup'), true) ?: [];
    return ['base' => $a['base'] ?? '', 'user' => $a['user'] ?? '', 'backup' => ($b['on'] ?? true) === true, 'backed' => (int) ($b['at'] ?? 0), 'trouble' => (string) ($b['error'] ?? '')];
}

/** Sends the whole database to Nextcloud. Sign-ins and this login are taken out of the copy first. */
function nc_backup(array $a): void
{
    $file = dirname((string) (getenv('QUEST_DB') ?: '/data/quest.sqlite')) . '/to-nextcloud.sqlite';
    @unlink($file);
    try {
        db()->exec('VACUUM INTO ' . db()->quote($file));
        $copy = new PDO('sqlite:' . $file);
        $copy->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
        $copy->exec("DELETE FROM sessions; DELETE FROM pair_codes; DELETE FROM settings WHERE name LIKE 'nextcloud%'; VACUUM");
        $copy = null;
        fclose(nc_dav($a, 'MKCOL', nc_path(NC_BACKUPS))[2]);
        $to = nc_path(NC_BACKUPS . '/quest-' . gmdate('Y-m-d') . '.sqlite');
        $size = (int) filesize($file);
        $in = fopen($file, 'rb');
        if ($size <= NC_CHUNK) {
            [$status, , $h] = nc_dav($a, 'PUT', $to, [], (string) stream_get_contents($in));
            fclose($h);
        } else {
            $dir = '/quest-' . bin2hex(random_bytes(8));
            $dest = "Destination: {$a['base']}/remote.php/dav/files/" . rawurlencode($a['user']) . $to;
            fclose(nc_dav($a, 'MKCOL', $dir, [$dest], null, 'uploads')[2]);
            for ($n = 1; !feof($in) && ($part = stream_get_contents($in, NC_CHUNK)) !== '' && $part !== false; $n++) {
                [$status, , $h] = nc_dav($a, 'PUT', sprintf('%s/%05d', $dir, $n), [$dest, "OC-Total-Length: $size"], $part, 'uploads');
                fclose($h);
                if ($status >= 300) {
                    throw new RuntimeException("Nextcloud answered $status");
                }
            }
            [$status, , $h] = nc_dav($a, 'MOVE', "$dir/.file", [$dest, 'Overwrite: T', "OC-Total-Length: $size"], null, 'uploads', 250);
            fclose($h);
        }
        fclose($in);
        if ($status < 200 || $status >= 300) {
            throw new RuntimeException($status === 507 ? 'Nextcloud is full' : ($status === 401 ? 'Nextcloud no longer accepts this login' : "Nextcloud answered $status"));
        }
        // Keep the last 14 days, and the first copy of each month.
        [$status, , $h] = nc_dav($a, 'PROPFIND', nc_path(NC_BACKUPS), ['Depth: 1']);
        preg_match_all('~quest-(\d{4}-\d\d)-(\d\d)\.sqlite</d:href>~', nc_text($h), $m, PREG_SET_ORDER);
        sort($m);
        $month = [];
        foreach ($m as [, $ym, $d]) {
            if (isset($month[$ym]) && "$ym-$d" < gmdate('Y-m-d', time() - 14 * 86400)) {
                fclose(nc_dav($a, 'DELETE', nc_path(NC_BACKUPS . "/quest-$ym-$d.sqlite"))[2]);
            }
            $month[$ym] ??= $d;
        }
    } finally {
        @unlink($file);
    }
}

/** Once a day, after an answer was sent, so nobody waits for it. A failed one is tried again after an hour. */
function nc_backup_when_due(): void
{
    $b = json_decode((string) setting('nextcloud_backup'), true) ?: [];
    if (($b['on'] ?? true) !== true || ($b['try'] ?? 0) > time() - 3600 || ($b['at'] ?? 0) > time() - 86400 || !setting('nextcloud')) {
        return;
    }
    register_shutdown_function(function () use ($b) {
        function_exists('fastcgi_finish_request') && fastcgi_finish_request();
        nc_backup_now($b);
    });
}

function nc_backup_now(array $b): void
{
    $was = setting('nextcloud_backup');
    $b['try'] = time();
    // Only one request may start it.
    if (!q('INSERT INTO settings VALUES (\'nextcloud_backup\', ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value WHERE value IS ? RETURNING 1', [json_encode($b), $was])) {
        return;
    }
    set_time_limit(600);
    try {
        nc_backup(nc_account() ?? throw new RuntimeException('Nextcloud is not connected'));
        $b['at'] = time();
        $b['error'] = '';
    } catch (Throwable $x) {
        $b['error'] = mb_substr($x->getMessage(), 0, 200);
    }
    setting('nextcloud_backup', json_encode($b));
}

/** Everything the Files page asks. Returns only when the question was not for here. */
function nc_op(array $in): void
{
    $str = fn (string $k) => is_string($in[$k] ?? null) ? $in[$k] : '';
    try {
        switch ($in['op'] ?? '') {
            case 'nc':
                out(200, nc_state());

            case 'nc_start': // Nextcloud makes a page where you press "Grant access"
                $base = nc_base($str('url'));
                [$status, , $h] = nc_send('POST', "$base/index.php/login/v2", ['Content-Type: application/x-www-form-urlencoded'], '', 20);
                $j = json_decode(nc_text($h, 65536), true);
                $token = $j['poll']['token'] ?? null;
                $path = is_string($j['login'] ?? null) ? parse_url($j['login'], PHP_URL_PATH) : null;
                $status === 200 && is_string($token) && is_string($path) && preg_match('~/login/v2/flow/[\w]+\z~', $path, $m)
                    || out(502, ['error' => $status >= 300 && $status < 400 ? 'That address sends you somewhere else. Use the one you end up on' : 'There is no Nextcloud at that address']);
                setting('nextcloud_pending', json_encode(['base' => $base, 'token' => nc_seal($token), 'until' => time() + 1200]));
                out(200, ['login' => "$base/index.php{$m[0]}"]);

            case 'nc_poll':
                $p = json_decode((string) setting('nextcloud_pending'), true);
                is_array($p) && $p['until'] > time() || out(410, ['error' => 'That took too long. Start again']);
                [$status, , $h] = nc_send('POST', "{$p['base']}/index.php/login/v2/poll", ['Content-Type: application/x-www-form-urlencoded'], 'token=' . rawurlencode(nc_open($p['token'])), 20);
                $j = json_decode(nc_text($h, 65536), true);
                $status === 200 && is_string($j['loginName'] ?? null) && is_string($j['appPassword'] ?? null) || out(200, ['waiting' => true]);
                // The name you sign in with can be a mail address. Files are kept under the real one.
                [$status, , $h] = nc_send('GET', "{$p['base']}/ocs/v2.php/cloud/user?format=json", ['OCS-APIRequest: true', 'Authorization: Basic ' . base64_encode("{$j['loginName']}:{$j['appPassword']}")], null, 20);
                $user = json_decode(nc_text($h, 65536), true)['ocs']['data']['id'] ?? $j['loginName'];
                setting('nextcloud', json_encode(['base' => $p['base'], 'login' => $j['loginName'], 'user' => $user, 'pass' => nc_seal($j['appPassword'])]));
                q("DELETE FROM settings WHERE name IN ('nextcloud_pending', 'nextcloud_backup')");
                out(200, nc_state());

            case 'nc_off': // also tells Nextcloud to forget the app password
                $a = nc_account();
                if ($a) {
                    try {
                        fclose(nc_send('DELETE', "{$a['base']}/ocs/v2.php/core/apppassword", ['OCS-APIRequest: true', 'Authorization: Basic ' . base64_encode("{$a['login']}:{$a['pass']}")], null, 15)[2]);
                    } catch (RuntimeException) {
                    }
                }
                q("DELETE FROM settings WHERE name LIKE 'nextcloud%'");
                out(200, nc_state());

            case 'nc_backup':
                $b = json_decode((string) setting('nextcloud_backup'), true) ?: [];
                if (is_bool($in['on'] ?? null)) {
                    setting('nextcloud_backup', json_encode(['on' => $in['on'], 'try' => 0] + $b));
                } else {
                    nc_need();
                    nc_backup_now($b);
                }
                out(200, nc_state());

            case 'nc_list':
                out(200, nc_list(nc_need(), nc_path($str('path'))));

            case 'nc_mkdir':
                [$status, , $h] = nc_dav(nc_need(), 'MKCOL', nc_path($str('path')) ?: out(422, ['error' => 'Give it a name']));
                fclose($h);
                nc_ok($status, 'make a folder here');
                out(200, ['ok' => true]);

            case 'nc_move': // also renames
                $a = nc_need();
                [$from, $to] = [nc_path($str('path')), nc_path($str('to'))];
                $from !== '' && $to !== '' || out(422, ['error' => 'Give it a name']);
                [$status, , $h] = nc_dav($a, 'MOVE', $from, ["Destination: {$a['base']}/remote.php/dav/files/" . rawurlencode($a['user']) . $to, 'Overwrite: F']);
                fclose($h);
                nc_ok($status, 'move that');
                out(200, ['ok' => true]);

            case 'nc_delete': // goes to the bin in Nextcloud
                [$status, , $h] = nc_dav(nc_need(), 'DELETE', nc_path($str('path')) ?: out(422, ['error' => 'Choose something to delete']));
                fclose($h);
                nc_ok($status, 'delete that');
                out(200, ['ok' => true]);
        }
    } catch (RuntimeException $x) {
        out(502, ['error' => $x->getMessage()]);
    }
}
QUEST_FILE_END

cat > "$dir/public/files.php" <<'QUEST_FILE_END'
<?php
// Moves files between your browser and your Nextcloud, in pieces, without keeping them here.
declare(strict_types=1);
require __DIR__ . '/lib.php';
require __DIR__ . '/nextcloud.php';

need_login();
$get = fn (string $k) => is_string($_GET[$k] ?? null) ? $_GET[$k] : '';
$path = nc_path($get('path'));
$path !== '' || out(422, ['error' => 'Choose a file']);

try {
    if ($_SERVER['REQUEST_METHOD'] === 'GET') {
        $range = (string) ($_SERVER['HTTP_RANGE'] ?? '');
        [$status, $got, $h] = nc_dav(nc_need(), 'GET', $path, preg_match('~\Abytes=[\d,\- ]+\z~', $range) ? ["Range: $range"] : []);
        nc_ok($status, 'open that file');
        set_time_limit(0);
        http_response_code($status);
        // Always a download: a page or script from your files must never run as part of this site.
        header('Content-Type: application/octet-stream');
        header("Content-Disposition: attachment; filename*=UTF-8''" . basename($path));
        header('Cache-Control: no-store');
        foreach (['content-length' => 'Content-Length', 'content-range' => 'Content-Range', 'accept-ranges' => 'Accept-Ranges'] as $k => $name) {
            isset($got[$k]) && header("$name: {$got[$k]}");
        }
        while (!feof($h) && !connection_aborted()) {
            echo fread($h, 262144);
            flush();
        }
        exit;
    }
    // Other websites cannot send this header, so they cannot act with your login.
    if ($_SERVER['REQUEST_METHOD'] !== 'PUT' || ($_SERVER['HTTP_X_QUEST'] ?? '') !== '1') {
        out(403, ['error' => 'Missing header']);
    }
    $a = nc_need();
    $over = $get('replace') === '1';
    $id = $get('upload');
    if ($id === '') { // small enough for one go
        $body = (string) file_get_contents('php://input', false, null, 0, NC_CHUNK + 1);
        strlen($body) <= NC_CHUNK || out(413, ['error' => 'Too large']);
        [$status, , $h] = nc_dav($a, 'PUT', $path, $over ? [] : ['If-None-Match: *'], $body);
        fclose($h);
        nc_ok($status, 'save here');
        out(200, ['ok' => true]);
    }
    preg_match('/\A[a-z0-9]{8,40}\z/', $id) || out(422, ['error' => 'Bad upload']);
    $part = (int) $get('part');
    $size = (int) $get('size');
    $size > 0 && $part >= 0 && $part <= 10000 || out(422, ['error' => 'Too large']);
    $heads = ["Destination: {$a['base']}/remote.php/dav/files/" . rawurlencode($a['user']) . $path, "OC-Total-Length: $size"];
    if ($part === 1) {
        [$status, , $h] = nc_dav($a, 'MKCOL', "/$id", $heads, null, 'uploads');
        fclose($h);
        nc_ok($status, 'start an upload');
    }
    if ($part > 0) {
        $body = (string) file_get_contents('php://input', false, null, 0, NC_CHUNK + 1);
        strlen($body) <= NC_CHUNK || out(413, ['error' => 'Too large']);
        [$status, , $h] = nc_dav($a, 'PUT', sprintf('/%s/%05d', $id, $part), $heads, $body, 'uploads');
        fclose($h);
        nc_ok($status, 'take that piece');
        out(200, ['ok' => true]);
    }
    // Part 0 says every piece is there: Nextcloud puts them together.
    set_time_limit(300);
    [$status, , $h] = nc_dav($a, 'MOVE', "/$id/.file", [...$heads, 'Overwrite: ' . ($over ? 'T' : 'F')], null, 'uploads', 250);
    fclose($h);
    nc_ok($status, 'save here');
    out(200, ['ok' => true]);
} catch (RuntimeException $x) {
    out(502, ['error' => $x->getMessage()]);
}
QUEST_FILE_END

cat > "$dir/public/agent.php" <<'QUEST_FILE_END'
<?php
// Where helpers call in. A helper can fetch its own AI tasks, send answers, and
// send its own scan and app time. It cannot read your items, and this file never sends commands.
declare(strict_types=1);
require __DIR__ . '/lib.php';
require __DIR__ . '/day.php';
require __DIR__ . '/nextcloud.php';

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

if ($do === 'where') { // a phone's OwnTracks app reporting where it is
    track();
}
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
        nc_backup_when_due();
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

    case 'activity': // app time, only from a computer where you turned it on
        activity($host);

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
#   activity on|titles|off   send how long you used each app (needs ActivityWatch); "titles" adds window and tab names
#   uninstall   stop and remove the helper
# It calls out to your website and opens no ports. It lists Ollama
# models, passes AI tasks to Ollama on this computer, and sends a scan. After "activity on"
# it also sends app time. It cannot run commands for the website. With --updates it keeps itself up to date from that GitHub
# repository, never from the website. It never sends private SSH keys, and for cron
# jobs it reads the schedule and program name only.
VER=7
set -u
export LC_ALL=C
OLLAMA=${OLLAMA_URL:-http://127.0.0.1:11434}
WATCH=${ACTIVITYWATCH_URL:-http://127.0.0.1:5600}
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
# How long each app was in front while you were at the computer. ActivityWatch keeps the record
# here; this asks it for a total per day. Window names only leave this computer with "titles".
next_day() { date -d "$1 +1 day" +%F 2>/dev/null || date -j -v+1d -f %F "$1" +%F; }
days_ago() { date -d "$1 days ago" +%F 2>/dev/null || date -v-"$1"d +%F; }
send_activity() {
  url=$(cat "$conf/url"); what=$(cat "$conf/activity"); day=$(cat "$conf/activity-day" 2>/dev/null || days_ago 30); now_=$(date +%F); z=$(date +%z); z="${z%??}:${z#???}"
  [ "$what" = titles ] && by='\"app\",\"title\"' || by='\"app\"'
  a=$(mktemp) || return 1; n=0
  while [ $n -lt 40 ]; do n=$((n + 1)); after=$(next_day "$day"); [ -n "$after" ] || break
    printf '{"timeperiods":["%sT00:00:00%s/%sT00:00:00%s"],"query":["afk = flood(query_bucket(find_bucket(\\"aw-watcher-afk_\\")));","win = flood(query_bucket(find_bucket(\\"aw-watcher-window_\\")));","win = filter_period_intersect(win, filter_keyvals(afk, \\"status\\", [\\"not-afk\\"]));","RETURN = limit_events(sort_by_duration(merge_events_by_keys(win, [%s])), 400);"]}' "$day" "$z" "$after" "$z" "$by" |
      curl -fsS --max-time 60 -H 'Content-Type: application/json' --data-binary @- -o "$a" "$WATCH/api/0/query/" 2>/dev/null || { rm -f "$a"; return 1; }
    call -f -o /dev/null -H 'Content-Type: application/json' --data-binary @"$a" "$url/agent.php?do=activity&day=$day" 2>/dev/null || { rm -f "$a"; return 2; }
    echo "$day" > "$conf/activity-day"; [ "$day" != "$now_" ] || break; day=$after
  done
  rm -f "$a"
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
  last=0; upd=0; act=0; wait=5
  [ ! -f "$conf/ssh" ] || { ssh_remove; rm -f "$conf/ssh"; }
  while :; do
    now=$(date +%s)
    if [ $((now - upd)) -ge 1800 ]; then upd=$now; self_update; fi
    if [ -f "$conf/activity" ] && [ $((now - act)) -ge 600 ]; then act=$now; send_activity; fi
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
  activity) [ -r "$conf/curl" ] || { echo "Connect this computer to the website first."; exit 1; }
    case ${2:-} in
      on|titles) printf %s "$2" > "$conf/activity"; rm -f "$conf/activity-day"; send_activity; case $? in
          0) echo "App time is sent every 10 minutes, starting with the last 30 days.";;
          1) echo "ActivityWatch does not answer on this computer. Install it from https://activitywatch.net and start it. This helper keeps looking for it.";;
          *) echo "The website did not take it yet. The helper keeps trying.";; esac;;
      off) rm -f "$conf/activity" "$conf/activity-day"; echo "App time is no longer sent. What was sent stays on the website.";;
      *) echo "Use: activity on, activity titles, or activity off"; exit 1;; esac;;
  uninstall) [ ! -f "$conf/ssh" ] || ssh_remove; stop; rm -rf "$conf" "$(dirname "$app")"; rm -f "$unit" "$plist"; echo "Removed. Also press Disconnect on the website.";;
  *) sed -n '2,13p' "$src";;
esac
QUEST_FILE_END

cat > "$dir/helper/quest-helper.ps1" <<'QUEST_FILE_END'
# Quest base helper for Windows (PowerShell 5.1 or newer, no admin rights needed).
#   install -Url ... -Code ...   connect this computer (the website writes this for you)
#   show        print exactly what a scan would send
#   copy        copy a scan, to paste under "Import a scan"
#   activity-on, activity-titles, activity-off   send how long you used each app (needs ActivityWatch); "titles" adds window and tab names
#   uninstall   stop and remove the helper
# It calls out to your website and opens no ports. It lists Ollama
# models, passes AI tasks to Ollama on this computer, and sends a scan. After activity-on
# it also sends app time. It cannot run commands for the website. With -Updates it keeps itself up to date from that GitHub
# repository, never from the website. It never sends private SSH keys.
param([Parameter(Position = 0)][string]$Action = 'help', [string]$Url, [string]$Code, [string]$CfId, [string]$CfSecret, [string]$Name, [string]$Updates, [switch]$Ssh)
$ver = 7
$raw = 'https://raw.githubusercontent.com'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$ollama = $(if ($env:OLLAMA_URL) { $env:OLLAMA_URL } else { 'http://127.0.0.1:11434' })
$watch = $(if ($env:ACTIVITYWATCH_URL) { $env:ACTIVITYWATCH_URL } else { 'http://127.0.0.1:5600' })
$dir = Join-Path $env:LOCALAPPDATA 'QuestHelper'
$actFile = Join-Path $dir 'activity'
$actDay = Join-Path $dir 'activity-day'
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
# How long each app was in front while you were at the computer. ActivityWatch keeps the record
# here; this asks it for a total per day. Window names only leave this computer with "titles".
function Send-Activity($c) {
  $by = $(if ("$(Get-Content $actFile)" -eq 'titles') { '"app", "title"' } else { '"app"' })
  $day = $(if (Test-Path $actDay) { [datetime]::ParseExact("$(Get-Content $actDay -TotalCount 1)", 'yyyy-MM-dd', $null) } else { (Get-Date).Date.AddDays(-30) })
  $answer = Join-Path $dir 'activity.tmp'; $iso = { param($d) $d.ToString('yyyy-MM-ddT00:00:00zzz', [Globalization.CultureInfo]::InvariantCulture) }
  while ($day -le (Get-Date).Date) {
    $ask = @{ timeperiods = @("$(& $iso $day)/$(& $iso $day.AddDays(1))"); query = @(
      'afk = flood(query_bucket(find_bucket("aw-watcher-afk_")));', 'win = flood(query_bucket(find_bucket("aw-watcher-window_")));',
      'win = filter_period_intersect(win, filter_keyvals(afk, "status", ["not-afk"]));', "RETURN = limit_events(sort_by_duration(merge_events_by_keys(win, [$by])), 400);") } | ConvertTo-Json -Compress
    try { Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$watch/api/0/query/" -ContentType 'application/json' -Body $ask -OutFile $answer -TimeoutSec 60 }
    catch { throw 'ActivityWatch does not answer on this computer. Install it from https://activitywatch.net and start it. This helper keeps looking for it.' }
    $name = $day.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($c.url)/agent.php?do=activity&day=$name" -Headers $c.headers -InFile $answer -ContentType 'application/json' -TimeoutSec 60 | Out-Null
    Set-Content $actDay $name; $day = $day.AddDays(1)
  }
  Remove-Item $answer -ErrorAction SilentlyContinue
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
  $last = [datetime]::MinValue; $checked = [datetime]::MinValue; $acted = [datetime]::MinValue; $wait = 5
  while ($true) {
    if (((Get-Date) - $checked).TotalSeconds -ge 1800) {
      $checked = Get-Date
      if (Update-Self $c) {
        $one.ReleaseMutex()
        Start-Process powershell.exe -ArgumentList "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$app`" run" -WindowStyle Hidden
        return
      }
    }
    if ((Test-Path $actFile) -and ((Get-Date) - $acted).TotalSeconds -ge 600) { $acted = Get-Date; try { Send-Activity $c } catch { } }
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
  { $_ -in 'activity-on', 'activity-titles' } {
    $c = Get-Config; if (-not $c) { throw 'Connect this computer to the website first.' }
    Set-Content $actFile ($Action -replace '^activity-', ''); Remove-Item $actDay -ErrorAction SilentlyContinue
    try { Send-Activity $c; 'App time is sent every 10 minutes, starting with the last 30 days.' } catch { "$($_.Exception.Message)" }
  }
  'activity-off' { Remove-Item $actFile, $actDay -ErrorAction SilentlyContinue; 'App time is no longer sent. What was sent stays on the website.' }
  'uninstall' { Stop-Helper; if (Test-Path $sshOn) { Remove-SshList } Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue; 'Removed. Also press Disconnect on the website.' }
  default { Get-Content $PSCommandPath -TotalCount 12 }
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
# Nextcloud needs a while to put a large upload together.
ProxyTimeout 300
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
# Only the page's own scripts may run, and it may talk only to this server. The map pictures
# come from OpenStreetMap; see LeafletMap.vue.
Header always set Content-Security-Policy "default-src 'none'; script-src 'self' 'sha256-GKFkl5Tk/WN25DogXLaXVO8kR1b5gZCS6hOMOVvw/1E='; style-src 'self' 'unsafe-inline'; font-src 'self'; connect-src 'self'; img-src 'self' data: https://tile.openstreetmap.org; manifest-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'"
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
  <FilesMatch "^(|index\.html|api\.php|agent\.php|files\.php|app\.(js|webmanifest)|index\.css|icon-(180|192|512)\.png|comic-relief-latin-(400|700)-normal\.woff2)$">
    Require all granted
  </FilesMatch>
  # File names stay the same between versions, so browsers and Cloudflare must ask each time.
  <FilesMatch "\.(html|js|css|webmanifest|png|woff2)$">
    Header set Cache-Control no-cache
  </FilesMatch>
  <Files "files.php">
    LimitRequestBody 9437184
  </Files>
  <FilesMatch "^(api|agent|files)\.php$">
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
eNxCuRWUST5renIyLZdqq0Hyaup/9fynp6ZlJmvOf3pqeub/P///O/7VjM9LjWsCv0Z8F9cB/i51od8ryL3of1eYu19zMR83z9NiXseWa9tc2qLVvGNt5r3R
q/UN+XFNMpv2uujmrs1MzRd0vsTUZt6YK7tGupxafeszVw1duHHW1es3T1383t53/7qv44BuCWJ95aSaCQmLRozwPnrt3llvDRmz+Hlu/lXtD688VPlHp91H
B7RbufiHM8/9PCFTKLx3xfqleb/afunZb85XW0qzr1/sz72lZ48zl/ZetKGtfdH6n3eV/7B21h8tlkaWt771szm3fjo2Ne3xuAWtRq2+95q4gjjuUO47b2zx
vX9zm3fXZjx15Y3NDq6/4rvVcfHxHTr2nd88JbFg49NTUqZtaZrx7HUPPTP78Yqfa6469kjq4+tT57eccOm7LfcuveX3zsP/LBVLM6/8+twP7b0r2596pZ+w
/8EThUXHfmryhDdjf/aY9mKLny99d9RTL0S+u3dFx0tf+GlxFv/5sUUpazakXLnBWdPmlhd/3vjenGOnH9t451sJhxYNrI7bN5K/6v4tr15SdN2EyPzHPj//
yHUHK2r+/Wb9/ibDqjNbX3YyMfUb87lt784x3bj3u2tu+nTfhJuuvG7t3a3+OPzXgTsPD53QxPLdHVcf3nqReOS25wItzg078cGO3Ejuo4/N+mHr478VDuq9
eiE39YW5nz2Z9WnRpt/dG54vyZv+9AOTd1c/06FXx+7N2r0uPv7Fx3WnW03ZtPLEWVtg+vJvA7NzXi8snfLlvz46+2tFTmTTO0Kr9Y5/c08M2hW3qvWaPV+0
aXPfyPn+uLVHuz3/xPTvFh/5/MtHvprnNx2uP/+vuhXdVv1r5N6dpsKV9k4fjRp2m/lfXfrOstZfH+hZXzpjaccbmj3/0/lVVdmnK3567O76Y2u+b9Hv5Qda
tF4f/9W2x6tP7Tj33jcfp87o0mlW16GfRZ7f0yFu27yCuLRZ7fb9NrTweEL/4Ttqbyi7tXLcZR3afrJ93WNNO8TtO7VnehJf3ezEZe0+eQihr7lN4hb0WlZ7
x1NPXrnkz8s68U2+H76kyahVm+69zjk+80Cvyue7F73y4IrTF51yfXbX2hMf/Ri860j6dVc5d23Z3aRztqumPu6xn8NPNv/XxR16rjgxo523Tas2jtr7299x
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
abddXDIv/fjkeWebxZ9oO/z59lfsX5d9W7uL5old22x85bZWLkeH5Z+b3ly24Ez/F598dMflX++8+ob7H5ld6p/iv2us/YPr5s9M2mnadcJV0nNs97lD/1rU
O3w0u7upNHTsfFz67HbvnG83t8vcQNt3/lycP//Sex8XO3PmQL/9ccvzhn0S7JPwxss1r+x4f1iTlivnrO7waWLpVZ/sHdrlUuHn+EW7O39SGBzir32r/wtj
F0xxF7xc76uauu3Fm65Z8XV12Zhl++6ecvTsxvnX3pL1yaLPTrR4Im5d2tHq1y5+7kuheffbek1qEnfR9nEHQ+UL9+2d5x1ZHTf0pX3j407kH3u8zHR89e1c
2y3Ndu8b3fHYWj5j99r7ezWdwM9t0bG0w7X2NvuXzF02fNQfr/Ydmdujc7Pe3b+b37xT7d3bOsWN+ni7+dC+1zLdY25IK2jRZNqRCa+Pycu76tW5cS1uf/bS
Dsnbv4nb+OLTyXsefuX+iy8+8tFzu5u/k7a9uEf/pzskDb1r4M5zs06ebFNyxdp2z3z88YmXz38wrfKZz5LfOVjorLqj+M4xS29dFGja4uGrluX7373883s7
L20yxlH08gMDvn77CDfZ5N40++TEHjlXPnDLsf1nBt7Wxf7sK/fNiBRfmtz5yukvFZnzC4b3Pzloh/3BXrlzm6VOmXtV/XfnxZlP3DzPVPdM+1NDp/pOcyta
976X/6L/jOqV7UfvOHrj9e+NiXu5+9p7+Hvcvjd+LGw1IGXxqq/3t/AML1k7853gXz1KV39TOfemvZ/vqet7pvm5+m8uufuhdQ9fFEq7usm6tNNjlqdb2rXl
n2j/8Dt5H+8f/sGAx8TxPQ5kf9hjyi/N2n5T0X/TXM+JrSuWPDBg+mXHOHvaky8syl+1oOnKDknT377u1fDPE5tfvm7ezeG8T9+LjLZ1nH1t2ajy5PU9/+xg
3jL2hvEbwnN2el0rVu2r/mrlDdtat434vrr44ub71o5+ZtHEZuWPTpm65Z2WTydecfjtVsv3v+65YtW57WdOtxNbX3789N7Mix+J9z1b0XvLw0mteqzMSpp9
xwvcrOm/bfn10g2nRy1/v7q24qYxJWdrn157uvSSZ6615NY/tPi+Hglvd3wuZ+Um35Yb205wNO2y7aGl+4quaNnWeXbEJ6PWbnMXdv22Ys2hCd/OX3djwjUV
+bvDi18ST3mrT9/W++sTrx8afLzu0vHjB7R/Zd6Pfz467L3NexbNGvzunwXnnOdv2Je24elbsq5+rPTLT5Pqz5z47p3xM26559iSbdv+tL6+/Ou6O4YWvV56
Wpj/3Usrbi/r8kZSv4wJt+5u9d7WhPhNQ/pmdzZ/3bF7O1vZiZt9l685PjNv1JrUp5rFT+u3cOWO1Ncf6fdeVmLPrMO/j+/9Tddp+28cuPYi+9kFLz1xr7vP
7UcSWj3c6t0f1mW1+X1d5wd2HLqoa9XY7E+uKJwzMrCmTfMF8X1nzLx3arEpmGK70557InP6vhSx7If+PT7P7OCxDX4nLrX9R9PEfv5X50xJvf2yPStefez5
jtvKr7i054mj54d9uXiEt3na3d8PefvLMXkrn82p++CGwffkOt989Cu+yYYJeyZuPLBswd4Nb2w8Nue2sefa5Sz+o+uLxU7HqL2TdiX0P/fDiiErpvVa+lTL
6pWBqTmvXXzDllc7F755dNKMhBahTR+v5gatvtj88NFw0m8Zb7iyZo7u+ubTe+rHj1s9uduVueuzu11/5njxgSGX7J07y3Pss+37DiUv3/zd3SVThbee+aFX
rybNcrr/ePtD813jXu37R+bAw9cfaX9mlbt12clvD5X9Xv9g2yt6bnqwfsKpGy9xfNnxxbc2LHruh8vLFtz36Jaacff3f/L+vfMX7Oq6tWu3k622WsZ9+Psl
9a8u/v7c4ZzyW5Z8c/z9hxffecuNV03nx259ZmTNwfJ9n3Dv7Nt4Y9MzP/CbdmQ+cXr8wPGjqm++a03h9cv2/Lms3bEdQ+I7vfLrwA++rX/7x9kLd+8Yff/M
/eem/PbLmjndju/5bMlO64vXjLxtfHn3bkXHjwnrBz44dOBHm6uve7vZ6U8Gf1x44q5rVtxzT/GIyMwHVl+c/qP/jq3PJ149fPLM5WOr7z3RLJmrv6Vn1Yz3
W7RcOuT5n/q9febhk2LpC70Lq048Yfv3lmc3rg0dm3bsxeHLvv1YmPTl5JRFjyzofvSeR18YM/a3dQcLKpre8dVbc9t//0WPtCVLBu5/b9WCu7aMLM7ztBv5
x4CnFz03+fs9417+qGBa76xQ69eKB994ZKFnTZfSXp3Oznx30rmxb8b3WLNmYYnt1XFiv/4JfyStLi7rOfVU/TXWpdeWZzXNueGWd44cGDMulOn98PcOd5e9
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
r8nVJQ9I+W89PfLhdz54tyE/Pv3pHRbc9Z+R9PIP31i1/Y2jw0tfOmL/kSNHHjti47X3/Z9fPH/BVfc989iCVy8Yyx0wdH9xxvk//sxY59un7PXg0+V09fDb
yxvX3bPDyYnYhzP+/Ou/vr/lt5ffdfcHf/7b6SdLL11y7OWBVf9vzmG1n1/21OGvze1554MNrfMffPO+1V/86wNHnXbxqrW/bt5+x9GR5y5/d4/piVtnPDPy
6tM35Y4duGjN2OA7D0dO/+/0utueyi+4+MJVZx8xfvMBT6z6w+2/OXXXO7ct33rkZ6evlw/c7+KVq4679I6ro4+/+U7mmK8fP3jts8cun7719NN27n/2zjsG
+rPLr3/3ubc2dP767FVPV66/67n142MbTl8349rF7w9esXSXFy7eeNLT2976t+ue6fvjE/3X/XGH6fk96w/POSj2/k+OvHT7b7189SXbD1/7wOPamQ8fe8rC
gx9c9Zn8zTeveu+mbW458v2b1q+6eKf12k8P2RBafdfyfWbuVTnpdNSOk/Y/fdnz1/QoJ/140WsPLn3p5tHWHRdfs+KllS8Hd/praNpt6695b98bVq4KLtn7
tX1fvSBz234/XPnwlS+ufOSp2GEXHfDgS7N2fOo7F76ydXnWI28/stsux7zy3EHvjE1/9OyXf9UR/vYF+x4zNtyc+c1Lf/eL20f+63cfvPmHow7e6s0lG9Vp
6hnLHrv17H3v/fDOym++99utw/c+vsd2G7Z46ZDWPucu2+rRt/77hOB2h31uh+eu/fB7Vzxx1Zp/HT7m2LcfuXbe1Sc+/cC6xqUPv/DKF0/cY4fXv77/Dx6T
1y4IvdqKb3POIcMrp28z+8w9trnq3KOefGMk9P0Dd+/aY/sFp+yxUyC0+PfX5A/smX9Zs3HKj3709h9v2PmV+55ef9X804948owtZ3x++9cufeS+/uHTTt5x
45IfLV94yi3lM9b0vPud16+esWvjp4M/HHt29c9f6xj+3Tm7X1+6YmlXvRm8Nb3tF8ofzthLDaxdcPbvD9juilnD3/3/z1z81Bb3v9xc8sCjly1fc/zS3Y7+
0/gfd9t5w/bvPLrVjr0PSH955+Lp59Wu6b/pNqW15quL9zxh/1Pn7bh19JGOv9w645xLrz5v6yfX3BnLHPDB/L7rFyyOZOafsbLjb5VpGxYd97nHrqxteeLS
SPe6yA3XPH//wlefOeHUb6nle+Z9c9r5UvfcFQf/Yl7liP1POPcvt2hX3fbiWb8NbPObBckF6v5bvrTy/mLxN4s6Zw88+9XSQ7ffsfahBZunyt8/Wn0isXaz
Gf9y6YyZB+/3YH54+tG1I187sHrzemX/JzYecc8bh2xcfIqy443f6D9nzr/831XKCXtf13ftuTNvu3+ndxvN7LHHPq+tCX9xyVavZxdF93r0L8dsqw3eKR25
4zG9P9lpu8ai8T2PXfb4Hvf+8qWf7nz+ird/fcpe/3pGj1b9z522+PHuyVenn3r4ridt9m7P65nO6VuoHeGThy9bffyS/3h2l0z9oIPPPXzndx/57i0vf2bz
hUcFDr5y8Xk3fuvQxkE79ymvPD5tfL/UjNfOWDeSnLNzfsG2yx9/+4znplXeK21xbrj52Q+W/O76ka9/dzf1lZsf2e7Q/1kycvB788+6fM270/ZZi76znvBl
KyqP/eKHr6xc/bhy7+laY8NDhdUvnNej1o+7tn/v2QcfeNDhpy1CfXxyYu+d93lk5ztmnC9ts9XN08oH7P3Qhbs0Pthh3aMbT3x7r4UvwxS3ZPGhi25a8NWT
Pz3suaz/U7b4+zj/Kd2S5fwX6/50/f87rf+7w//x+r/lwpWLN9tsi5PI+n/2UdHRvTf//PN9zzx31byvBH9xw6EDTy/9TqqaufTbfT9bf+Ov7l77Qih72MPr
5TefTx16511jb/5ydO/kDl+7pv+x928e+68Xxvf6n73+596/rtoz88t3vjL7jf/oOPjZF3+w7g8X7XhD/6/2OGTzz65Y8/3DIl944Lknt+m6L7lX1xu3LHjj
pp6FJ37/pZvW/Pj1n120esOV0nvK43ee+/yq23924yU73VB79PSe269468Uvbax9buNJ/b/9t7X9azfcu9OBv7pquHVB4aLLLzr4jiu/seX0rssvSj6w85OV
YG/nEzX1vKHLjnr1GvW1Lx573Yu/vua32g3PRe9LpM9775b1vzrjukNePP4+ZfbP7ppXXnfb00d+cNysNy5aPWN9unPHaTvvujKw1WdKPdGXvr76piXrT/3y
aWfWr971tD3vXnR08JkFv7ym9/rXf/nCzLN+dvv3rui+cnb8kvRxT/zpD4ceuOGJS34cy3SvykirfvPWQ5vJs6658IKFBz1yx3ZLL/3B/Rde/+ouP1+0xz6Z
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
/QEC1wW8AGgLAA==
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
