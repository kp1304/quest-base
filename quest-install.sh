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
VERSION=21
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

Nothing the AI fills in is saved until you have checked it. Quest base shows each entry first, and you can correct it, leave it out or discard it. Answers wait for you, also when the page is closed. The AI only copies what you said, such as "2 years"; Quest base works out the dates itself.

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

**Places** come from [OwnTracks](https://owntracks.org), a free app for iPhone and Android. Press **Phones** on that page, choose a phone from your Gear, and paste the address it gives you into the app with its mode on **HTTP**. It then reports after you moved about 500 m, at most once every 5 minutes. A phone's address can only add places. **Pause** stops saving them.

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
    // The phone in Gear it belongs to.
    in_array('asset', array_column($pdo->query('PRAGMA table_info(trackers)')->fetchAll(), 'name'), true) || $pdo->exec("ALTER TABLE trackers ADD COLUMN asset TEXT NOT NULL DEFAULT ''");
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

    case 'answer': // shows a finished answer without taking it, so it can be checked first
        $row = q("SELECT label, content FROM jobs WHERE id = ? AND status = 'done'", [(int) ($in['id'] ?? 0)]);
        out(200, $row[0] ?? ['gone' => true]);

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
    // A phone from Gear goes by the name it has there now.
    return q('SELECT t.id, COALESCE(json_extract(i.data, \'$.name\'), t.name) AS name, CASE WHEN i.id IS NULL THEN \'\' ELSE t.asset END AS asset, t.paused, t.seen_at AS seen, t.token_hash <> \'\' AS linked, (SELECT COUNT(*) FROM places p WHERE p.device = t.id) AS points FROM trackers t LEFT JOIN items i ON i.id = t.asset ORDER BY 2');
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
            // A phone from Gear. If it reported before, it goes on where it was.
            $gear = q("SELECT id, json_extract(data, '$.name') AS name FROM items WHERE id = ? AND json_extract(data, '$.t') = 'asset' AND json_extract(data, '$.kind') = 'phone'", [(string) ($in['asset'] ?? '')])[0] ?? null;
            if ($gear) {
                $id = q('SELECT id FROM trackers WHERE asset = ?', [$gear['id']])[0]['id'] ?? '';
            }
            if (!q('UPDATE trackers SET token_hash = ? WHERE id = ? RETURNING 1', [hash('sha256', $key), $id])) {
                $gear || out(422, ['error' => 'Choose a phone from Gear']);
                q('INSERT INTO trackers (id, name, token_hash, created_at, asset) VALUES (?, ?, ?, ?, ?)', [$id = 't' . bin2hex(random_bytes(5)), $gear['name'], hash('sha256', $key), time(), $gear['id']]);
            }
            out(200, ['id' => $id, 'key' => $key, 'trackers' => trackers()]);

        case 'track_link': // one that was added by name before belongs to this phone in Gear
            $asset = (string) ($in['asset'] ?? '');
            q('UPDATE trackers SET asset = ? WHERE id = ? AND NOT EXISTS (SELECT 1 FROM trackers WHERE asset = ?)', [$asset, $id, $asset]);
            out(200, trackers());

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
            foreach (q('SELECT COALESCE(json_extract(i.data, \'$.name\'), t.name) AS name, p.* FROM places p LEFT JOIN trackers t ON t.id = p.device LEFT JOIN items i ON i.id = t.asset ORDER BY p.at') as $p) {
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
QbNHqHZlNvEpyiqBbU7q7i6UeyqsAXrrW8qzwnShr6ebPcM6hh7cnYCLTGYJenfLNCw+yBW2deeb9uwGHe6DkIcNN8C9Bfgf3kMWGW9R1uBObJhZ0RM72lyI
dwT3FuB/f+eO4CZPkIb3G6Z3ABlq6B+6nzxy5cjw+QdyWSvnXKtes2ZyqG2yc71dXbyean4eBNruv+v57+3u6euKnP/e7t6+/3f+/yf+m9+/p3vdYfhr90/X
HYd/X1yB39ewe/H/nqadeNqjjXVX1I+44gmPve7oxx9x5BXfO/qKT5981HNH1h3W94iTH/n8pxyeedSVT3xM5ugrTj/hKStPevg1L33f05991Y2XPvP6m8+/
+r/u/vxf3vSErU/d4C9Vz54/c8MLd+9uvPO8uy/97I7Tr/6g/pynH3v/tV+r/vH4u7699Zhrr/75jz/w6zP7rLE3XnP9i/f8Nv+bkzZd9t23Tw3849XO0AtO
esaPH/+sF97wuOILr//1nTM/v+7SPx7x4pVXHPXSb1z20q+f0d1z67orjzz1NW88bd3oOv1rQ//56bfbX3z+0Z+/bvO/nfBPh993/dN++pp169cf94RTnvOo
Qsfoje8+t3DB2x+x+f0Xve19y7fO/nr+6d97R/et13c/57FnPv7zj737xS/4wxN3/WnKn+o74fu///mxjWuPffjfN1lfeOtDY+Pf+9Vh/9rY/IWB04/1j/j1
4z9/6r99aOWnb7zmCY//0K+uLhnf+t4LC6+7oXDCDeX5o1/w4V/f+F+Xfe9Ht9z4qs9u+NoLt82tu2ev8fQ3v/1jjxm/6MyV59zyrT+/46L7Zuc/95mlLxy2
c67vqCf/oKP7h9rvb//8ZZl/uvunpz3v6/ec+bwTLrru9Uf+8f6/3Puq+5995mHZn77ymfe/65H+N1/2geYRv9/50JfeO7Qy9M5bLv35u2793Vj/s15zlX7+
hy7/xm2lr4/f9IfaDR+c3HPhu//5nLvm3nfcyU848fBjPuXf+sBXF3905Lk3XfvQL/PNC1/xk+by4KfGps79zie/8svfzg6u3PSf1pHXm5/T/7X/znWvPup1
H3/g6KPftPc5zrrrvv3UD/7rhT+9+pvf+s47vnuFk7l/6c+fXLzmqa/+5N6778iMXVs8/iun7nyZ9sknnXJpbukfmyctTV384ic89/AP/urPrz4w8KPZX93y
+qXvve5nR2z66D8fcdT16797+61zD7/39//1w692X/yk4y99yrO/sfLBjx+37vYrRtf1XHrMPb979tiDG7bseu/Cc6dfWt335OMe99/vecstjzhu3T0Pf/zC
TmPu8IeefMx/vw3Q1+WHrbvy5JcsvPLfbjvhRX968vHGYT/b9aLDTn31TW+8qLy/796Tqx88cfzf33rNjx75cOUbr73uoa/8wn3tN3svenr5zrffddgTByrz
S+tu+XXrtkd98tHHnXTNQxcf0zj6yKPNhTcf+8o3/eUp9Qe/2fHfrz7xd6d8/xdn7sjefNM/fan+jdeM/cf7vtlx2T2dvz1wUf8fdjzi6t/+5dZ1X+15+pkb
rv2wdcG6tz+/74Er/+H5/d/8/l8e99Ct5/7pqx///heu+Muff/Ppi+4/femy7w+89cT5z5jee75Wuf19n+v4nL3jzqMzt//5o9f85OcPfO5DT3zq7Je9P936
3id959zhGzv/8qr5x1zwh3uXLv71F//l21/Nf/3hPy//9nsPvndu7B9/+dgTj/veuX+46v6bjm/94aV/+vZP7u+ZftLHjhoYN373iO9ebRXP/fD2+fn3//a4
m07t/HH28Z2l9VddtuExd1+w4RT7njc/8p8ef+Hwcz7Yl8se1/GeGx/x1fLtc//SfNwjNxz+auudlyz2tp571xtO+tcHn9j3rn/eMfCDG+8rNx/e/4zzjnz9
LR+4/84/r3viC3/4iMe97ptXLjx87O1Xn/3EJ0y++RWP/+ANJ518zmO23/Ho3G8bz73jjz948u0f+1bl1LdeevqT7vjV1z6c733o9p/97HfX7Di/8Yz3vGT7
8mjl1E9ce/U51s1644X7dv48d+zYjQPTw8ulruvvO+WP1757/6/f8Obfzx1z2r/e89if3Xv8sT9uTRy4+7Q3PPAfZ37g5k/t/uYT8y96cPxrN1feXnz2L/3u
m7bmapevv/mk97z50zPPmJz/5a67zvvaNY1nPf0fx/Z2v/rr7xo8ZeS+3u99+/mDX39h72fv6XvmyoZffegvP7Duv+6pZ7563zP7zvjvszovftJ1Fy7OPvXA
XTedODX8D+9+eP5lXcd3fuOO44/72tDQpxZO+1C/v/ffDhx24KhPX3dh9fMffOj+rw+PXfX8nYtn7SjeuelFb1lqzB6TXZh9xfm7h7v+af+Ze29+yWn/fsw7
39u48bC3+F/Pn/IM7+Zd5jHj42PFD7z6F4PrvnHCWXc/9rtPf/W1j3rnZ3//pau+eN97Ko86/9JX/cR/6BVnf+ZpH3lns3blj++65K1690/vvfnuq+/VzIve
dvVRud/3Pnxe+dl33PbiD2XOeu9Lvvv0N/3qE89+0229Lz/peYcPvv6yxT+8674vn39M8fn33LzlzgtKjcG5l9x+b/a7J194y/adrRPfv/7NL9xX+cv59+63
f//Ii//riy9/1YeaX+v90+47TvqXPa980kuOuviOrzz2OWePHPGb11xxQndm+Lr58ZXLXjikdd/444Uvfd2857b+a6+7Y9uVv7j7nGO/9PEX37Vt77rHzm68
88T/uPWnn/vzj4+/fbHQff1lG1+w+wsvu7L3WUMXvGLj2yr3XPedl73nO694yXdefkvlvlue/eCtw2/N/WRh59CH3vHk4r7JH9WveuSbTr9l84seOfWb9zzj
yHO+8Nn1t/Wv7P7p+x6z8uBH1x39PKPr2Eef1PWU5370EU/Rn/PRJzxFf6513xWX3v2KF9/1kT2DJ83f8NjsZ9/94uyBxvTn3S/t+c79tz3KeFF15uT/uOfl
H1w+zLzulK/9cf01n/63zd+a+faXtBMmn/n79/7gxvd/+00/H7rtzo+c8un7Hn7L5W8Yf0P+te/57S96rto/6vT8dmPP4rknnfuT3B+e/eJ3/emYSx75UK97
+Q9GVn70hW+NXv3EO77x0oFdT75k4Xmb3vex5u0v0m8auPuy72344xWfvOPbX289/1O/ev2tjW8VrnrNJz//L99+/eM898wf9zz5ywNn/PCYex867phv33js
k9449PzHHnXnN88eeerA+3/6ia/e8pszPvWqH+Zar537zClfGL3r5Wd+pPb+C4fumfvjO959wmf/88jHle+8cfMNb9nwgTO0a656ROudG27YWr5yx95Z/dJC
7r7ub+454sENVx139Cd2v+j4G+649+NHZP1X3XvGBdcfOO/0N571luf+aMujTnzb7AWPm73k93/66hGj2T2Fufs/sfHfX3DTZ4a2/+ZJF79r488149zxYx9s
Xf/28z4w962dv9w3t/mCu76//PADJ5w09c7d7/vIa5uf+tZx/cdfdczwje+6bNeHzffce8OXNjkXf/kf7ryo/4/XfuXLv2t95bZn/fjhE755yabPfPixb6z8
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
pHRaxZADSK+zAkSVjaUzATKeeT/LvdUUopslXBR5+BZTvNOcQggAw7cw6uvicrZVKrk0b3AqTGYx/lxN8Wva3LRv164OCnwqn0ujCXEdF1XKtL6OvHXLgBX3
bPeSZVc2zzvPXO3ywnqDNSN9044w9VcvFu+4nB/tOZqx9t6N4atKtjntGlvNy3qTEQkf0XfxXj6JBduyqm7iDPbvE12is4sbxwpqQza+s7SbZ7PxW5Dnuxzx
rTw9/2B7wWqtZXAo05gxvjkVn8JWr7xiaaO14XNZ2cs0FpGmWgxnWLTN2kMIpTvzPzyqPeb5mmJ0194ucXXtlKmZFYVuOx7pgOjJo9YN+JfVxsM8SPUzp2RU
VTmm/DaGED/+aLrJ2G+bu6scS05q0vZeacDNWcb2mNg5/eLvW9I+hEX/meZTf8HhVsaZHVuily/w+1ja0Yxf8wt//pVFr9OdJmgbH5/gGhbuujN7zTe7Bzvi
63axvl86erSdtnf8rqfb3xx53L2+uKjn49s4Q1pM06Z55+dOWrcwLenwtbwj+Itqjw/fMQpd7tJhZ1dXmvr5TnJy7GT3k15LYt8G7Vy5pCn/1/KHH6PzPtzZ
8k5Q96bA6qkpeWWScLjhUN7qGdu2xXwp6UiKK+4RLsp92DXc5mBirNpp2+CCNUNF07ZHlM398mLJY3sfd8NzB2m3DPbgNP8679bzkVHdwK1e7t/y9OluEFoX
iLS8Zn96PLzg7uHzZrRH10/cufh6gfu2j+t/fwMtOTnTecou+FbAE9sZyUr33X77D3qFK1ec2f75nlubL3H8ryFVYrP08/PxQ+D3/Dv1idftRkz3aIZvX5R+
FTb4h9pusC1DL5Kw81/er3w34X7Fuq/XhpRWxadYXm+t6UpWiw50+F0lJQS+K1TbRl45zZ629qIZemEFFNRwJnk+TopQnjV7mav2aO8dnXFb/towAr3gcbvk
a+GqCrchz86PR29oUO4LTy1ZS6COqFfOLleBL6+x893c1Dc2j0iLjIDvgNRu7HG3FqVT0NsPzd2+EHrfrKSurWLD0PLGJyLkdpBTbNGtOUH6eSmTw3IpFehN
hWkTL4ZrLNm/U2SWfgte7s1qEMZtbO4utp3J6LA3Sx8FF6ZV+zb6bGtM1Szjqpkhz0lO0xvTSM9mkkTpw9E7QCdTQ/uudAkdQ+CbSPax53/Ro7bcn+YG50i8
4RwJWLo7csvoy6j1CS1Kv/dyNXVClsH2iKJwwi8qAaHotYuAsdYLQ6pXRTlzRYXwtRCwggt+FsKskuEJx/JyygsfoRfgIt10NWInJqhWSC7X1ManJHs2pVVc
j7lbUdIINqUkXr1gGGkOyRB2L71380ouVVawdi0GcqBiN+PRhAqN3hsqQmqIEsGDKxKiN1heVujdXyi9fAP2RvtQUOybVyJTC+QWiO/4inqVL1mkqNzb79Gr
KpE9dqGTNUXpzuh2pO502ZldMQOWjk/xKfeSJh/aTPg9JiAXvUO0qyhMc0KEbQJlRfCGT7nbzp+Yc2MVIFWeo3ETvnQUr548xOHUpukz63egnG0OWGq1wHEM
fLEnc9K4vntUziFK2R0b0Sstt6o/57FwvbezUifQbZHbae4Fdx7hQg6Y9QqHe6dFTnqYbaPoENztdrUvZ2aD5++SycKizK/UnvNGv9saYfc9lG8dhQu0LqjM
2rNkfC+H3EzFc0OJBzQSxquksNFdnlg0bKedRKaAuGRZNU3d4DUOLDQnNRSZzGqX4xZNUyuypqRvLlSWNAS6dmlJrK3ewkqL6R4ZErkwHatTlTHrw8vw3YS+
i5XH7E8rm5fi0WXcGWVtG1XWyEYv3J2dNC5+pw5gXqG7ddr0wGj4OpST++yVusNiAh6iTG9PTxs22ZOoEhNwB72StsslwlmUzof59fZrodrBdYZnLGOJE1Wj
Q1HToHazNMsylmytNd8s/Sg80z1J8wxum7jr/i1aFJW0f1iYmzp6ByrIeHn9oVL9WXt2buSKUnmI0L5so6C38XQ3UNNrxtkFJg03L9VC7yzWLH2YXFJfcunj
8JOS21j3hcun6bgTDVbilVVSeBKVKdo4d8j2cTY2eJy5x/TE8K25t19/LbQSzR2iRy07p7Q913m0csxZWBxs8X9tXhtSe2PTeHjEC92JObWQCy1JcpFzRn2b
+7myrvXEtg0LvHovzaq7Dv/tvB3M8iqU5QDIT3gytvuFTZ8qeo62j1iRAGKs36fXDQFLXQYksarqZSN5uo3yzfY5l8CeSTYAmKa0y/B9qTS3IQuEyr2yVuOP
qD3X+GmjagWgMgZm2Peg5gMfR4Xi+WVsmFezX5bfOxF0OpzIGZVdvuohcmvPauXoPDB9C5hKbdsed+sl5dLbji0bhgZmGYrS14B9A0YTjp7qzVPgq6LeaDq2
5rjbWnXWWEOMLk948gsUrTxRKpq3qpNSkm/EvyyHjVXQxMPnRaJDsF4DkU1BVrFhaFWG8nSPLoldfvnnUNz23VfnhkYk2ZU1FtYhGm/VeH3KWbHBq3mTYwLu
LSrddcK4weB7UFzPukyvtfBFXVhmgal92L3q8n3bXjv7eaNwI2y9P9q6vDOv+WXzsobt6G23YgurK8PG3akokVxNzBQW/GY+JnKcTXLmr/oLSm4QC1eUcUfC
dvhGdRLnKjxL7eaeoeFKtnxal0bU/5+/bvC//37i9x/YNLrIgMrn/18bY9DffyCZEEhGRNnffyCYmpgS/vf3H/6f7D+LDnmz6AI8F2LT9XufBEwW5skP4vnS
eXj4l0L6FfIZEI0TINsTDxoKICabztOXoW/J9/eRK6FCbH+I31e4icPxw3txRH0lTD/Ih45nQYFYasijmMvhMwVMDpsMefE5LKGAThFwuGQChUX3FpAJwb2t
e6cj5vjTed4sTgCZwaTR6Ozg//aCxfgAupcvU4AX8uEyOotOFZDZHDad0q9ApiWNB/kgxbJDk8loD7AYsRdE9fXhcYRsGpmAw6yCD3lDPCZOpp8Y5Q6PDpSY
x2T7kKWDcbgCph9zE7oVPIgvGJwOhkVSCqAXm+/N4fnhOTymD5MNT4YSwKQJGGSiCYHAFVEYdKYPQyB5Cv43zKMx+VywhWQvFofqq2Cf+iYHbxhoiQgLDoiP
2A8S4dFZwFycxfTjcngCiC2gwBWSGcnWDEpfMi+EPNMPI50K2qKT/7m2CFMHawmKBxfxAYiK0cVDQgGHwoVoNHjTCZT/M1zBzgkZy48pwnuxgHDh/Tg0OpnL
EvLxLJgYnaegf19fjpDKQFRZjPfjSx4hRLrJgCd4EQ7+byBloIof04bVSAFtJlsyrixpRA0HaPlzY/3U0voPI6voCnQM4uIZgJ8IT0E9i8MjI3rHhYBKK9wj
aNDOmoaGXsZ0YxMTWfMi9maywJ6RmWwGMBMCij+Tz/RispiCQIWGEM/iQDQ6TYxpJukZ3M9Qi8Efns/cBMuhF4cHzBBcStmER3AF2YwgNRoEqb3AmLR+2g3k
bFM/kxos4zLEUtJGBEJwf33rrSYRBhhIMQGMcvc2MMY2wFiK3gYmMlPgcFgCJleuhTGmBZfDFcrVm8oOgdbiUK/Y24iosBHML4WL9fdjwcvhSm0FEWOrEUMN
Goi96AzInwlERshj6WjS6N6QkCXQdHV00KVIrTOTzQIih0eMNKWfr5UVTh6HJcbuOZfDZAOJw9P9gRzzyYgksejLIbiUJl+LGjPpADw6CxIw/bEeksPts4te
HIEAaB+GN/1GQxRxkAkDemIEKfQV8WD2iHnyAioZDP0fbAUMMcSKcAbMCIAwIAEZrqVQQR0PKIaAITcWboBeSKXMVPu3BKIIHDJcB5aPdb3oPAfsIFmGbB94
mgP2QFYo236A2Us6oByU7eENjAkeYjMxE0M0QczhQlTYuBAoiNFDt0tSiDMg8XGw/EG8QSn1qsMAtIlyJgvuDQEZFCvCN8FApwZoHsBksfBUBsT2oZN7uyqg
jRugvwysQlfaD2mBNRvzcVShF5OK96JvYtJ5OgR9gj4o1SfqUhDbiO3e+/zjvphuP9dj0JXJgmXYZfevF2OGlDXiA7EKeCK6eBDPhKg47Fj96WKqkMcHtkui
931tfHiQl7RSyl64jCItg3mGLYC/YxSYx+EDy8nEwjBpEW6wifS2UmTs9fspi6QXbPf6OsA4A8ihD05mNfo/qFc4rcE6SfwYUgEBmyydjB/wkRQFrPMCvfux
D1sofQ7+b8WLCrGvNFgEcFDAGCi2FCuw+grnMDiHMBMYvKHMpBQ2xVqPH5BFiIj/tZdUGNMKBYif5nh78+mIi6dgQkhNGo2mGEdKECOBYGoGmSkCdhgi3sg/
MwIFhXhkEleEowFvQqfhNA3NvBVNyxt8Awbbj8kKJNvTWf50AZMK4ZbRhXT9BTwmxNLvLdTnA0sBAB+P6U1BegE4SScbmBrz6H4UZGlS9GJgjPF1EE8sAZw8
iMYU8slG8MphNIqIGLDngBU4Y/CniSaWIBOZ3oAFArpIgIcAgGaTqXSY15RephAwTJSCa8ACSi/GRV0poA7QBROwgUqlSpAuyaQPcCHfsWtACpBxaXQqhwf1
RQ4DBMXITPuZEFSy4ADExwfoMGauvbjHmKCFXQOPzqVDMKCWfBt0PDIDRsz6coXeHKqQL1bAFyP4I0/Cm8njg/kymCyadKMAYkEgheyO9VYh4AFTJ0+RBckT
lGwDwj+Zon605KrlZiE3Up/5ZPJhG0mTGkkJTpaKiZeXF+XH7EBCQpyc6KGiYojJoyDfsaJiKIOiFFH5GR6TBuEx6YcDDMTyfnQG4a/MKFL5RcwMk62vuALY
NFQ5YZDPRo0abBrgeAlHNANa5yCkMmkQ7g8OG+gfXd+Rw4aoHH0/DpsDgmcqfcBlDTj+YO3g6fRZJpLCBaEKKW81KbImyngwE2US/PNajrgXJHYzmIc2gn+/
WVdigQwxFgj+jkHvwOKyIdz/ZCA8SYSOhWmF8gWMhCOZDCJTikdD52xk1DdnI6OBOTwgNRaTLxjQTtJFwH3TgLv6wVykRrF/5ubfEIOnIpvkHCy8HYC6uDel
Y0iRlypp5g/mOBxs4UzQvwGJ8gFCZbFgnynpKonUYIGUS4rj0LYDk0IyMxweNgyFDUC/FSLZeOIgO8mCvOgsjGIRDQhmYLXA6w+SIJaZCRcCHpTDw9g+rEsG
0Kc36URBZwsvGIdHWIZ8k+GZxLojoBGPALQBFAELLmFVGDTFLJ00JBDwmF5C+Rw/vJ9U6ez6JxOw3fpLN58Kwek6MCBWWnrzwvAa5RCU0aAjSDGRHDb5QR95
tKC4EYoe5MkL4ZMLeIp9Y2C64b1ZkI80jQXkQrIMAxMTk/ngEYwKA0iWBMN5QUA2mTL5b9lclqL0t8L8B8pYmSyI8U8kWmS7ScCJsSINwGxcAIMpoOMRrwWY
HcCDuBTFOVWEdRLPAUs5/If6GHlpwqB0iSqYmppiUIAkQyYRE5JEGYj9hIU42MQBEYEOFoHoYtVQ8dhYvIYxH3jS4DzqPxRa0odOdOUQoezwP3RICpVsUOel
PwhuEmNcvNxZ33+fJAZmsphcstSMw4LRf7vh/18FuVSEgmBHVk5JBKwR7581RRMa8JRBbzwsp1wQ5mGoIglPWbxDRByDRM5kXIEMNbEfmEZfilpqDYmGMKAw
gkUT+UaQoEB5byErtIYDDILjiqV0DUAvXL/EPJy8HzS7IEFXRhjQjswJK8l900fNBl4xW9EzajhEG/BIundSYkXpcolNNMXk9k37OId6OLghjoDlP6U3+0fm
cQSQgK5jZEyjYx2Ywl3WVzCpQdCJDMKFd45opBjiSlIR8oOzOHw6HmijAHjKAUN0U2P4Q5E9LZeqAma3SBhciXxH4ggicPzzENFygRgcP0jflc6jQWyZXITC
KH2gdw76HR383PoUuc6f6IX6UgknjM3gj/wWoigOwMheAZNNIHFYNKZ81ryfdsNnnHAEhE2jK+wISwTcWHLQqMHlcXyYNLLt6sUwbHKRSp2BIxNOlXK8BQaO
EDC5Ih1HItGCYGBKMCUSTEzN9HGORJLsM4logZctwDbQ1cBus2T0fzU4SsoUHbnvAR4W89RbpdsL1XCD8hMbP+r/qJG8/f+ZvdH/8YZIlAGDiOfPn4+Bu0x/
BMIOELNi+5nInCijB51S8SORSBQFGObnX5BRZGkHS75hJ9Y/xDbEeBwThaa3XwBu2N86Sdb4E4cPg6dppYfCsJHwogMpxL5kJamT+N+BqhFPMVAlanbQWoUu
SyI1ZA2NAUyliQxqIAx+boqdMDb+kwv6e9eMbYNX2OgHi+/jmwwYxyNpVYkLHYzb2KwYRpBkkQ+eiCaw5A95Fc5RLg/WnygKA0jyOADJ+8oeOmN3uN/yghXv
tUw7hc1+Xl7kNgeZnkJ+YkhKl48k+PovHqWPLr+fS1Q4Can2Yt9iwRBE+YHQkxy3W/vRaUwIx+UBYRf3O1qTmh2kGqWHh2gbhHwBmS4CCoweow5YO1BFcDBD
4MdaQ2PyLFgC3jr9NTRIAOH5HDYbES4Qh9B563qrxXi0DM0kSFYCv2gKlgLbJ0XVdKCWRpg6vr+PXE+i4lq4IwFThUIE2b4IZFTcAOnetzqegDXY6uDqQVZn
NMjiZFbeb3WEgRcns3BFqyMMsjTEHCtcjySt4A/xdPDoy3O6gI4PDwokAgmkwh/JMwk8m8EfybMheDaEP5JnI7ImnQZ/JM/G4NkM/kieTcAzCf5Ink3JmjQv
+CN5NiNrUk3hj+R5PlkTGc5bOh8CKEBQnrQAzNDEG/5IC8AUiabwBxTI+kMzacp5wHe05kv/USRHidj4nEzAvGaIPdMTMvF9WFmfHwh46ocXMvXxAJ2AsB0t
0LcB9HwdIaoz8mgH+us70304dNyqxforOcCGcvQVHg4uAzU4Z0AfA8j1F8CUcX/Ayolb6MfZwOylJf/oHOjnxZFQwbSnwIlZIDSBLMkaFb8XYcTv84LeTBGd
JrU5OghaR7rq4iA2DacjcblkKgfi8em64gE0By5kMb0FdJqFgCekr+t7+wRNEAQP0k/Ue6RngRjJdZLXlFDBRU99UfOp+5NkYEO6Dn17SYYIXPKzNNBgTEIF
jmP7VoR8Y8HBJR5UDEowsI8gcD7rkLeyZKYECn6WAOqQ10lf1pIhg5YpogRbs8C+Kf+pQySAOQMtgrcLD/kBuCQgUyEWVQclCBfr4vRw6JMPxNXV7VUktEzy
pEuRe70J4Q3aJFBXwQuqipVUGr0hsJ8MsQMDGHQeXVZTB5Ji/d53qcB3NARGvvYBYPgtKwWITwGbJEWw6khlGIMn0WWxwbgQC+8Fnw3JI3XZFkitriSUl6mC
g25dOUiPNpApk550yVhvJE2AB5GIH1+aLAAbhEYB0hyIiWwOCfZJ0hwxwBFyp3NI6onU9wYBEVLEGjQax0ve3hD/gII+wN7gIy0zHJjZ8sohJ6h4rKSSiYpE
lignqCj+/JkBpco0iHIAv/zv1KQXYP+UeOHQIhqdT+UxufCk1vXmnBDvi25jgOTEEEQu8gcdKAEeE+gZ0pGPEv4fji59E3oQoyQtZND96BY0iOc72GJQpPCv
eCJgClh0ufnIcMO4HzeM/9UAMHST4iOiCfaqh1xUg27vAGhQVzYoGKgtQGm6FFj3gNYA9O0L7CWMu5negdKUBxmthWkq0nEZ/e1/zjrgwrk8jh+TT++/cvgt
L7EC6y19UxR2d+iLnfBABoZ8HKgN+K/2rgNOiiLre4JnwAieCcOwgOzAzOx0T9jZWXZFJAiKAdQTmT1vQs/uyCRnZhPjnqgYzxxQxDNhxJxQMZ0YwIxiRDGC
ngoCep5Zv4rd1d3VYWZBz/tYfy7bVa/+9SpXvXr1XrSQKDpINkhRNZVlJn50mVHrCTkrb4jm4WVV9VSOQF7O8NtNuxU3aTb1xryyopC2bMFlAWcJ/NwJ7JzS
7ZksmqhFzWRcET7e+reUWVEvZ32JqRQXeGuPUT1xTh4mVaU7iTgbNXIjVlStV2RTLfDq0cEZAvQ2CDEdUtY7wlhIveiJ9JOZLnga2PqtQm9bx2ypZFfFYHXg
6IIwl3SXuvNSeWO1Y2W9PpqNS2k6V/N2OozslWwR/FWtLZXxo1fu9Cf42dKEzPWDal/ixqcJWl8qOiyxaeTG4apuz4LtOZ8A36two8hOwiwx7zTiCwx1OeBv
Z5VFJecv47KacESkYb9SWXtVVEaHb2M1rEk03SZW2rC9K+xGbdoNWlqzwpoMfAZWdfY3KK+zUT8X6guNjxSGNPD03qg6jxvWAD3QidrLdXbmxKIu4wXc5OSJ
5HRO3UncrM51K7b85kyr1Qn2g9otK1mYjddqg1dPAlhz5dLBNddF8kL1oFuEqz2883rFxjrH8s5VRK+aSBJIPWdz8Ko/neuUEvbQ8O05tywoRi+iQOJcWb6g
7VsBszHVmcqDZiMZk8sL5naNdg5wKqanJXBYNtL8QIf3RnpbAv62LQYw4YYqnKmkcejgMbXW52SO8QZiOUMxgEme5M7IIkO3eY4UORlNF+kBvSDBF0kJw/rW
V2wKzrIqaRthRTTJmmrbknyiSTBE2WxIWzKiDSjMcIyAF8d0zjJoaPm5JYgld1eGbCABijweNFIXryJLFGyUhK3FZAEUhYQAWFQh7NRXdOOahbIajzcAy9Wo
yV0j1SHCHkW4o8ZxOh34qIuSuQUDMiU7p5PWMaZDHJN5GUdwWw8civlHFuMKMhKke20lYYTm3l40gn4SAyWRZQ3GwGRWpk2pSCd4r+DsdTPeACibN77S6liw
7tS2XioLagusxCYtxxnebDWxMjowLUjw8YXSga2Yw0JRRvZeBQeqhtKwsCHqDPT635RpfmX6oWSX+yKbuVMIMHcKYrFqNul0rp9cNf0HVJVoa+XQ3qrRexYH
U0IchisHT2LubhfYYjoZqqN5VF2YqlH7pNmUK6V32FWEssBDDcpUqH6ZdlUNgO4XZJGmO9FOVB7hdlMJhiaFsq3uZHsWi+6kaBGBMiRJ+EweGYuhItEKS4UD
ZfEgmXaVDLLRjBSWU6KjSi9zIGuBYRbYIkPv8mjPm2TQnu8lOtiiZ03wYXTPqOlSd7IAIooOde2VvUNNxw1/RDjZLUkpZ4HADHANjMPt0E1+fF6x9tNvy+wI
u8y256045U9HlXA61ZDT7gqqFXaO35hXbq0ShQvFsBWyMmagYKHSiMjkYtBOgEoxopEReKjjsayDt4/Hmh8WqlAIlykbBxwt8OaSKbVCAmYGX+ACjkBbmmGL
pHCKCnqVSiAc+Oo0Lwyrg0h6QIODZq2Vsh21xWgS9ISCFHWjwxulcDnQglup5ohhxlAOZZIrjLaRpZH2i3G3suyWFagBqQT/aSqtlAVfWGlSo2ERVsm+VDcP
GokaGJXt8bhULCIoKZ5MIO02ORDDDY4lk/FEAxOBoAZ7vaGoKDXC7Vsyh5nxJkOIHxxCkicSUn0yQUNJ2oZ6XwJq2oHdQha9aMJliSe9bCBBSMYkKSYwERgk
Ea8PeiFfUqGQK1AIL4IgQRQgKXklQQ7GyaUglGlVWPvG9y6pLHyYKB8OmDaCCtbaNkJPaAzbxrmhLoOMmTLvOD7TjlMZd2aV0erGynWDhST8z6KaiACPJPF7
4X8mlajp316vADoHp397vb6EENf170BD0hcNsv0b8J4QdP1baBB9PkndvwOhhiAaS2z/FkBiL69/QzVRVQQGSfriyUBI1b/FhDfordf1b38C1ERI07+TyQYp
KvS+J3HvEqyF8W7ePbyFCtjGYdZILKzphNaME7qKdYzgzXQT6Vz0vFZlanuNoXR7bqHUA0DdHOwYqLKkcBxUWUyU1F4ZyajkFpAZn+rSyUO0yqKRAVpl6Whq
ewVUpg5uGdWTiLqY7DxSZUnRTFJlOXFae6Wkcxu3jOwspy6hMtE5ezyED2jAFJZafsdINF8YXTbSx0GwWpcUhyjmJY0vGoxy4wpsrZTIRAMlMnBGk/Mp5lPw
37KtEvDNcQToXQR656PhX/3OnF1ABa1KLqxI+vByKK3SEFsiQTHg6ABjDQr2JAdTEIOXtG6fp2GofEfG5VFl9YgRWknwUtQN89U/c/bAO0v40lm5Rxf8waFO
Ln621IbRa0UnLwOBk4HPWzm6j4fOwQ5Wge3nYHsaOOANVYAHeOAhDrggVoEe5KHX89ADVaDX89CDPPRQFeghHnqAgy4KVaA38ND9PHR/FeiClwfv48HXVwMv
8OBF7liqBp43VvlDlT9WWfGYSosXisd4bzkUld5STrE3qyMARzgjbGhXjAHnpmWw+ZlzwOH8qgJmUTxCQJGv5QtSEppSKkiJ9rgE7bzD6uOJ2bi3C83DXbxF
RHNRwtjjUdYHjTl6VetKBf56yTcT7GJN2hYN1hV24TN8q+TCegpqVizuXzlNwgUdhR75O/KFXB5aLZKK5VHF9jwsftFRW1tLb4nauvNtUhbf4zrJI7NsrgQl
ofixbiGVwWax4FV7rgDSohetoJagxgK2c8Smw1ulQmusNlnIZRygoR0FR6sjBpI7y8Nd9KUw0Xxwu0udbpl/dxdWTGODuvVBM2gQHmAgFbnGU4V2c0NnqEOL
06VObXoUpklNdiP4KR/S88LhaQn1QjUxq+usigBFiE/XkTMayfhJPBPqpo8udPTuaDrfFsUyZBSMZYt8MDaOB6mK1wJDRx+8RCjcLD+jhEwsPzmKwrtefY5E
okms/OOnuuoo5lW3Lo6fIbVpq2vfWLpdw3wMiVKz4KCqDqeOT9ShcDeLlWBUwW3tEumQ2pqBQjN1GB366j4QLcE7U03yopRPRdVBCTD+aaGNInhtxEZrOwQb
h8456pT0MlcVCu9u9RVGlJ7Qt3Yx9RZ14fIjDiwb0cVzc+ZdFmNHOerYFLS4gf6Ko9dlAmEcabvo+wEOV5ZSJpC0LFz12WDcD1SUnJlPGyHPf1IXmK45fHQh
9ztqNmCYngsYqmaii5qD1/CgDoc3ZOEwPKnBlt80Z2+aszfN2Zvm7E1z9n/7nN1DDwHo5qIMzqO5kivcliuWwByO3+cB8nDNAblMKu6YLKVTUrLG5SDf0BqG
Y9IUdQD4gsrzULxHIKAJbGicQzaF7XJMGTcJfLgnS63t6WjB5ZgkZdM58A+2mU1saEeLAPjgVIw0IIzN4bzawdGi4DhE6gSfMirIDlvJiaXBfEwv82AUnJs9
IjLe71bs2bmLmbDo1wZmEmExpA1Mt4Z9ojawKx32BbWBIgj160h9MFSHGgSh9YQWWfbrKlIfA3KA282+miZP6OscgMxJiUAxPCFVsmKGlwzUAEwZYpJC87Rh
gUkJA7hpYVJBTgfqQ/AIIptnupWbrh4lhLRyYlBqwaNK25U2S8skFVFaNqnITSuihEo6H0qnriQfPyWuJUFVTX6QXFSz7DdIDROLhGVmw0Cu6pBRAHUElHq0
Z9CDV3VEUcqkYrl0AqoZaaJQcD1e5cjew13CDzc8XjGAuCRbGBIOa5EJLGbbYQv66tlAwiKoNyYQiuq7pAQIDSIELGxHPVVufxKGGgeHsEtJJkFMbvqYtzpw
CUe6mqksXKXDKp8/Hr/L4XU5PKILdznisQjJkMLwl0PQyfFhpsRWtiKSYbRGhUCRT6LVIDXlhKZnrQ5VPTdSMDiBqRDJqwM6dTrlSRqOTiggQYIRl/LGhmel
hdy+e/GTM47pJHa/Xj1EEmoQUfvr1EJqtXDQ5BddfagnKjSfQbehxPYZ2q+UojG8RfFrjUo06iuS02gak1AOjk0oRw013QQajdiFctSoLUPBxpXNQoEPbCjK
wdiHctToLETVMNCcEGwnSkZmEzpJ4SS4S4S1XiqBeityi6mhceHBTRBAghTeE5lh6KlkFLveItvkm0Fvo9o2CGMEUXYJ2BONxQphZE2odhq2KOJUdwSelXbi
9afRiqCnTXC1ia42n6vN72oLuNqCjJ1/nskSalYlqjFrYsTRrxVvEN4TcxVLhVy2tcwWAi4VUqEnDrbHrumxhKsYzeRdeTBrGI8T7Xzk2vhbN3s9m2Gsd91b
ATLp44x1CinTUwRhrGOIkHdoT7EdVHl7vmxg859BqA8MVU1UXo5RGIBG1VXdHriI90BsdAHtgV8l5BqNdUHjVWslaIYWCExH82B/R//owc7S0JNa5JkZjzRk
tz6FbmucTuq6CxsphFaLC+BIbFRCwGEGTOPdsmMRZMwOPi3uyaVd7WlXRsq2lzUW7nqg+2HodrsjlZByLuJuO9qeSOVcmA2XlIlJCVcudhxYVbR5Z1KJRFrr
mgpCIjjGGTNaKEh9o9LgxcmVyubbSy68ZLly+RJULci7YL1C/VvUxOrpQNcrVbGczkbj0yAAXX3hEwgNVreWcsbTGxhGkgy1loPhmvvfzzfubuR1UapYOy3T
Dm2vglneNQ2OkhZ4e0TagzeHVQQA/4BuTajVGeI5FlvnhK/4jeqRXGoRemICFRCD3haX2hAnzCUmc2GGrrbkSzOodhMtQNMmYbLXyEe7SR70moycBKElZzAe
i2Dbiacb+KhAnSGuV7B1hKsq2hKwOZNYdPbNpLpqwQY5HY254MUa+uU0gGMT5KajJCQL/LIf3hQ6mOUcbER75HEC5gXILB2doIZo0Yug4NBJtbxClTmVgmYC
JU0C7u+joAeB7bgE+ma6XVJ5YEi3NTJm9+mKp06PkoLTlOLniDQiMg1kQOtOpqR0oiirZbF7Wz647OYCzjzGdO5uUFSMbjsJWJdKbRWmSYBuVVmKNrAGV8pY
KtsOGqiyREXQAUCLVppTGqwXVaUEXSKRkjKWyaCoLJsAjZNPxZHPpGwC9GDos0l1liDLJdj8pMAKBU4sOh8q7IIib1uhiiHRJ3ThLzBSpBL9AKt8JlUC+1pm
LGByowmJR0iLkpJ1Kyg1u+ApdGBVN6Gbhv18tLAbAhLW1J4tpdJgzwBmdzC9qpyRMaoSw8sc/UiqGUml8Gwc3H84K5zDhpfVSLz5i0HnTV+xXKJb7y2SsCsH
q5U54RmbhtP6xDu7TC5XaoOTBagCcPBLgV1RAhvzzhW7tDTylYHqhMrKDlwqwQHz5aIyA9nyalcYetwhHRA7HqL2S5x0a0P3ZhrHxPQUhHeSyIRrLJqG3UsW
M8RzoGGz8O1+IwlpL0EHyFBDxBMZJQswI3XxaCEBBkw0QSxUoOAwE1pH112wVvSo06Jh6sarvZKWCTVMq5Ajjd6wik5tfMANOyrfLW+x4M5l06B+QE0i12ph
dDWFLJE0cj1goR5OLqgaeY7sFV83jH1XnrquzsMOjSlzfB2gV39lzSNADz03lDlu/IpgSZ7ercTg7x4PvqHzlmVtYRzQRYPIrkeJ6ZZj6DTqgSd2L/VVDz8E
xkQy2TI6SUykTizLFvxhiKh9FEcToFeDmMZvQuMnNJFpAW9kaKRFQcfG+r2y/QwS4It4AiSMj+jzBJyU2G9K6ZfpzBEhHrHg5S2zHhySkD9irQN/+nSPNVnO
nIRKLizrXQKFw4SRWhQ7Qox44F1GxBlhn4ACamiwAEUBvBQ8moNehv9FwgMc0uOZAZijKuZe+CnInwL89CvRfhQfUAICICAO3aNBx+tiuRUsxG5sRDMMgxxi
Hf6HoUq2g+M0SyjUuQUSD/foahi6bwctAC8nmWzAtzYPRIIwBJmGAKAc6CyiHBOVt71ggaQetWCNlRly5WSJ4np4iUImiUIGiYJ+40QojpcoZMJeyIi9hqBx
IhTX0+NxZ7pA1aoOQQb90w0HrG1qQgz3Gxp67J3GnekG8wUYrNQPCppvDHIW0KCFSURb9ChzOJepiL0oUFAHaucxQBGyk0cI0oIBzhTBeBpD7GdKSt68GTRT
UkpnPmtm4ExiSenDlGwLQGJc/ZkYU5W6N9Pa/GJKfqbEPkwcsEWMmzStQJvMjW6EnAYztjWtH5Oy5UbUuODJdHsK7jfA9h7NFSUpk0e343jiKYaxa/JaSI00
DVwOMKDgs23wD3oMTzed4NslomHpdDmEZMHplIVUEBlM2mjrmo5m4DpId5JKYFiUt5fwoEG0Z+n5WsZiaDiO+pQs0MaHkwsx/KjPqQ38OwPODGm1cE3JhSgc
g+UNhpc1HnHhKbusssbrQdWqrgTMqcapMXNO557dPXhXiK+UZA+NbGCYBIK9D7wrEuEwZIwW6LsxvBzW2/rRUBA0nymUzwLIJ8NYMeWzZMqnMOU3hfJbAPkp
jDlHVvzI3ARNYYIWMEEKEzKFCVnAhChMgylMgwVMA4URvKY4gtcCCBBQJMEcSbBCEmQk0RxJtEISKRLagelF5Wg/5GkDU5T58HBCItSlbfTYNtBdLftjm9sC
CyMFy5Z9qQ10JMue0ga6iWU/aIOdwLqR22ALW7cgIPNZkPkwmUVNCLgqBIu6EHBliBZFEHERRItKE3Gt+SzQfBjNZ9GBfLgH+S3Q/BgtYIEWwGghC7QQRkN7
AVYCBsISHW1lZQiALxiIxohqYMAdM6oq9IdldWFyvw1yv0Ie9FqTB70yOT0HYrbdIj0FajFwvMPtEPFhEMnXwXBi5OzGQwoTN1gTN8jEYORYUqPRQ8gFG+SC
Qi7aIBcVcr8Ncr9CHrBBHlDIbdSioFSjaKNmRKVmYG+zJA/J5LAns3cnpDd3us2XDlhXnWBGr6M7i/rAUBhitdGANNarEsrffD1FJQZU5mulKGAqc7ZEzJdo
vqFAldYJpyrTbRnm3m/OvR9zHzSnCmIqNAFhOjz/dIKzRYmE4Fv6VIludImokQlB9OrlG08GnVCrkTnV4/xVeqhOSun3MoQmZcLUkWl+f7yNzCpEogEClGh5
DooMVU9BetthdP5BKVE51Lf2NCrdalKUdKsMkUmY0GUSMl0xY0JXVFgyrUJcg1Cm4sajmAiEaWCICTQRFSDaBkvaBplW8FoSo8kUOWYRkEsbKO7CLlpU3nrk
UFAAtRcfTyxaTBVxk6AY9E3ahFEoB83tJjJJ3Usft/yaFQZQw84qGqeDE9oNj//MJ5Ye614NoZLLatAiKrV3KLFoV22+bLaGRevuVdHkN7k6o4TMgyeXg0lP
3zvxAmeoAvFrJ30QTNrjYbVnlefoJHM2EtDiuyI3uS/RXh158J0/Fi2Q+398gEcqPgkpDsDSjL4Pvp4h4ZQqVYzrSUAg4FS+6cRZaNUFPEgIU8h1FqGwBctr
5KAwHB3y/Ehlx0UqJzaS64guIs7xupDMhk3qN0/qN0kaME8aMEkamQaCjoXlAn2QjwIIiKt3NhnGjiiiqgjJJVILZc8RmBWYlZ2GsDpRF2ESpubxaZKhEOhV
jii5jSxLSo6BiKeaPEs0y4BHlyfqaZFpkJLfHqjfwRgHFSaCORPkw3copsS7C1KHVChKfDoaS+hBJlo6EEQi8d0kjkd3uTiAxGricAxSBKIjxY3NRpZVgcQt
CCVFrkLUhKz3EDWZlE2oaMA3vnNhMsMeSLSZUSJ0U6OhUbzt9XhU7OidmVACyAgbiyAQNziezYahIJlQ3ykxqdQpSdmy1pcKuhmmsQo54YrveUUhg7xxHQoi
/mgM5tDY8aBCqaoSVaCcdWsUXttCl3Ze8gFFN/Db5IoC0gmISHs5gWLMEQQZQjShEimNOZgog/lMqHyExm9C4yc0ZrnRvIImNEFCU29CU09owJ6CBkcgVQT7
7KDTlGF6xlUpBsp3IWqoK4++u0B1kEnDula6QJktiQMycdCamNYBvEWDl6xGPQXe09F4827QDQpkTumTKf0WlEjGLaWTzFQAP5mRhmLZiUCJ14wwGYcNYJBK
hfZsHN6sI60a+cZESqdTebCF5umT6C5vZO0eckdiTNCND5DKNzlFwoBivJBLp+mBpcwExaS2aEcKKU6hOHhTDh9JJODLrTLPv7HysMupEIOTYL4r0lLWOYhU
SNABQh0vCv56f8gX9NezhOCEZ5wvk2cmoaFjWpwQw3NlvotJA057NtL4VWl09cBJM0KbpmhWd12wGIkUVE5PNGNNLcZWnLPMvIPh6c4x0Ujng2pTsxFYKUXW
s5YZK7HtqkXQNbAhoklXKDGVrM3AsLYNMzJpH5ykrDLXIJ912FCnWk0LTZQkRKw8ucgkL7EFtQOhftpEYeRC4KLbAcKUeqhYWX5ch7SN7GARUg6YUj/Vwokq
OF9v4XwMnNyNUQ+zA4UI9cVMRIttUqKsN/6BIxo5YUqZVJ2QM1plSqJFryZVae9TSqQ7XOYaiQURCmK+kELKnBxKEqXQAqbTSR4limDowJwUi5qVS03BpMRm
eMvG1nsVWkYBV02PXokAslawokQGQ2+vDYlIi147l0QxlJLgN6KEUYhSiXSpPyN19QEbKsAV6ibbycNYX5nJ11Ef0GktI3Bo0yBS5+PgkjfVgYZqeDaGNWaX
sbLgdPhM+Q15+fzGq+eVB2mT15CXzysZAAadQu78rW6o2WxEB+MwVUIqgv1gHOriujTfkTrBsPcxZNV0P8tcjCuJzdkh8Bs0016S8FhCf0XqAl6jgiCCaopg
gmzMPM6Np+3PQAY3GrPBapgN8pnN5/IaY/DqmR5H405Gpn0X83ekTjQsprxKVF5QU3TjotIcobs0XmHxIx+0qPFZlglwgcmyZkBLl7ZWumgZUuJoQotXKxfz
t9kIlRe3yivRFN24EmmORqNStbpyFwZERkyum5WNkFRTNlN047LRHLllIwIq+ojCREgFRVSUTCt8gLIncwgRUfksqHyIym9B5UdUVkxjnoMWVFC0ku9Sika1
pXUl7MJyOA2ZmUgu36XUirXSNqS2nYFIM/DZo/cRatsZ+GgGfnv0fkxtE51gB+1RoyaCWuXap4YolC2SmeI4LlA309J8RfR8t7qhzTAFCiraIhcxsc8WsQ8T
22OEsBG0RYzqs8TUJ3lklC8xlcPTlIcEbNUY68CTiikxZTVXmM+XmJ5m/i4pD1/kCP4OqCTBpoBBILbA1ELBQtkKEDfYIm7AxIJgixppT0Fy0R456hcxpgJM
9ff9mFq0SS5S+pBN+hCmj0yTsh0RAzdtSJ6ugTNx6kYA8Y0lujw0x+ago9tKeHHoMMkHZpRmhozJa4UApm2wQwtbH8mbyc0P80KeXvtg02zQpyYTiTyUemTr
fuWqH6QSfChmVGydELkMiXCq7J7IMhtiXsylJlZZVHPS0vmM4H2VwPuM4JFRLS4+jLGfgc50npxDupWPn261j64xrydjFzN87GLGPrbGXCCDHakj9t8qyURj
Oo6iGbViJY1o1IZdRQPsYgXYRR22YhkPvqVhDQMLartjLCm0HqQmVlcLtS9kXHGEQgGF5vrMIGG8GSCKV+CQSUAzvBLxUGoIiAnIHALNs5R1FpIZI3aM1UJn
ow0agostI9pBxpRW2ISKoLMNZZ5OZRDKiorOq8R4ox18SmuVg0yHtMkYq49ltRVq0qdVJE6tUR8ukTwjInsAHAsBOD5fAFjdTDQOILFI6USJw0on8Lc7mu1G
FiaUi0tEQYPBSRWsnNPd0NBWZ66QcKPPsBwIUOAtKla9IM2nvlctIDUzFRXiRn/7qqIC7KORr6KjgXKd0HNt2UhiTNZiaPxAsRlR1ooIWXsSNAm5LuDdExBj
b7J8rmwoMcSkBjnrM0WSKCNybSRNRCRQRsn00XJCcn/Bv7hgSQyxddE04fHtoBqMkmkj5bWNCpeMEvII5MRIFMWTPxFzlfjaxAhZFy0nJPcq/AsVPKaw0KTM
Fd3g95+lNgDa2lbW2AlEvTnMUvR4ZBuJfGI5mqGkFtf9OIk2HCsCRONwA8pWAAkx7JPEpBY4/Skut+XAgBLqCSjBQSY4qATXM8H1THCACWZQQgx5SAkWvF7G
zpeHGLNNk3VYtjcvePNdDiEAfrmhfVtFAZcxwe6iVm+j0KczvNJ2BGECv40EjYzRIZmWtevvdDk04YwFfjZSby5fF6sPJiFy+YsZbfmJYV+vraJDahEWXfj9
FR3sMfVFF62L7k3815QExQtlnZsHNQBiAGqTe9F/WNkelHMEnw10ye50aiJxFbDm5P67aoFcJvq9Za0zDNhswUql4BaYNu8n/ZybEraszCbEwDsGZ1dCjGaV
1c4w5GpRBSvGuhjVCbUx7zLfVwQTUKuY+5Zz0bmlkMd50unUu7Rg0chWR8UESJNMpUuyV3Di0kP1BELx6KEKpg49VIGycS5VqOLOQxWMvXmon1sQvx3qQOi2
QxXCFAI9zcBlKP8vFEWxqM642nMT13LdeAC4tJdDLlYhxKWy7ubSbkhwKHokAM0cT5dctLiJFNprFHIZTVAH4FkdUsq5yJruUiYjxVmfS36z48JVSKoMN5BL
NppBzKa7Sbj2m5iwcFGNdmQ3AxpQ63bB7TGMUlskazSxRy/XODSX71LbMTZO5nQ28szgK81HQowBKYVT1bjwoR9siAhTf5EWsyaXyX5XhcQtaVAyHPm7Kg+a
zg2Kg+J+R6WB8gFeOUD476gU2GH5f/dk+TuqTjKtc+uTxP2OSoNnTG5hfpcTqub1q6ZIVuvv76ig6KaAV0b8gJWmQtIFtVs12S+0znNNkUkn6tOJBulEkI5x
sVNW/LXhQjFxTusaZqnlMwVzMaI+XSBHbPog9OJGipfUxsnai1Auja26o4TagB4PfEAFuIqEQ8TKJXydDQLCIfTJEIgiG42+2FhVYlGbNqiKRRYRoX5Tm1TI
MYpNYex6SJ4oyQkFUqGJVT50opBSzol1zZAk0gxG8AYSUitNTASXLB4OAoCOoDiUKLDlcyVr1iCVGgqFYNbyUVDfCcZROdy7wvdPJSmM48AhtD2LpI5cIhIp
G5xsg5vcMPrtLEM7/cSutAdZ9Y3UJaAfaRzvwGFu9IFjImG1krnTVMu8GniVMp5zA+v6bQyGqlMPrIITRbDqZCWrHCRk05oPhaIiYZUtB6gN5TQw5qA37gjN
4FVnZoHHKjITCFiNFmux33Rs7xB14ybF6GGLUy5HFL76juiIIwx1pAX8h6EjYfbSzMm5NeMwBR/nsjwV07lSEwyEdzrxQgo5rzBgCdJGdMSYIxgaCVdd9dXX
/K9eRuXtptPg8aaOJSfGppbSm0qFdqmFZo+iQO4kMoJiQXZhjkFxJ9ei+AbKT7n0cLoMu3M1yLS7Mhmw1ypGebnZsiCvMdlSE1nbtXmS6AiNl3PFIGBWgIZm
nbbswUKrvSxPeQmsJ7KZ+7+hb7kGImFiuiSbg1pO6VwnmI2p/RImrBJEg3oiexjYHcOKdrwjHJbDLXXw+RDVIhjcnqo4srxJtcarCA56soiwNlwNnFsYWHuF
idvc9QaJTA2h1cu5k32D19BJYYWvQb0ysErv3gjeQBsfQ1DHrca+nDa0RhfOl1GsMch7I6jbKCVmexM3d8P7YcZ9EcHS6ijwXBwZajMgD5oR2ckC9qhZpjY2
VBJ2uJtq5LhlIBDkpgqqsFuiYL8LRiatkW4yQSWeGmwieuV0yoN5y6S2H9RroLvSvYemb+jRU3gFOg2HBPM8vuq35eQhsa00PZ50FDIBrbeH4Z8kb8ZGupfS
UEaR72iGtuIn7RpGbb6D556wPHjfDWclrGSBI1y6cHgzieOMlhdMV/EToEoyMj7LkMy5l6D6HIK/VlGCvShK0LQoqgebYsC8PL15HFpxljZfiooBs+KhWde8
UOTtJZNIfmvYYNG+1b5nrCgrG48bG0ybWFYi049JOQq+aDYvK/MQsurS2srORNAgs8B9RM3kQ5Tb2KnI4immPFYpDH6qoFUhI1j6Qa5e2VkM3RZBD8HZGxAE
WbONpLLSkCPJGP0xkpDRIqP1JN/nuwWBkmlu+hmiWkA09H9C4wFqR8fbi5HwDFA/YfS34mXIK8civRaRxFehrST+D2krsVWCvPZqa0XvVk+VhmSsr022QqDt
lkYDZs3r26SS+XG4dmUe6SUBtnHFMmnvRoFuicAIjktkeimGo3iFKpvmQgOJ4iqsAur9GHYg5KXegU9thF038YDC9l8apu/HCrVsyIc2n5yII9tm21CBQFXo
06SuYmj4/teGhqaK1Dscr2GFbai9Ve95sLvZ4iy7vMz1ncxlSAdNbdiqoWrcdfYm1ypce2qzo6dWzrixPL9uGldGNanvXTjaZZVI3+gVtMKG7oq2mdvI/RJL
b6qtFZwa/YYmBqnYmnNfIcu4+Z5QzYToSlKOMN3DE5YrKVihObzdIZcE+G4HvYWKxsm1Tphv/1p7e8QkanFaGsdm84R7WpBpmxSfDthtkddkKntnMoKklLLF
aW5yzTwL5pAZMMthAx9xNwpPNs7CPHEAutTDUt6I3DPU11yIC3gvQ1Q+ZE/GTl0PikyLNKtuCBHDcNrE90stqCtBK8EItJntOipK2HtMTcxyc8NXWWQo4swY
Y9K6LFXkLU5DY9PGeeE8sJMMPjyAZR1nWEFRC+SGYAaWy61wGbmzEbJtebNVXhjIKp8KjYRyM4Wc5ay7FkNmu18VO1rR5TI234MhQZizEkM+eiyxCizRAMtX
KRC/eP5KYaBdEHiNDKUOYMQk5Kma2Q5PYwnw7Tdvnla/j1WD8nbqPNgNf2TYMHz04tiA0CPTyN4z0pSPtkpkbVCL5DAfhA6RtdiW5RllIpsM4IFvWCsCRiww
IjoeE4y8jiyjtLFkHQ3tq2w8GagbzLgjElRj1aJwmzvfZaqsVFacztvBwyuIOSK7jPAQqSdazB8fj9K0qJ3mWcF1courgLGP0VR7SO3qjydo41XfYnKm4MRU
f5OXXdrgXpkg4/imGm+N1gy61wCEvFwzwFC/K/ViodN/y2mQWx7dxW0moS9X1Ve5YhVXuXjvwGVWe3fL5bXa21yxmttcNbMWZxPeBt38VGJj988HtdI6MgQ2
0Bni5mKpPKTJJZ0r4kyos6pce0kFjAhaGN9WUleqpPRkRWlZo9bPKvp7hECRldGg5wTwl5MLJMFHfN4iNxJs8OVnOO3ZkkvgQ9A9totYjuERwRc87kwuIbmQ
2qFx1cgPBHxgTePUjebNgM/gzYCvaJxFMppAVe82zgDWu5ux32AENSMHRgmEagiYY6EbqrCnIWCMVQQrLuarlCMD0ByT1YJVLU/m0HACsgvcFXZXgIymC/vQ
FSCDGcx+XXBZxsIZ4/kol61oKiJwVLtCh2Suy2EEZsRXZbMZhuPfPWuhrS6hDZHNp0gttI3ZMZeXsuzcmMqqAEGsamKEwr//DzMjrRZ+V0O1UmFnUwBlXQjb
mKwlaz4sV11Bj2+hucDHlteGgHptwJCalSFgsDIEikbwaF1IZd1G2KjPGa8KFAatCQBGvSTocAxXBIqDJ0AABN87cRYEHaLVesAH1i4HJrAGqwEfV7cYmALb
x9UsBaa1oGZX1ulPR2NSWu6sxYz6RQCKbdkoqss6RqRWKatsO6HhTQ0viKBlo1n15J4yjJ9A0PUzLY8R5uDBf1fRG3833soZJMc5imWXS94Br2oPPVqeyaNb
C85l40xqnklio9r9vRtyypba3OjAKsInNSW3EJZDUGPUKm9sjI1WuwVZozibKzmi6bQjmk04ahU30yEv9NRdRm6xu9JQ7CP4zV9fCH5njwWonwEtZiJQkAkR
sthrHL0HbM9kw0KdW+iR6WQJPSorKmakVoQ2mdU3JEo0qAXV7Qi8Y7IFFxlObkoEHmTzcCd1ry2rHynFQ0+OYfFS0O4GeY7M3m9W6pCYl4dflYd/Y+RBmwnW
FVSN1+jDo+A09kNIYpClanzzimJBUJvbJyK35aadxgcNjcMkne6gv2zm4TzoJ5TU6zx8t13b4O3ojLj8Ib3XeRCNYnGkKq21c3mF1tpxvEJr7Twe0vbCP7U6
uc88uc8iuYVH5VDvPCqzjqNhvqb+jCGBPQe5LKW1k1xUYENHtjTWymUspLPrtRLS2vPwgSgrcmYBU5gYdZej/Ubmtv2V2Nv2cwxuy1lEpgk+5AlUyUdATvsg
hWxUAXsCp0YV0Bd3ugmRKS2Bu4n8MhA/CYTBxC0qjcC6KzACz/6qCwwY3Isxpk5e8RhTJ6/YjTxMbq//YErBa0EqeBVaK4c4yOtDJiHv8jfKjl7G3zhG4Tn9
K0iWzHQr3MaARTOEuyXBR589KNbWIsTJgW6W4EYJHrJS8bL8ahB/96A441UTxaJVE7So5aqJGhUm6YSGcE0ZppS9GBHq5KD+koVj4bpgtCaAeAeI1yc0Xm+E
Xq02ArvYwExNFxtIYH8JQWWw4Xsc0tlzE4UoK/LDRFJU4FgJpjBZKuTojee+Q85iY/rY4AzFhiAeihGf6IA8oKNmZBqsKrCt8UaGRkaIEU8D3S8qLlYC3qGO
EQ4RRQH+afo2t+g1P/eIXoa80y0GTQekGGSo8bZRNN03YrfL6hRB0xRBVYpeLEZ6iIA5RMAGhNk0EOzltjOo2nbSvPPukMWwDDHUG3Ht6xklN5KDMY3hqEXt
2Nwkko1QZBRYJNXGM0xnNA491k0kzoFY5UPqHYiT5lfUe2RrgpbeJ9LSw6UYeQuTN3zoq4dEcTeDOEqlSgwXZdOFClHgpQon37hzIq/QfrnQIl24NNtfEtOb
A74+W7oliowKqMEr3e9C2V1huiw+RK6roayFdInpqWxTVsplWxzDnWaurglIKw6I1Pm8hiD8axYCVKE6Xi+yNdbBw6w4fHrtO/4bfsyE/vV5wIiZjfL6fYNx
Yf00nvdSQps9aZAq66A3vaH3PFh2DU4F0BqwfFPmN+RmYz9328gM2lRq9Rt3HrtvHwTjBv213mn8FhzbeMUhGFauleKyYav/OnrVvwKT1fdPOu2TB1gAKVoo
whfK9EUWDoiE4YYDOvQ0Oz8IgrPRXDaAPH1qkNsgbFXJfBbJfNxkSMpBEmIBh5aGCDsEG8IOAXZDsDHd99hUBj0tQPUE5X4OEMDI/hpVmsdsilzsOGh7No5s
VsJEJACcHcIokJDTtwv6d3QOEMV/QscmLLaBHjPd7UXUeL+LQuC1iUwH39FFasGZNB0tFiPDI02RYahEkWEAwikX0AdBIG0tphzehILlVz9Gp3/z7gHbq1JO
/FVx4rfgxF8FJ8GqOAlacBIknERG6E1Qqk4+qEVhq4/QmrWkJx58Oyh3DA/VDka9KuYOygH2PN8SzmgqdCOeLykwJRsOijFGFOlMaG3Qw/kw6txkib4XJsD5
m3pS4Ub76ejG2cRXnWtVm3YyaJrBcJXv4ZuHq+5iWALV8w36pg/KTPUv+aylqNVLUtQ8w8VJ5hmtVDLTnmLBncumuxlCGsTSG95n2dSvSGChHjyGk4yZ9wgq
DYVcIoGnQpXaRDNDzigrAGKnXqNCKZ1exqN566hvFuuHNHRK5+JTHTI6j6Ia1eVBdcngNIrrt7ctvcE4wUokdqVkNPdCLi0pz5VAjIuGobejmDhTcue7rIRp
zSidDNXi+g15cWBeULIWlcIRVOiy12aoOnshh/w1avi/ij3zSqdDDy0BsnGy5qil9TJeMtnVJ03Pd/ZJk5IlR6Pq3hzlWF1TdPBxYuMtd7PplltOiTfLiLiX
G2OuJukIj2yZXK+FOgLw0UL08CKegB3FO/jkmrtniKLle1/eAm5vs8AF2NhWFavNtDr7itzcGPuGDRvLnGL1GdsyrGirqL2xjdjTM4ru7B28ZxvlYjeYsbvC
NcNrGlPZNqmQAoMtGU0XJfAJ9rzRNOj96XYp7C2aINFrKdtoxG+3MSLZZxsDGqeVn4lUwE3WBE/zgsU2qqCFxFr30ISj/WKpXlL0Nmts5lFGGRnNtqalZquG
T0itfDj0LkNBy7ZnYlKh+YSRgBD2w2irJbYBn8xzBwU+LWVbwS7XPrjXCrx7g4LDt3UVti3zdLIXTQtRNlzLyk8wN3DDap40bvCq32DNiq6Ak9E4UV5JRjOp
dHf4gFwmFXdMltIpKYktUVCDlHAiwyH0/rbYGc2rrFX4vd7GYiEebi+kaz11cQjlLiAocNgogX0DIHBjJE8n2GaJTugZLVqqrUFfNc7G9mwqDmY0NyhkqxQ+
coToddePdR05Yn+ve9w48K/gE+DvgOgWAj7417j93cK40eAv8YAg/D1mf/T7APDbBzLzeQX0lw/85Ud/hdBvROUVfG7wy4//DsG/SfgB8O+x6G9RxP8gdK9P
BDE+H/67Af6NU/gxyP4wX1HAacC/+J/ARqnseqvKrv9/WtnhQi4HXcIRBWZPEOrlNrKeo8ODk0mpIRFsZB0xhAcLXjEkxkAgNMUGaZLRZIB88gnzuTza4Sq0
JMSAnBhkA+T10UBDI+8VbHiwGPUmvBBLsbA9OBGXYlKUDePngA2TD076pGAi2qh/SBke7I8FxSBEJztvBVq/81JwmSug8OBoSPR5442yi67wYG8sGAt6QUhn
tAD9pYUH1ycCcDZwk/dR4cGSL56MJRrJHXF4cCga9TYkG7F1QYAQr4/Wi42ysR0YAnpSQAlRMSZJyWCSjaSlEeL+eIDBkfMXkgEhEIIRbdCX0uBQwh8VUSGo
AznUK3zxWKPsQg6GJMQo5Fr2gMdQER94DJXi2C482JcQkr5Yo+LaDtR9VAz66xU6pkCgA/klqUd7d1eGOjbQ8DWopHixiD/CjkZNMLweDJMZvhFvyIvgQJ6R
wjBG0/fBIIn7Epq+LwUkb1KU+74oifUBgdf3ZUK574v1YEjWG/R9hZz2fSlan4zGDPq+AHq+oOn7/oAvXu817PtyDqTv+xp83qDA7fuxeMyfiDJ9X4bm9H0Z
V9X3k8kGfzTE9v2QNyHEVH1fCsUTIbbv+/2+WJDp+/VisCEalPt+vRgPILbkvi/EhKBPNOr7lDFt35dLru37Pp8YQ9MN6ftKhkrf98VA4ga27/uTvvpgvbrv
iz4wwES274OyiagK2b7vj4vJQELV930BMR70cvs+LlCPB/Z4d7RQcnhi0G98Gi1tg1FoLJfodjbiWxaIlYgnk+STvhvzBKHARsE43hwDjLdEQ8ICo1WL0Qov
5RSQYDKkY0TQgsQxCOGajcmTGMwLG9Mtx0iCXxUjUbRE0hvzszFFEhOtbwBxbEyCxHjj3gahgY1J4xhkgdy8dv35LhoEpWTxaB6/GWLRMhw0fj2HDNDYwONy
qaw+j05OHrjEmjyM+CVTbC6bRXaQokVwWGpRbcsYo2tFsNmGHpJUMjokLNfDtFA9lW7ZbZ18e4mevod9HhG9EeKy4LCFSKiQuRPiWIraEBM9aKNDX33gLyw2
IWeBRmYZ8Dq85LVy2NsI5XkeH0ogv9loxDyTYNmPMRYibOAS6GRLGskfB5jAsO4Wy51tKXAugtJIKZwv4IZXtFMKUlIqFMEeOdEOzelncljBGH06y8Nd4ZgE
ZyUXMVPMNRXhFTLFQakMlKtFs6VGvSBHS6KTS/HOhsMrPQnyDoG9AJlRPQg+kJuVxSBFd8UpZthPUZwudVbCE6KvgCP20b/tukNOF7RIRLPaftbMEdB+ItDU
8ekVZUO8tNvuF9SyHx8Hi4orzd0dTefbooqUowKxDLyc12Cypgx6Xy4WrdLSqdJu0DIq6nwVjC7FHsOGqpZq2NBZlOg9M4ol+Qprg3VuoBWyVSy10zmIsV0w
eCg0Q9tQ9aRyPdO76awywbDi1Ml+GurxyX4K2R2U/SSKr6hKOjA06mqf3lIgrpsUiVuqClJAn1X2yRmHVlUlqnTIs0k36DTIAsPb8wpYqvg+DirmVdZ7pQru
1mpqekZNl7qThWhGKjqK+VS2XMqVlc047qS1viC844Cq2AoxfhrnHSrbfFZ0Cdm7NpfgZDb38p7Ql6jV0DMbV5eXtdyju25C0V6nAw06PRB2zSboISwjnA5S
Xk08cevmdcqO5OA8pKWCYU5NHXWlSrBC9VXEXFnZqSHNrY+mgjT3Nsb1I19KaWrBTjincpQbM5O6ofd5sGq22WzTz8b88dQhP2qetlImvbHygCt80O/fjBj2
0v4rBL0C/RuHgxnUF9jM4f01KqAdPo91OP6/tv/IQWMOPeCIqYeNdcAe0LzNSPiPIx2FluikbA0MAOdB8E9GKkUd8Tb4lKTUVNNeSrpDNTQ4C6auppqOlNQJ
ZQw1DrKmNNWg/WpTQupIxYkUzEVXEzRJNAkumgo+DGlCD0MgbClVSkvNh0PBrAOaIRhZh0NUGTKSFibP/R1gdSvmstG0IxEttsVy0ULCASZKR6sULUDlogzs
8YUiUg9Got+iB2YJNpzTQWy6qSYTzaaSILzG0VaQkk01nrpoPu/plGJyhIo8FYf5l7rzgKVUBmwQ6vLZViUtjHYLDaIHhqoSAtS05C7l2uNtbgyiThPy0jRM
oXGiTC4GHboDntwgwI0qh6kDpeI0qUvwCgbvihhyIt2HtLhGm8tpqeQoNg2DUs5hYK0Bm8KmdA402ZRSrgCK6GmVShNKUqZ2GBaew/uhYc4TTij2xKOleFu5
J5GLt2cAuIf+MTYt4e9oCbBV8qAbpWJjKllbHNREMnLKqQBqoXsKcVdfO2wa4p5hvmWY00PZH0Yu5ob1jKwj7G/jcJCSkHbJ5BLtqIYKuWIxBzb5qayjWIjT
tj2uWNOsSqw0EjqCFNskqaROLTcVmj7jxSKsvToyWKBgH/yTSHU4UgnUZhAffEIaElmHB9xvPv+no91QCCl2wc72W8z/oi/g087/frAkbJr/f4WfMw87ZPx2
2+wBu+F2Ew4cMxn864f/b9UX/M4dv+yvm23W9+4JY/Y/ousPsW8PHXbgabMnvj7xqPDR/ic6/rzf1f+5e2Zm4Dnzus6dM6fv4ue3jU2698y7Tv6o8eUP9lt1
7pznrikMbb2s/bD8nE9XC7kJz3qTZy3v/OWSn74uCssGLN9h9GNveiLTf/li9va3dXVMWXn4+M7Jna8cvviGJX966d0Lr1ny9iujP7uwO3Fg+zOpQRfcv0V3
7fpT9npueSaSO+yhzOK7n9zh5KD/l0HfvPfDd30umv7YEz998+PpJ3tXXj71Ssfsvw8/NP/CFa8ftnpEw1c/LSpf8NzaJXP2+eHZI067bPat75Ueevgoz4or
vx44IPjgoLc7P1t+e2Jqy6Xzulu/etFz+r8jdy98PTn6sotnn3N4z70Hvjr784feP3XXR/tlHpy85YAFwsRxl82afczch6/1LVv7Vezovx3besM7U6cP2HrA
af2b33n04Zbm+PSbv16xblHte+fMXp69+bEVC3q6F51+96Abxn7XetWUXT68bPGJy/s9+OONbzd9+WrzjV/uMCC5Z+HF4Qf5v/vn5Lnbn7Xq2su377jh2WXS
mS9OPeWAg5+bvUXy3ntnf3v7NvdN/u72BbMv22mB9PikRa45j03fd/Be2RNPB+U4cfzp0969rkE88f4xq5+bsvLervLDl103Y+WsVc6dfnD1Xbjgum9HzZ81
2zlhyOpRn10YWzjuzlkvXv3RrKWv+w+99MDnVg7d8fVLLv5468zQpeuX7r7L0R+vOOir7gEvn7PqrRr3RReOOrq7ozT4pLmfvPRQ578++Wnt50ccvNXaCYuj
faNnTHvlwXNGPfXLo9n3b/pga/dTywZut2jzlZPK+543bauX1/37OOd2h267w4obfrnpqlevmbd3x9FT1y+9YeS1xy9/9u7i3Bc//Hif4wfusOZv4+94Rbh1
tOuzcmCbcyd1zBqwzbAzB25zzXlHvPZFp+uWiXvUDdx+9CkDd3K4xn56XXJiw/5XlIqn3HXX+i/n9/94yfIF1+x/+uGvndFn0M7br567dElzx2kn77h4wl3T
DzjlvswZ8xq+vmTNtYN2LT7eemf3O3NeWF3T8cm5e9ycvmpKXaHkfDDSb7fML4P2ijpuHX3Opwdud9XQjuvvefuy1zd/ZlVpwrMvXzF93rFTdj/qPz1f7t5/
0fZfvbzVjo3Per//6rIB5+eva759oVie99exex43/tSRO27tW1rz/YODzp177flbvzbvUX/swJ/2b7p59FhPbP8zZtX8mO27aMwx275ydb7P8VM89Xd75l/3
7jMHfPb2caeeFc08OfKkvhd460fMOPilkdnDxx933vf3Sdcs/OjsDxzbvD86NDo6vs/KWc+kUu+PqR3W8s5f088/9PCtz4/+Qzhzy1HRV4O3bjboj3MHDT54
3HPJjgFH5Sevnpi7d4E4/tXFhz/5xaTFY08Rd7xtZvO5w//4l9nicUNubLrhvMELn9np62IpPnXqu9I89z4TtloTH+Pb6+Xvj+4ntT7qnbzj0Y3/3Gm74pie
PadOWzbwqTdWPt7/ghnr3ztlr73PaJByb+60+f17hD4bcOphu5642dcNa2K1AzaP1rhP7rhizrETHnlnl1jhoIPPO6z/10uvv2/VFn844AjHwVePPf+2sw4p
HtS/Sfx4Wd+eceFBq8+4uzM0vH9ydL/py9afsaJv9tv05ue5S1v+NOGTmzv/dv3u0Y/vXbrdIT9P6Dz42/3PvnLe1333vRWMswb3FTOyr7x058ez5iwTnzpd
Ki56vm3Oh+c3RAvH3NA8ZNjBEw867LQxoI5PDg7pv+/S/g8PusC7zVb39s0cOOT5i3cp/rTD3S8vPn79XgesglPchLGHjLl99F9P3nTYM1n/N9rib+P8J9Z7
dec/f/2m9f83Wv/3gP+j9b/PAbPGbrbZ5ifi9f+cI3xdQ/6w87tNb6+4ZuSfnS/NP6Rl+ZRLwrnY3Iuanl5w21tP3PqhK37oiwuEte+GD3n0se61b3QNCe1w
wnXNr3x3b/e/PuzZ6+e9fn7qh9l7xt746s/Dvnik5uB3Prrj7s8v3XF+81sDJ/1hyxnzbjnUs9uzK17bpm5JaK+6L+4b/cXtDQccf8vK2+fdv+bpS+csutr7
rbjs0fPenf3Q07ddvtP8/MunNzx01bqP9luc33bxic0f/OPW5lsXPbXTxLeu6Shf2HbplZce/PDVM/sMqLvy0tCz/V/LOhtrX81Hz2+/4ojProuu3mfqjR+9
d90H0vwVviXByPnf3rfgrTNunPTRsUvEYU8/NjJz98Llk386ZugXl84ZtCBSu2Pf/rvOcmy1RbrBt/Jvc26fsODUI087s3Dtrqft+cSYo5xvj37jusab17zx
4eCzn37opqvqrx4WuDxyzKv/+fyQiYtevfx+f6x+dsw7+/11z28mDL3u4gsPOGjpw9tNmXvHMxff/NkuL4wZuG9s5+E3jr34ySEXxpy7+I48+5nCpAvmzvv2
jBOvmLOvPx66IXrH0KUHTQkJR536xFbCMf+485zbz2x8dk7oVofwzLund+928muzdrz81mGvjTsu9GBo5WkPFC90HLlmxB4311304sPPvz5/3O77Z95+9sBn
hmw5/qbyrtde+E/phm8W3P3dVXNuWtz37LFXpg9Z9+SQ8xfNGbTv/N37XHbH1q8fcPalNz9w1YGjhdMmT7906NKxU2qFo65PPzmtn3Dnu+tnPxE97LQRA5un
Heqfc2v7rMNgvt+6J/5h5J5Xrm86aees96ebb3v99T3O3vfVq9ufW73O+/h257/43apFHUvWrZm/85J/jfra90twycw1/X4e/P5u8875aO7fjjnk3+cd/Hhp
0V1Dfzznr1t0zfj3quP6HXzluHWz/nTQz2sf3/um04a/6bv/+32Czmu3fGXFXudumsw3xvyfiRamQzti4Di9kRYBq/NfsF7Uzv/1weCm+f83mv93B/87t/oj
+P3Pi05+cbPNtjgJz/+3/bnP+fGpO7+w/NT71qx4MzV3+tvvLtjr4Le3XR6/J7DgwwSYZ7q++PmrW/7zRnL5pz8feeNfHvnmi6ZPRg57eOUb4g19T+341+bX
Z4++2rvt2Gu3vXm3hW3zHxzQMXy7PvfftO3gI497Yt0bw3/aMfXs+BOuuWTgz+POXLjc++Ujx+z3ylYvp/5ee7dr2Iivn/hu+BNLr3nz6b22XHvfm5+u7167
1NfvvY/Wrfzx/k9/9gx7KrAmPCt0fXbUeQ87z1xyX583bin16Qj97YHFT1y435vf7LLi7TXXX3fIDk/NXZE+M7z85V/arpq74x2vbDdD+H7rsTtff8tHOy+/
b8uPLu/YM/mP/zw8dv2+9U9N2vzJQc3XdH+y00rfyG/OcZ58qhQ+8bE3EvPG//DeNX3vOT129hfOPuuXPPHq8Ilv/Hib55jOp9ouuPC1Pi/fN3f75uXfBJ+6
96HaGf6l514w6c2XPn4j07RkXWb9gAt2dZdHtyz47J+DH3n+37s17fzWx1/2iTS/+sP2n+8s1B4+/ocz71oy/uyF6fsO/cvDPw49asz8ls4FD+cfXPvF9iNW
rPhul7H3LvxxZjA989uFk3a+rmXSl9euSu/+53tO2nt1YVlPS/yTmTs8/P4nE76a/cdbJh717fuuW59adfqYiy69c9z+14848P53Ju7T803jXs0zzm7+5dND
5++Tv2uN46Bgefyqk2GqZ77cVZp15LbfX733K6tXbjZ+hw6f55Nbr390zdqXj35v5ke+bV677ckvFh3x3apTAHHruLu7jiytCHZ4Tpl7xZ53xvvP7Vz2SKBP
afW3x++xtrywvempQHqfS84Ldz3+0kUfe7733PzCxMNvy77iDzUMKXU55yd9l9zx5qEDep7+eu+z5u/5+KvfI9BPzrznk59Omth1z99f/Xr77Xfcv7Ds6vjo
Cx69LTfliO82G7rHI3/77v0+d4Raf16741unRfefOvWT92eGl1+V3f3yw4bcV/aNPSpz7WXBly777v1Ptr7n+20HfX/SE8ev2Xvyq+HQX5c8s5dn8p9cV69Z
e0LDDTM/uWefCXPqrzp+9T9jP6w6pe7o/boOvHjFLavOXLZw7VEr3T8OfOKS1978ZYcXzxE7Pe63f9r7oZ710cFnh/YbNOnnzW8dOE4YvusJX75z6olnvvLQ
hV0/1rsvPeuVxvOGLvDdvvuWrwxv3LI78PkZsT3+c+esD8/2TFxaNzSV3GHEnkc+NGD66aHHRq6beejFr7fv/OPq+2oO/vzdfY559IJFc98Zcvu9P+y/yHHv
4y9c+FTg7VHPz77p9PqFL+83fMuR16yae+4plz70UF/nDac/OeenR78N1s0dMn+3gWcdN2yL1x487NyBp3esO0P8/oRFOy/ruWLJmt1bbuw3+fnHTn1j9ZD2
f1zUd9WCmSedsG7dlOf3e//6lWM2e3zg04VI2wUv7L2weK7bMWrIwlPf6tv9955tj/3PTd/07ffkwW8/vu7yR1aX3rnm/kkDl/S7bfmk9x/8+pwF/Q7Z8YNx
U7bc9eilb5de/3TmTnf1//K6hn7CWV8e/17XTU+Mza/yXHhk+NOjbmt/9p/BcVe+P+mr9y58I/ziwD/33fHR1KsH3b3r93dmLjih+NbKUXt++NTUr044uX7S
Fhf9POTkfg+8fPFax4QHT8kOv++Qbc7eY/2POy/bZ8lVR/SdOfCBbW5vv2tI/c5r99n1X+P3fHH3++fdUFP4oV9L6wfv1LZPmzBy8YQ3dl2zz667uT+8rLi+
35c3uDbfavLZN+dvvPl44dzbSpkPfj58VOP3xy+c8/JjzWv2eeeBLfLHrVr+whD/m59efnLPvJkd/x68/fplAz7Yvm3xc9fe+5er5j/7TPix4Vf1mTa+8ftT
nU9/0ufnz2c+dPpbqfcOnBh85R/HNLZc8NB5fY5tHXbvV+/5Tzzzgc3GPjDt/a2jx33zh+4HL9rrcemtH97s337vvH2O9/U/6aCn1wz78NqdFj7y/PY7Ldh5
1+0HLH95vyk7ffHISdNvfvzF27eYGJ2/6v0T1z516xnrukr9P/q+5YHFD+70p233Gt/z9C+7j39v86fHPLBr6pudJr7a2tL3r+80bpF6ZPHh1zY/V/NOW83u
Oz47dZfde7oPqf/k2MA9zXts7o2+s2kHtOln08+mn00/m342/Wz62fSz6WfTz6afTT+bfqr7+T8dJH+jAJALAA==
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
