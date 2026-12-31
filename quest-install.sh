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
VERSION=23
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

**App time** needs [ActivityWatch](https://activitywatch.net) on the computer. It keeps the record there, and the helper sends a total per quarter of an hour, starting with the last 30 days. Turn it on at the computer itself:

    bash ~/.local/share/quest-helper/quest-helper.sh activity titles      # or: activity on, without window names
    powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\QuestHelper\quest-helper.ps1" activity-titles

- Apps and windows are sorted into work, learning and so on by themselves. Open an app in the list to change that, for the whole app or one window.
- The clock shows a day from midnight at the top: work, games and fun, or chat and browsing. The inner ring is where your phone was. “Away in between” is the time you were not at a computer between the first and the last use.
- “Usual” is the average of the other days in the last two weeks.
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
    // The same per quarter of an hour, 0 to 95. Names are kept once, because they repeat a lot.
    $pdo->exec('CREATE TABLE IF NOT EXISTS activity_names (id INTEGER PRIMARY KEY, app TEXT NOT NULL, title TEXT NOT NULL, UNIQUE (app, title))');
    $pdo->exec('CREATE TABLE IF NOT EXISTS activity_slots (day TEXT NOT NULL, host TEXT NOT NULL, slot INTEGER NOT NULL, name INTEGER NOT NULL, seconds INTEGER NOT NULL, PRIMARY KEY (day, host, slot, name)) WITHOUT ROWID');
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

/**
 * One day of app time, as ActivityWatch on that computer answered it: a list of 96 quarters of an
 * hour, or a single list for the whole day from an older helper. Replaces what was there for that day.
 */
function activity(string $host): never
{
    $day = (string) ($_GET['day'] ?? '');
    preg_match('/\A20\d\d-\d\d-\d\d\z/', $day) || out(422, ['error' => 'Needs a day']);
    $j = json_decode((string) file_get_contents('php://input', false, null, 0, 2097152), true);
    is_array($j) && array_is_list($j) && in_array(count($j), [1, 96], true) || out(422, ['error' => 'Not an answer from ActivityWatch']);
    $text = fn (mixed $s) => is_string($s) ? mb_substr(trim((string) preg_replace('/[\p{C}]+/u', '', $s)), 0, 200) : '';
    $sum = $slots = [];
    foreach ($j as $slot => $events) {
        foreach (is_array($events) ? $events : [] as $e) {
            $s = $e['duration'] ?? 0;
            if (!is_array($e['data'] ?? null) || !is_numeric($s) || $s <= 0) {
                continue;
            }
            [$app, $title] = [$text($e['data']['app'] ?? '') ?: 'Unknown', $text($e['data']['title'] ?? '')];
            // Private windows count as browser time, but what was in them is not kept.
            if (preg_match('/incognito|inprivate|private browsing|penyamaran|samaran/i', $title)) {
                $title = '';
            }
            $sum[$app][$title] = ($sum[$app][$title] ?? 0) + $s;
            $slots[$slot][$app][$title] = ($slots[$slot][$app][$title] ?? 0) + $s;
        }
    }
    db()->beginTransaction();
    q('DELETE FROM activity WHERE host = ? AND day = ?', [$host, $day]);
    foreach ($sum as $app => $titles) {
        foreach ($titles as $title => $s) {
            $s >= 5 && q('INSERT INTO activity VALUES (?, ?, ?, ?, ?)', [$host, $day, (string) $app, (string) $title, (int) min(86400, $s)]);
        }
    }
    if (count($j) === 96) {
        q('DELETE FROM activity_slots WHERE host = ? AND day = ?', [$host, $day]);
        foreach ($slots as $slot => $apps) {
            foreach ($apps as $app => $titles) {
                foreach ($titles as $title => $s) {
                    if ($s < 5) {
                        continue;
                    }
                    q('INSERT OR IGNORE INTO activity_names (app, title) VALUES (?, ?)', [(string) $app, (string) $title]);
                    q('INSERT INTO activity_slots SELECT ?, ?, ?, id, ? FROM activity_names WHERE app = ? AND title = ?', [$day, $host, $slot, (int) min(900, round($s)), (string) $app, (string) $title]);
                }
            }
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
                'slots' => q('SELECT s.host, s.slot, n.app, n.title, s.seconds FROM activity_slots s JOIN activity_names n ON n.id = s.name WHERE s.day = ? ORDER BY s.slot, s.seconds DESC', [$day]),
                'hours' => q('SELECT day, host, slot / 4 AS hour, SUM(seconds) AS seconds FROM activity_slots WHERE day > date(?, \'-14 days\') AND day <= ? GROUP BY day, host, slot / 4', [$day, $day]),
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
            q('DELETE FROM activity_slots WHERE day = ?', [(string) ($in['day'] ?? '')]);
            q('DELETE FROM activity_names WHERE id NOT IN (SELECT name FROM activity_slots)');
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

    case 'quarters': // the same, by quarter of an hour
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
VER=8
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
# here; this asks it for a total per quarter of an hour. Window names only leave this computer with "titles".
next_day() { date -d "$1 +1 day" +%F 2>/dev/null || date -j -v+1d -f %F "$1" +%F; }
days_ago() { date -d "$1 days ago" +%F 2>/dev/null || date -v-"$1"d +%F; }
quarters() { # the 96 quarters of an hour of day $1, which ends where day $2 begins
  i=0; while [ $i -lt 96 ]; do
    e=$((i + 1)); [ $e = 96 ] && end="$2T00:00:00$z" || end=$(printf '%sT%02d:%02d:00%s' "$1" $((e / 4)) $((e % 4 * 15)) "$z")
    [ $i = 0 ] || printf ,; printf '"%sT%02d:%02d:00%s/%s"' "$1" $((i / 4)) $((i % 4 * 15)) "$z" "$end"; i=$e
  done
}
send_activity() {
  url=$(cat "$conf/url"); what=$(cat "$conf/activity"); rm -f "$conf/activity-day"
  day=$(cat "$conf/activity-sent" 2>/dev/null || days_ago 30); now_=$(date +%F); z=$(date +%z); z="${z%??}:${z#???}"
  [ "$what" = titles ] && by='\"app\",\"title\"' || by='\"app\"'
  a=$(mktemp) || return 1; n=0
  while [ $n -lt 40 ]; do n=$((n + 1)); after=$(next_day "$day"); [ -n "$after" ] || break
    { printf '{"timeperiods":['; quarters "$day" "$after"
      printf '],"query":["afk = flood(query_bucket(find_bucket(\\"aw-watcher-afk_\\")));","win = flood(query_bucket(find_bucket(\\"aw-watcher-window_\\")));","win = filter_period_intersect(win, filter_keyvals(afk, \\"status\\", [\\"not-afk\\"]));","RETURN = limit_events(sort_by_duration(merge_events_by_keys(win, [%s])), 40);"]}' "$by"; } |
      curl -fsS --max-time 60 -H 'Content-Type: application/json' --data-binary @- -o "$a" "$WATCH/api/0/query/" 2>/dev/null || { rm -f "$a"; return 1; }
    call -f -o /dev/null -H 'Content-Type: application/json' --data-binary @"$a" "$url/agent.php?do=quarters&day=$day" 2>/dev/null || { rm -f "$a"; return 2; }
    echo "$day" > "$conf/activity-sent"; [ "$day" != "$now_" ] || break; day=$after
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
      on|titles) printf %s "$2" > "$conf/activity"; rm -f "$conf/activity-sent"; send_activity; case $? in
          0) echo "App time is sent every 10 minutes, starting with the last 30 days.";;
          1) if curl -fsS --max-time 5 -o /dev/null "$WATCH/api/0/info" 2>/dev/null; then echo "ActivityWatch runs, but has not recorded any window yet. On GNOME it needs the extension Focused Window D-Bus. This helper keeps trying."
             else echo "ActivityWatch does not answer on this computer. Install it from https://activitywatch.net and start it. This helper keeps looking for it."; fi;;
          *) echo "The website did not take it yet. The helper keeps trying.";; esac;;
      off) rm -f "$conf/activity" "$conf/activity-sent"; echo "App time is no longer sent. What was sent stays on the website.";;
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
$ver = 8
$raw = 'https://raw.githubusercontent.com'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$ollama = $(if ($env:OLLAMA_URL) { $env:OLLAMA_URL } else { 'http://127.0.0.1:11434' })
$watch = $(if ($env:ACTIVITYWATCH_URL) { $env:ACTIVITYWATCH_URL } else { 'http://127.0.0.1:5600' })
$dir = Join-Path $env:LOCALAPPDATA 'QuestHelper'
$actFile = Join-Path $dir 'activity'
$actDay = Join-Path $dir 'activity-sent'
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
# here; this asks it for a total per quarter of an hour. Window names only leave this computer with "titles".
function Send-Activity($c) {
  $by = $(if ("$(Get-Content $actFile)" -eq 'titles') { '"app", "title"' } else { '"app"' })
  $day = $(if (Test-Path $actDay) { [datetime]::ParseExact("$(Get-Content $actDay -TotalCount 1)", 'yyyy-MM-dd', $null) } else { (Get-Date).Date.AddDays(-30) })
  $answer = Join-Path $dir 'activity.tmp'; $iso = { param($d) $d.ToString('yyyy-MM-ddTHH:mm:00zzz', [Globalization.CultureInfo]::InvariantCulture) }
  while ($day -le (Get-Date).Date) {
    $ask = @{ timeperiods = @(0..95 | ForEach-Object { "$(& $iso $day.AddMinutes(15 * $_))/$(& $iso $day.AddMinutes(15 * $_ + 15))" }); query = @(
      'afk = flood(query_bucket(find_bucket("aw-watcher-afk_")));', 'win = flood(query_bucket(find_bucket("aw-watcher-window_")));',
      'win = filter_period_intersect(win, filter_keyvals(afk, "status", ["not-afk"]));', "RETURN = limit_events(sort_by_duration(merge_events_by_keys(win, [$by])), 40);") } | ConvertTo-Json -Compress
    try { Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$watch/api/0/query/" -ContentType 'application/json' -Body $ask -OutFile $answer -TimeoutSec 60 }
    catch { throw 'ActivityWatch does not answer on this computer. Install it from https://activitywatch.net and start it. This helper keeps looking for it.' }
    $name = $day.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($c.url)/agent.php?do=quarters&day=$name" -Headers $c.headers -InFile $answer -ContentType 'application/json' -TimeoutSec 60 | Out-Null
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
QXO8d0d/dJm/ps93zUL187rVgE3zZYJBhfS3dq2tBj8vT1GyoclTN1X/cn2c56ZVUJnHd/HJTDbPoC6z6nhh05CtTJ76dnGbn8pzY/LcFEl6/Xwij80SVfNV
0j/O0m9965fb9U9PJzPZkgaLzeLn7FQmJ09xW5fHI9zqoKtl/lN/fSqP7Z/06mXVHO6qVzy1ruyueu3Mvuv2rjrYzl7mR/uymZyqBGdbVjNWb0W/3j2nTaGm
1cqdVqBcWRHNf2tuDZyd5m45eB4c9xwxP++2Vwd0/F2bjm+7V6qUdHWTX66OFv3NGXY+/GfI76ys8pu+qvzSrfwi/Y1dlHib4cFG4lSQV+JtRHzaGf5J2qB3
0yeOtn+dXfbe3dJGiL/ftvPQJLndDobtpv5qJk2y+On61GY93L5zOEe6WukmPi2qZfmrauKk1cQsWn6xiVQsGqXLHZz1rro9y3EOzogHjLH3EycA/vLy8mz4
y5D54P71DbLaV6ldV9iKTUq3d9UqCywOETcqjrbHYfe2O4wMa9slwtd7NzRc3k9R2egdY9tqEjuUdYtN8lt75oCLJN747ls7aHe9ISX3/zh0WAbKdocBepcR
lX13dXbtDA09eodijliKdwczgTj3VonXd727rHeLy6EjP4Db7939cXDrvu6s9qaa/xzp6fpyouGbrKl+c7n1t2ZHnxXV1THbdAcG1+RpVsntL6eImdNLfbTy
77ba2J6Gq+6N22zIMne0af3prkcsldPvRBZ7d8REOr3Yx6zfDi7dD5wN/4eu0s/15bXuhtlxN/wWG/b/j4o/uxVP80Xxv5TF4ZG+tjRxMK/TRXMq160jVyR3
syLVLN69W0F63FXnMV/qXKJoEFVI+rz61u2CwW3vdnj7d5KW21Tq0r3vkjgxcMgNJawGv5WhN7hpLyH6dBfVwPoCvRpcRdfE6eGf6BCuuleGoFbX9Y0S8dqd
Tdmlu29wQf2NHznVap9jCZHtJz9vtFzwwe03Dlj1RU57QFQOpIj+RdidFGmldrzDDjH41iYO7qgRA8r4JygBLo0w+K6/eDrmcS/Bwg96TKFsyV0uuXtQ8hWy
0ej9ieqiJ0P1/Mu6PpLOwMK/c6WCl+XPq41q+lO76VXdrYt58WWKdHn2bqUpe3TzS3yC3UNThibT6u721+zlZKY7kym+rK7LI05iTXlusCLPruzK+Gm1efrl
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
Cv/7H24ICnmMMCxvW8EZpCmhfWh+7p6b94zff8AYTr3o2y3HXiyiwMUtjpTLPKVoaQV4uqH/0fs/MjS8p5y4/yNDI3v+//v/v/HfyomjQzvOw19Hvr/jIvz7
rAb8fh4rS//3UO3hj/0tc8eNrfNvvN89XnrBfc+/543fuODGj1xyrycf33HenrtcctenPvhuhbs/5QG/Xbjgxssf9uDNB97xoj96+yMe87Sbr3/kTa+++hn/
/MFP/PrP77fvITvD9eaVK1fsfPqRI+3XPe6D13/s4OXPeJfxpEfc54sv+FzzF/d//9f2XfiCZ/zgu+/88RV77OmXPe+mZx39aeknF+964tdfOz/2e8/wJv7w
4t/97n0f9fRX3rv69Jt+fOviD156/S/Of9bmc+/1R1964h99YWpo+A07nnLPy170ssfuOLnD+NzExz/yWvdfnnrBJ166+28f9vt3+8xND/3+i3b09V10v0c/
6e6VgZM3v/l05fGvvcvudzzhNW/feMPSj1ce8Y2/HnrDTUNPuscV9/3EPT74rD/8+QMO/3I+nN/zsG/+7Af3ab/gPnf83S77k395+/TMN3503t+0d39y7PL7
hOf/+L6fuOxv3735/Zc97373ffePnlEzv/KNp1f+9JWVh72yvnLBH77nxzf/8xO/8Z3X3/z8j+383NP3L++47VLzES9/7d//9swTrth80uu/8qu/fsJnllb+
6aPrnzzv0PKeez3o2wND/6H97C2feGLh9z/4/cf+wRduu+IPHvaEl77knr/44q8/9fwvPuaK8/Tv/8kjv/jGu4Zffs47O+f/7NDtn37bxObE615//Q/e+Ib/
nh591IueZlz97hu+9KbaF2Ze9XPnle+aO3rNm//iqvcvv/2iS+738Ltd+OHwDV/97Np37nn6VS+4/YelzjXP/V5nY/zD0/On//1D//bDny6Nb77q4/Y9b7L+
yfib0Vt3vPBef/qBr15wwZ9f+iRvx0u/9pB3/c0133/Gl7/y73/99Ru9whfXf/Whtec95IUfuvSDtxSmX1C9/79ddug52oce+Ojri+u/17l4ff7aZ93vyXd7
149+9cIzY99Z+tHrX7L+jT/9z/N3ve8vzr/XTX1ff8sblu9428/++T8+O3TtA+9//YMf86XNd33goh1vufHkjuHrL7ztvx8z/a2dew+/bfXJC3/UPPagi+79
+be+4vV3uWjHbXd84JpBc/lutz/ows+/BsDXDefteMolz179k79908Oe+csH3d887z8PP/O8y174qpc9oX5iz6cuab7r4TN/95fP+85d72h86cUvvf3f/st/
8ZdHnvCI+q2vff95DxhrrKzveP2Pu2+6+4d+66KLn3f7tRe2L7jnBdbqy+/zJ3/+6we3vvXlgc+/8OH//ehv/tcVB/VXv+r3P9360oum//HtXx544m2DPz3z
hNGfH7zLM3766zfs+OzwI67Y+YL32I/f8dqn7vnqU37nqaNf/uav7337G07/8rMf+OYnb/z1r37ykSd88fL1J35z7C8fvvJRK3jr5xpvefs/DfyTe/DWCwpv
+dX7nve9H3z1n979gIcs/Wvwyze87YH/fnry5sFfP3/ltx//80+tX/vjf/mrr3229IU7frXx0298623L07/3w3s8/KJvnP750774qvt3f/5Hv/za9744vPDA
v7/X2Iz533f5+jPs6un3HFhZecdPL3rVZYPf1e87WOt72hN3/vYHH7/z0e5tL7/r79/3msknvWtPUb9o4K033+Wz9bcs/1Xn3nfdebcX2q+7bm2k++T3/9nF
f/OtB+x5418cHPv2zZ+pd+448buPu+dLXv/OL976qx0PePp/3OXef/rlp6zecZ+3POPKB9xv7uXPve+7XnnxJVf99oFbfqv40/aTb/nFtx/0lr//SuOyv7z+
8gfe8qPPvac0cvtb/vM///t5B69u/+5bn31g42Tjsn94wTOusl9ttJ9+7NAPiveZvnlsYXKjVr7pM4/+xQvefOLHf/byny1f+Ni/ue0e//mp+9/nu93ZMx98
7J999R+veOerP3zkyw8oPfNbM597deO11cf8MBx61b6ic0Pfqy9+68s/svi7cys/PPz+x33uee1HPeL3pi8deuEX3jj+6OOfGfnG1546/oWnj3zstj2P3Nz5
o3f/+tv2F1/6kCteeOyRe6Y+f2rw2ge+9Jq1pYecef+rHj4/+TtvvmPlOeX7D37plvtf9LmJiQ+vPvbdo+Glf3vmvDP3+shLr2l+4l23f/ELk9NPe+qhtVMH
q7fueuYr1ttLF+qrS8+9+shk+fdPXHHpq5/92L+78HVva9983ivCL5Qe/bvBqw9bF87MTFff+cL/Gt/xpYed+uA9vv6IF77g7q/72M8+/bR/+cxbG3e/+vrn
fy+8/blXfvSh731dx3nKd99/3V8aQ9//1Ks/+IxPadYTXvOMexV/NnLH4+qPueVNz3p34dTbnv31R/z5j/7hMX/+ppE/vvgP7jb+kieu/fyNn/nXqy+sPvW2
V++99fG19vjys9/yKf3rl1zz+gOHug9/R9/Ln36s8eurP3XC/dldr/3nf/nj57+787mRXx655eK/OvonD3z2va695d/u8aQrj5//kxfd+LChwuRLV2Y2n/j0
CW3o5u+ufvoL1m1vGn3BS2/Z/5T/+uBV9/n0B571/v2X7rjHUv+tD//HN3z/n3713fu/Za0ydNMT+//wyCef85SRR008/rn9r2nc9tJ/f85b//25z/73P359
4zOvf8y33jD5l8XvrR6aePdfP6h6bO47rafd9c8vf/3uZ951/idv/d17XvXJj/W9aXTzyPff/tub33rfjgv+wCzf57cuLj/4ye+7y4ONJ73vfg82nmx/5sbr
P/jcZ73/vUfHL1555T30j735WfqZ9sIn/E8f/fcvvunu5jObi5f8421//K6N86yXPvpzv+h73kf+dvdXFr/2ae1hc4/82du+ffM7vvbnP5h4063vffRHPnPH
K274s5k/K734rT/9r+GnnTjpDf+0f3jt9MWnv1f8+WOe9cZfXnjdXW8f8W/49vHN73zyKyef8YBbvvRHY4cfdN3qH+x6+9933vJM41VjH3ziN3b+4sYP3fK1
L3Sf+uEfveQN7a9UnvaiD33ir772knsH/hXfHX7Qv45N/ceFn7r9ogu/dvN9Hviyiafe4163fvnK4w8Ze8f3/+Gzr//J1Ief/x/F7ouXP/roT558/x9f8V7n
HddM3Lb8i79+88M+9vF73rt+6827X/mKne+c0p73tLt0X7fzlfvqTzl46ZJxfaX4maEvHz3/WzufdtEF/3Dkmfd/5S2f+sD5evj8T009/qYzj7v8Zade8eTv
7L37w1+z9Ph7L133s19+9vyT+tHK8hf/of/v/vBVH5048JMHXvvG/h9o5umZ+3yre9NrH/fO5a8c+uGx5d2Pf/83N+746sMunn/dkbe/98WdD3/lotH7P+3C
yZvf+MTD77He+qlXfnqXd+2//s6tTxj9xQv+7V//u/tvb3rUd+942Jev2/XR99zjZY1vv+5FC59ZrD78sV8fGXAvfM7sdX9/u/Ogr/7ZbV99/18++yXH7r57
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
2iHjXXAENG85Gv7jSknQIZycqYEJ4CoJ/knLRckVa4N2QcWmmvZiwhuqUZIzYI431XQk5U4oMKlxkcW3qQYd7JrickcyRkR6HmXZRbOpifcoWNDKpwlZ+UCy
xWQxJTcfCqXcLuibb3QdTtEVSImNqDL3dYFtoJAFt0xXHNwdo1kpH3eBFcXVKkt5qCmWhiM+X0C63kiOXvDBIsHJbAbITTXVpKVMMgHSa1xteTnRVOOrk3I5
X6ccVTN04MkYLL/YnQMsJdNgJ63LZVo1XJjt5RsEH0zVIQKqKdlbzLbH2ryYiB4nxCk4VKUxUjobhQHuAU9ekOBFjUO1gdZwBuwifM/CxwcKnDyVQFjcos2l
lFx0FZpGQJHtCLAog9NTUyoLumxqMZsHVfS1ysVJRTldOwK/RMDHthHu448v9MSkYqyt1BPPxsCVOFP0KX+MT8n4WyoCtoo+9DxXaEwmagtDmkhBbhULUM13
T0URm7L52hHTEfcU8y0j3D6F/RHklXVEz+g6wv6WLhepCemXdDbejloony0UsuA0nMy4CvmY0rfHFmqadchaJ6GzeqFNlot6bLWr0PIZKxRg69WRyQJfKcA/
8WSHKxlHfQbpg08IQzLr8IT7zdf/lNQNJapCFxxsv8X6L4gB0bj++8GW0Lf+/wo/Zx5y0MStt9wNDsOtJ+0/7jDwrx/+v/kA8Dt73LK/9Os34O5J4/Y9vOsP
0W8PHrH/abMnvz75yPBR/ic6/rTP1f+++8T04HPmdZ07Z86Axc9vFZ1y75l3nfxR48sf7LPq3DnPXZMf3npZ+yG5OZ+u5rOTnuUSZy3v/OWSn74u8MsGLd92
7GNv+iIzfvli9ja3dXVMXXnoxM7DOl85dPENS/740rsXXrPk7VfGfnZhd3z/9meSQy64f9Pu2vWn7PHc8nQke8hD6cV3P7ntyUH/L0O+ee+H7/pfNOOxJ376
5sfTT+ZWXj7tStfsv408OPfCFa8fsnpUw1c/LSpd8NzaJXP2+uHZw0+7bPat7xUfevhI34orvx48KPjgkLc7P1t+e3xay6Xzulu/etF3+r8idy98PTH2sotn
n3Noz737vzr784feP3XnRwemHzxss0EL+MkTLps1++i5D18rLlv7VfSovx7TesM702YM2mLQaTs0v/Powy3NsRk3f71i3aLa986ZvTxz82MrFvR0Lzr97iE3
jP+u9aqpO3142eITlg988Mcb32768tXmG7/cdlBi9/yLIw/wf/ePw+Zuc9aqay/fpuOGZ5fJZ7447ZT9Dnxu9qaJe++d/e3tW9532He3L5h92fYL5MenLPLM
eWzG3kP3yJxwOqjHCRNPn/7udQ3CCfePW/3c1JX3dpUevuy6mStnrXJv/4NnwMIF1307Zv6s2e5Jw1aP+ezC6MIJd8568eqPZi193X/wpfs/t3L4dq9fcvHH
W6SHL12/dNedjvp4xQFfdQ96+ZxVb9V4L7pwzFHdHcWhJ8395KWHOv/5yU9rPz/8wM3XTlosDZDOmP7Kg+eMeeqXRzPv3/TBFt6nlg3eetEmK6eU9j5v+uYv
r/vXse6tD95q2xU3/HLTVa9eM2/PjqOmrV96w+hrj1v+7N2FuS9++PFexw3eds1fJ97xCn/rWM9npcCW507pmDVoyxFnDt7ymvMOf+2LTs8tk3erG7zN2FMG
b+/yjP/0usTkhn2vKBZOueuu9V/O3+HjJcsXXLPv6Ye+dkb/ITtus3ru0iXNHaedvN3iSXfN2O+U+9JnzGv4+pI11w7ZufB4653d78x5YXVNxyfn7nZz6qqp
dfmi+8HIwF3SvwzZQ3LdOvacT/ff+qrhHdff8/Zlr2/yzKripGdfvmLGvGOm7nrkv3u+3HWHRdt89fLm2zU+y33/1WWDzs9d13z7QqE07y/jdz924qmjt9tC
XFrz/YNDzp177flbvDbvUX90/5/2bbp57HhfdN8zZtX8mBmwaNzRW71yda7/cVN99Xf75l/37jP7ffb2saeeJaWfHH3SgAu4+lEzD3xpdObQicee9/198jUL
Pzr7A9eW748NjZUm9l8565lk8v1xtSNa3vlL6vmHHr71+bF/CKdvOVJ6NXhrvyH/N3fI0AMnPJfoGHRk7rDVk7P3LhAmvrr40Ce/mLJ4/CnCdred2HzuyP/7
82zh2GE3Nt1w3tCFz2z/daEYmzbtXXmed69Jm6+JjRP3ePn7owbKrY9yh213VOM/tt+6MK5n92nTlw1+6o2Vj+9wwcz1752yx55nNMjZN7ff5P7dQp8NOvWQ
nU/o93XDmmjtoE2kGu/JHVfMOWbSI+/sFM0fcOB5h+zw9dLr71u16R/2O9x14NXjz7/trIMKB+zQJHy8bEDPhPCQ1Wfc3RkauUNi7MAZy9afsWJA5tvUJud5
i5v9NOmTmzv/ev2u0sf3Lt36oJ8ndR747b5nXznv6wF73wrmWYP3ipmZV1668+NZc5YJT50uFxY93zbnw/MbpPzRNzQPG3Hg5AMOOW0caOOTg8N22HvpDg8P
uYDbcvN7B6T3H/b8xTsVftr27pcXH7d+j/1WwSVu0viDxt0+9i8n9+v7sd7/N9rmX8b9T6jnTPc/f33f/v8b7f+7wf/R/t9/v1nj+/Xb5AS8/59zuNg17A87
vtv09oprRv/J/dL8g1qWT70knI3Ovajp6QW3vfXErR96Yge/uIBf+274oEcf6177Rtew0LbHX9f8ynf3dv/zw549ft7j56d+mL179I2v/jTii0dqDnznozvu
/vzS7eY3vzV4yh82mznvloN9uzy74rUt65aE9qj74r6xX9zesN9xt6y8fd79a56+dM6iq7lvhWWPnvfu7Ieevu3y7efnXj694aGr1n20z+LcVotPaP7g77c2
37roqe0nv3VNR+nCtkuvvPTAh68+sf+guisvDT27w2sZd2Ptqznp/PYrDv/sOmn1XtNu/Oi96z6Q568QlwQj539734K3zrhxykfHLBFGPP3Y6PTdC5cf9tPR
w7+4dM6QBZHa7QbssPMs1+abphrElX+dc/ukBacecdqZ+Wt3Pm33J8Yd6X577BvXNd685o0Ph5799EM3XVV/9YjA5ZGjX/335wdNXvTq5ff7o/Wzo9zs99c9
348fft3FF+53wNKHt546945nLr75s51eGDd47+iOI28cf/GTwy6MuncSjzj7mfyUC+bO+/aME66Ys7c/FrpBumP40gOmhvgjT31ic/7ov995zu1nNj47J3Sr
i3/m3dO7dzn5tVnbXX7riNcmHBt6MLTytAcKF7qOWDNqt5vrLnrx4edfnz9h133Tbz+7/zPDNpt4U2nnay/8h3zDNwvu/u6qOTctHnD2+CtTB617ctj5i+YM
2Xv+rv0vu2OL1/c7+9KbH7hq/7H8aYfNuHT40vFTa/kjr089OX0gf+e762c/IR1y2qjBzdMP9s+5tX3WIbDcb72T/zB69yvXN520Y4b76ebbXn99t7P3fvXq
9udWr+Me3/r8F79btahjybo183dc8s8xX4u/BJecuGbgz0Pf32XeOR/N/evRB/3rvAMfLy66a/iP5/xl066Z/1p17MADr5ywbtYfD/h57eN73nTayDfF+7/f
K+i+drNXVuxxbt9ivjHW/7SUnwGdwoHr9EbaBJzuf8F6wbj+1weDfev/b7T+7wr+d2/+f+D3Py46+cV+/TY9Ca//t/2p//mxaTu+sPzU+9aseDM5d8bb7y7Y
48C3t1oeuyew4MM4WGe6vvj5q1v+/UZi+ac/H3Hjnx/55oumT0aPeHjlG8INA07t+Ocm12eOuprbavy1W928y8K2+Q8O6hi5df/7b9pq6BHHPrHujZE/bZd8
duLx11wy+OcJZy5czn35yNH7vLL5y8m/1d7tGTHq6ye+G/nE0mvefHqPzdbe9+an67vXLhUHvvfRupU/3v/pz74RTwXWhGeFrs+MOe9h95lL7uv/xi3F/h2h
vz6w+IkL93nzm51WvL3m+usO2vapuStSZ4aXv/xL21Vzt7vjla1n8t9vMX7H62/5aMfl92320eUduyf+/u+Hx6/fu/6pKZs8OaT5mu5Ptl8pjv7mHPfJp8rh
Ex57Iz5v4g/vXTPgntOjZ3/h7r9+yROvjpz8xo+3+Y7ufKrtggtf6//yfXO3aV7+TfCpex+qnelfeu4FU9586eM30k1L1qXXD7pgZ29pbMuCz/4x9JHn/7VL
045vffxl/0jzqz9s8/mOfO2hE384864lE89emLrv4D8//OPwI8fNb+lc8HDuwbVfbDNqxYrvdhp/78IfTwymTvx24ZQdr2uZ8uW1q1K7/umek/ZcnV/W0xL7
5MRtH37/k0lfzf6/WyYf+e37nlufWnX6uIsuvXPCvteP2v/+dybv1fNN4x7NM89u/uXTg+fvlbtrjeuAYGniqpMh1jNf7izPOmKr76/e85XVK/tN3LZD9H1y
6/WPrln78lHvnfiRuOVrtz35xaLDv1t1CgBunXB31xHFFcEO3ylzr9j9ztgOczuXPRLoX1z97XG7rS0tbG96KpDa65Lzwl2Pv3TRx77vfTe/MPnQ2zKv+EMN
w4pd7vkJ8ZI73jx4UM/TX+951vzdH3/1e0T0kzPv+eSnkyZ33fO3V7/eZpvt9s0vuzo29oJHb8tOPfy7fsN3e+Sv373f/45Q689rt3vrNGnfadM+ef/E8PKr
Mrtefsiw+0ri+CPT114WfOmy797/ZIt7vt9qyPcnPXHcmj0PezUc+suSZ/bwHfZHz9Vr1h7fcMOJn9yz16Q59Vcdt/of0R9WnVJ31D5d+1+84pZVZy5buPbI
ld4fBz9xyWtv/rLti+cInT7v2z/t+VDPemno2aF9hkz5eZNbB0/gR+58/JfvnHrCma88dGHXj/XeS896pfG84QvE23fd7JWRjZt1Bz4/I7rbv++c9eHZvslL
64YnE9uO2v2IhwbNOD302Oh1Jx588evtO/64+r6aAz9/d6+jH71g0dx3ht1+7w/7LnLd+/gLFz4VeHvM87NvOr1+4cv7jNxs9DWr5p57yqUPPTTAfcPpT875
6dFvg3Vzh83fZfBZx47Y9LUHDzl38Okd684Qvj9+0Y7Leq5YsmbXlhsHHvb8Y6e+sXpY+98vGrBqwYknHb9u3dTn93n/+pXj+j0++Ol8pO2CF/ZcWDjX6xoz
bOGpbw3o/lvPVsf8+6ZvBgx88sC3H193+SOri+9cc/+UwUsG3rZ8yvsPfn3OgoEHbffBhKmb7XzU0reLr3964vZ37fDldQ0D+bO+PO69rpueGJ9b5bvwiPCn
R97W/uw/ghOufH/KV+9d+Eb4xcF/GrDdo8lXD7h75+/vTF9wfOGtlWN2//CpaV8df3L9lE0v+nnYyQMfePnita5JD56SGXnfQVuevdv6H3dctteSqw4fcOLg
B7a8vf2uYfU7rt1r539O3P3FXe+fd0NN/oeBLa0fvFPbPn3S6MWT3th5zV477+L98LLC+oFf3uDZZPPDzr45d+PNx/Hn3lZMf/DzoWMavz9u4ZyXH2tes9c7
D2yaO3bV8heG+d/89PKTe+ad2PGvodusXzbog23aFj937b1/vmr+s8+EHxt5Vf/pExu/P9X99Cf9f/78xIdOfyv53v6Tg6/8/ejGlgseOq//Ma0j7v3qPf8J
Zz7Qb/wD09/fQjr2mz90P3jRHo/Lb/3w5g7t987b6zhxh5MOeHrNiA+v3X7hI89vs/2CHXfeZtDyl/eZuv0Xj5w04+bHX7x908nS/FXvn7D2qVvPWNdV3OGj
71seWPzg9n/cao+JPU//suvE9zZ5etwDOye/2X7yq60tA/7yTuOmyUcWH3pt83M177TV7Lrds9N22rWn+6D6T44J3NO82yac9E7fCajvp++n76fvp++n76fv
p++n76fvp++n76fvp++n76fvp++n76fvp/yf/wcKrKAxAOALAA==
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
