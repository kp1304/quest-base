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
VERSION=22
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
- Apps go by a readable name, such as Terminal for `org.gnome.Ptyxis`, and the same app counts as one across computers. Open it to give it your own name.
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
R6vlyQ+tvmTihovkw8du1zn+gNhWz590+Cmz5v78yD5zGvfcYeO9d//6yE2277/gtu3HzH3t9uDra/5am97/qOqWsRsc9M6ix/dvatrjkcPHjD3trm3HV97+
2Zgr/nJr5aPXPXzJppu+8+q9D23ybPXt7XtOuXV8xb7nTbv7x5WffrpVx66rx9352mtrH/z15YN67ny78tlXWhMrzmw/a/+T/3BibsOx1+1xSrP+3O/evWiH
kzfYX2l78MqpHz/9jrQ0kL5q6NPFezbsduUJHz3/5bRTd4zd9fDFy4fbt63cYbeDH2gLNrfMmvJp3R2xP05sPHzjqmWH7zH49a/WoTcdd0Rg4M5tPt/3QO0L
6Ywt975Ifm/K8t6zt5l3x/vH/P6F/cc8uPvqC+UL09oT/2zdYmp01TkfPz82M6tj9aHPGr/t2XnuZz2HH/vYu48O7PPlJj8OfrbZBddcet1GZvVeG1xa/cX+
p9eExm0t37TNdc82vfb8rJen3mAt3PPF+r/vuezfG2/9WfeUqw7PrL35jJOunHrwTh9Jsepb7j+x+ZyjNzx7fMXBTx/ySP67xZv87tIjjss3vfnC8LzIdkMH
dM1NVV424ZfxwWvnH7Xw8vxhd2eTZ5yzpvfDs4+6bcuth7UPN910kzWr59154uKNU9cvO/DaZze/tXzXt57e4vTnH8/ses6Pt3/5xThry9998sVjtZv+qUS7
q3vva6+r2GLPs+MVQ2feL608+Idrv9/28i/mnv5Sb3/3sft3fNt/6+ovOje784BQ4+A1qy7es/Tp7e5tOPsq7dpjtl6kbLjjbdecvKZt1823Tnw7+425q29L
t+78Vff5ry/66shLjyndr7v5ofyqB6zPs71fnLr3x2sff336JwPbLlw4dZuHj/jnL9fPfOHqR09cOf25X1p+TPx61Jrqy289Ib7XDZ0fvFkx+OXar59duPyE
Cz866bbbfgk/fvrHA2fu2/Z45xfqkV8/cMZpXTs+UTFp8qI/PLTFCzeXllw1Y5/6HYIfb7f7uEjX2uO0353/yaFNc8+v+vPGJQdNOv7sO6oe/9OkF+LlE+Jv
/bRw7892Puj5Y6at3ij27dEP3HRRuuy0d0q3uG6L5765NL7VT5fucOUdr2+084r59W/s2nrYnNz5W21ydMk+yw+96MD2gBGNnBVrXFt78Jqo1fXNlD3frR2f
iUx/dkzVNq8eZE3SHzlsWdVpOz16xiM33Lfdbaldt52w9v1fZ36wanZ2k+oL/jHj6Q/2bzr7roaBl4+afmFj4snrP5Q3uHzRo4uvePGUox+7/IkrPjrs1Pk/
jmtY9fPOf2lPKHMfW3JP6ZQfvzljxhkHTTz5z5v3np07sOGvmx517SM7tD75/pLlpWPNq147V6o7d9Pgde/nK36Y/EQyfui8nZ+89dHBhQvOXbrLbo2X1e/y
+y8/aX9xxmaPHb4y89Hbt695vfL0q7++oONA9ak7v5k4cYONG3b/52nXHJlc8Mg+P9dOe+v372zz5TnpLbs+/er1rp8G/7j1rhOu+uPgos+P2Uz5YLu/PHX5
ifd+87uuoy++/tq+BZdMueWSx448+p6db955l0+3uDm04O8/bTb4yKp//PhWQ+qEkz775KXrVp11wjF7HCzPv/nOOX2vpNa8IT275opjNvzyG/mqO2pv+mLh
tIVze4877/zW35/y6C+njPvojhkl2z/8/bSXvxp8+p9Dxz90x7xLDn3+x2U//Pv8w3b55NG3T7o7/Jf95py6MLX7Lm2ffKReNu2P+0579ereQ57e+Is3pr/W
uva8/c648ML22cOHXnnupjX/1M+8+b7yvWYtPfT0+b0Xrd24Uho8YcKK5S+N3fzkGff9a9LTX173qdV5/96tK9beFHnm2ruuWG1+dNBHf5l1ylevqUs+WBo9
8U9H7/7+hdffv//8Hy59paV7wzM/fOrwbf7x3p7VJ5007fkXzjn6vGvntDdlxs35eeqtJ9679B+PLnjw1ZaD9o6bW/61ffox7xyfOX/Hzonbf3voc0t+nP9k
yZ7nn398R+SRBdakKaU/V5zb3jXhwM8H9wuffEAqvmHDUSc8+86L+y8wa7N//2n8BV0vbbu4Z1XHj7+e/c6Gn3x5W7z7u+0OWvrlvE/nLj9lq4t3ObBk0rRL
Lpj/zDb3Hfv0a4devWdH5V92/+Tyh5dnvt1p5fHXPPm7X3doXLLfjM5Vp/T/K/6H8g0u/2TPk79Y/cWkb+886x+blxx7woSLdx245ZXkc7scf3zvTju+9Of+
u45OxKpffPrR28854oB7tllwUscpFz7xwoenbHHH8fvvcnPtNrnG968dO7Xhindu2vGY87qmPpxctdNmf73mr5mfy+c+dfVnffETJnUmtm/89aW99/72/A8e
abhiTeXSK9/8fTp50Jkn33X365V3737+lavuu/qCs1qO/q729MeuOefGcfvfeuFlny291Vh58U+rvu64Z8efzlvetMu/xx5ivrP42QOr3ztkY23TpXP2abr4
hcbT3v7nGdvu8/41N7551C8nn/zApsemjvzulzdPuP+iq/591Yxrv/rqixt6X+o8+oyBrX7e6q4PH9t/x8qz3r3/zZdT8a6nXz5h6hGbzb32qwXHPnre+/dF
zn9l5d19t1w668yLF609YObYwS/HnfTZSW9+fdzJJ/77wp1Tm91jHDD99I8+v/XTmudvfPnLjgP1k+S3zvjnnx/+17HHLmiId3R898sv1xxx/2kz5Ms7xlf/
tu2p2UvSj1yvPZ4f/Nt5F140dEj4ttueP+egVQ++tMzc64FXT9x69b9+jeyx+IBnNnjlo7P2+mnXJQ1lx1+26zPn3fH0nBWv3rXimVf1wz7cND9hr7cGnzm1
IpU+feJLNz71xdWbPLqH/sycRR9//ELkwi+1vqoP5qszf30z8fg/npj28Mm173yzcuubTux8bLMvVuwRrjpswgcf3h37dLDsnY3Lxr2663VW5QZtu131Zu2B
R2731/C5Hz226a7vTdrx45krjuxJ7T7173/+seyMWG/4je/2GD94zE4P5nsv3uDR2PLXV1ebHX86rau/6d4/rvyT/sLSpX94un3yaeHjl1+cvubyTf/+yffv
/XzD4fe9+vYee9XUZNp3PfeCm9/Q9n7qmKXn3JyvfvmeXz427p7w4Ge/2/CcK49c/svLd19/4aLPjyyvffXNg+vfePuc+ce+P+O7+Zv8eY+2Ce+b+259/Ml3
nnRtZOUzCxsOOGzsMwvu3nbX3fpuOW3Trx94t+f0zCNjs/vd9Ln64MPnnP7Oi62XvDlwgrXiqCWvNG2/+5bH3V6yd9+Rx8965BXtzcNPizxw+HOxoT9MeOn5
1y5b82LXK//+/m/b3nHbe2ujW4zf5Or7N2/6rvfo387d6oexe1dGJm70QNPGuz/fo3377qbXXRZfWnrUcdvuO/W9/AFnbLHnnSsv2OGT5NzPxsTuO/i9MyOb
nrzPRdcPBZrGzPl79Mvf//71XzfZYmX9yh9XLbu/Z4dtluuxj4YSm2zR9H3pFp35Pa8pv/VOafLu85Rn33//k2fHHtt0ReNB6lNP3ffRb3/befX9j+5sXtn3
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
