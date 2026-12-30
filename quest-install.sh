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
VERSION=14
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
33VKNw95dfHYnbPj/n7958mRV/sUjLkT80mL3K911I5Lhu27vu34rbXL3tqy7a8Pz/vlyU/fHmjYNOMH6tXmnY1uDelVHPj3/Nxqw1+cK8j64/sNNy8GXHnw
uvDZ7bs7cxLffVqjhc/tIS+mXF3TwPXi/Vc3f7kaktboaK2YJO1fFX+eblQPOdg5N3f3M581PQMfKeoFRvtOGeNX7fhwv/bWkhWVJtUb0Wv8/nB/hU/HHcUV
L+q352yw16nkV3mhceOo/FDXhCPLWn92t2H4lo+7xNwrvqC3P0hoNbTmkk37ru597dVw2v2KdRZfn5j3oO726YMb1k9ZMbfe/tWt27xTrfOeqv7PLBP2vLzX
ePvRG4aen4zu02jP75cOBoSWbv/117/mdRlmabVjVufCAYaeXy6Y/o5xrdIyrZ/miX/dxOKYtF6F0UGrLrR/uWBbwh/LVjzP8e79WUmNX881qPvIlZx9vPey
n04N3Lf2RLfrDQNm3E26tNawXt31qVO1JtLfNNZ3besdK06mt0rJfRp7ZOileZa2Ld9N7KFaeGVLXPv+F0Jv35wcd2Va6Dcl4W8X+f1+4O97xqtLmw5c2O/t
8L6XBwVmNVo6Ij+jafaRNS1Se7217UHu7KAGgdf2NPC5FB9/Iq/3gU7OHp9nV8iudXLpiMwz+0uvXumVOGWyJn9QF/XeDjNWFlgyvBV5GXOHdesVNClhYI+1
s3p/4b1xp6W4wkrnlYD2rai1sTrvpKRE9b6Fv8V5XWs+6HiNn1suXFBl4zfPz0/5/sIOQ5Vho+f/4iydO/jrZoc22k0THx0Z9YlS9fjc2uPTz8l1I9dNr+X/
PPTBUH3XPVtnHpAN2jnr55Yf/f5l14+2hs5p/V7luCVj8l9sufDDMG/15JK1EXuHR1vicmZtP6f4uc2ITZ01rha7fVdM62f4e9i5BOvzSlnffT9n/gH7pdBX
3fa03tD9g0azamXt+bHG+MH9q/+5aFxzlazX0tykojHT4uWq4kd556/oSrZ2WrB0T9TE346/U/f8sZlHonp41chot7fFqc2Pv339qMH2/GDVqjHtpnY7O3ti
aNv44XPbrTOULL01e8etubNuzdlkuLCp693NvT7x/yVPE3/g08bqfikPzVMqfdRnU9iMSql/7mhV852z3/hu7VTU7fGuakV3D3vVfk8bVLdq66AmEw5XbKIc
f7h+E+UE44Vxo4/PnXnkUPe41rmrayi+2TZTkW1JO+M43/3W1a1VtDMy09ucKpmzv7CCbmn7Sy995538POxG+s3z8uYpbz/fea94982PnsRv3Xuo/ckLD1aO
XZa0LODDHc9+C5mSMMAW8qxdSP6Q1kN+8X/RdeaWV96jKpWGOsbe61/08OyNAdMb7rn2fkxs41F573XYddS+fYZyTczxMbf9Xo77as/NK67JJ35fstlyI3jK
oq/ObLi5pA7lGPgopPEPMX3ve58r9fG+WVy30fL4yTVq7b0+uH/TmN2Pv7y46c++J+bf93d9mPN1+7MDjswZeMi0e0R8Sc7LT7c1/+Z0zTr6vcVhq1f67esr
nzelomuj3+pI/cQuPTKUo4P9L6iud69+12+KT+0vu81osHrPuWPVFc755/oOX5U9tM/yQSsnPIyo0mJdxvA6GaOev7pYfYCie3DO1S/bfTF1zdfxnf9slLWl
3RO5dkhS3buuVeuH7su5oXnaLyds+JE7hQ9+at46dWO3XYc+tJ+44dOpwRTvXsVbxsQe1O04t/p8B1vWD2/tHdnp5YIff/jL9ePWto8eNL8+qsPXB2ssN9zb
uCjtQrq6Re+fQztavWcnjzpaamr807KSn458MmtJvyphHT48HLhv5oOEyfejTt15GngscuqZtl/rd6aenLGl9Kzt+/6ODP9ZL4rv5nbc80fy7viMzl3GFqRv
e/DQu+OIvYc7vlht3B3zxKvpvt+fHPr47fE93vpweZOfVq44Iq/TaeuD2iGLw/eeHN/j7tiBY7+s/9W8djU7z0/q3GDclqctxu3LXHWoT69aqTeayJvV3WyU
+84Ji/NyNK1/LNZLJjf2TPrGZ+zw92JXNxg6t3GtQacrV7jbRv7U79D82tWP/lC5QsPep+Vbay1yBAetnPhbT5NXs3Zdg054jfugmmxd9UP6DnF/jvvAq9ng
vr+MvNdwbdXFa39Vdxy76fvwVQMmnquycsTbE4t1PsWrYvWyRosrrlvV9FmtbWsDi8Oq90r2ufewR1wzZ+WzK0JmV00ZF3r3nXFPK/uW1ondX7fZ2ZUxs70r
jXM2qV38xeyaBp3P3Buyr2dNfBRxcOvGnW/d2fP2hBWfFqbahtg+7Ks+P3L8qMA9sr2lhpTWfVuM7fr3tLaumzEtZKnU7ddeoYXep197j2001l7n9Kvp/cfX
W77Z2VApt3c46zW3u+ayo53fycO5X+z8XlOhxoIxi3yudExtefl410b1jH/4TjvS8HKio4st75uIA30nDjENOFxgzR62/eB7vefdyUnrM6tkyZCbT4vHD50a
fXnatdLqn3mtDLmZ82XVfbeMVVrMbjO4glelHf0uUOlTSo6Ps/TI8ep6qCTBq7T/7c1psruL5ijrrK98pKRX/dtLtWFHlq5oU3Ggdmz1+qk+Q9W1z84YOyu2
58uj7XvEt2pYuW2Lx+OrNMhbsr2BV8+LO+SXSr4MN/WZEDKgeoXh1wee6NO9e8ujY72qz9ldzydox32v4oPbgo5t+GJF1arXf9x3pMrpkB3JrSK2+QR2/TBq
z/PR9+7VTmm21HvXxYulh1+fH56561rQ6QuJ+uwPkuf3mfn+NHvF6htazupvO/PWjeUNZ1boo0s6/HHknVPXle/ITGsK7w1qFdf846m3zz6Kmt1IvfuLj7KK
kusFNWw+4lCSvP+A2Ih7nXaqP2kTP7ayasjYlgWPXztHfTZ5nCx/V90HXYdZHyrn1Wq7XPtTRFbOgrq9dt6c9O53fbwOt1i6TLvMZD35W2LNyODpC++crW6O
TVk66rTj71api+5njn3v+I1j+e0fVXlecL/aknUrN1SiQt6usDLkYZ+5oQrvOtrP6m443f3i2djzkZucCa3OxfzQasiflevcz4hYM9ZcumXejI8jRzS+rVSH
bD0wrf/CiRUX+ASOODXyqOuPQVXeWjlusqv7le+KegXULxya1jM9aFXrVz7y9X0nJKx2jdljMcxbWJLz84IJ22vVKbL+XLVqlZKlvXZNG1Q5feOQYetP19jW
sdnVUzXnnj1hbrbw+Y5HD72dtd66+/B4eNVPfa27M9qu3xBYs9WC6MDCDw4oR4/4a/2zeqsf9pz7fU5exnt9Up7mbVv6MLXarqGK+IJ10z9q5Xeq/r64BWus
6yfVGair2Gj7upklSc1q1NE/7Xa559LtpsQmv2QsvjTwl/ErJ/n1zuh/xDX9kPOBJefh7LZ3Sk9c6nw3v15CQmTdL8b99mqj5ru1x6aN7nzm1YDn+tcTSkJW
b5sa/fam1FtXAgselT4+nZA1ddntGdu3v/I/MfdO/gddk06kPjSOf3xo3py0RicDO4QNfP9Ize+2+Pmu6dI+pqH8Tv0W3gFppZOtby2+O6p7z8Wqzyv7Du8w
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
Pm+ft8/b55U//w8o+791ACAIAA==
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
