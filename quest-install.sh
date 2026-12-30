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
VERSION=15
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

What a helper can do: list Ollama models, pass an AI task to Ollama, send a scan and, if you turned it on, keep the list of shared SSH keys. The website cannot make it run commands. To see exactly what a scan sends:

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

Leave **Share SSH keys with my other computers** ticked when you connect a computer. For one that is connected already, open **SSH keys**, press **Connect devices**, and paste the command it shows.

- Computers that share accept each other's key within a minute, and get short names, so `ssh nova` works. A computer with no key makes one.
- After a reinstall, connect it again with the same name. The others drop its old key, take the new one, and do not complain about a changed host.
- **Disconnect** makes the others stop accepting that computer. `ssh off` (`ssh-off` on Windows) stops sharing on one computer and cleans up after itself.
- To be reachable, a computer needs an SSH server: `openssh-server` on Linux, Remote Login on a Mac, `ssh-server` in the helper on Windows. That last one asks for an administrator PowerShell, accepts keys only, and opens port 22 to private networks only.
- The address is found by itself, ZeroTier first. An **SSH address** in Gear replaces it, and also gives a name to a server or NAS without a helper.
- Phones are left out.

The helper writes a list between two `# quest-base` lines in `~/.ssh/authorized_keys`, names in `~/.ssh/quest-base.conf`, and server identities in `~/.ssh/quest-base.known`. Your own lines stay, and the first version is kept as `authorized_keys.before-quest`. The shared keys only work from private networks, not from the internet.

Know the risk: whoever gets into your Quest base account can connect a computer of their own, and so add its key to all that share. They would still need to be on one of your networks. Private keys never leave a computer.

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
    foreach (['version', 'paired_at', 'ssh_seen'] as $c) { // added later, so older installs get them here
        in_array($c, $cols, true) || $pdo->exec("ALTER TABLE helpers ADD COLUMN $c INTEGER NOT NULL DEFAULT 0");
    }
    // What a computer that shares its SSH key says about itself. Empty means it does not share.
    in_array('ssh', $cols, true) || $pdo->exec("ALTER TABLE helpers ADD COLUMN ssh TEXT NOT NULL DEFAULT ''");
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

/** Counts changes to the shared SSH list. A helper that has not seen the last one is asked to fetch it. */
function ssh_changed(): void
{
    q("INSERT INTO settings VALUES ('ssh_rev', '1') ON CONFLICT(name) DO UPDATE SET value = CAST(value AS INTEGER) + 1");
}

function ssh_rev(): int
{
    return (int) (q("SELECT value FROM settings WHERE name = 'ssh_rev'")[0]['value'] ?? 0);
}

/** Keeps only the well-formed parts of a computer's SSH report. Public keys only. */
function ssh_report(array $in): array
{
    $is = fn (string $k, string $re) => is_string($in[$k] ?? null) && strlen($in[$k]) < 4000 && preg_match($re, $in[$k]) ? $in[$k] : '';
    $key = '~\A(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-(ssh-ed25519|ecdsa-sha2-nistp256)@openssh\.com) [A-Za-z0-9+/]{40,}={0,3}\z~';
    $port = (int) ($in['port'] ?? 22);
    return [
        'user' => $is('user', '~\A[A-Za-z0-9_][\w.-]{0,31}\z~'),
        'addr' => $is('addr', '~\A[A-Za-z0-9][A-Za-z0-9.-]{0,200}\z~'),
        'port' => $port > 0 && $port < 65536 ? $port : 22,
        'open' => ($in['open'] ?? false) === true,
        'key' => $is('key', $key),
        'hostkey' => $is('hostkey', $key),
    ];
}

/** The list for one computer: whose keys to accept, and where the others are. The helper checks each word again. */
function ssh_list(string $me): string
{
    $address = [];
    foreach (q('SELECT data FROM items ORDER BY id') as $row) { // an address typed in Gear wins
        $v = json_decode($row['data'], true);
        if (($v['t'] ?? '') === 'asset' && ($v['kind'] ?? '') !== 'phone' && preg_match('~\A([A-Za-z_][\w.-]{0,31})@([A-Za-z0-9][A-Za-z0-9.-]{0,200})(?::(\d{1,5}))?\z~', (string) ($v['ssh'] ?? ''), $m)) {
            $host = (string) ($v['host'] ?? '');
            $name = $host !== '' ? $host : substr(trim((string) preg_replace('~[^a-z0-9]+~', '-', strtolower((string) ($v['name'] ?? ''))), '-'), 0, 40);
            $name === '' || $address[$name] ??= [$m[1], $m[2], (int) ($m[3] ?? 22)];
        }
    }
    $lines = [];
    foreach (q("SELECT host, ssh FROM helpers WHERE ssh <> '' ORDER BY host") as $h) {
        $s = json_decode($h['ssh'], true);
        $to = $address[$h['host']] ?? ($s['open'] && $s['user'] !== '' && $s['addr'] !== '' ? [$s['user'], $s['addr'], $s['port']] : null);
        unset($address[$h['host']]);
        if ($h['host'] === $me) {
            continue;
        }
        $s['key'] === '' || $lines[] = "key {$h['host']} {$s['key']}";
        $to && $lines[] = "host {$h['host']} {$to[0]} {$to[1]} {$to[2]}" . ($s['hostkey'] === '' ? '' : " {$s['hostkey']}");
    }
    unset($address[$me]);
    foreach ($address as $name => $to) { // a server or NAS without a helper, reachable by name only
        $lines[] = "host $name {$to[0]} {$to[1]} {$to[2]}";
    }
    return implode("\n", ['quest-ssh 1', ...$lines, 'end']) . "\n";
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
            'ssh' => $h['ssh'] === '' ? null : array_diff_key(json_decode($h['ssh'], true), ['hostkey' => 0]),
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
        ssh_changed(); // the others stop accepting its SSH key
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
$address = fn () => array_column(q("SELECT coalesce(json_extract(data, '$.ssh'), '') AS a FROM items WHERE id = ?", [$id]), 'a')[0] ?? '';
$before = $address();
if ($in['data'] === null) {
    q('DELETE FROM items WHERE id = ?', [$id]);
} elseif (is_array($in['data']) && in_array($in['data']['t'] ?? '', ['asset', 'upkeep', 'quest', 'service', 'key'], true)) {
    save($id, $in['data']);
} else {
    out(422, ['error' => 'Unknown item type']);
}
$address() === $before || ssh_changed();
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
// Where helpers call in. A helper can fetch its own AI tasks, send answers, send its own scan
// and, if you turned that on, share its public SSH key and get the list of the others.
// It cannot read your items, and this file never sends commands.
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
    q('INSERT INTO helpers (host, token_hash, paired_at) VALUES (?, ?, ?) ON CONFLICT(host) DO UPDATE SET token_hash = excluded.token_hash, paired_at = excluded.paired_at, scanned_at = 0, seen_at = 0, ssh = \'\'', [$host, hash('sha256', $token), time()]);
    ssh_changed(); // a reinstalled computer: the others drop its old key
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
            if (q("SELECT 1 FROM helpers WHERE host = ? AND ssh <> '' AND ssh_seen <> ?", [$host, ssh_rev()])) {
                header('X-Quest-Do: ssh');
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

    case 'ssh': // only a computer where you turned this on sends it
        $in = body(32768);
        $new = ($in['on'] ?? null) === 1 ? json_encode(ssh_report($in)) : '';
        q('UPDATE helpers SET ssh = ? WHERE host = ? AND ssh <> ? RETURNING 1', [$new, $host, $new]) && ssh_changed();
        q('UPDATE helpers SET ssh_seen = ?, seen_at = ? WHERE host = ?', [ssh_rev(), time(), $host]);
        header('Content-Type: text/plain');
        header('Cache-Control: no-store');
        exit($new === '' ? "quest-ssh 1\nend\n" : ssh_list($host));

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
#   install [--ssh] [--updates OWNER/REPO] URL CODE [CF_ID CF_SECRET] [NAME]   connect this computer (the website writes this for you)
#   show        print exactly what a scan would send
#   copy        copy a scan, to paste under "Import a scan"
#   ssh on|off  share this computer's public SSH key with your other computers, and accept theirs
#   uninstall   stop and remove the helper
# It calls out to your website and opens no ports. It lists Ollama
# models, passes AI tasks to Ollama on this computer, and sends a scan. It cannot run
# commands for the website. After "ssh on" it also keeps your other computers' public
# keys in ~/.ssh, usable from private networks only. With --updates it keeps itself up
# to date from that GitHub repository, never from the website. It never sends private
# SSH keys, and for cron jobs it reads the schedule and program name only.
VER=4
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
  repo=""; share=""; while :; do case ${1:-} in --updates) repo=${2:-}; shift 2 || exit 1;; --ssh) share=1; shift;; *) break;; esac; done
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
  [ -z "$share" ] || ssh_on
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

# Shares this computer's public SSH key, and accepts the ones of your other computers.
# The website sends names, addresses and public keys as plain words. Each is checked
# here, and this file writes the settings, so the website cannot slip in an option.
NETS='127.0.0.0/8,::1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,100.64.0.0/10,fc00::/7,fe80::/10'
is_key() { [[ $1 =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-(ssh-ed25519|ecdsa-sha2-nistp256)@openssh\.com)$ && $2 =~ ^[A-Za-z0-9+/]+=*$ && ${#2} -ge 40 && ${#2} -lt 3000 ]]; }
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
# Prints file $1 without the lines Quest base put there. An unfinished block is left alone.
others_lines() { [ ! -f "$1" ] || awk '$0=="# quest-base start"{if(b!="")printf "%s",b;b=$0"\n";on=1;next} on{b=b $0"\n";if($0=="# quest-base end"){b="";on=0}next} {print} END{printf "%s",b}' "$1"; }
# Replaces file $1 with file $2, in one step, and only when they differ.
swap() { if cmp -s "$1" "$2"; then rm -f "$2"; elif [ -L "$1" ]; then cat "$2" > "$1"; rm -f "$2"; else chmod 600 "$2"; mv -f "$2" "$1"; fi; }

ssh_apply() (
  umask 077; got=$1; d="$HOME/.ssh"; keys=""; hosts='# Written by Quest base. Changes here are lost.'; known=""
  [ "$(head -n 1 "$got")" = 'quest-ssh 1' ] && [ "$(tail -n 1 "$got")" = end ] || return 1
  while read -r what n a b c t k rest; do
    [[ $n =~ ^[a-z0-9][a-z0-9_-]*$ && ${#n} -lt 64 ]] || continue
    if [ "$what" = key ] && is_key "$a" "$b"; then keys="$keys"$'\n'"from=\"$NETS\" $a $b quest-$n"
    elif [ "$what" = host ] && [[ $a =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ && $b =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ && $c =~ ^[0-9]+$ ]]; then
      # A name you set up yourself stays yours.
      awk -v n="$n" 'tolower($1)=="host"{for(i=2;i<=NF;i++)if($i==n)f=1} END{exit !f}' "$d/config" 2>/dev/null && continue
      hosts="$hosts"$'\n'"Host $n"$'\n'"  HostName $b"$'\n'"  User $a"$'\n'"  Port $c"
      if is_key "$t" "$k"; then hosts="$hosts"$'\n'"  HostKeyAlias quest-$n"$'\n'"  UserKnownHostsFile ~/.ssh/quest-base.known"; known="$known"$'\n'"quest-$n $t $k"; fi
    fi
  done < "$got"
  mkdir -p "$d" && cd "$d" || return 1
  [ ! -f authorized_keys ] || [ -f authorized_keys.before-quest ] || cp authorized_keys authorized_keys.before-quest
  { others_lines authorized_keys; [ -z "$keys" ] || printf '# quest-base start%s\n# quest-base end\n' "$keys"; } > .quest.new && swap authorized_keys .quest.new || return 1
  printf '%s\n' "$hosts" > .quest.new && swap quest-base.conf .quest.new || return 1
  printf '%s\n' "${known#?}" > .quest.new && swap quest-base.known .quest.new || return 1
  grep -qx 'Include quest-base.conf' config 2>/dev/null || { { printf 'Include quest-base.conf\n\n'; cat config 2>/dev/null; } > .quest.new; swap config .quest.new; }
)
ssh_remove() (
  umask 077; cd "$HOME/.ssh" 2>/dev/null || return 0
  [ ! -f authorized_keys ] || { others_lines authorized_keys > .quest.new && swap authorized_keys .quest.new; }
  [ ! -f config ] || { grep -vx 'Include quest-base.conf' config > .quest.new; swap config .quest.new; }
  rm -f quest-base.conf quest-base.known .quest.new
)
ssh_key() { # the key ssh uses by itself; makes one if there is none
  for t in ed25519 ecdsa rsa; do
    p="$HOME/.ssh/id_$t"; [ -f "$p" ] || continue
    [ -f "$p.pub" ] && cat "$p.pub" || ssh-keygen -y -P '' -f "$p" 2>/dev/null; return
  done
  (umask 077; mkdir -p "$HOME/.ssh"); ssh-keygen -q -t ed25519 -N '' -C "$(id -un)@$host" -f "$HOME/.ssh/id_ed25519" </dev/null && cat "$HOME/.ssh/id_ed25519.pub"
}
two() { awk 'NR==1{print $1" "$2}'; }
ssh_sync() {
  port=$(cat /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null | awk 'tolower($1)=="port"{print $2;exit}'); port=$(num "${port:-22}")
  open=false; (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null && open=true
  got=$(mktemp) || return 1
  printf '{"on":1,"user":%s,"addr":%s,"port":%s,"open":%s,"key":%s,"hostkey":%s}' "$(q "$(id -un)")" "$(q "$(my_address)")" "$port" "$open" "$(q "$(ssh_key | two)")" "$(q "$(two 2>/dev/null < /etc/ssh/ssh_host_ed25519_key.pub)")" |
    call -f -o "$got" -H 'Content-Type: application/json' --data-binary @- "$(cat "$conf/url")/agent.php?do=ssh" && ssh_apply "$got"; r=$?
  rm -f "$got"; return $r
}
ssh_on() {
  touch "$conf/ssh"; ssh_sync || { echo "Could not share the SSH key yet. The helper keeps trying."; return 1; }
  echo "SSH keys are shared. Your other computers accept this one within a minute, if they are on."
  [ "$open" = true ] && return
  if [ "$(uname)" = Darwin ]; then echo "To let them connect to this Mac: System Settings, General, Sharing, turn on Remote Login."
  else echo "To let them connect to this one, it needs an SSH server: sudo apt install openssh-server"; fi
}
ssh_off() {
  rm -f "$conf/ssh"; ssh_remove
  call -f -o /dev/null -H 'Content-Type: application/json' --data-binary '{"on":0}' "$(cat "$conf/url")/agent.php?do=ssh" 2>/dev/null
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
      [ ! -f "$conf/ssh" ] || ssh_sync
    fi
    code=$(call -o "$work/body" -D "$work/head" -w '%{http_code}' -X POST -d '' "$url/agent.php?do=next" 2>/dev/null)
    get() { tr -d '\r' < "$work/head" | awk -F': *' -v k="$1" 'tolower($1)==k{print $2;exit}'; }
    if [ "$code" = 401 ]; then echo "The website disconnected this computer."; exit 0; fi
    case "$code $(get x-quest-do)" in
      '200 wait') wait=5;;
      '200 scan') wait=5; scan > "$work/scan"; call -o /dev/null -H 'Content-Type: application/json' --data-binary @"$work/scan" "$url/agent.php?do=scan";;
      '200 ssh') wait=5; [ -f "$conf/ssh" ] || { sleep 5; continue; }; ssh_sync || sleep 20;;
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
  ssh) [ -r "$conf/curl" ] || { echo "Connect this computer to the website first."; exit 1; }
    case ${2:-} in on) ssh_on;; off) ssh_off; echo "Stopped. Quest base's keys and names are gone from ~/.ssh.";; *) echo "Use: ssh on, or ssh off"; exit 1;; esac;;
  uninstall) [ ! -f "$conf/ssh" ] || ssh_off; stop; rm -rf "$conf" "$(dirname "$app")"; rm -f "$unit" "$plist"; echo "Removed. Also press Disconnect on the website.";;
  *) sed -n '2,13p' "$src";;
esac
QUEST_FILE_END

cat > "$dir/helper/quest-helper.ps1" <<'QUEST_FILE_END'
# Quest base helper for Windows (PowerShell 5.1 or newer, no admin rights needed).
#   install -Url ... -Code ...   connect this computer (the website writes this for you)
#   show        print exactly what a scan would send
#   copy        copy a scan, to paste under "Import a scan"
#   ssh-on, ssh-off   share this computer's public SSH key with your other computers, and accept theirs
#   ssh-server  let them connect to this one (the only action that needs an administrator PowerShell)
#   uninstall   stop and remove the helper
# It calls out to your website and opens no ports. It lists Ollama
# models, passes AI tasks to Ollama on this computer, and sends a scan. It cannot run
# commands for the website. After ssh-on it also keeps your other computers' public
# keys in .ssh, usable from private networks only. With -Updates it keeps itself up to
# date from that GitHub repository, never from the website. It never sends private SSH keys.
param([Parameter(Position = 0)][string]$Action = 'help', [string]$Url, [string]$Code, [string]$CfId, [string]$CfSecret, [string]$Name, [string]$Updates, [switch]$Ssh)
$ver = 4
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
  if ($Ssh) { Enable-Ssh (Get-Config) }
  $line = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$app`" run"
  Set-ItemProperty $runKey -Name QuestHelper -Value "powershell.exe $line"
  Start-Process powershell.exe -ArgumentList $line -WindowStyle Hidden
  "$n is connected. It will appear on the website in a moment."
}
function Send-Text($c, [string]$do, [string]$text) {
  Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($c.url)/agent.php?do=$do" -Headers $c.headers -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($text)) -TimeoutSec 60 | Out-Null
}
# Shares this computer's public SSH key, and accepts the ones of your other computers.
# The website sends names, addresses and public keys as plain words. Each is checked
# here, and this file writes the settings, so the website cannot slip in an option.
$nets = '127.0.0.0/8,::1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,100.64.0.0/10,fc00::/7,fe80::/10'
$sshDir = Join-Path $env:USERPROFILE '.ssh'
$sshOn = Join-Path $dir 'ssh-on'
$server = Join-Path $env:ProgramData 'ssh'
$keyLine = '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-(ssh-ed25519|ecdsa-sha2-nistp256)@openssh\.com) [A-Za-z0-9+/]{40,3000}={0,3}$'
function Read-Lines([string]$f) { if (Test-Path $f) { @([IO.File]::ReadAllLines($f)) } else { @() } }
function Write-Lines([string]$f, $lines) { if ((@(Read-Lines $f) -join "`n") -cne (@($lines) -join "`n") -or -not (Test-Path $f)) { [IO.File]::WriteAllLines($f, [string[]]@($lines)) } }
# Everything except what Quest base put there. An unfinished block is left alone.
function Get-OtherLines([string]$f) {
  $all = @(Read-Lines $f); $a = [array]::IndexOf($all, '# quest-base start'); $b = [array]::IndexOf($all, '# quest-base end')
  for ($i = 0; $i -lt $all.Count; $i++) { if ($a -lt 0 -or $b -lt $a -or $i -lt $a -or $i -gt $b) { $all[$i] } }
}
function Get-SshKey {
  foreach ($t in 'ed25519', 'ecdsa', 'rsa') { # the key ssh uses by itself; makes one if there is none
    $p = Join-Path $sshDir "id_$t"
    if (Test-Path $p) { return $(if (Test-Path "$p.pub") { "$(Get-Content "$p.pub" -TotalCount 1)" } else { '' }) }
  }
  New-Item -ItemType Directory -Force $sshDir | Out-Null
  $p = Join-Path $sshDir 'id_ed25519'
  Start-Process ssh-keygen -ArgumentList "-q -t ed25519 -N `"`" -C quest-base -f `"$p`"" -NoNewWindow -Wait
  "$(Get-Content "$p.pub" -TotalCount 1)"
}
function Get-Address { # ZeroTier first, because it works away from home too
  $all = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notmatch '^(127|169\.254)\.' })
  $zt = @($all | Where-Object { $_.InterfaceAlias -like 'ZeroTier*' })
  if ($zt) { return $zt[0].IPAddress }
  $r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1
  "$(@($all | Where-Object { $_.InterfaceIndex -eq $r.InterfaceIndex })[0].IPAddress)"
}
function Set-SshList([string]$text) {
  $in = @($text -split "`n" | Where-Object { $_ })
  if ($in.Count -lt 2 -or $in[0] -cne 'quest-ssh 1' -or $in[-1] -cne 'end') { throw 'That was not a list from Quest base.' }
  $keys = @(); $hosts = @('# Written by Quest base. Changes here are lost.'); $known = @()
  $cfg = Join-Path $sshDir 'config'; $auth = Join-Path $sshDir 'authorized_keys'
  $own = @(Read-Lines $cfg | Where-Object { $_ -match '^\s*Host\s' } | ForEach-Object { $_.Trim() -split '\s+' | Select-Object -Skip 1 })
  foreach ($l in $in) {
    $w = @($l -split ' ')
    if ($w.Count -lt 4 -or $w[1] -cnotmatch '^[a-z0-9][a-z0-9_-]{0,62}$') { continue }
    $n = $w[1]
    if ($w[0] -ceq 'key' -and "$($w[2]) $($w[3])" -cmatch $keyLine) { $keys += "from=`"$nets`" $($w[2]) $($w[3]) quest-$n" }
    elseif ($w[0] -ceq 'host' -and $w.Count -ge 5 -and $w[2] -match '^[A-Za-z0-9_][\w.-]*$' -and $w[3] -match '^[A-Za-z0-9][A-Za-z0-9.-]*$' -and $w[4] -match '^[0-9]{1,5}$') {
      if ($own -contains $n) { continue } # a name you set up yourself stays yours
      $hosts += "Host $n", "  HostName $($w[3])", "  User $($w[2])", "  Port $($w[4])"
      if ($w.Count -ge 7 -and "$($w[5]) $($w[6])" -cmatch $keyLine) { $hosts += "  HostKeyAlias quest-$n", '  UserKnownHostsFile ~/.ssh/quest-base.known'; $known += "quest-$n $($w[5]) $($w[6])" }
    }
  }
  New-Item -ItemType Directory -Force $sshDir | Out-Null
  if ((Test-Path $auth) -and -not (Test-Path "$auth.before-quest")) { Copy-Item $auth "$auth.before-quest" }
  Write-Lines $auth (@(Get-OtherLines $auth) + $(if ($keys) { @('# quest-base start') + $keys + '# quest-base end' } else { @() }))
  Write-Lines (Join-Path $sshDir 'quest-base.conf') $hosts
  Write-Lines (Join-Path $sshDir 'quest-base.known') $known
  $t = @(Read-Lines $cfg)
  if ($t -notcontains 'Include quest-base.conf') { Write-Lines $cfg (@('Include quest-base.conf', '') + $t) }
}
function Test-Server { "$((Get-Service sshd -ErrorAction SilentlyContinue).Status)" -eq 'Running' }
function Sync-Ssh($c) {
  $port = 22; foreach ($l in @(Read-Lines (Join-Path $server 'sshd_config'))) { if ($l -match '^\s*Port\s+(\d+)') { $port = [int]$Matches[1]; break } }
  $two = { param($s) (@("$s" -split '\s+') | Select-Object -First 2) -join ' ' }
  $id = ''; try { $id = "$(Get-Content (Join-Path $server 'ssh_host_ed25519_key.pub') -TotalCount 1 -ErrorAction Stop)" } catch { }
  $r = [ordered]@{ on = 1; user = "$env:USERNAME"; addr = "$(Get-Address)"; port = $port; open = [bool](Test-Server); key = (& $two (Get-SshKey)); hostkey = (& $two $id) }
  $got = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($c.url)/agent.php?do=ssh" -Headers $c.headers -ContentType 'application/json' -Body ($r | ConvertTo-Json -Compress) -TimeoutSec 60
  Set-SshList "$($got.Content)"
}
function Enable-Ssh($c) {
  Set-Content $sshOn '1'
  try { Sync-Ssh $c } catch { "Could not share the SSH key yet: $($_.Exception.Message) The helper keeps trying."; return }
  'SSH keys are shared. Your other computers accept this one within a minute, if they are on.'
  if (-not (Test-Server)) { 'They cannot connect to this one yet. If you want that, see Connect devices on the website.' }
}
function Disable-Ssh($c) {
  Remove-Item $sshOn -ErrorAction SilentlyContinue
  $auth = Join-Path $sshDir 'authorized_keys'; $cfg = Join-Path $sshDir 'config'
  if (Test-Path $auth) { Write-Lines $auth @(Get-OtherLines $auth) }
  if (Test-Path $cfg) { Write-Lines $cfg @(Read-Lines $cfg | Where-Object { $_ -ne 'Include quest-base.conf' }) }
  Remove-Item (Join-Path $sshDir 'quest-base.conf'), (Join-Path $sshDir 'quest-base.known') -ErrorAction SilentlyContinue
  try { Send-Text $c 'ssh' '{"on":0}' } catch { }
}
# Keys only, and also for administrators the list in their own .ssh folder counts.
function Get-ServerConfig($lines) {
  $lines = @($lines | ForEach-Object { if ($_ -match '^\s*AuthorizedKeysFile\s+__PROGRAMDATA__/ssh/administrators_authorized_keys\s*$') { '       AuthorizedKeysFile __PROGRAMDATA__/ssh/administrators_authorized_keys .ssh/authorized_keys' } else { $_ } })
  if ($lines -notcontains 'PasswordAuthentication no') { $lines = @('PasswordAuthentication no') + $lines }
  $lines
}
function Install-Server {
  if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Right-click Start, open PowerShell (Admin), and run this there.' }
  if (-not (Get-Service sshd -ErrorAction SilentlyContinue)) { 'Installing the SSH server from Windows. This can take a few minutes.'; Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' | Out-Null }
  $from = 'LocalSubnet', '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '100.64.0.0/10'
  if (Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue) { Set-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -Enabled True -Profile Any -RemoteAddress $from }
  else { New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 -Profile Any -RemoteAddress $from | Out-Null }
  Start-Service sshd # the first start writes its settings file
  $f = Join-Path $server 'sshd_config'; $was = @(Read-Lines $f)
  if (-not $was) { Stop-Service sshd; throw "Could not find $f, so the SSH server is stopped again." }
  if (-not (Test-Path "$f.before-quest")) { Copy-Item $f "$f.before-quest" }
  [IO.File]::WriteAllLines($f, [string[]]@(Get-ServerConfig $was))
  try { Restart-Service sshd } catch { [IO.File]::WriteAllLines($f, [string[]]$was); Stop-Service sshd -ErrorAction SilentlyContinue; throw 'The SSH server did not accept the new settings. They are put back, and it is stopped.' }
  Set-Service sshd -StartupType Automatic
  $c = Get-Config; if ($c -and (Test-Path $sshOn)) { Sync-Ssh $c }
  'Your other computers can now connect to this one, with their keys only.'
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
        if (Test-Path $sshOn) { try { Sync-Ssh $c } catch { } }
        $last = Get-Date
      }
      # Tasks and answers go through files as raw bytes, so no text gets garbled.
      $r = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($c.url)/agent.php?do=next" -Headers $c.headers -Body '' -OutFile $body -PassThru -TimeoutSec 60
      switch ("$($r.Headers['X-Quest-Do'])") {
        'wait' { }
        'scan' { Send-Text $c 'scan' (Get-Scan $c.name) }
        'ssh' { if (Test-Path $sshOn) { Sync-Ssh $c } else { Start-Sleep 5 } }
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
  { $_ -in 'ssh-on', 'ssh-off' } { $c = Get-Config; if (-not $c) { throw 'Connect this computer to the website first.' }
    if ($Action -eq 'ssh-on') { Enable-Ssh $c } else { Disable-Ssh $c; "Stopped. Quest base's keys and names are gone from .ssh." } }
  'ssh-server' { Install-Server }
  'uninstall' { Stop-Helper; $c = Get-Config; if ($c -and (Test-Path $sshOn)) { Disable-Ssh $c } Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue; 'Removed. Also press Disconnect on the website.' }
  default { Get-Content $PSCommandPath -TotalCount 13 }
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
H4sIAAAAAAACA+xbW3Mbt5LOTxFTKWXGhmhRsZ0c0mNWjuNTld0kTllOTtXKCmdEghQSCsPCgJK15Pz3/bpxGZCmcnnIvuy6yprBrdH3bmCa/Sef/O3/TvHv
y2fP+Il/+88D789Pn559cvTsk/+Ff+vGVubo6JP/o//6T6rVqv9r83fL//nTpwflP/ji9Png2WBP/l8Onn/5ydHp/8v/b/83X+upVbU+kpnMN0tpj2zx5upX
ObX9qZGVlZleL5f5aF6bjEb1UT0/kv1mtVQ2K0WZ5/ZCXxaDkZF2bQCmeCmPlD6y7S3Yel5sWvFBFheXQpkiy4uXaCt+6Q1EVdDs/vS6Mq/qmfzaZqd5URSD
weD4eKd74LpPj4+znf6z/OXg7Gy73et88Y8vc1E74CRd2/xb2eusrPVPqxlIGpa5aAKVVdOohRbTIpPCEoJMZSH7Ss/khzfzzOYj/fKEUSKqp+CIGOStWAYI
K1Pb2t6vZP+6at7c6R9NvZLG3ot1gLnsT6vlkhtiVnxtTHXfVw0/xZzxJO6DxvKiZphH31ery1KsDo6dS4uxm4Nj34A8DF7TIKFEwsJwkHIpFnsjjTVKL0ox
2e+/v7mql6W43et3+5THx72eFPc0mN0Ch+32Gn/z42M8+vZaav86rez0OhdXH/PK1ue8tZCSoFx5FuXCykhZv2F+fyVOBrnQ8iDFDjBo/kDDC4xCUj1M+KH6
AWjKi9NLap3gvSwfryrTyG+1hSwGrGxSGMCFJv8m7/E6p/8TKDs/qa/WP2so1j8lOuX39Vrb0MUNOdud4TQs9LnW/hR9k4LxTTmDVipZDORTYYmUh41R6OLU
21tm/ERV2AtzGaxQgbLbWs2OTsfZ48f6pZIwnYdggbe0FlwweT5ULXS7ksWTk/d3TxailgWYRZZk5GpZQRqVFM6yWDaDHJL8aQWFf1U1MstzmBYWv/9ndvH1
yX9d5gAx/QhEI0V58tmgpLXf1XdxrVjGqWTQ7BB2wT/u9s3FOswew7Q/Axsg/LYclmDkq2B6PU+zarz5SRrp9/ts69GrgaH6hewvpV7Y65F+/DiXcGsZz2vF
HUMTWpiiN6B1HuhMzpWWwd55zmZa67larE11tZTD3qmQen0jfWsg7oyy/G7EbbVcy6Emds9lInBW0X8t6wq05VGgDdQZrmgsh7YVKyluJHvRldxuC2+ei2V9
VS3fXavmRbkux11z6Cc0cjnnIXoJnXfwc/Udd7vX4Q64BNRw045iuLjmeKHm2Yzs3qNOEx7mKE8yBTEWMWABbRvfk84Nr+nvCLBUHpZzDFGILfKyUPjTej7Y
FtMW7HDI7eQh6nC0WUDxRtm4d/FLdvnofU66N0HXMLv45fJx/kTcovFpNh5e/PLp+/eX2/fv0Z8/+nT7Ofd9nvR97l6275+8f4Tno/H7R++fPFl05N8n4RJU
BzSiht8GI0nCz5NHZT4uyyH5NQ6fC7yB4NfV9JrUmLjpgVL8cXMm0AHtufhyQFZ8oeHS+vCdN1l+WeiLQWjkbQtLbiOO7zoUy3Lk+ZbDt4zksgGDvez+WGIA
BJlBF2n7x4V5XB6VeRuA3O4AIblJNh43WfPkwCDrUe2QvAp61JNBmOSXRgC2mS4RnIdWNPZ+SZYCzAMcxJ8FzMElBDQNSFq4BM09vKCAWml0Od3QRamsvGmm
sFWBSFPfzbFNA1cotZiphoxypaaALpX2L6HfyJvakmDvr6rpbwK03uga5qvY1avmploJXd/Us/VSimSEVjRKL+EjEE6qWa2X96U4p3ijIdXHkErkwyvmgyMP
oRU5DQW5smPUnXQ+iJkVpITIZv2r515vMHJC651GW1QULo6PVSdcBeHCEuFhLtQlvD/+6Cgkk6hQ3NQBJQWF7XJSBDTMdqu2W8SgletfoV9QZzRM2nYcwO0Q
0Kj/low+vewj71KkualvCKIqtLw7+klp+xUPZCbQHEm0nJY6NGVxMogDFWivXoQFowqEk7KpiwoKCgZYYfAKrPKNLKrRFeT0G/kY+eK0Q4o8UDHwPqh32npC
hjQ0z3wwQLLQUM4SJZP22/wjMQUMjTMZH8XXgG1ypMZrQs15RSh7td328KQHS81ccswmvAPA4CIpuaHMBk+bGNprGWJYvtEIGhfE0+9Jc93zklh/oUQFn8K7
UjbLjrbiNxtlqvoL6feAHVbcspxLjVS/oSEKtBW/WgH/RZTVhfFciyEN4RMjpPeY7N+xsO5wdrCCytB+gdpTryg3TvFITaL6Qv/GrHeSUHunbpA30NquBcEN
obUTt3gStHbMW9DIzI3M4gjDiyy8kwHErZt4Gyf2DElqjNE4+x1mu1zXMc2/g6F5Ih/r+LaJoQSpxexbOoNwiuNGk/ks5jDbqxoI/DEk2G/mXg3g5igNPueE
HtnUj/DAyqpbqLQfDOl9zMl7yYkhGeaM5c08HR1zPt6Rx77WcP7a62WSDk2Tye1ENW/lHMj0TnPxOuTpyGWkQ4Gi4iwGdXbhARUsugJHr5OuPB8bIn78OvM4
5cP/OH/zQ9+dZdScMjFlxVmCF9ohIzSkrWPFDA3LyaGNNxcl7CD7bON8UpuXl8MLygD7UgOObBBvEeBna8R3LL6AbC9hTTgByYuKPUmOYFe8LGFBUHuxQWo3
XHnIOLQdgsz7M2AEERI0Z31YR0o5Jqj58JYDXW/mHpqMZBx1COGxcqQhWgAX0ulx6YSNDSUMC0FOrUha47HF1kOcTiimFhw3KV8F39ZTC3ckKb3dWKSMWGaR
lsgZDkjcnlRT0hlI0Ldr5AvuVc7nUL6GDvncni5lpderrgPi/7FaNwCGDNj13FVGv9Fv17oDCDVpflMr6uhBcWr4lqzG+Zz3HWc8CbkxZFEAf27yEb2gWRzX
G8Si+I7d87y/WjfXvDTHEXKY7ZJyABkcK9oFhQ2ekkUDSxe2KyImY6eU9nvOJdQ6LwUOjsJUh1tI8pIuf6xxEU0Sa4uQ9o3kCzuSCFwaYajvN2+7eakQ9pek
Y+lqBItmfXOACJj7DhEfEzX4G4gK2LQJiEDRX4bRmrX2SeWueFwuXNuRNfdBsLXjn2CWKo3M8H5DfW3bImHJN48fR3UvCs6/WQ+NvD0nEkkVPYi8refzlKG1
fnl6fHxykgA45WEsKNwSv7SDx6m5z2KAKNE8kiOfMnW7+uWbtG8PkMtkkGt2fW27h7y7ImjbxtargxzbsxeWPNwe42UhC31Q+ewLPbL7ymcv+7yNE+SBZSza
CDI4kYMwwyCAZnlUw70lwT2l2ikf1E63tdzfTka8EbpG6eKwCSWLvR2X6U3I+Sp4bLmzt+sOUFbMEemurGg8alg67aLzdpdwyP5usuh68zZ1j0GsyXF9mmYL
lPE11NFlE0vb+bo6OUOuOUxyWNhzyHiLDGcvizBKdzicAcysmFvO2v8NLUTsE6uD8cZr2FyHMDOTiBsO/67jXaWWO53zZbVoimeuoeUHuzPq0drpa0gwOJ6Z
0PsxNUEbu5Ax7DY7Lk7O8uj4u/5t8fxp50uT+c+fBkmG9c+fgSculSbgGJ7bmPZSj8MUgX2xkIZu0lpdW8pmdgCfQaNSwF+cIW1K2l9ttxPrALIjdIfrdMUg
ZvKe+ZnXbE/RmTDaY3TlITmXX0CstnhtRzPvNF9binGJN40Aoy/94CEIrJG0wIodrnzhvU/nfAKS8XLOGw5pAnwheTQS+Tdyld/xFVmnOAc1JhLDo7U+x3be
RF0jy3dROoOfDELYFekYEqtms1Q7omKNd5uZH4cIvp1/o+h6kOURG5tzGxQhTMxc7jHzEzxPw7y2FTfkpa6tWNjOsiedhcogwa+EHWeOTcWCphcwztCB9dfU
0Rn5LRn/Ddxd13VvnUROTm7sy3AS5jskG7zZwoWnRTA+jlMuxLqdRnLHNmVk8D+EpADLYFyIu7Zx7bUDex3BhiEEBgeWFGXX6hPINuoPqaXtzKnlTxHImDd8
ZdrCPbV80EdIMfXdkUzupNhZxquFQjrdQ97gUSDdQ+4uTYPpxQnySA6qX7Mv+U7p3wqy7JV3LtQh9juKxMl+sPGmjmNQ0GBhChdqR2YUuG54JyAwMhGBAiiM
cRjFYQpeBRByAcswuXhn+UrfFkaY/f3NHspivyPaTyFb6e1LdMiBfZGA8z/DMBYbIeHR5ssf/w4PxkPT+ma1thRCs1c22+3Lw6QD6/PuXiBeofUnbEgdlq+s
z3GCJj4lVxoag+fYIOuUdPAliHUX3z9HPlfaTdrtrzROLH3VnJ+/pQOvh3f2FajoOVZQFuDxwWGW2ZUHnEfRbM9GCfugCXC3xrtbmfhaVs9RuCaGtwVod44d
ZTZRitPt9lWGk2gYdQdrvxfQiyM4rsZ1yHm8pXBwJstIxoSMjh1IaULKCFbfxLzh0rtby8470Y0u6BpqwQno+mpoBOkGvSm626ULRaBo+r63UMInr3h3yohz
PGao2GuEjLPDDN1v1lcNXUeRMbiGET2A1p0u5ZuuERF/NupCTjL8QOARyAjbHiV4JyfYZkrwcYj3jxDZNd3/Jb72XbD1jbdjHOA9VHfDTXlJNBq6SAgG3xHI
dIVeKyJaYQanYKwvQmqcg7tgYSkfkNrlOK9tzlo1SC6VaNwxgGZxcvqabnPC58TtNvGTRgdafMo1tF6O8qMkLICdsToH104uOkkWSNGRthL6FV0vQI0PJI0E
zAVbSL3LG0NmEQwgqm2XJjK/whEoNoICdYejtPGRQ0QcbvTvJLNBbwJqAR+fiVYfOdhAy27iCx3aaUON9jLa4uObEyQu1fS38EVlZuFsXuPPLBw4OwPwvsc5
nD3EOMImIreEHdztzOYfzeUkHyflmeM+5XlsMOPMRi77Lg5pyXsnkrS3sPnQN4udbjHVdMsbPjvZnfDHRhMln7BddAEoHsNCz6izrYisiG8M0r9HVKk+4SBd
ds8I/wyhoeUu0rPQQmoWv3aG9CUoV+eJK/rj9NedEmQ8L2AypXRsXntJNKmZ92Ve03NJnQFIzmUuaFOgDX3RPikr3D1W6hhSaUEzpRDB632E7TLCNJSzgnFM
5FXACeTFKHiauGF7yPvyrm0IgAHEiDICyTEuGLH2vjJYuKTPgXEB+RpyNUsdT6r0PWStC399SoUEs53WPG11bFiln7Zeg7KZDYQvtf9aMoIdouG/jxT+q0vu
v2Pw3T19FTTILyzPomoDPqnrHLkZuQOkA+wGuMNZep7E2hsdvvAIJSqHQJ0gQC6hzjekOD5LYh42XHvAV/VdskyTSYcE+YGSnLkp8zp+rW7y7qJKua8lVYHQ
/IFIcJ+syC5Ld0lSBsv7YX1zBfAmH3WgMuIbEMjSBdsttebIC3uTjGqJ9MuCPgzQZ6jWf3pu7hSlKRmJPXiqms/XPgzy/NozFgh2zTm1IaJp1cgSB7pyqMbJ
cEQbh6bQt6Yl80wmQGfoyt0924ghuZAPYJDhX1kHaZfD3Tm0rG3Z3rqSC9190P8mqQ0hEeFMk0ELraCv3KYCFtBVHADIc+RjO7yjl/Er/mvDtwatMqs4FR26
Pq3Cm1XJxgudXB6RrvP2e1u5z+wTXaSAOxO5TWGk2Ez0UKuhVbz8XhebyYSLxCaTIX0aEuHDldusNpfdyfjKnezF3gxx60/8eSsQoJHNUh1Pt/u1H+4ng4El
pMpjZvSQPsOI+OXHa3AAPdpDofQTSxjMy8xeDKicih45f7UTEo77fucD36u4koZKQabrQ0dlFusbAGyoNEgtrTSHV7oxt5SrTYiISPweGD17CIieRRBhMRv0
3nL/LfIhGDz8O2To2XdVYx9eT6N/Cg+a+Ae4xCkP4xPKbg6CcIMPLlZ6ulzPoBU7avUuLA/DWM+TXRnpQ3N51E39tVaplUQ99f2tWAa6HoSXzHAwWa8PEYmB
BwnkxD+seB1WoLekQTo77OzezcCQ29Z/JvWVdtHuw0Q3zPvHyW/V4tr+wQqeE5Y112puD+DJ/YRpU9/Iw8TTyIPU+yrfwyS6QUekrd+S8TZyln0stHSQpp7X
BpnPIfEmYzyRd5g94LP2xlukK44Ph9H1ow7f8LF533+WbqBMHGeS413p3RogjgZCFebCXlLUd4W7rlTFuBSs5+IOZUNVV3jgvlm/qxaXFOm5kufoW++zY4qw
W6J6uK6hyvOu4o4vAqkU8oPOKm4ha0E8UkDlXAPH4+ND1Zrk1KXwnBhuKOYGFKq+PxyF+Hqgjnos+1fkUivECRwI+aJkHwp3/nkgLcXQqj9hghwlotojbxLp
C0eEKrlG1HsVJLNaS76ucrc8NpZLhGh9rn2lVSzLTgrSDmaTTvhNUaeCFtOiBqNJAaaB6yFRmfar1WpJoa+KQmvGyA6odIHzz6WrN2KIrDJNWMs5w2hZxPox
oNJ9xHJ6xwrMl52KdNylhrFg8gzpf7KeSjQOrgeRkhJL2ncNnHmoFkuqwApIUwWQytb5cJ1cb+muqMrlwo5BMIsdBtU4ijSFKxdTkdBql9CmCGVqdHmHNSnd
JIIOk4yA4XzA97siJcWAGQoIHGDGF/TFa4cZD7GTZR4ZMi0UfWityTMn/Bgz1tk0H06T6609Z8F56ooo2MkWR45Z5ELIccWisEzxaX67pWdvgIT4tcmo3jUf
8wPwuCW6lVSx3hW5+e2p+GNDl12CD8IdLvQ5NyhkV4p2zzZF0w3bhTT0k4CYiIpYwoQ31fy8ljgKWnc6o7qezkslv/74obqBi3HOL++HNA5ZGv0aIYab0v9Y
gZiPVC4PeahbdyEv49JJmk1rvhGYcMkUpscyp3wUjgc7Wao7GeBoRHFA2L3fqcSyLfNASZC/wA2FIG99KWssDVLN+TWX1Ba2XezU7PHpMdxPlbFaO15ZhdPv
HmRElz3IoxQYT+QbqACyZz6e4MptYyHq3gQPN46rnXFTdSN0Es3MWI3vzfDW4KQ4McOFyf2perv9ndq7w0OaKt/8DagrUZ2F47l3I3yHWtFVRnHPzjRyLmK5
K8IOWdM6Rw1lXfq9WR5GuYo7dz7PuLzMGl/ZOYR+4ZhCpbzbLV9mlFhXUhlnV8pbc4BXWR0v0io68ANOPaxdYBl1Vb9UyDf+YPggFWLVLdaODfXW+fCK/9YI
nl7tjhDapJ410MMDRWnNGoRm0EUoaxN0rHO70iUjMz5Ef/Dlyb09JQp44/ip3AR4Z7pd6N25J9zPN+Q9NfkZONYeKATFiqbgqTs5gFXKh1XkGr1Tz/Vq7K84
bB6LrYdrVxDbRJkk+HupdG6Vrtq/gVc/PiY3X4/pCw7tz5c7fFPAC3FQdz10e8Hmhg1adwGR/h4lfDr1OBjHKBVRObAi1uceH+uwr7/Z6PJlirctFwh3ewSY
oTsAmnDhYlS2oGHsjoCTbus7/Z+ueDq9ZEgiBp/Kw63McA2Oh726pVCk6q9o0mmiSbHw/vQgC+NgK2rn9Y1o3EtlxNR3UYWQWBr+kZpY8zMxwl3f0HnymUnI
jrF55wzEvwTwEqDCYtldyY2dOLjUILkJnJtULmn5fejbuFuxTep/nd8TivUPxkQ2MCJNJx2sIEJIRXnPABEkrcoFng1ECosu1mRf0Hc7XpqhHPP1Dqd4Lsf4
H/b+tLtxK1kTRr+/v0LK41YDlSAtKmfQSLadzqpyV3m4VlZVd8s6IkiCJJwgQAOgJJrk/e03nog9AYSUWWdYfda6r5dTBDb2PMSOOVKrtX5SeaVm0DVyxEc5
GOmnq5K2pS5yCKAuAY1aT2NS7ki0KDjhnn8LFW27pbCJlDZuIPvSVV/Uc1HyJPCU2P0sU1LzsRTURm9l5y31hXeajnINZHNzAOQpdfgQDihjFAx0le5EQa3H
R/PZGFzRGlls2aui9KzQO9q3jL97AtkPxnKpgqB4tCNoEtKOZKgCQ76a3wB1YDmHHcgJajMS4o9dyEmKRXwIUYc1Y1KICE3kptQzyfgxC04ZORbwSwc8De0F
ggmSLmPrQZCd8BZsfEj4Q3r8IcVVlrOqDk0cgbBcAcoYG4uxlkMgZ5/OQL3f8z2w39/Jj6fgv8EbZQy8vVPsuTDmTV4Csdf0Lwwdiv0+0txRJ10qqoios1nN
QHU3AoH1lcD6UsF6+kJJoaTwEDivjMDYT+waWJ90NOeOltxRsaFRGD5aT52OOum+wkfKUWkTQ60xF9XWYsO5JFaMXOobIjEcFVhyyAYxNLHuIORByv5HtC5V
Nse8S+4d2VW6ysYPLg4ima/GsK8ZWx6G5cS2GcfmTMBmNofFa9swqQMMN46lOZKx4AlETWGDTVlAbhoW261W62dnRE5KPu4w3jds2iitBLMox/Gum8e75uMd
O8c7G81yvgIrr8kr2dDCC3uARfJiXpoEYAJALr9RvBEzx6N2llAlTEdXdIKZzMLv4Nq/ZusMnY+m/XDALgYXDsvg3vaKVo3eph3Y+ug0CdMOJH3USNao+ai2
qUDIR2XoYrUbhRmlsJ8qR3koLTMpsy75hgvnjDKewlx/1Uw6p6Slk3QuuRZlQxZ403y9bb5uG68Ox6w8knUk4SXuZGq5KIN1Se048pV7N7/kOycEg/pHLTr5
LkvLkhEJv5jeJ3pfsmqoa3Oj9Lh1FpBc+701iX4PPKlKJ2w5bWkMAQKpIzeM9cdYGXPZk0MIlQjiEiVPk9rHIb8we2kcqtIDkXfRZKnPl4nOqCbReeNvquDF
cJbM401W6wTCxTwGRII2sGp9o/8VLw1hXfdA4pDhgvaPa30mgLcC3myZXmWnlErPrx+2jZrUBDscodK142xl5t3uKgM9mFlTLA5rw+1aMmIFN+lV6GrwfGuv
A1OdxYXo1H/L9J5jY5c6fQCZ4NDrhnXa2ipnZ3eNjDhOiqVYp0B8mfqbCPUX5DZJEYT2qJRpY1Rta7HG0H50ssYpnyZnftL06PO585lTLE5tyGFor8gn7n6R
PqpxBDUjkclb1RvprWvGZPkhxsSIluDvwoSlRvnalfRbk8gC0646mKdywhlb9khQZFBqAG51oGpU/qSJF+teBA6aaxpiLCgRLIhOPRG2uqvveAa0PrsdS9IY
RN4chHRO67K7AoWPzkKpdeirq8iuV+Uu55IzeX74UfOqpqmAbnVzR28brBvqyUevzQFhEtkUYcM9h3kwtB2y5P7IEvnYTWEHAd8YWeZ2+l1pt5iGQ9NUur9J
H1Eg69hU0gmHZ1RH7f3I05HzCAnpS7xatoZIGGoQO2o1dIpSnL+hcpHezlQ6Kh/cb3q36mKe39xqpg4mxx0aN7UbkUl5seLWDBI/dP1GiDU0OxVapQ0urbgU
mj9wQhmTF0srhllmd6qb4+9a0/UzplglQddGGGWhsbe051l429rYnhBsZs6dih3rjWeqoLfTe+fVnxUo8R5EMp+51B/eLVMCrCVzoAzhZ1aoUpCguTKOVpca
8pVpxGznRgXMUMQRakIfq905Op6xsAVOjImYqZNOipkTpwd+E/Qc91C4ibQPd8oM1rh3UHZqx2WiRAwkEkc83cXdsDpPmi0KrVyxUz/Y3tplBvdo/eiZpMI1
xAKPw33DGu/cVp99sGrWwXJOEJ8El0TBoZ/rRD4Xy0+dC2tkVclY6gd3vgUrrunM8aD/GWutwUt5a6vO9wYPmHGJPZawQzqnWBsBQ+8+yq2xVMOQaI+GG+ZP
r33o5ylzO400KpMpRmROzx86Z86Fq3fWO23fJJqHDRVUx1jhkQvaWRJlCiQvLSC6UKutdelPiAgYuvcjbU54JGCnB4BGqMZn7w7LlKkytVFuUjhlu02bpEyq
bxdLxaRKdZ/a3Aq9kRuBZar1Fev9/jZV+oo1xG7QjxVzQIchea87fynEabpaJbMUrtjKYJYk6zANinyahHFgDKjCIog3CwjJ/mcxCasA/IgwC8RkK9wcCJSz
67SUrliFuIjQUH7PR5doc+CHl4yTrINVsAhuglsMaKtEsYJ9eCsWsCskhHKI9kIoF7j6yp5PbuHAgGnhkcdn/BbTzFom0dt30gkpHOg6lTxvp1uzMjCRmFA6
F9Tpc0VxLZ20bATfcRdsX3mgjq0iXvB6lI3QiP4Ysn892GiJ7JP1fxeO+i4knGJ2VdOKDmnN167xnjTzLLi6uUZTN47ebwp7rTAtA6IuU30kVrTgPOXno8GX
52E6lDFjvgkh3Y7qp4OwFhHyJIKBKVy9cR/XyhQ4mJydTfra8HzqTbQRZrCGKkyilimmc2HO4bCOPO2+Czka9oeJ8tilO56wPbioCifRto14QLaaeTepH96k
4j+OqeoaTFVtxkPHet1XljtKp8XcM2ux2mOLB3aFc7vfe9tRLntCsV6BPecJS/FCcPhyKFyq0dAq2JU6O1tg3rAq8vUKmWmCb1LN59/SPQbOjCReXRNyGdxc
D3MgNli+mpaPCCylDeSuXxLI6otOgOq4w/+F6uk9HROGCuvaW9GzYzVb8E4rvHsQXeG9uAucCBFGixUsaC7kaMoKK21JARNrmSGeu8zHJnuu9Phb7nvAnro1
fmHWuJU3PP9u1ZikDQ5CUEOYCLELTYNei7AYUS8Fx2X9UYHofqi+0x4UJwhUgH8l65o/iCEvquIH9xM2bJQk9OjwYwRC0ubX4u6vYHTV4MoIy8Xz4HJH63wb
0fG5/9a4tBHZbm4d6NS9nsgHfbSjgBM70Gm479ppCKL56Fb96nEVDKtkfz5MrIekRPv9gnpGcj2kxpkmGoEtCaYnYxyHxvKVcDBlvUuVVAX6zF6KkFt3eM2j
xlbwk4bns0uDytjR5cze2bXcJLn1Onod1tcVdlKnQoYwZCtozBw5o1yrPN9V7427Ps2sBznIraZqNMbnnGUbpVYe7UCjcpQIc5cBt7Gq+2AG67CNnBo09Fer
4FTucN23TKamfVUrzaGuVrPJwf6AlLbhoy9lc7CGb6yk4RtLLm90B26xpFnbrtNj05yifjRaEkf1iBB6eLYUBe5dUpZF+ec4n8mtzmpxf8uXnDB7j4/fYZFm
G644rA6whqmhpvOuyGtCC/viU3G/vxxa6AubCfF3EMRsvkMUdlBF42Vdr6vwyy9vN8mvVb8oF19y+70ymSeUe5p8+S8ECOp0lfS+2OWHcdPAlsjffjLV9ikl
IZfGPSesOQnEl+KTQd1azgYV/3m16z8P1cCNZBIQYuOLSpMicUoY4HL3sUCF0laitS4CnrXBeXDFxa5FM8mQRu+ZKKYvJVXpsAc7loM9Kirr5iHIgoJ2Nc+G
ZqMkMTvpiWHDnPNzGbNHpiClzRHEcUQLs0orBo1FBo84QSE5LKJYxZa8L+L9Po6NpJR2ApzBMoqstR3FeB63lO39NNY2a9Ye1xCQ65jFVFESXyWxmt7e4Hp4
CvMQk/8COgZvkRn6NbH1SRFrt70uz1qRpvHTAVesF433Anx/mD32NH/79u0A+HQMsBOjASLY6djQQMXINNU9GNHuIZwnJ0LdsCzAMoCqQWAtb4Msbtjt4HWH
iYviWKZrFTsru4nNyqK/suEAbmMX3mq3keglXySgePXMsIUWEtIZlA/7m3S239fGbgZiA3zDZeTTPqnTnDBTO3ElodFQHRmVPcLo4iC39tNe7vjHCLCFzUcW
wTrOM5wRz9SQlD+cXI9Eo0U57W46TXLYExdkwZVh+pUpwI4MFdjJY4LQQy/uO85vRRkl9sNTSoYnuxRj/4p2COWmabuO4jCRrRIr1JggJPQKlWpf4l8TMlfW
Gpnjvdijv7VIHkxPYGIfuz4rcKmm7qVaqj0JmZ85zshPRy7l8zZM469KO7RYjy2JShpbfD10DNcdS/ULa3z9mtAOz7XFvji4B1rs3eYxaKC18r6dzpQPNnOQ
RrTKQOjxzWFB8BHVJoU1ulvHziasne7SLqzRXde+/rVjfn48AL7kqEH8Gw1ehIPndhTPG3b5F2Ama8RWzuunu9EofxB4Z8oQoJsxiFGQLfDMp/3e7s2zM54C
mcOlyrpoA8MbBxguDSCk7AnyipUdMI6bG75GvqODyBU5wPBrxiqXsUIqT2vGJfOmfKuMRP2VLv6yf0OXU7bxegOtWHuDDUrAKt6o3gcF0xhFlEixxgwqbb6N
2a1v42HS6/kVodnDG8C7wLQxMPhPcbBKDDfsx41+p+p3xr+Oi5FY+HPAbWLllbA5oDzazOgbAxrQWxV8VF63sNS6A0uFj2DoyxBZBHWMq8E1oQHp1cV1AMXl
Z9cWGlyGeB9CsRLnnX7iaKdu9zAONuKsO4wP4pASJsCX0HeEawyc3B11i/KleVXH4FbkyodzERTZTLil1pwkrIJVMUvnaVJW4ZTI9g68cRsf6TEyWwKyjIl1
OD4mbPmG++n47nUyiZfxsdFgAvYk+Ydi/3qT0feqZtdRqiIHK+eajA9yY7CrCg1t26YezaZjfnUd6NaM/wEtQMYyQm8EHcKzWc0preb0K3Nop3o1syi+ml4P
i1HW11MaFZSi5EONntJ2NJmcq8zLosrbHQJCPFurclD6LZsoQ29wUYK6ZMSLEN4NrcNrQrr6SUaF06BWmJd7VU/sNn630fP9bgPs8zadJRVtXrwpz1/m0Xwf
WictTqmW0Qur9MPjbO1y0OI2+y+623jaC+9iauwPpqPFlM6hwpx1EyFUepR7MD58QGSndKMLpu4g21Claqc51bRHpBWZxehXue3W5ALoR/BvtLa78WPtW778
kgUsithC44zJAzsUE5VYa9Jg74xve9X0Hv7dYzGKib3L2NGmvIsbUt4PeBXw6iBUv7Z46R9iTY9Z4ib+JL9ynhFIIGjAfMsC7MipbLzcDzJseTiChX9cqPev
Cxg3bni1ZmL7EXGQhXxqLJ/eERo43OCU3dyBqEsUzSSA0JzW00wXkHAa1hKKWRQpXKIoPgY/C7MDj4LfzGjnBXP0BAC99nw4dhCaRvy5N+kb7bZDpYKHgnbF
hRwR6yZlU/PPEb0gGC33dSZ35hyuzwhL4zvggIgBU5fBkyjmoIxYyhzEJCcy4l6ml2eWC7AGq5DnlKd6NHV4V2zeTu3Nggl4TzRsGs2mWid5Rdd5yAvEKwFW
E+4tt7COClKz/JnplAM6bHnTXP8cshXXvw7hL2v3/QLteoxuzYCDBtwjAi7c/VWkOORTqxmI/JvRRq6elR9mhIAgRsLKIfriprWNcloCShgO9lmyboxVx/0x
vResfsisYrB3QkWUlex0esiHMYYPZNDUQqKX0BbQTpwTRb/RFUtnJKV7Uor7jpy28Bo6NdSkI5qrdeiYvvEKbxiGuN6a9722XaILRNyZRnB/n1xb+aZAibpo
SDPywrhpuLllRdVShYOB/c6HJEvWhNMHqSTyuihX7zPgWvqZPbDTtBRODJTLv//pfZZg6REZQSCeoAONj0HhFvo+rpff/1V9ihrOlRvlG/mCqmjHpGHssdBj
X4DSrUcQwzCnJcxdzxyFQi12RbijJpISegHBKkwPhCwRSYjDIgF1aoLPSX2JSAUEtZoJvLsCm/h1Pl0WpaRCcdNNFR3wJIPkhhMIBaqW8Tr5Ix2BcBpMl2k2
o8sjzALw2yoIceg4RujJhQJIpVdI5ad1oRyQg+9Cy5IW3gYuHabw1NXcJZmLFaYezKZ46Bf+kKusrJQ0K6JdHq+ScKx3wThw9wQidlDnpklVueaPQRFUwTQQ
0LtbTcNNsJ6Gs2A9mYbzwM7wOvhtk5TbywRqIjQBq0Du9A90iYZL9fKuWGF9w0Ugd+kPYJXdHA5RFtxGNEy+XNfQ451tqa/p9J2euO2BsK2JhYIE1swE07Sc
nW04PpLkFjsR3Xf4IEDok8jZT9RWotsqzWJGlUkOViAi5gwzgmWwlhAQBQPM2wXt3rhAFI9CXkP+sKI9vMqg31qwGYtXmDT23pX20+rde/biNaXzWKuJ/8Bt
V2xX05Gube18n7W6AW8o6wTO8qFpvClEHcwXsZENpqJFYnXhOK33VYr1P+/MhEaAbzxgglDWH054wulKlG2uWiM8l52fHw5Dqsuw7SeQwsTiQUW5N7eOh5Is
WrIjGUKbVXWSMBTuOJMCwRomEnjwLHgC95JhEx4EMPlmp+z3MRzx0402S/PFNyVqJlo9sUYLh1uqZuKJ6RAGUGMAkGyoi3bHncOQjUca1T897mATmVlEdwn/
3TgOJ93pbLRcu/AkakAXdXXrHOZjsDRpX+tONODPorF3b6LFKKezN6HfMlxqjVDelDQ1hbe2e1S+qA253xf42N6l25HHHo2apy/YBjf6PBECyuG8eBLD6X7P
zjXo+8ScONqNwa2/GKk1AuhWDyqFIDkz4/SL8jclL0461V94AomyYGDlI159XCGQOS9ptYh0vQUrA17obDNnxE5+wO0ohDkLaGSCgi0I6OLLmkAA94C3zy2k
c4iMcqvjHOw2K0KPCRhKKt00B2U4vrPXQGGvgUpfE9PA2RN0O7hLTZBWXgFt+daY49ZYYwPMIWZHSIw1Noy7N5cg8bs3p8+IGN0SdAhxo8AvUOpN6cZBoTUt
JW2H4viSqTpYD3CpPizptGL4q+D0NG1vGvbaismYFsFyO4P0LWxaHagLBtc0u6lKJxmdYZon53KoWtfKNFD3TebeLxtqi4gLawUm5i1ynB1HouJnseyDyPuw
ZW/iryW1P4trRqI19D3h+EUnsk5jv3mUS8uLOC6oi+xaBxkkyU22jlsHnKbcq1vYhHgwP5QRLhKHFFYOTQyAmnkFAx2xbdIOCw6CV9fOraZ3Pi320r1osWNW
MlHTaMXd2+9X/XlaVjUvpLicda9a4WT5VA61rZXEtjGA/Z4uzhV1a0OnppKrZzUSoZhyn2WGwAOQypT2+ulps7Zh5dYHy4xqNMWsTQX5o/SV2UytmTwc+MQu
1XkGNt3CG7zWCBSsblXE3XRiOcXO0sW6KYuCbhqIPyEm9f2QxRIb9nE5wgNfsvZqDVWai4G2kEyHSp8X9gg5F63dWzKMnG/con2lcLIeTHyVF9dRwVpcpRcT
FATTk5DRhC35CrEqcciKLIlvk3cT1wvcqtBCrLvC0d4pcVOBEPAlqqUAhtGxNAqKHUMnuNNbxwe2hN30WUMAdRGcL+kCpsGZY2IkTrYRqNqLN85itS5yAidW
/cgkwRfehzJhLqwDqGsLqHPl1VMpOWD7a/6N6nJ99uwCrJy8r3RHzehNSkPktSwMH81FYV/yDJm+7uCRLs6rtGaVOuPy9rjrVB9Nc66nmVYCdnw52D4aRjVQ
5YvXTpw1xQoYWgU3uH9Nqz8zvCZgTDu1gVrRLhXuiLziGpUB9adZIWoL0ixVXjELLa8bI9H57GdIO6rqj3GWIcTYQ5n1d3dUbtZANhoBmj+enc3cjaCHezd1
KQTCUXAiqfM8VY7Ht8L4dTzaOvh2vASi4mOad9S9bSfOzo6bN3YpVG2tbQ0Ppi7Z58ec8+8bfD5Wh6s8oeySPn4OiMVISPlmHSaHhsHLTWGUOpmDamTVXnKs
c9BPZz+VyTy93+/Ht2P/6bg3fgomTkUbXz0Mrp8+Dd1Ibbc8efwxumplvqDMqCQ4D86vHUGACyqNC2vPy6NOVZZvVUwfZZvCYYH6buBJIXYnRbd92r2Fm7FW
FBAVkcS1G07BYOWscE7KbNqr9Dqs5Y61TpiwWu+E2DuFlxrnoL0YXADTUBKvGFy2n4UxCML8eBfZlLMz28uu3eY4sCwit8nnow3Rh862DUtcMVUUj5hJUgS7
lPCmUuORLJwoCZHM+rTQ8MV6OVKPu0MoT0RhZH3eTHSj1FAR/da7ITohuuHsaYhwV1vczoA+G+8WAv+JCUEKXRL+qoTG61MVeIseInBDL7H3gwXoFG91tb4W
PumW3unjjU4gSqNMJW3iwVHtR5+V45SFCkdzpURKW13Rry5EyA5hyv671JsDfb8Irgj3v3YceNbRAqg04WaURcKp7PdGIqUpaNoahoc32lLG0c3V/Dpc4c+E
XhGZrv9xNFeimhXt/I/C/fdn7FxjSkCmcJXXCCrllj1ZsF08MzudXLWPBqKr4jpAmzwd9I7ExggoA5HpcwKAPClz7fIKcFVmBN2Jaq25VmOiqaKqUW2FKebp
PaqpatUEJ2lD11mVzBN0Wh1i4zCswfHtDZDaZBFoAdwl436p11CQ4ERV8cQQNuIa3FA1bkP+AQFIaLMSoVDV382y5J26KwL+MAWHMXPTh4AQ7wqJ1JY0juhf
i3iWlMGd4pmqT2n1lyRZf53RvWdByQcFuNib2jgeNwQt7xsfZ62vieKwRVqSVorsYzaFcbrlCSvKpRbKBbaI34rZZez4sa6NNpgRsyovtnnFnq7Ar7SXu2RV
4ZWYUJYE/47ZCiLiYikYtIoqjzmerMUT6c/OatVVW4zLjYI3Be3TGK/jzWocYFRTjx3npcwxj41xhOOD3c6LxBt2NO+pZiI5oVkD+SC07YHs0qQlS0waKxtC
WJF7WhMgwTmjXHcp8xASV4tQO72KrSR/lPa1Q8HYD1OtGkNZxEUUOwv21KpB92CmHFhVazjtRddF9zh6q5SQsdGDtIpKmoPJCux0ecZjoZI3cDYhz3ic6mTk
yVQ6njfyTG0RASTPZb2AX2b9Mm24ZeaZ5P2FFUimynMkRrKqorG5I6pxsKxacsZ81qhr4bqnYdHKTeWtqoDZjvs9oR37/dKRetzoVYQehBHaptGSSMt3Gwl2
rNmwfMIUvzBamVBVM1o6xpFEe0sCYIpzgSJhPyJ4zBKP33yLciv5+23Fuka0LMwQR3RFSnFwHEnW6AZ8HY3yMHY29m3V9CiITtDmpYavuE1+Mh24dg73D60T
gUNApB9U6Arj7qrY7xdGMzWPirMzVmTm+RJ3eRCV05s40asi1m+mM8hO9sBEbenzu9Gng8JG88q/KkQfE1aFtVeOqpFyUYy4xn6on0KOTW00aMFURbLBth0n
jjn7eRoLvSdOnwgyfUfzKu7aaWa+OvdZ3ZavKdNXvx0i2+1ZDn3Eo+aboZb5Mj7yiuynbtBcOoWJmMUyT7lVoXNz5lEzeu1Q9zM/mtOS59TE3itpTo3iIaWz
3iGcaiA8LV3XBXBENFheG7MDng4r+vfYCUcKJWWLCast94hWrRZ20lBYagSFCRt75nxYW2V2CeEGgMtEwTV7HOzPc8EvSt7Ppf6EORhp6GW0gee5JDm+STye
LimAiNshcnXp9/zUdKEJOD4awfpqGfenABix1RUpPPNGd455pnzG3ZpGGzmmiNLaE5WDYEcpUFwKczoVnQGJ356bERC8fqKo8icsXcAEAFf6ji6Dn70/Cgf4
6huCtFnBTmjAL/TohAfpqHcRvnzuK8SbLafp3Bb9mymY6Kz4pbTQpo72WTb8Tlm5CBSkIhNC+djJWhXxePZ7gowsH6KXYRahHzwqD9FzbgjRGlXh+OaLXX0g
OsxDNORyNL6ZT8ZEfOGKgfe6EeJu4VpM2fcBQjaOXj4PofRn1O+7Nd6mVuPNxIPS4SBb4zvXS40+ZH2lxwfNoz7m61LeifYz34jiq8bUq8zRJHLvE2tEdjrb
MPA4tbR0uYHcx9L1pyjqUPa+4inytXbPF3QyytlIbYO/4X1lcBrFK7ysorb3GCEfdl+E7L7siyTjB6UJRPTTF+DwShqegi+EGc8JwlX9Iq7rUqXwY/AFpkOl
8GPwBagpSWC66gvpFlLcXlK+orCpeKG0ZVHVUnaKHq5S9Yan4IuCQ9xy5cUU18QXtNBTpRsnGecasYQaR1/U/WjnfAG++4d0+lFywVKnUnoNidJGCr5glRxk
eK8/QQ/kXaWJPCBBlxLmCS4VmDy/BMXIQllg/XeVeF3b3YTgTjzsH1PCxu6m9b3Y8yuqE6pHWINUyUHiIJ5CTv0OQSdhV0E7BDIVc72HU8W3q6/Or4GjfWF0
jbS7Xqs45ze9uJwMtKcVQEx223JyERq9Lp30PDSMQJ30LDQs1dpqLb1jHNr6kqRv0YC9uBpSL5UZ3ECc0sx4EaRuxo0Xt3M8C2I3R66rytsZnwe5yVjzkUaq
UlnMokuEFA1moh9lFFR5lWR7j9kfk97g4v0O3OVMoTTeLIKh8rSqvi+gQMRxHmfRzHXiyeKET3aR8szhiVjYUGI1bX1XBxsiUW3BOeaaPZqp3aWInR3vmNLd
RWmAjRUfjLX9Ca0NpnzkYZaVp4tSd6/kL6X9sjHKAcAoazFGpK3FQgU2Fxj4KXuoGYRebMqJlz3qnXQpcbtUN3Zyzh0s3Y1stzxvcjgNVVjy1DLL8qsK+Kh0
vDJbXs4fZOTvQJThARtIfkv1e1mph/TBCcd3bxoV7dWdUrM+fLE5zsW3bWt9UPDqwsaKi7OysW/tvaWAMvJjWBwSJOk788L7NLB+Ozuac4UvH6ouFwmap+Ay
PmvhbKm5JuCXzdhNwnhTJV/znvdluzuEvXt5zUTPzAZGryUkeq3YWBIJveFyaNrwq5lAUXJEf+tQ/LcyrzHR4Tno0mIkhxvF31oFma2hbO74RJ46ZkhTZTKk
tOFKJX5CEURrFL3pd3z1Ecox9ZpJhPGMJyD/zBGiU6NiF9EmXCX1sphVBHPlVqgCpQ3LglncqkYwOws3gaPJHc4DrW++Dlzl7XBl1M8XgeFuhDe0r+zbVhX5
NqnqstiGE12FmKiFSULZ+RNlplFstOkazITpYp0lZXivHj7AjQF9KROTwN5hKCml8cNI7F28pvWhhEs6rOVtUoITnmDAMeW4XxcVHcWERrxMyrTmrRJWSWCp
6pDu6VlaJiwrqcIsUdFMqnCTHCIO5EnYbDn1MjBoGAEprNQdqsSFWVBI2pfsSNYrWTdamfjSXrC0dK29MeZgrtxKdkFYogm7OEZm3jeEjzdaMr7YY1DFafQP
jx3qKO1kaYsqRQIOMxLpx/mQMpQNT6WTSwnihGyVyYZMB3/YFY5gyypWu8RYn0IRzeXo450dHsG1noITaC8xr1Fy4OFVzYFVfjz1oKiAOQ7klppqPGBJjyPl
7p66Nx0e+9U1EoGaEKdJDL4WLrODQ+yLf6idiAjc/PBCpJeJqGzCyb3mum348G1w3qbQ6vbSKpjjN4YLAPotWAftnVdVwQK/H4rgBr/vi2CLX7qGLvFLuGTJ
nqpmVZDyw7QKEn7IKpjc08OGkCN4MfQKRUUXScPuDPpHsq1nBAV3h2HRNFLuXjfw+XZ6ZZjTgmWp5RkiOXdJDyZ6VbOpwz3oFTmIcBrLlKl+v4ffKk37QYXY
OXBRhfALoiNmD15ERGOQacVWfQCjDJ5XKZUFVE4Yx6liVaUlFpE1LpNoM5UATk2/TJpRCz5JOkyjW+j/jRUxOWZHjPexVzIXAgLYUot/GXdwP8mbH4hx+UNz
m//7z0TIvqRc0+V0qu/nu9RT15fy06FtVBXe74ethJadQDxtc37LY4VrfFW7Q2wzXaZXLYANApJf2TOyQZnZBhxpiTkywyNG0OzIlt7pksPngZphohW6MV71
aCAT9UOnoT+l6g/HxXCmrnAuWSFKg90qvU9zOJxVbrfhf6w2yWmgKDPB7mK1guFOkr9PykVyWUMxakFoFnC7yJXDQnCnPDcFUxt7YhpV4WlqtMNPc1hrUypt
hikYLPZT6k5ONfWmdF4LUX7kt5ruHD+QuyJmVAxa+IET06KaWtNqFcfWjE0POcZ9hhByUzb2ZpRXtF0dcGgqQuuOxwI6NrXPxs907tnlqcCGsfHhMJ1epWDk
goWaEvlCf+CkVzkloD9YwPTasqDYRx7NBCMv2VThz2saPBHL/KCRmPnUojb07KJB4Wxq0JjZtIHH0KvGLcwXhcnQu0ZlzCeNsdi8CmWhBIuyoGTuVGsxH87W
eG1iKJTQQlFmUxcRoYE5iAi9CeLW9B2GFUgMzScBBNo2it1sE4epW8pqMmdzNlW+KsADNXzPg8EWM4MuNjui0Xa6GRmPpb9104Vi1sCgTwh7tvpENk6MJ34T
3cguYnsfuEZXzgdC+8PaxdS5/V3Dg0Qdud76hIXtcmcJkBC8veYrwlppHPNGZ80hJCPX7PrqWmP/rN9w7foKmLcLPrAmQd1wMbBuF3NojUbT4PZyEDL4Pe6u
25Iio9EOHpmcdlZTswI7AmPCcNMwL61+iLEHP8QLELVJSRO5YltSIkvaJGdIcKwbSNKHhlMNxd+/i8u8lYQzkNL7j4o7toM+qgCvq2v3hFCVzgnZmU1ahV0T
0ADpruUNw5njZIY6R8nKlBqBjBfTth31tGGBp8wdCTFnWVMQE4qD3yK6nbKqCt0TLpnruMnbwIfOwfOgtq34+tMgiy6DzbDTheCR7eBOTP3ERuyAqhyDJYDj
d7hGgDXR/RNUsBj1AxULzDGJYibASNwQctAk8UBvBCi4e0bK/49S3DslBJguI5jRZ8LXAKqd2dDxYtCnDTaFLTOPTk9hSuPVAEWwnFG/Mf+in+MiV8Ca2eny
2U1MuxJjScTVxayQhMdKKB5W1xtvnBrpTg2kq9QaHgoMAqPZwAHQ2ZkajhogBz6F2STRrFEBB+Pmpj8SdLn+pbRIQ/s912f7qwvj3Pzp01Gx318Sjc7ey08H
h3AnT+fUDq0B78Hbqebj1mJiPEsyNh0e7/c2pSdsG2CLeP3emHcnV2MM2ySMWTBKabxZO9Kn7XS78bey8dlKX/RuHB807rqDp+GsOw0SWrCsEMBa29U/0npp
loU1YAlBoeNSBppT94rWsmC5Rl2mK7bmzjUmrMwH8cHjYKhB0Rehp/JSinxz+DITjeVgGpVXVbRRcmH1rCTDw9MpYVd8QtSHqRIZB/SBsHBgZS/pGA+FD0uZ
no5/JLg4vhZOrFzOvNMwDeYJl5HVhVSJ4MipiXLTQPVTU5lqSqDPZPqAjtz0yN46H02mYd23sAxBEB2jg9Qy001QKZHESy9gCk+Adaq82p0uHSddiTHKUg0T
isjSb+ZVVPAKBIUj4Ll1XwC4NY3UCSa+AXSVFGYqFn3qBemSF+TmUamD1QQ4nY6YyICWnopQwYBfWJMe4mqMYhezBoNGFM5C9DYGSu0WL8DbcRScjlmAcFnB
TGPo8sj+vECoCD5/vBdGRFcTUbzOYvr2JZK++JK57yxhuTq/7tfFX4u7hPDCKvH8p5YhzbzdJJBNJ8+1q0n+TpM1O2Yw14HyXxUw1ReWtG/qJTtx1rxofaHC
S5aIuapABGCCY0PFUDhuG/Ug15+xYhFhztrlg6+Y871sctQWUFO8idivSHAbbFmKKp7irM6j5ufAP9XwNrrZeBtB7sDKnAXzYAXrHR8qi9ODIQrhTZEzW43z
UeLNg50eiB6YDAhMXPoqWoVUkzKfGE3DD0RI0XkSESutqhGs0s3+IWUWCayhom+8cqMdQt7iDGzPzhankTljSUN0TdS2q49+iCbDxG76s1fw38Hh6iE7xQXj
baP3U2/LMV4m0WLjTYJtIMEejHQ+Z0cU0PGTDOIjkPMEE/4Wyc9IfjQeKuVgoMC/dJtbxWvWoC4Lb+Lon09om00auTABk4DW8YaeHM9vU3Gzeq61f5uqDImr
ymC4LyIfmm2g+iCWO0ZZmh07KOEwTs5tL52PlQ6ZAopwUCVsBu2MTJMmgIgfptZ+ss3+kSDt7GdYxWgfV/U2wzUJv1tYAyiPEpjzwXRhpRpLBATvpy2LZoeU
UP79RI+4VCf3DURJNeu7laiuQUdZYJ1kTTt4dxdJKDitEXIadWtHWNFr09NU2eFoqgTOBwC+4aBEhCFwoBwOQ3R6OeWIRaY+DVOdOAZ1q7fCTBN9FifmoJpZ
hNLDlNyCTXZKsBQeCVk+52jN5Jm3E5CVKLsxgmHasCEkkrNUbsPqoWOIr4wnBJiozNAu0c8NKwfxdebkNLoBhDPQnzLgUHjoOe0TGLuK/qR8s/qZcl2L0Qpb
A3U2YuouVWzKjLk6GWN/LXcpdC3FCK3z9pFIjKVDWhRZm59zwi6R4yjNPLi0YLD2rfAt285Z5BqspApo9djzyhu4794OiKHDyVBOYemqwg90I4RTlKM07KBc
dLiYaRmsyuCGpoHWP1TKuAJ30zAOlCQ6csIAV1mDJ3lFnbyOmv0iRAQaduJgzfjkEc4FgxPCzxxPcIKT1VfT62A2TEVEPwMhRplGpzDAjC3Xc+aP8qvZdZSF
XqUgAb/hxhc0SHdiSkeHGyWMMsMaUQNQ4qGfKEMXz1lGENvwVnBFEAHTNZNe0CktrCOhQp9SmhGohEMmHE0zttCsAsIqr6GwKXJf/2A9WVm3CVlX1ONEqZoV
pw177g3irmnet1bTLI2/KaNsoXngEuFOQeo/qiYJZhR9qH/8MYZt5xayI4UX7hobETxGDqOXi7yqjKDMZ1m87JyDMGhJjxTbR3m/CQpP6xGWUArpT9lxISzt
Kz4ua2ZTHwrasnKvniYjnI+wuBpcsxYmbM7pcqFfAswC6+Fr0l6tEjs3y7oR6k3WgVBnWaiwiE6E+hiPFhJX4dFX10QyPoRMR6JGc0XDuo42xlp7KLg0NNqm
fR3KvvzPR63RR8yqUSpposf3hNzdJ6LOGPst0+P4yPS4xumL2ZHgLBMxJ+uOXFrxwUPyzSJRs8sF9W3AUs+S9YKiGRvPQSYxEnQ4P4TasxEWiLn+mHiwGs6l
z2m7z8b14dOnRmAAbWTaACIhrVnrkPczttY3RZElcQ4NJVSq7gd8kdAbcM4zx96RAcKPgjjAZd1Fp4JhCZUUwr5p30bzwMtEz8OeU9+sfK1cPs6jqyKYmsu3
uTJzP5g7XMvMVdtzlExOy0Q7VZ3zZcSdulHB4MY3hNnr5y+IPJ/QzR6sOaMjgLrZ+OEV8HH/Olg53o7E8MG6AKwVA+BrT6urrmkx5dn1xCMO+QZBeQiWbnXG
2gI6EW0JHxSPIA1uwv/UAEFMvIrPwrEWYVHg6HC5AJJ6RQCJ87JnJzBcFlkLB0TXcSEysaFBJecnvOXG7XaLxw6f2qfU1ZJhUcK6x6xtHNx2DZbrlyuemQWC
Ylgi6tmF9dNxM0xG3k3maU83CHhFe+gGurDs8mGZcTB5ZUxEVEwmMaSCbatphZaVipZKQc3FoOmL6FIQ04d7QM0mrMIKK73wRq6x3IdzptO6r7ZRwF1hI+Wo
Nv3xVIcAKnXotMFBxXJrAIbUxxxixzMJr8TMYljEHtwOwSRrxZBlm7mGSSxz00e19t9vICvc/DYTKcVFd3TIHL9kWg7eSKPeYFQa57MpfPTCg25oPAODHjAO
fh3Hum2n8scElCkGFYYh++FlKy3L9iFEmmFeouj0+uDqcUXG8w2fZEiy0kWuIt4pgsg4wOEscZ4XRNxT3b17TuW5S/Jpgclznx3B8bKGHxLt9D932CbUPZlN
6uCvxUR1Lx9ZR2PPLoLaOiELHc+nz57pL/TywuV+HF/NjpUuXNXoF61vD7nJEcgvO66pUjvnTK6HsWuBDVvRtrMMUI/Qe6+nS2RiZ/rOO03nswvx2on6otuN
+NINYhAK8F/jB7jFnSIEnXsXZ2fvxCcPcio96hyeH5t19waNqiW7qdiUTDetbDYXPSl/DsYfgi1XbnjIScYN63pdF/CZK1o/MogVZN36XoA04lu4KD1VL9qw
dlSHdwCpjjfDTFtz+4+cjYRNI5RxoaPrZwr3mfG2LLJZUlo/Ak7iUHe+u9NUk2PAe2R+74ZqcmnCEZVrpvhW3z3ZWL9ul6qmoN5YPw3sL6lMZu/zGuY6wR9b
Zl7zBWIb55tWcn2P5LKdPF0hOW0nV7A7C+INMNJi05JkfafijsfKlR9lSMQU+cq1mILpAefhwCiUKd5cGT5ab3AtfoJFsL+JBo4seKPi9Pi76eYpfLx+dU7A
fMOghlqDGzXwSqNGPMTNpmF/0DqJ0XTz9nxUbPb7e+XFH90LkCpVFxsLf22lf20ST6p2aur3hq8bJhpMoZ/doKa2yDdOkWaB2aYzZuTf4SrnOGrkfNOU++rz
WPMD7hw2pomYIyRuPjaRx5YnyQFIy4gXK1ghtUzmIRQm5wgaFtb8RHuAQDR0Xo/Nw1iTajx+ylZrov/LK79gIw+O7gFMm67OXRou46Ck2j9SvfPw9JSwbjdQ
PE+haNTm8gODLPF7EsQcxO2Po/NwoGh7A8un0c6ZH6hMaXsDPDfvuoBHdXa23kC2isEiEjO/KEuWcBEHrpGLEm8bTyFWpKy3jeZB8Zt2d6FftUMLeQdnVTmz
MVxTeU8y+VUOoySPuIVynsV/lJPwtZO9wi08fcdaJ+eOX8I4MJcALCzkHPzE85EGbQd80gmrmC6jB9Pe2tBWI2+78abAG2N4GsEWyyHmzxCofkrII8t17GW4
j9iT4+tw8FIfsdNCjhllM717i9vw7KWQL84FB88r+jiy4hL28DcNjO3hbYNdwnFPFfcCnIklvPAl8LsR8FHTOMFiY4hoCTCwBWGVmz7H6IcNo+G4dSFIQtjN
LLlndlzYGwzrt4TkFRuQm2Woe19aVoJzM/cuiH5hl27QWwGfHxYz0+mP67qCQLrgQ8ZQQBJ9RlGjJfatWNKAXw2TAzBU4c2mZtf0C1F1hIMV+h59YJvSW1bF
896X/Hsqrgu8XLv2hYcFriZaMhPkIEeMhaWDMNnw78XrEE5/fJiecdjb5yGf8YvQ2OC5AHEqINHBQpdNCMehf8XSj2YvzuzbVTWDSBnBv/h2sObKG4PSOWpr
a7WtcbLdfd9wyuacPRgQwZnx6G9eut/vYLVEpTefAVGESSDtZQxWMgYrmQErkOTNQeLEIyVNVJIWhjdEB8cBP12H/MOh4QQEJdqsrgmJkob1XWNEAimMd0EX
WrS8nbpgo+Vz0AUg8FFs3hxg4tCTzvTW2us/2H6jQiicwcuw2ONPE+aYq5hfjwDQsVdCBxo19CYZmIon/caSOhDaQdQsoLYYmQOuHU9FROtump6LHDDuOiky
GY3XosDBFcMG5ggAz2aGsZ565XMSsJVNN4IpujZNgikYhd8BmODdvBjwOz07K1kgtwmmynUSvPxt7Nn4O+7kkzGBxXNzyL7x8o3IApOGk4o/8/2t0CujbeeJ
oWypi9B2/cZ5c7wANA6y9rzu4AkTxbUasWhUQgt+oy1wEyUFo+oZEI9u8Te0fVVRaRMXO7ptInZJFmmaPmnSRQOYla6SVTFKQqyUU8d243puO3fFsKW2KVSu
TeVucby60NnNo8HLYctmHm6PJZ7rWHkgfPnCiqI0g1yFK5jKD9sSB9wZ+OEPGl/Orf+hXU6XoHFbejM8LXEbZaLjCB5XtIw5dsAzGFbDNWSsuE1iIUyZIugd
0M9F4MzSPhqcXzz3HQP8JbNMTfe5a4a/Uh+sz1PLdamDG4UgBOim4tBENqAwVfV85OUcIDW6+jtAHqEI0euhpcHZs5eDLzgcgb8Jl+WzVDMdeeOwwQMqfeV8
Qol2fXUnQqAsT4178ko9BurjtaOZnljJpe9clVfqmYrw77UtEbe04QMVeC4lQhBSTmi/yTXseAtKfXijgsrJyOqKwrdtmIap3vC5fjgt1FWPEqm2wADrdqxT
0aRvnehZO+2NERYKZ1NFansVsGRBOL73mwhqn8Hlhg7LOyEAg7sNMzHfbWDnH3zYBO83Qx05E0F66shzOZTaGbqI92FsKE/s5UUFIMlBRiDgi1HXKF398prD
loL/LW6JP2yimkjgm7//7f3Ndz9cfvj6h3fvby7ff/jw/ufLG/Ay0bsImqxOxsvLn1t5ylmkw4XNHNfK74z+5IeN8OEkRABUkNnTzc6kzOeU9GHDDPegnokK
37sNR8hoZZGgAI5V36wBztpM2+ciHQaksGXSmY1cC7hNd9Z7gwwKTlJa/AAsWakXTkrYNwlLiEs40iSEEM8p3E0bJ/jxqCvotFzxw8Q12uwUHiujxMgJDM83
3F0lPRSvdQRomd1W+tadTy5RfY2xZuTshIxt/SXUEySBsPVB7EDYlSGWnBKd5dfgCW8J42IkHmsFP0DwxUJ1r1lNU04LWwkFhUSrUGHcZrR6QK+1ibck57Sa
NMEgDKCcFM/Y6YgThhUfB7T2vgpXWEu4wpq7ZsMVsg/E8mexetL6mN74q9Me/fd2zMEhDeMriuUYc2ux8fRYzIQRz391cBLrukN6EjgS33imtTGWYnaqwzNV
5Xd5luaJ9Gfk9g0IUakfjZmh1eSKMg5sHnBnXHuhYtZS/dB7Rmrb72lF9WNaDjU3kDelCRTLhq6NoL4Be9fko1DNNO+L6LKZeBxw+R+wXnfs1qFcV80IAwCo
aVgYOOdO6YO5+1Xs36czX8k1tIMH8cogLhmUiWjNkEBZu8GB0e7gWhRtmgdc5RvpJ25QxU6Vxmluk9QzOX2la12rcFm5CIf0kiuhFademnDflxWHZVRW6Q1T
CpaC0WGXAgcovcl5dRhQM6Oy5Tqg5MARhNRuf4hXCY6T446SKmSPJDfsmxIL9Q+9w1Vg73LmMHvmZp+wzxQb2quM2sF0jKwPURRGshlP2aphBpg3+karseNW
Cb+Rc/GNjYsTeuXbZ6NceQ+yIVEZ9RQdAtMkwkwrPIoqV5QxdLwCxa3z7b6UWGHCUJtF42f9F/3nr8fBaqajRy1pMwhueJfms+JO4mnIc78uN1WdzOCemtVU
ljMfM0GllzMFTX8qqIdbb3y7ScbBTtL+/OH7v7IXj4Ny+LLjDixm0Yq2VPR2pQsjI6vZw9sJoZMcNjT88su7u7v+3TMOG3pxfn7+JYQ9wW3n98GbN6+/RMSO
LyVsxzjYmhHNiulGxwgZ6RcBzpNZtJ2dnW11T1S0D29cJ6t1xnG8gns6uMrDtxUm1n1J+oYNqLCAwhL2tRv20N7N2pMKCPShIraRhalG3veNxkOjMaRqSEXr
FqMftXv6w6V3M+Mo0460qyvXLefKjz4BZ04r8EzD40/WHyt3gD2ej5mkK/srwqfTdWZsYTnuPLRk08mGbtex/j4ObF44l3KdpNMcmUaRgBnCPdcMzeHmUmns
gSypuRItwE7Yh7qEKavZnkONo5ULd7Uil5HP8ewu/nPMe+C6gBdvNDah5QRe+thIU31UPBDlfLE5SXUg3pJ4K10qJgb3rEvxKYfr4zK5TYtNpbtV9wnnt37R
UzYHiOCHP3V7K9LBYWvXpkKS86zjxodKCeHhsbIpcMsPlfnqZEZV5EmJIxstZqKJxDtz/BX9vP1ilxy+wkF9O1YB4tSWHH+FJ/WdH8dhov0iUq1TGbeJuCfh
ItwqjFq16wtenEa6KT471aNrWx0v5xthWe2j154RG1L6qhgV7hTQVNuagk+sBd3eweXMjXvEFvVuSjGjlDs3pVpSyoeZjolTLYu7sWvniaMqhjQiaE6u3s2u
o1oiCzCy6rCWGGOlg1oTVSJ1sNANYPa9wsq00WijXrcOAgq7nCVXeT9RpQ/antQpZSMu5s0KSqrgtD6NTtl14Kgeee3OBNwZbL7SNAEnwezRHZ7zcGYlD11g
pu/UjYbpqjsEf6cH6GBQ7+0BBMWrkYOoHvEshuOcDgIRWFd3NKWntRBYc1ueZ3mntRAcf+VubQgKzJ53kNjQHubaGXB6MdUE31f6ImrfPLP0diymHQg6Q23M
W42YhGlVAbRxWCzbymg8DkV3PJ+bzQXx6Tz60huF/7of+r9Uf1CV0VP4pR0l+tbEiIVPkLJQhCUUStpwmorLLP4LzomjxwIGkw4sNhz7jhidGWjniLam5A/j
kL4rs6YhPC2NRtWcFX0AGBsKJIm25U10poQzNSy3gXViJtTwxqwdAFJI+0VMr4eFdtaHOlLUEW7mTFaeLkQZTlxrK8wIrpBV1sJhPqnxE7g0nmzLq3wuAW7z
pxGNHILG0qwSjMHKeR8hO73ceD4WTxMASc7VqTg2w3czxn8BjqlXYB1CFsSnPqZjrQYJj3uycXHIzM6W3aC88xS0+LTWp+kK8UDivP7CWfXKrLr1BK0ZGURN
ms+WSwTHiWDENmzbej1qrTAjHPFd53qPMNZCxZzJnbHpzRh4fSt3w19CF4mfzZXlhdHE06Z4bOfGNwm4SuLmBqdPdOpUZi4elcMSTlvLtiPQ6fyIV5dG0zmh
109Lvmg76krdsA/w5frgZCCMt/+pCYEKXS44+3QeXY3/kUw+pqAUvy9+p7+ranwdZHPmMhrybW61za2IPV78oNQyP7z/Xx++/vn918xoQ8JdOquX2qxymaSL
ZQ1HWAvWKgJMETXi2fwBnPvNl/d09X0cO8TS3EVdoks28tqVAhbtZuFidPhHuQl43ToGhLPO5sY48mWgvY76aq+0M0IXL9dMfSj3vktk4tvHq25XAHUkQM0b
5FesYFTmsArWc1cvQvsKNJiQnkEHtSR0JbduYrA9WkVGi5m04nrPjyOzXkPditi5qtilP/38459+fn95OWb9Jauk1rPuKTj0z48/ffjuxx9gHbtoYOXK19l+
T+NNlJeWNLKLoPQxxtNlMv04Ke7pOilyOPUMzcRw2NwUgl+pTEh0T9UGD7IEHrqmHcGGlHv8ZsQAdasopfbcjdNWaiKOzawkzLKW0uQRL3FoOMuCOIqGMpj4
BKLYcEEwUasFIg6JIeUFGSvO0TSFWnRB5BT8RsergHPMEoTAe39LK/7XlIhkWl0JDyZwdzl38Lskbfiwnj8QLye5Ws6vGdDTL0w2YCusQB3i+/iFmunSQMir
PKiuoyPPcoHy1u4BU1kxs+9mzgEqbhVkIgzcFxMxdqZuL2il6ZRfDa71uQsQ7XPQMuuEHa9azKvk6oLdD4bYdlLVMz+ccrQUZUFKlVwfOBzdiCcxZ1eRneA9
EU1r+PC8rStffqJvCVUiOu/Oc4Qc/OWrKAcfDHzelmG2cuRnvBM7uFux/k7HEgZsjhesGzp8+JMwy3Nlzsk7GlnXCWRgh6H2OqQkhQT/IDtp3iyOnxxb2t4y
dIDYkIQNsbFBXiB8lmALdymjRi8CFo8YBFN7VwrsDET34ODnB7ZPCyo/hF5GO9QZNq/s9M79y8vD4fVix1hKLqQbIJPQY9v/FFdVepvslfcX/4svg1v6+K+E
/Y8I3Xwoz3ZOZ3Ayj44iFAf3c57kLfuHncxtxGIU8QO7Afzgci76htNlXL4jIvbr2juHfdlgMJDoTiZ5IMnnreQL/+2bl0dpXw0ungXv5pFzkVlnFVGqqdNh
bWV0o+bcWuHe5eyaw3RCvjS6Yk8C5XV4xT9+/9cizb3xydhn3m/3PehpMWCYj1r3lvoS8I3Gz3zRM/pRBlPFFBJschTPVUTLkG27C/ZZ7wAh2iSediDaJ/Bp
Db8HfjCASyP59q/tb+d+eLyzWFZivIF++rZUPF7a9pdz5bMvl/gsMoZ1kmV8J+nCszJeLNhyQ9cGspNZdioh3tTFtChL0QaXauJ8hkuNVUAsWvTdH3/++vv3
OhO8wOjnjM7EUe4ffvrbB9Mq3U7tDAbL0hMwMOPoxLesB6/Wzf/d93/Sef/+3bfvf9Qv777+4e9fX+q3yx//9vO797YxjYWqiWR1ttNBKPN7EPY23HyMPIXV
sBmVaruJUlALpw4Gwi+8CslMvwpTkN73e4X6UeVBFTgFGWODhtIm4Viz3fI6KAeLWIxNyHI7eS5Sr8Ym/PG0Uu7xfbhqUU672aQKmKsfusbFud+RQ/B0SAe4
9UbEFerol1df9/7P9ZdyVSLfKRBjmjmeOPF9U2KsODqyBzeJ9Utyg1fhR5ZyFOcxgfGenk7cXJyi8viBnUFwOO7mUYOJjLm5sj5gHL8ohC7QPBkXsJCcRW9n
QGzBGXYd0c4lGpboUonGUUXoEm4vyyuZN9zKcdahk1nUD2xR+HAF1QkEg28SD/IheaJTv97AzkvJrNcWH8KlsMgh9nIS0zyt01gNy8GW8nXLi2+tFA2Fd8BW
QfQ+l6CiItQp15GSRDCzamU8xOyy+HcoDKNsmAeCGIbl4QDk3uUAS0RuhRIDXNGyXtVr2HMqjRLuqHWDcfVL+Ut+/eWCuQrNolRpPBZa4JEKUH6E8v8P5ozI
+oQy34HdoKwuIYvUIWVTHVJWNaMw3KHgpyM6qnG+SAgfk0UIahZctNceXnCoFQ9TrH0ewz6DEE8YdcGQnivU1Wl1AoXKN0tRIXgIUAWkCTYwBu03Dj4gSmz7
W5LPxsF7+0U1QymdPMrAWcijFdSkej0iig6a2JjtoTKg4pcgNp5hjpfXce5vF41DRXLjYI6POmarZBCn6J9DwwNfN5s0aG/GUjZjqocS02YsVHQRtQUKgGmz
ai6OW0Ve7PZch0MhFPPLfz3/ZaYgmOqhP8IpUc+GCJzKlHEULVgVu/UjFDVtmZ+LQiQ0/tDL6DahNSXsjmizbxUrc79vJF8u41lxh1I+QjOI0Yjic4pvAaOI
OS55zcHAMpyu1Ey7OuTcLYfShJeTIF1DuythbVfnsHfsFTWz+eEgqO+NBaBRHXRscYGAbVGssJMUBdBXvtcCCaug7kJfu23KMdXFmnna8sPOr7U4DMpVI+wj
pyt0lSnfd/CYx1gXtnH/Rln4SX+vyqAcweprpBExZE6vh0LQYoOmVvpbxZ46s81aRNTTTtWIPlRELAAqP3kW7fz6u1iD6wcPg0gwWotgWsu75QwPtGYsaN1x
DLvHxdFTBJW1C3F21sbfGQXhSOLGrb/S3VDB4X0dLzX9HRu4brkuGQwbwWLFoyicugITsZmOHZPAkpWo7AB9RCj5dYc7eZ3YMBF0NtVMsT9PcVns92tmwen+
xCoak9q5ms0Zf1UMYxtByHxnl0oRbd7CVwpQ1sN3opkz1bAwmz9KHC6MMrJWAAmbVeFgRlkWMRvlGfH+6pqjArztDZQCka225smD43+IpFS7tiUwGJGBDlzl
OyFZa4/7DpnRzp5Q1lI+1fu/kRrFhiN3gO7qcSG2TWyX6g1c80E+7ApVcflkI80C03BX1ITW0dV4WpfZOBhzuDf6jTP8XSV1PL4OpgTkwClQ0VvoyeFJEM0M
SaSSlCd99fKtjvQbUEfn8kmufg50P92UwHI+iBI+Gue4mVB+K7O/JNuAO6LS+BmJ1CuVRE9IQAdVCh6RlCVSbkw0al3kYyHrkr68UuPnwSqdzbLk0UyDoAR1
9GieiyC5p1tFy/artWyvnIYKv375gbozvmajTEPWQCsmyNbG7L3hZzYxin038DH2fTETrykQ7ClivW/DVMMNkvaG5Hl5oAP+NQ1x6yND3DKarq+g56pZeqUb
d8SGTFQ1HnwGhtEuqabhmP7ERHIGhG5PkxCa85t1OI7LsrjrbdZjmX31juexmkeVxC/jgO7lXCfhmVIYRQrHsA3guseHYLZueQdQ8wJn9B3zAj6mcqp95CzE
nnwGCNwzBRykS41ZjViLkZ0wj4l6G7Nkz+g5jpjrq7QJ1YRSEgcAU8HhnbYIBm7WbExPFJZvJxcXXDBfw5aIKRecqPDd/BDcz+hArYMVDb4Vf8xbr2nYHf6B
uihaqBUP877o8d4oByhakajUWkJpYBuPW3pAhasqM20pxWRG/2XWVnWZuzot64YWy8rRSAkXUVp26Z6EN7A02kYNXWtrpcY/hb5OK3mfRqd0ylrmMDpYLQw6
jQ9IOo7KCpR91tSsy/MuYQFsLIqnJnxuwyL8QhwwMrXZMpDV+Y9M2BleHKe2k7RVLlO27cqj6L77A3TB64eq0lJncWCQsaHVxjFOmsHwTYV5ylSYp3wTTgwL
TbyuSBinchMmSeeXlL6MRizDAhOvaHz8YzhPGra+RQBHTyqLtomYnQ1GaVc++vJytO784tGn54QecfB2IPeEH0PP+jhvUNb+YWOUxEb3sAVKRMgyh6owQYHg
lHDdjbGMUR91GYSe5syy/8Tpx0FFdA5yjoytthnvg9KDMX+EMDImLhtncwMtchYY5AxtLrkXzS5BKBGnCiIbkqTRpjYiVg1mToOQr0mjoWnpENSmPN8TV2xk
pa2rrqMbNxy7TGMjBw06pxp2MM/StlnAo6U3DGdtEF3gpEM/jlYcw5NZvymOVjwUBj+RB8H9UWUG1LcryqWiVEJ+5kOoVBPxlUQdu0O7yNHkKKuHFfIb2mSo
dYHiK6yGl7bL9mO9oZ1d66xewp4b8NfwFaGjLHbJopYNnaWbSbJI859Y8OUHm0S7iVM1Wq1tzky0gsoKzzixXWvexlmw0ZMzC9ZaFWjlnOila9m3EJO/G2Wg
NeMuR4XiN1B9q7OzVT/lgCrLs9cjyhI4cQTD5dngJZ2rxN0SMzkB6M897CCmPvcquDk72xr/2CkRsUIGI4xvgmoDa6OZYROsnLCLYAqv/MTl8orzpLOzmMuK
uT0sgaY4QmODy64kh0pQ+TQzwQ+8dbTqF/nfoZP5jdVho3onG29N3Uz8Q7vjjq6bhHs6uY263IF7cFGbsACt4ffGZ121U3jDKStIs2YHD6FqhrejRUPvbOaH
C9gc24wIDHdVbyDOxHGZiashD6PAQqmBfK8cP+/3t/v9DcaSCWW9doYV3J6dLZQy2+x4dRQRDb3PCv/cI6SOTg6ufcKO0R6LpYo8JfvOaQYwdlxJKlZKsiH0
SLlDhdNIbS4qMYxzxyyUr2obv4ktcYaVnJzabKO6ad2b6lCRODhZF0yIzl3EmIDzMLPWcJlGjKdRcpVdRxWbVtKTH96oh+FWfOdNmxUDKG8a7bl+5S2QD3bW
/jc7MuPdyFnlGznbR47NIR1C3obryPHrvdK+dvGyVPpwl5mEhw68ZXvfC+tDNv4SpjjYIzPeFbC5yfW+l3xjZmVLdbQV4Xbg9AhfAbOvjXcYl6raTQnWOovO
2ftEsFE4kre2+rsMgYwyr9KcWbv60cjhqktLJWdnc28qrp5H77xjI+gNLRNW4158YRFSEtJcbWUTTeUgNL7zxGVvz5m3kNGk+3fUAKHg9to+4S+EAq6NMeRK
G0PG6I0ShSowJBaRVHd29lxlEDFosFYqjSut2og8r62rL9fg+zO9/xIyvEZkkSpagfzx0LlC6S6b2ILoQ8mHgXWMD9mZklEb3KN2cA9MsIt7YApOaagGSWpM
kOduOtlGgFEzB0AtH9l+itEGiAQc413r/Lont6KJqCxJW7knt4IDyBo/m2hKh26/f5/BB8YsEt8ZOmgu/MTBJUcGj6OuF6o3r/3R2tv4YU7HHTeuuvD0cQfa
dwjujuGl0sJUT5cGZhaiMooLjUMeeIXoiGI1EHeoRmhsBZcdDcBCa5Ky79Wi5XuPCB4UI+gCn6ZY6+nZWeFeoFL5lJeaJtRembl801dmreUHWg8Lw5s7eIcA
TxfzUCBNkJ0p6/XOjX8rTleonHxzwN76COytmh4blgB/S4YZ2SjTVrxLQkWsuxwPNyMjkiV8j/PhSRpo7xUits+dnvvhGv5I1kQvEDT5THJM+SvHGZfHkdcF
aLD9VUsE2VjQe2oVAHG7xcbFFfsdUx5T/HCrqRq3q4dg/RA+27zwosrMSO1s4BeDi1EK49G+Do6kqTKQTMsmSkspCwURYfiWdBw62W2OX4joAS0TwSlTqJjU
/QdcUNBhu98Q9b7bpLPwcvP0aaBdVDOBWlpP1Y1Qrxz6WSC2cbGjplQ5AxIHePysolvwM/zhSW5MGpsrVjVbmShP/PxRPPpLRWJB6L78ZL9al/+6nMTDwYgf
CI6Tmg9Et8wkK36vxuPgPIBYxY1zy4DGCQ3QDMijPSLpkDy6Ezb0wCYTXSvXqXJ4P7WJamASAMOpwHgUvmyGGigboQXZ98alhCm4VK5cLlWMg0tl9nkZcEDv
SzeKgXppuEiybqDM43fUI1i0CDZNb+eBNu1VbpZcp3aIj5RWChmWFxMURV6/deKDUcJkqpwzKau7lfyqn8lGbR/1Y5LVwyxWfVCrVC/0g6ovUb+VdNZoxsU4
jNHuJoyJnuPA5RE2Ae/pGJ4CaTGi7VSF3eMmWMbKHIhpwu4ERZcqZRz7TnkuqPiQy25JyqisscGI0qCRFkR0GatokZVATl8SIUpkRkmJlO8G9wNVjhgqRs+1
0qBKAjMME7FQD5TX04aHlqgEP0GEHDcJ1ejcGARNFsmRx9XagSItl4AdQKXDLt/xVINw1ZoAbjgrsrfNFEEHsyhu+BgX3ixw7f2+dmMxGHf/gktP30aCCk7P
2OWH+3kK7FAb2Y4SHLqCoH94elrI538rKpebQA515hUIz6oCCGRB7gQQaIRqgF4wxxQ/pRGdVtoJrD86PWeV4wJ6V+XoFOb8jZ5aaZ+yrJCwEY4bybLpRtLf
WVqmbuyEpuee20R5ydUirJJN2Ggxyr5AZ0+7yf2s+lQwK9hJ3jx8RXmaA9c3UEG2Ed8ZNR9wOt3mjqnU3QOPVkM1+3c6aHvOLiIUDw/9u5VrsmCfM3qKrFqo
5s2LgJuuHeVV9TW8/LOOTMM17kSIjjBDZLChcsEaPX8dqA/WbQwrp29o6mbDy0wM0IJ61NmxsI6mINtmkCsE3kxTiOyZl1V0HqQIZ9AfA8NE2lCmSvOIg+AQ
rWmcjw7NUzQPtt6KUJe1t9J49goqpDX9BMxHB2OaujlHNzfG51COJubsQbVk0oAvp0e6q2kJQ0e4HVauW0RgHICRWKmLiU//jqA8QPxGr/pMkIm5IBxrAJFV
9K5QsmozxezvGK7JTlfMHJzCxd5DjKSCaITazl0Apajab24JPWsyo2kNcKkTebaUl5MViEulAvjn7Qzx/UbtBAG1tN7qGO3mfFvM2Xf/Mq6syovn62SJKslI
6yVITm8daB2zkX5gDC7U8Si0CL7Rc80CKYQx7KxygctA4jfTMm2wph1zpw+mgY9Du6aYxoRX1HMR2osXL8HjP6NFmqkAIrQ4R25fKBurSMXcPv0yymNhARxs
11EeiSDpcBi6zmmGinxUfqnZtcSa1sgfNhzWGD0kgWJ0AMtNLhc3bcVNxCdfUr+bf5uW9VZ/HG76KULZwZs1FU9nARGd0JHfZHBsQhMwjYnotHuIIMOBznbk
Gvs7l2dXuLdhouFkIEbiIhQ7Vot2/f4J8hYrWOiQahx1N6iibz2aR8TfaMUL0WEWvHK/L96eC2WLe1HiaOsrMDd97LwISwTs+yo3jius7ocW4h4HCWnTwjMh
giWIOXagh3vBn0Gzgj7A+pJ+ohm6fO5w8DnwARRKYFgwzTxWGMYeZCtfuaAeqETdwDsn6AvTrBpylmaAsQRcx2WyYY/T7MWJ0TpfVD827DYe6dMROzu7iq+N
cuB+j3mwUeRghUnfdXdj7SpH+aA3Ptpj4cdCy7BqR32opU34mfVUAY71ICMjyLfKjTuXcaXcwjCSoBwGsYfPLQ/dygUoCe5ogg1HJYMLmkOw7eTC0uyqCzMT
9TtTx4aZB1aYcR7MHIZUk5Fgc63AM4A+lOLdrVkeuJsQ/Abzpim/UdcqZwPI2H14JNdhdfZ6RBANUpCk9jIBd9gTGbhjeUCALMTn0Qp/OlsMdUEOd06VvZai
4IystHylXYjm7sMDTIBkv4/uE0gs6ccAJDk/NIGaK0YzBx8k/VWaeyyfmUcSyGo4/2o2nFveYX01p+0EZjeemNnNDwTpE/rFYmvulBFZZW83I1ZEk2GB5JgR
MnMkLqNUqN49MBLp+3mz08boC6FENj3RYBtmX0V0A9Df+dDyPDPw+Grw6lX3M939THb/HM5oN76/xc/xMJywU+D+Hx5uaSZMxQcmSreUSUvZ4y3Ner1g3uth
B2ZvZ8Jsptb0hTh/OsAsfLVhX3ZgsJVmCqhL6vp9aNQB5HO23QDDMlpo2du5b8Y49KHtgDnUCg+U18LGdURYE/1b8lXIUXsARKKV9COzhmIPLkBiOWFnZ0sJ
nYIkmidGahfBDS3+bTTvrWjME8gHCMs4h3xaDCpuFTOUNm721S23WbNoRkVki9YyksxlhGNTYEVu3ka3GKJxLy5jYwrH9MvfREsOLlSK2o4x9V/QQBcY6ILq
BjWWXC16K2jvnENLE+TN1eKarrpNtFCBaTYmyNPIbTZE2Q3KZjTKzdsoIRCXRJtwAoRkyzVtro+3THBDLQv2nyfRZHRkVmkMJeF2Afq5Log1lCUGI3fs1F6u
Uw6bxxcmFOGEQUAXbm5dyweIYvwV3acInxIRdqrdMQ/11cvHRdQ4bTlW4PSrKH5avH1L63mFaFtUzyiOqqeDsIiq4fQrpMbXfKWCKetxE5REzdJYcLuV0GLk
6nXVaIVzDONe7+350Od8BQKc4O43AQBptv2Q4KIsYu5Akyy6pf5lb7Gbej29e1dPM9wxuP7m+HlKQ19H9EMHcK7JmrlPh1C2Hk3XSJ1BwOy1C+gniLHyFV3Z
iGSc0465Hl0KaF/DS9aCWoVo8tLAwxijwjZUcWGYeGEcfOpK8R1n6i3dHZHqn730L1lEr9FDQ1dwI1Z0JYoy1ptvH8pf3lGml8/9qXxSYLu2X6eQnfi70quE
wG9qGW5cLUPq0wbzqupHYCzlwZc1id0a042fq9YcJ6DQrSRMHyIqifYLm/JzP3Pl5afV1bq4Hun+hF7WELFXkBHIp0ARGpkSilcQCVpscMe+XggRJowo3v6V
X4ognlNWeSFyElSsIufAenP4jaOU6gt1U4dg5oakrqAegkrYzOVUujx0U8/OOI0Z083hJaONB1vJSowBOOICkVMe9AaHxaigDxvcvTMby8104p29eAFcU4t4
iTpYHGjuGdTCHPfY0yMpTebsu43DYZuJ0HruumBeB/AgDKyMt6fH4Xsu6FRAQ0vppTEey658K+OegLHHe4xIyWaFEMrZz+9aS4Z56hlprKEFDTOfuu+wzK/W
xkg42ADDAzsBqzUzzGCrTc/o0zLaYIvNg0Ukfi6DG/QbBmY3EZzut9gmsuZC+d+IIHNDR/B94wiKipy+cjaCkTonb6M8BnE2hW0uXR2N2gjkJeeYW3munVGK
4qY5oDCohVPbzNEhxPn5I1HOgLF8qEeMiaKABLcN+UD9EV+fvX5OOxNxHEHBMbI7lVNTnp3dcRgzUYRZ6eVSCzLsmCcbmny/X+73t44A+MadtfZ4N7nRSoH2
iieBRMWdHfbzXaItEXVIZuhaabWx0gWZzBwu2NnFHznEIhxVEK6fNCZcqaYQ9Nnds3NUdmfhHL+4bwFA881rOMyoomK0KNh5IF2+PNJitGZviKrJMGXXRf9M
Awe2giLQ0IyR1KrDd4BX4gKv+hDFhBlUYL4JhwE9IVy0HmHbTdGpUvNhAVCCD0lT0Vpp3z2meve+xePfQVxSKmlbyuK32EjqCghVqmBF8CUOM4CHDyyap7/C
C5yxQ5qUTQvgt2DkxSb6EJRzi0AxqkMdoV4vuGEy2KRGAbDkaA/CSHYoDFUFxx0Yzr4TNooVO3gZMBcLg0zqIzgaxE1doiKKh4Xl5yPmKKPXxbVREjgEda3d
Sbh8KyNIgA7y8R2uItM5W4AgifGqY+AJ2D2KP1VjpdRVC3gJRmvOLsGucgdVGq2gvw7NzdpZw5ZZNEgbOjet7Z7zwVLIro5IpuzFcqAStHhzeLxiJchN7Ckm
RU20s3lpeANG7sHh4CsLMSPWvuFVPTt7B/m+vKjbgWN0Ewzbmg/i+lJW3GSRP2BRSqYoOUDvV7/q3gsbQs/9yF0HkVRDK6WOdutwi038LqFdfJkEZXhHT3W4
pL9Ton+D9TTc0t/JNHwX5GFdB0VIDb4P0lrN307LnetgKczc8L3Sqf96vQ679AytXn+t4rWIX2LcfBKDBH6FjZuf01vthZWzKkYh+yJPTRhWWim4BbmWyEDT
qISMPtrdYLDL6dOnwY0VtNXBjeAJOVLzOk5zLTjnd0hXyuBGm1zKl1vAJwLE61mwAMVR5PN04ZkhlX1JYQeZ+itRNodgw2p+/X7fjj9lkypmVyUcCrfPbdHg
Rl4KxzfiA0Ul0sXFpX0OsAI8w2QxnxASJ+CArI75RKlDtBorHQ7IpFN1bCsqaeam6SYYfgWttB7GHpBQhK3Eg5XgHxe3wn2neCNR2T96oDsqsRAstM+eaf9m
mnAElv3+G88RwJ3Ejg5GRPCZY2KNKqUNza8wJ6sM6pR4MTscYQ9FASrWK0/EYIrAOpvkhuq8uYmmwWbmxXaQ0B8qcuMS0d+ZuIy0uirV3wGC36XUyrRvtk6A
aEdK4Ow26Su7oBM30e0DlGZEy6IxpaXRvVCzSYd4k8P1l5oKS0wvpsPFNJoywDLWORY+0beaaDcTUORw8OgEv6ehYljefO37fXOKxV4Hpv6IC8OxhUyMPk4z
DhVKiRJknDC2PbeGiRhQuugqYi/a0zlE6FUY4xsX4X3tNBiSR/MSlVbJEv4AAfw+iCrcgB32uQqW47G288+9EshiKzpn0rCv/vuflNmP6qW4pbFhPsQVsrG4
HuvK4LDEraiRT9eldPIP8Hhh3Fq7pVR+HsORz5rb3jQr4o/wO9nyWQMVlt5tj3YPc7ehYhHUB8JJ11icL//1Ku79ft57c/3UG4U98+L/4QttxU7YNAJpij+r
L3+ZPb26/1/X9LNnbx0jFLlWL3tK/nLhj0ZXxtlOb+w3PVg5Hrm0WS3l3rlRVZZlcXfyviwRX/Aq20xpX1+HJykdCJz4k7Q6KZPfNgQrZid3yyTnLydw4opP
BFZnxrpNXLsu1+wbOP09CS+eByz+Yc9AmuXy9ny0i7OUugfHzOFOeZO/oXvifpXlVfiog2z2MYOKxb8Mnm7T5O6b4j4cn5+cn1w8p//HwTzNMu32tKrL4mMS
jpVR6LsiK8px8ESSe1zhk/DCJMAR/zRePwnHJR2q2bjxAdNsvhyC23XUsqJT+ErTQDrx7bbNrVVv06torryKfvlL9fRL32dsQm4Y7YIMl8y1davk2Exv165n
e7myncAivPRwtmbsg2LjX5CWrBqN2NoRNv3sgBTqdmL8DV93PEOj0c1anthgX3+TVeCP8sjW12p5R8qdAIwVnUBExqZZuz7g6CjGrcBY9mAPzpTHvLvpXsHY
xb396MrJwCmH8TUU2iiHaK5aZ1Ej7aiVZkv3RQXvlooRGlVdy0pT7R3KJnJzjW4Z5tJlSQ+q1THaqQJOZgmDbI5/6Dm6Grv7aiw6N/14UhUZzfalzazX4ge2
Hvc2/h/U04MT73+pctQqR32UYyg5iPz4I3zNJIKybSLr95mhaLCj/it9QjoRZUpIyc3aJ0A320wTj3bLVY3wHdFbxLpGmKAoB2UNd31UcjzlI5SynxqIj+nt
7GxHOdXgx/51qNIPXAD9Vflpq0r/fVVEJopLIDlAmnYepROlFsnpVCODPq6HH6WMqskpJCm6lNuSPB8CO5CeqXSD2jJVSPksuyZqkzMrCIQUBkJf7NID/YkP
vFvYdP/rwWALEbVsLK4lLtO4t0xnsyTnknCoNAZA5I6bE1qZibZJh0D8weszo9wkEvJ2LQwK+ppfTmOYxcqekyZvGQPoiTYCN0r5epVk7KnFQ/PpIUwNkje6
gqu8mE4Z/V4f/GuJRLTWZKc+26cm7tZ+b8zOHWcR4qQLsFDtPet3BOylu1y7kFX+R8SKtulalSeNfXexdXXhuEhL64yNEaDqpuQwRrnO6KQFl9Yfk4IjuNAq
ODA/Aubwh4IwPdFbBVMNrlArd541Y7yH4I7KyvVHsFNdnXTtPcFzDyv1hMgcvISl8oAOkoNvSrkhR6NcQJ26N/UNeUWYeQf0CNPgiU7uNW+yOGivfVgET47X
+UlYBQ7wCqftKzGTzmzUnTuLNvrSndMjn+5wjc2yOgQ7UdJdahvLHRddqFw3jYZuo4vOIW05jFK77yzAU2E1ESDvEN3H3uWaYRHhn+/WTLJsfViP0gtkJhNf
+0RStjKMdd5HS+2WatQnqvUqKBPYeF5dX0d0Q5bBTg2J4Kke8mi0GY0WZtjqtTFro1E2Gt12DqhOjoeTJ4G5nmhAgQMawvs1VNzsKQ9XRl8PYVoEdFOncRmm
cva9KzolANRz5Toe63GPnXTt4gcfBAMA6qcwgKPreCQIImgDpf+Z6FVly1lq4G7NF4fscHjDN9H0RjYGnU46aIUvBhbv1xH1Qfn+n8SzRdITh4dNRPHqaryG
4Wywm4Xj75/1X784ed1/eRE/P3l+AsA6OHnef/W6R39endi0l/1XeGxmUn9M2rlkMwmqkkamHmV54dbU62ruHNlejjnU6Hjw+uL5xWJ8uA7crq8GL0/e9F70
X5zQv7++PhlcqOz3xTyvfqXs1/aEE1Qu4fhnNr6GT6KVO1NJlj06RYPz/sXL1ycXg/ji5IL7d37yrP/8JfVVtXh7dzup37Q7SHN78fLiZPCi/+zi5dcDnp9z
Hvng1XLwMrYpNGm9Qf/lq2fvBm/6zyn9Wf/Ni5cnAwyq//zNGzy9/vrlyUuV/+XJ6ynVg09U7vlgQFNABXoX/VfPXp+8Qnt66gaLN7cp5gJH2R02nRgiO+Oy
N4u31aPjp6HfPtP1pUVS5UcjpaWweYo6e/b8leRh35nBjggH+rrlv3LsaVHH+szzc0l59AouB0U6OZ7OkzdL5JSOrDczqrqdh2bs2bJ/PtC5qsnty+fH3b1o
ZtuebzZ13TWqRra7dH2+yLrafOXkWj+bLF6lnW02s12sz190tulm+y17/etsphYwby5ghcv48Z178uLvZum2L57/lhw3+NzJs3qZVh1df0Gb/7b3LH528kx2
YI92olnvbLJ+sfz1uNTrk2e3erkuiixbzrvyvPiz3qtvXqer8vgUXdDEDf6st8YgW/0aJ12Z3twOzs0JHfTo6c/P3ffexd/f6ErKbPv62VElL50OT6vi/tVC
zXvZmPdPwtQLnFA6tK+y3oveC93mYjW/mKoK01aFtyWhDuJG5+F6V6gUQOBlT0/Zb+UmrzJVadyoNC2n2YMXgHxFnC06dQCc0638lvSjodpgtUAEjH8X2OX2
e6ozFwx8i0Y3i/X2uHsKamhI8dyBFPRMXX7NwMRCjXJrgcfg1a/bJD5aXIK6L6cELXG3XPT6b3hDPJ+eIwlvJ/S+HJxPOQftmv4b+qPr/D29f7OZq3muGgNY
bx4/glTJ+a3dvcvBx0UXbLgweepNdf5sdZznVaOiMp++mXZmsnkGdZlVx0eFlmxp8tSv56/zrjyvTJ5XRZK+vO/IY7PE1WyZnB9nOW+09dvr1a93nZlsTYP5
ev4x68rk5Cle1+XxCjcm6Pki//V81ZXHzk/6fLvctO+p57y1ntt76qWz+14276nB7WQ7O7rpzOZUNTgXndqxGrj//uY+3RRqW03dbUU4Sbqu0uqfPLp68INl
milo28z/pjP/4O7X7HXakf9Fd/b19PfX09ZJXxVl0lsWZfo7uPwZH/XMHRKEs48elecnF3QiDVo0OOk/7/Ut2jM4IURkiguIriMgOc+enVz8dsHI2PnLV8hq
i9J+eY77wKT0+s8bdeGeJXhA1RGMvui97l3EBr/qEazov7gwqMavcbn5Ta3Sxh1Sms+L/1DgyljCy9vec51rVqfzTVeu1w6OkLyZFOkz1cGZ20H63FMc1sfu
q/6L10A7CJN8/rXFcakrr/uvL17/nTBfi6vS0/KZ+94j1GDgrBolLAefytAfvLpw0GkgsbTY1I2s/xpP9Cd+SXcM/gk98Lz3/HeD1b2sX9Vd25uyy3S/wgPN
N36ET93kTAs+d558XOs7fu7OG4ekeewqJpT7JTYJ3R4vYroK9Q6lcbyg/fhi8LVNJJz+BaEwdFsCoX9mELsX5/O749v1Gc06aj1p1Nzjmnutmp8jG63eX6kv
ejNU97+t6iNMa0XoyAsHcRhsFx+XazX0dWPo7Lu8p+f1sW1DQ7uI3xBSIqv6sn8xeEMdfWEaefZ7nM1acELVL7jAqtnyolfAy/Rj8459evKi98LFrCa/phfL
4ysD3fuzRvlm+WD15uIoE13ygz+/aKGJzjtjBeY0bubPykpN2tLt+qrI0xr76nFM5uL8CJO50GSRe688f52+fDGQzkIigntlwLfH/YXcQlt6vaAl317IrzoX
tx+T5VExgB4udyHlBq9a5W7vBr+tVmpcC3dcxbSOF4Sa3j++KC8IIyToaabp9+VtebweAmWIridq2JlgJpAHF39/3X/5+rUz88jO1O3z7Dk+9fivU5ILnFws
X/ZfXjiYvgAThiVc4qRdjmgFLnrbKtiTDnKLPaeok8NU/efXXV+4Bg2lLmbPXi8WHQeRkXiNAZxP0t/mrSNy31Pzzmfkxl2QdZJP0+wTx5KA63OCnK/pdBow
TKDjDc0n/r7667P+6+e4aJDRQmHqff/1s4yG8uwCsOXZi4u4/6L/QjMpXl48o38XGb4841wOBKeSdMW+eWVgdPx6U22OwRuA1/MTc6JWH1/9rhGg28ZAs83j
XAlAvuXAVBRvq/Nl10X54tZkql6+eZMlqrWt21qZzMukWvamd48zyyzAw0Z606NncLPeCEvL8Mku6M9faQ41BnH7ZvnidtoFoZ7dvlhaQPbbq7o47wZktlk0
2m4W3LLnPW6W+qg317NNOs+edfErXv6ZGtatTm9fvnqtZmXSmJUCHiB608+fFWy241lhZp6alWdmUgbPXrxKnnVweTAnpnP3y99ex6pz927nqmmc9wTKPdq3
V0fg3BAt8ats8HsXDfVseeGWcWiG579Nty+KziV6dXvRZD8se7rUy9u78v51FzFydPncmkJp8dv097KjEPa9RiMnr+5eXGj+3mVjfpK4nC4fhdvU6wuwX589
5z96yp//+qr8tQu7GihUdsColV7H58mvb15tVBfeNbtQ3ib/1KX42rkTLzqp+3zx8e7X3xok1yfqwfHvqChNpr+lb44uy5dyV75k7HorCbgszeX28vfFs4tP
FwOjEuUMwzL//e71ViMPd81pqus0XzwO7t70X74CUB48exlf0GKd8B+NBr58gdPXTAdd9GxAeF//DRh4rTL0+IwKnoOIahVDwdfPBu0ivYeL9B5pqfdA71Dm
otddBC31Huhcjzv3dXs8L+lSoj/nLwZx5zRIS4byf5FM77q2eJNaM6zT21e/l5oJ+6Gxdqu4rNfLogsMWY7AS72hNU/hwm5VbNuO7fny9SD7bdBJH7qk32q5
Xdzqw/e+0bN1XH7Mksd3FVEl5+AZMb3lUGj9Ny+JFs4GmE/w+V68bhBrL948l78ZfzvhfE75c6kh67mfLZ7hVtBz27DUuu6BfO61uiA19FQN/LF31AepI3O/
tsYgFViq8mJRll2cp4tbAxvL+bMi6+I+P18aon1xV9z9+rJjdz2XzcUr7qz0x99+HWxbKCDE8ZXIqpbOotZlXC0/xfIfDG41tMqnxXmx6uL5O5mI5roddDAZ
CE8l3KnFUn/VopV0Jat0W5fTjtv8pZXZzM7vVue/duAjL//+vE1yPXD/Jq/eDH5NW5PFs6Ioyro5XWmcL7Kkl9xPs3jFwQ566yLN60/ci/1XTIbTvnHx42f9
56+xJ2lHu3wSAjYDyPPc3fXqWU8Dj7tVkeS/dZ3kN2Zf/br5fb159fkyI3f0cZaUdU8PdRzYUfMXnpXcnZVNTsj14nGK7g2h6XYI248v0+3tETJ/AVLK5hq8
WS1Wx/IbgswnF+f9ZwSXAZYtVKanvzI8y3ovexBeMrRvZeOM/0efrOL3V8+OmWavwAZ5hj/nlg/y6n6RJMdCxME58r3kEieWfDif1B87JMwXIm9Bv3odfcOO
yOgDOv+y+bHH4/s/BrbkVV5qaZK7GPePn+bX3LyVek6yF/MjRHLFeS6sKGb2evLx5a00ZxUUUuhx76ApIPYwY1fTN3FDrjhpOhJU+TRKjHmn810pI7G6azOm
HgLcoLG0adEs7rNS9psFLSI2d0DX4IfYl/hNHrUGfcKAfnMninsuyk3JVX7dmVErGVu1zHjpia9qjh3HurnnPPQgjeJywarbJoJNTt1CGFUvsd+oKVaQ4i52
9c+GFJRI18UyaqpimmjDY9a2DBM2RB6f01NQLaN4GUyX2nhLBa2oR/1bKGFR+5GrZHUCVfwgHynvtPoBei4SKkCXCsvARIdTKSlcKsWRG9Gw9F3dNijWjvqw
+o2jlB+M/2enB2w4KGZThViy0E9s54CKXRUs5ovys7OW/mPuqj9qY7Ur2ovXVs++jKz/FA8rjbCGyQG6SEN3FuKAZol16Tf5TI9y1FH/ThSbckcnqIQGT+wo
97f6Gfv9hCiXrVH7g6ZmlDwSO9LYnUB5J2U92QM2dNh8x2Qe/BFr2uIMXsPECFEgutf0EGTLVgAVdbbUln1qokY95p4uR8vsnK7puqd2XffkV6ZSLAecDBjL
/GCDbmh3EoFyTgSjM489tP1ESDDt5lu6lGZxXZRVWMts/6ksNmu4hoRgYhmNe+NgvoTt0ppe4nKS0tVdbvv9cbBaOqEqb9haZwfboiydgjh6Z2rjlez68L0J
7VUezFrtFkn9zu2JteJzFB6vJEJfks9UwvXYBHpZoC8mqo/oOs+WZi8ul14ePPVyFdt2jEAASgcf3t7YlyKMM477C5e5Tgwh43QMR4gD4SRmBepROsqWXsqO
w8J0v58vDybYTXLN74dDsFw61oA8SOVBoWbjexPt2V2aoeOFmhrt6+UU1xpNx/BLnLv66UA5s8xNjSryPLshVjtgqGz+HdihwAZ3ZpSIjj3NZKidYdS+SQuq
KHYvDeumoLJRkOoo1kDKNgxvy8Zixx0ozc9iKdGeVeDhoDfw6eDOkvsf5944HCOSWG+gzQpd14CNIjDIbBTjGEY68Lm12ypHazpKSkPv4Ht+cLO0RtDLZJU0
TgkMNSyIuV1yRKdDcNsGAJulZw97KRfiFtdnec3WqvY+onO7XTbihYgNUtKe2ZhmNqa7D9HbJqgqVqav8ADUrKFDp/F+qTZd6Hw0hkKjy6UpH76zz4fgfnnk
Y5SjeoxHdXi3ZCdXw7KxhAQ7g8tmfz7gdI4wfpgfq2bc/VAZ34XNVAm9YxPEzm3XhFoWohGchmOnd13z2bo8YIwepd27Nza79yoOiusoxQam3hcBjzj2ZW4O
9NoOnCW7TIMfBH7sbiJ1D4iGJc1jDX+JsDDjvRQ4H+HnBy4sscfTg91GH3jjjtPqA7btn5K6TkoTTK2RyqrawfulsZb+auBbSBziTOmwT+p1dzgo02c6PFHT
AbNEHCg7U9MISsmoIL9Kr6M4ePq0fsthlhjDy7srM0Hv0R1rQphrQGK9tWkgwn4wZCb9o68pL1JQsy2s2C+yo7Z8lLPZYigZAJyTRTQ+HQc1/YTjIF/gFiwX
TVf0nhNimNWWvyP0pqwJs9GXG3yhEt33zqAyebCKt5Pkp6Kq5+m9zvaTCoxLmE5avb+nhcnjjFBAmraFgUHrMqEicMVwv07KFOhunNE+aFR/4J1nr2a4Z+cJ
PqcVOGc3OEfwRHz8F23n/nxniBumMtK+i+BCpl7AO60YmipACvtVrHH1dGC9Fqns4y+J3Ijhjkh/MF/oIs+VKyztnwZ3ed7rNdM8EDStfD6ltfP98svYr9oZ
nxCFxA//XazLhk+fYrTGt5Maat1VQc0haMXrlHI/UVtn9XQtmtsw9YNppFw1VhY1SRb+iLpRmQsHNxJ7/wsrF6ehfBztTGfUuZQLhYx9UzSyjwbssy8+O4vf
pqO4l/Y2OkSevtEWBB0ycQ03tChLEtVP6wVti3JIMIpon0bFhB17+nrUO8X3Q6orX8A+tdZuEOHAULz3SqWqtlwBZd6ONVzBuvuTwLKl+oJ44exU7fzMOFwo
yllSXibsY+I2Mehin9bwfTxdehwwR1z182EeJC+fIshfkBgojDNLf8xOpyMwTC2yneoNj7DRKSz0Y4UXXhGZrwKQErFU7PcVTMa1sSZbwFZ00hkc80HgwI3c
mEmKMW360Yz6k5XQG6y63anpgqfAbtcCRf5aFB83awflFmyvec/krr8oIuIQjTIyVkAnAImLiO0sg+nCvcx2rSXMgzaOXj6KMxNooEFabD8OHug2MhegenHb
s2M1MYVUt2i1wJEYj537c2qdoSVwNtbrmRtiipt05wDTjRNLeNYNq+ctWL1+HFavDlGufBlvqFk6VV5m7XnHJ+OnWZg5TtzEAdLp6SpYoMzS3y2i0lvD+4jg
ZgQdVr6c+CRanJ0VcGtGOUzoSxWdDW6AaHsES3h1Em4L1yQhgBfiqWC53596kux/Tu9QGXfxJpq5EG48Dp33wWhGJySMvZk2rwZCfRvNRzdPk0V4E2yj26c8
vMrg3FtE97VuZBXqtpWBTqLUWwTLtnezid6tT5+aJZ3g0lelb5/SLf3QoPRZy4geX7Tt187l9tYbyaW9fY99wj99ei2RKjcLBI+FWwv8Uywk+jVejU5SIrUX
bZM/x5i5EWUWzCxn+wpNn7g0PYgCxoioZTxz4+ynVjWeu/wrQvRmfFLZ0YaGedo3YVQQfpKDDUBoCrsMC9/jvubHS9iatmEzuwVpH1ZOe+zAcgYYvLHXCd9n
F2EuT6cWfyA+h0LPpX2gtYznylvFLlKqoAI1SMffQr5S+YivLX6n/G9IvLShg9hx8AZjoBkVgV752MsW8owAsIzJrV3wijtQyPKF9R7RRJPh0LrPROBfki0d
PQKXKwKX//rLlTcKvV/urn65613/wQ/psu8/9X+5/uLLNFhyBq8zg48MC84wg9+DX/r0649++bLx+sWXwQ3yeEhVaVTBfbWvVvvVbJ8t9vcZVRXcAnRTnv+2
X9/vy1Gy2l9Vs+x6dOtdLe/SyfV+leb7VXzv79f1fj3d09uUaljt/z/7abzeT5f7BOWy5X76m3e3X+7T/cSU8fe/TLxpnE11yh7CmbX/C43kF3//r70ewgfT
ftcJ59SjLfp99bR3PcJwZn/4pU+j47FdJe+v+QMPhxLKUTrdl/RguuJjTBMeebmYxKP9ssrw926y94qPVCiLJ/tsuvT3bJ7YW6X38rTPIKTtzeLy4x4Ap4yr
uidfZsktoTS96Wr7cd/rxdl6GasRYCnuubFRePMH2+c9Ztzf88o9/cXb3/yBklWIlj1MydM42yP0Nl3ho7CXxduk9Ef7TU7b2b/5wxc+1XvJ9SLkbn3jj3oj
z5N17o/4QbmuOPdvHv70ZfCOK9mU2T5dxYtE/vaoyv20LKqqN49nyT4R5xx7r0zWhCbAphUTleZJXO7LeIbO0pSkU7+3wCscf+jxB3d8HBYL7XAj+BPeT08R
ctGYz/8Q/+Bpe3w6ph8WJo/J8l1eJwv67mR7vxAmjmXW/Tdw7/5kSAdGiQlC3CDfje1CfcOOw+jk5fzJuzXf9vuteYYz9IktVXLee5PQ/JqqOgdBzPku7aeC
E97ZhIoTTv8ilfzG/ohuFEPK4UX+D+MlB8MisD0QDPJLOHO4Ggxc/+L8zgFS5eNL+5HDzjvV9iBl+nIcDM59p1wu5V4/Ui4vylWcSUlCmLjH728Q02ZAw/eD
vyBhZYe5sTnSAU21H8xsSjygCfWDuU0pBsGf6EKwCVMiCSjLyqZU0tDSptSSsrAp+YAm3A9ubEqGNfGD35CwtN27lSkfcPf8YGtfY3asGExsSkUZ7u1rTa+X
9rWk13f2NafXO/uaSW0fbMpUUt7fHLG9aPaS+2RqvZCclKPyanA9qj38+GFOvxf0C9v6ZKDKO77Yy2j5ySq4cD2IdAD1tUI7dRD1dVJOwQFYIBSrzcawQech
kDGmcUc2CDtQDf2VHVCo58mCN9yYJrmdmyY6Emv/SDm5oE1gMil5I829SZrHqzTb9iAvHdMstrOqFu/EyQRNvMlQcSyNcbAZRLOF53h1XS881TSBBX6bF+ym
M+cX+FNitq7+0lOVgyPBGcp4+pERMkIzkJAl8UzeC35nAl8UDYB/SHvmWBMtghR1y41BhuAdUHQDJwkb+Sy9R/hDvDLM75nEuempTVtz2qws1jZtJf3JNmh3
yS/wP7kWr2SUtuC0mFPo9YZfE6JbGA/nbzltAo4rumVodzWON3UxDsYxQAZ+YUAtb701b6Cx+smSOUIQlLI0mPPNKh9fI/Q2VzRlf77QWSjgzGlS1HWxOi5H
X3sqCT89yY1UnYN/e24trU+mavXVrU59u+bw3OgX4XYToqJ/C/5yzSG33UErZyKIF5qitdu0Siesd1HR7Ukzcc0xtt0iaunpiZ0lXSNsNr5T/cH0OihV9rtF
MJ5vZC65INwMeP41B8lGhg8LVQO1tZksSkw+9/Gy0d6ONlYeXqm6qBDyHPQDx6XWtUkBTi5anV5xhwk7o79zWqI/SbZKZ+NLgr4lMC6yCzlJ6ruE5ydWhkdj
wmjybItO1wSboJM6Bl0s2pOqZK+K54nUJo9EsH+iJVvbg1VkzTHp+dw4E65Gq+Z9dnvHf1Frxs8ZP1f8XPFzY2LS2lb7TmqtAtRLm0GmoVFzpuq5e6yemdO9
djXZ0unf8tN9upOqElm8eXN/39/QpRrs9E0QXvFGueYgljxtedET7I82lTxw7EMorYx5QQmCYcplpVF0dbT1WQPYHoHLG8IhAnFdottbqkLvF3Q9EwJxzfHn
uJqx2fEyAZkM5MZ+/5Muc2v2S5ExWJrF1TLhhwIRE/lhg6N6zcFN1AiB3WDuNlmdrmWb6jlH32Gkh6rKj5zE9IAcf6YUZsWMAZ28TeD2jkBEXM56mQI/VUEQ
Rr8QGTxPyiTnWYNS2gaeNlFkw6c6pqubtdR0lWhyQ6uLJdpSxz9Iv/9EaDDhLoRaXXOMjuZcrWSS7u0gkaoO8GVn6rtEV8yvd0cgSW0oLT0xVH/44pxIWZZm
7tRFAfXFNW/INa43+tlkVcKgd4OREwji2wZeOdJZUuA+oPuJCDmMxtyc8i7+Yq5qftQOTPnLE+eieyJJuLaoVm6bLcnokU3KaOsXqLFCOedGfwLtwSXnp5u0
jPU66V+7PRK6m3F9VMkqnRTZjIfDP1xQJ2WEGFBrT9zbWnVO4QihnvlxrXdIDm0821aZZPE979esKCrMl3NjU/FZyaqMU5QhYqzRzZQ+5rwjZyn8LNb20hH0
QvoiHVPPgoZQxWs613/CjXevJv+Jg1+oUWjUBxPHZ6F0RmL6ccde3PinVL8VNBEb8u6d3gbmQUON6rdNXFIFtP3+QhtyASDhrL6DS1EfzUsPDDPq5u6JpaGe
hOpcqI4JUqrgjlMUyOWMMk9lyxGWQjO1M09/0hcFulNxWd6oPXb6zW023reeb/OIL3gnk05o5KIdk87cXCbhCN1yES150YgVV1fc92bJtBBAIhW2k8ZMKjMS
w5uDylEeysp/aWeXMwO26XLlDLSh1gQN8Tkr4FSCDhfu8F7zFaA6S+7tZ/XGgS1tqn7l3940Xiuop97ZJ49+kcE1X3sLbCKTOC8KoADNxGXCpqbNxLK4O07h
TtMHxBekZ0GtdFfVm5qLisFDVffSOllZfJDOEXZmVfYKIDvX8AZGR4c3oDzpD9QQ7tGd+jVIrsJINYLnID28/Ql8lNiS8tvGkAmFXT5cOKUrMZYrfizPvBI6
tccbzBwx3vjqSdeoNwKjXSnsGlpniMm9J42ictb0LPJbowRtJoLNT+x5VinOoaZdTjeBm4UT3BwVIiK6OTgBOUQ1tUf4EPolbzafg5zAQNyZPHhGEmcs3F1V
jcaSnLqShA8wasHuwQf9WMunJzqhd88H0X09yrJtZtmaLEgS4kI1oV5ypwZJcpqxCR3Ztu1sW5PNYoPYRnLNzFO5j7QDNnVJMQWJHZFOP2Jn86VHFctvqZqV
q1A6Zp6bH7fOx635yLvYfqjkg0pWeWiH2xyJyoHEZgOTymlhUrXbnyTu58R8JnqS0vFXJfBxoyT5VYlCPjLw5AeVjBNKifyjkphWTDNC5Rj30YRjmttngm5Z
vOZb/3cqTf+adBrai6sUt5P6PSIbK42sYYCAvj3lhVw2L1IAdhjqARoyy7lSjctfk2bruCvhr9cUzwsk4G63P41Skk9l/1Pg0FqK1W1OnBoWAWUcIfkZa8wU
+2BZpvlH+qQf3I98U+FYyC8ma56WFQPUuKrbjTwBMMcVIhvCeUvVjsDoeYv1aBsJQMvCy9Y3Luy8xU5hVcw+64/cGI3OaVredNNYjEbTmIrL1jcu7LzFTmHd
tHluNA2oYptWb2ofyMrPEI9C7Qr9jGHIM88f1tDOn/NWqKY4yYzSeVMZFjHOFP7eq77RxhHooJ6c9K1J35r0XzcEcObbnrqSkEMlhSBs4ZHbIHzXbgFc2NKr
dgo8DT9YrEqyeaOUSrBMBZSVySG6IXc7ph5DS2iqHjrZTbf4wXZmp5kkgsLybqZitqDuGH7b3XmsNIfndnvZTqnUUkqynbbmu5k0w8xxajeT1ng9njLsBb0T
1oAX9Ee9bfG21W8AePRHvSV4S/TbhD9OzNcJf56Y7wDD9Ee9AVrQH52Xs+o3XLD0R94A0leIjMkv6Bz90a/oHf3Rr+gB/dGv6AD90a/cQfw1CZxhYnOgi/RH
v6KP9Mdk59zmFb2kP+r1CXNh1BEyz/eNbxoyM+rfTBqbXFunhm2rhu1xDVunBmHnCFdnY65Wg/fx7s7VbjR74J06BitC2lqZnbQnnUXi++MiJu2JwVudIkyl
mNz85tY8S5zeNPPapCfdJajhdgmd1OiKLoFrjv5VltVEHzduB+5Mu3hyMtrKNm7zd6bV7vzjdQlOQrCT9BAmOm4lSyq+xMrqYuAztju1NJ1aPmnnfaBfS9Ov
zyrCnBk9icKGYOgyDnLF5bO5VkSqLdN8wWuSA6GAQeRMeONrQliznptsymlyIa3pE/NQCtBy/HLEHNoJ26gMPtwEa7d14T3z6FoJ401WlzGAKd+ahkPUSHGf
wVFqfLTMCnxJ7tcxfZN6nEdU6SRIqzbh/cKgPNxBEaLZIU1ugtVNUDsZEjAfk8qOyUkxVd3mSiD8xNxpvXyzqsbqI6FhCLuCr+pRf6kyZsf2fk/KQjgQ9l3n
maeLDXNK4FoBGgdcdTAushmvW6MpxbdCbsQ4KkoguLo7TNtvsrhsFJmXsUaDx7MUHnYov06shHCefqRO2TSX47Wzj6mZXQZCrMDCM9d4/VML+zQswF2bGRi7
OLuwFyB4VVU6ry10lr/J3LgEKpKZEVoJI46oan5ql9EcM5V/llZTRgOn6eoYQRduIOMeK4U5qDOqmBFGNKO5Egpj6uBICF6wpIWFrzHweJ/w1WsSwzu5RbhN
k4Hbc780uVobxNFRTChm3sujMJyWZbFZCNzp2YzHFRkQsbNpjO3cMrZzF99ux9cdHaAWiA7Ok6pql/0TJGjFqsdCZk0GETy7NyCtXZUZsFONGrbpeq+Yz4le
5S3SkfinFtUobXCMvTmdW56uNYT+DF/HGeLZqOdpvGaAyOwbdcj5k65F8yiYfY4E665S3lk2iqOzyaciEdCPpg5NT6otpMhIQ1ZO4iwWMcmaIGstUw4N0Fw4
DPygUBQ66vbWiCdMBepRQ5sqndIAeN8iBz+oi0VtEJEbr9LZLEtcMbRMmQib8Wg+0BXDf9fY7qqpuyVhxowa4Xp3XixAN6Nbl2pkyoMRP+qRM/eXy1bCmUUC
cBb5dbjsBGIrI3//mCRrzo960AX+UdUhK3Lm27tlUtp15QLL7XqZMMPbPGm8YRXnm9iwFjQfXhbBJW5cMDFZ9OKaAOlSQ4kJ4JzmIRFWJJebkparEtgxwqs2
z5YNvY5nMxElWT4kK2no0gVBnDTX5c3bYzXooi7YpI7OFfZKX0TiqdLXNt3gkItwZVMNvJ5YqL4TdTnmIeEMsHMGwEdeZvxhmRFmBZ8wG0ZMLyp2TL3xO+va
8auR6L+7CRY3ZgI1yKD27zTVL3p5PYY+NFC+/uk5XCatHLdprDPQ4/F3ouLVZxrJ0VfUaeq+O65aV3t3VKuqUT6wGDmZMeNDnhaGucHvvUqxN8xbO0PSyJAc
Z6gbGerjDGUjQ3mcYdLIMDnOkDUyZMcZqtYwOsZRNQdSdYwkaY21K0uzoaSjobrZ27qju3VzSuquOWlmmXRlaTY0cRqSUypEjDyHN61PirxVr/RylGHrZth2
ZKjcDFVHhsTNkHRkmDSqmHTVMWlUMumqpXZz1B0ZSjdD2dVIo42ODJmbIbMZZikE7mou7Uv7s0vrt9PGNt/WrWZ7VM22oxqXZ2CWQqNbauktqmVUrXItpNR1
WxSN3x8vo9qxAFLauWtMmihwtHdZV572RuvK095rXXna260rz/GO68x1tOm6crX3XVee9tbrbK21+7rytDfgXWNnWOxWVk99JSJFODp6cVWCs7oKK9EyV7eU
gw0fJRlpgfl016jfUSNyM5l+6ozSUa08sdMPYxZq5ElpKKZNcHcT3EhtkstWpkrduQIoo2KxayeoCmdOhW4OW22roKoeZkMyWDyZIyrJPS7CQgC889tYfzUV
c0G3OplWxXNyUnii1RS6GW0XG5kbE2D76SRYkOJkag9YMro0oTOZzXc1l3NnLp0MTs2NYlJ1AW4D5HY782R31SoFu09LX9w32rlb3rnwZ8t2JIKO4i1T+jMa
g7M12JetmoBVXH20OLL79jiWrETbOuocR9EDljnmKogSVpSaqhLudAgd5tOHFPDWZoqnBuaHqFTVgOD8zCpsmq/AVYgtieC9GmWUL5LWOI3HJVxM1S2mUMwP
zmw0yln8tFEKCOaDZbgtu+jHrd090lp3ObR3XKruGFb94Ijqo8HUD4yj7hxC/WDv646O1w/0uWspHl6F4wV4aO67p/3hGe+a7IfmedLR58mDfZ4c9XnyQJ8n
nX2ePNjnSUefJw/0Oeva8g/v9uON/tAe797eD+/srk39QJ/vO/p8/2Cf74/6fP9An+87+3z/YJ/vO/p8/0Cftx193j7Y5+1Rn7cP9Hnb2eftg33edvR5+9AZ
ZBaAs+/1ewf8lG9dh9Z+6DyP8vno+OrkR8p0HmS3tbtHWusu99g84EJeuzeT9q2qguUc30K6nJXKuZO4m2ZFlTDfW3HJp0UpOqXzuKyXnZ8OD7TRNXngHSXJ
0WiYkdMswEkP3YyS/3hhbXrXGsnX9rLq1IdLdC2q29Ldwy11lmqv6KqYNbAL2M1qJXfF8OW47M5iOsy95vu/CfXRtbp8P+7M3F0qy/vjb2v3m95P/GXlfjEK
yO5bxxhbS+zMR4OTKtG0wVdTD+O2SEb05nf8M1HaaCx8gRiCWcb2xWwubcisWLjyaLdeU61+13q3XVg7aLSTx9kGjZKyCRZlvGUFS9b0Ms+uRteT5QY6uQg9
wLU0Xk2uNAdnn0UB8tDQGBM7ClZJMI/2a7JOY9ab4d9G25N4+pG7LVMu2PhR2tE62DxYimYpSZloHo1JNkvTyu6md3RML1mzlJPaUcbMdLOQm9w9C62l6E7v
KCeL0ixj0rqbUmRVs4xN7Cihl7ZZxEntKoM1bxVQSc1uGW4Ga2O67CmrogkJ/TouWarlFLKC6d1R0n2DWaKSm2wnJ7E797Yrt1XYEaV2o1y943drRSByGIYD
onQPMKCfmnaYyMQCQ6UQvHNfxkbwxAeexfSyWpgXZXk7NvLGY2Gyqas3SZbxbaokvG4TRtIFwXSZqHmebbRgdWcf/+TolaomxBpop4yChEJz1U9vdMZZwnYN
O/VrdoGxZ3Ism2QQt1YXd/pxLiI/+2iZkFqvV6zqHCOeXeNtaWbFSXbvva5khVrIMWSZCT/cG747B2+5V1x3/dL6vHU/b48+/+5+/t181hBcfi+1Hhorzis9
NP3c/Lh1Pm7bH393Pv7e/vhsJgpE8gyVs48J8+Dw805npRfdAfXY+LS1n7bmk9mievfJM4xzHfPDBeJ8crRPu3uR0VkleTIon81iGJpO9eNnMzY6iet2hZPi
vp3XIjUG43kQu+FymWwJ+3zndiqzG6Pxfpxp28q07cr0eyvT712ZMI1PxFe/kzJu5JE1dt+hBV+wbr38WMF+PJ2KFFo9CHoRrwltK4Fj4YvzopfRiLGfTOPS
5U3yq8ZUFRN/CrNGZtnyUwMgxeVHx07QuokBGMyzbeNZcjHI3ZRVwWY86kFDZeWtG6hskSotmrs4NYJuwooLNrZYJtlaKa0R9C3ulMaYNdK5r3urJN+Izt+i
JDyCNXMEUsO9yzJOUbtRjFD1s6IcV4KIvFCSwe3IxlDxRP1MBMemhntKfK+tBZStj5gTqJfcPib2sbKPbl4nR+6kV25JJz1xy1ZuPW6u/M4tjy3UY8MffmID
UaPYlibZDJi9vrhbCUZ9oaE+oNaqBwv3WulIt5P0Cht5lPQHAFs96OVTRtX3UrcyzHHvRm0DZMwkWQfSzT4BD3K5WU0cLLz1xZBjTjrU2rpL4EtHicWm1thx
R6Lpnzbym3R0886OaBI7J0GZ41rxnZqIldMaXu7dPvVW943P90fft43v26PvVeN7dfQ9aXxPjr5PmhVMjmuYNKuYHNdRNzLUR9/LxvfyuIVmA0ffs8b3rP19
7X5eH31tzPD6aIbXjRleH83wujFB66P5WTemZ300O+vmDK+PZ3jdnOH18QyvGzO8PprhdWOG1+VxC80Gjr43ZnjtzHAer60GGt7CB/1aiHGHs/9RtiLE3Clq
7qE4uyMazsmoWRAmI4MW7bDBOYhSK2w5NQ2qiqzinF1eb+UKuU9XqVK/q4vNdMkKO/zbgGysKpauN2JRqnAa5NOIBj+vY+bb3LddvDjZt8fZ0RO217VGmer7
74wwyHOa019AdiCHSSaW5frB2Nzry66h0/bkjrCp3nQJ03luvvlu4Jm984wpsEPgWK5NJjybzFX+v1PKvYKxKfDHz6A4WPgczJmbolPN5+NKqMFpMlPC9ngG
PVult92V3r6CDsEDkRV2HRbx46Z9/di1dx1be1alcSuWq+OmzerYtUdVGbXdqTUbVR6OxHKcLUHN06Syj237Zq296VhCOz6EGvanrXINw+uGLeoDzTaJY2Xh
OGYzTEaQmOIVI8WxMnQbs00bvsKGbdxhfTVuGI1ZpWmTcmSINXbsxpz88t62wBpbWzEnL7+y9RU7fRgzyrdGbWvWRuWRr3nQa0ZKmck6Ycn1WCy13Oyl+QDD
1uPSkzFbU41XaGuFtrjnKwYbnHvFuVeM6Jb8jj+oEoZXbvbSfEBbx6UnxhxpjOVYjlt2JcZX15E5g2O/AAKrZbOgksREQX9XHrzUJ2U00GELYRt6yBziOIc1
hugobW0fOgo6Vg7Nrw3jhLFy6OCc3JbKtqvq7eYKHjz3hNMbxWdxiaCcH/Q1u72PZejf9Zf9dX99319v++uqv076tGnoH/3W/TXlnvTXWX/VX933V9v+quqv
kj4tNf2j37q/Kumpv8r6uum+7ZB93Padziinz+P+2HddM1QQ9xi907HRt9ROjaA16TzXznPpPE+c58x5rtyKKrempPHiZqvdCupGK40XXlFXMba71aQat/Rj
H+xQS032wR61tGUf7GxLafZzxpE92K7kO2KxjttcU8MksazRcVPHdGyVSm1m2b1WWdR9SdyXSePTpPGtdl/KRj73xR2J8Ks+p+Hy4Sq2jSo+u4eT8bF25Lip
D2mzK+XHdkLVTkjaCZOjLJOjPHU7oTwq007Ixl3Km/9s58pPV7s9qvbfNKLJ+BElinGn5s04GHdqiowfVLAYd+jktGtRqY+qXowf0Njp7JF8eUQ1Y9ypz9PR
r66atg/NU/3APE0emqdt9zzVnfM06Z6n7cPzVD84T5OH52n70DzVD8zTxJ0nh9frsE3vNVkiLNvG2zHT9Ygx28j/WF2/N96YWdviLz/a8PZTGX7/Z/nFOofD
MRobjpCh33qrrfNcOc+J8zxxP0zcL7XzXLqZnOds3GJNfbK98qHSW7f05/VqMm4ydcaGaWMzrZ1JWDu1rp1K125za7e5tdPcunQzOc/uMNbuJDzYXvlQaXcS
PrNXE9eh1dj1UmXdUWqHU0HLvVRw7Eyq5ebKeJF6zJ/VY46sHnNhNTasFsXb4FMo3BHztP593GCxSPK4wUdppzn8kvFDXAAbq2H3AN10eCh+Q9XJLeiOukNZ
/0Bj+QP+sNM8tvkUkTy7kYWLPBaMUHVZ1Wvo9TD9BS8/vUxikZnXVLGijJ61MShmYUKWKArt4AbG/Z8SzGGnPGdvBl7MwV45nuts4ER2SPrSn1FfhH1x9h58
/lG/jstFUo9GiXoa1idpDgeMU4TweC++9M/OEJKQlc688dUsruNeVeQ8V0Vc0TiuJQ7lumTpwbciE/L8g+3qfODZjnYE4xv/dwSZ/e/jENGPFgMEu0nKlG15
EU4DA1oPovHJTS8Yhqej/n9/4vlX17vD//jDl7/8cvYv/+2X8b8+/Sp6u///fnE+uHj2/MXLV6/fxJPpLJkvlumvH7NVXqx/o5ne3N7db+kCWA0iT3fO05Gb
0PbfaLu/lmClg4vX7fCkL9+o+L/rQX+6jMt3xSz5GoHprqP66cDJ/PIF5Y7enJtwwRxQ5dmFCY2ZILKinZ/lQKKwIfQcIovpMB/nKoLn93G97K/S3ISiCkwE
VcQ0awV2ym1EJ4RHcnqawvN33UzR8c1iG5tGIl7mX9EUnJ2tBlf59Yj/hvlTSkKUS/Mp5k/xdRjjE+oqTqOo0gMovqpGvUE4GJYSQc0ro/xtzEkmPk1i4+ro
UY3KUKeacK9ciLfCorl67JzzJNn9iwn1OoRFQFwmMqkyD3rXISChPJowunlkt6IEeTMbUy1MmDue21UW9TYipCekbPUyrdxdy17zW4k1Ev2Dm8suuhNydIzn
8bC6S+vp0gTUoZHCml11LTRBVpNQH58hZ5jgiNc6A4dvztUnFfbalEX3vpBE+ODnPCYGZjOXmfDELNylhGtKnBH9qOtqhuxal0VdYBz9upBS/WmcZTqqDXzq
X0k3VEzjaxM0qDmF32zSrP4u/0BVeXpjfDU4H403+ce8uMvDL3b1YRzqyG2vOc6cEwiXtjjN32ZaFyXC8NC0S3v7fW4COCPWU94HIxmdK08lPu4iKyZx9oF6
c1VyQORPd7AMZHx0df3Pyx9/UKEn9XL2JdWNOmpi8alvng2L8FRvg9pGL6e6Ro0lpI069mgGWrvOP/hj/9CI+smBtBNfAq8tBwALtFHKw27cAnmpG5FZHaUU
MZnjpyiRH8Kj9hD92j+MA1u4N6CTjwLB2Gye+On4MD50zpt7ajHf4y/GTyXQZe5EA8b+wedAYo/p6dEBTRvz2rlUMhXvdfzTwMZC9f0h/G7cnbwvS5qN8bs4
z4v6xJQ84ZDoR9veqcp34173QUchTjDPto4Hhb4YOHV1TsgT/eHoUHxkd+PhI5HrVHjv9FoFXObF6II2HeuTYnFsfbw4ZXNxSl4cCxl0hChU9C8ctsoJ2VFH
NgqLp7NILMLxv6jWkUJtHzhyRdcycKibRtnaR4RSF+6oXvxRpTwGVUz8KoEDvcELn+MZ5uz982RKl9/1yUGC2/NR3+/H4wMhFZLhehyaLwcPTzJXB5/G0y8T
RtC8L3+p/vBLTn++XARjmjyaMRXnXHd1fGVXMadVzG2gsxzxB59GXWcnsNl4cWpZHDOop+NraupbBEGklupyqzCrMSeht3Xx3eWPCjzj9B+mUE5vZOPrZnxQ
Xf5mAw/vFkkbO6lXdMybqFGio95hy6AvlxKVVpWlN7Xsaj6cU5A8dgqw5jyNdIe7COMjx3b8PbyPJM7RPRwMBDsp5ldjPsPU05+Txft7IOl/+/mv42s/sduH
AQzhaO5WM5dnzeuPORw26/1OTweqTNsv7yCuSGY6jTIPXroZ7Bt9enbhfrJvf4Sv5dbry+fy+s+M4Ap7orFirbF8ky6oG7rqAO/oyb+zrRyN2cOD0ISEVdA5
Qwe6EeEbhQjrr8AJ93smH+iRfukyM5lvm5lth2ziVW5iDd3HHsIX8Z2+35dNjOukbEL87/JfheY6+QWjMgCGTtMv4xNcBnMw+Psn72B7mtPuO1ltqvpkkpxs
qmR2Qpjbkq77L3ay9dNKH5zRmHKf4KJaJlQHdOGo2pOprqYKT5zFOgFUCce/8I3wC80cvSOuqzeJOdI4/X99oPFebleTIkNIWG9cJh/j3ib9Hxf9wbP+AOB/
NPK6aC7U+U5078ahbvLLMU6g78zy9nHa7ezsNOmnORvU0nHsjZ2ik4GKGaWKn+aEsgCfqpPVmpl2Z2dbrOmI4K8KYJ8win8/iK7Gk01ds3f1NF8zu0MoYaUP
QRAjZgo6yWawAIcit/LGTg/iK/3a7qzLQQOv6M/SCmpeM0MEnKqA6/QQnRLYra/GMYGcns44vnbuubqPb9+qT84Hni2JT+qO8vR+YCcJu4CQ0GSsApraCXs3
MNTorJhuQH33Y9afVrT4UIgFd+fiWWJ4JnoIdIWyJvvPRVF3pTXrlBxDP4kezmOPq+nrnVlcOV95k7mgOAoIb0mXxzs6HMWKP1Cp3WQzoXmrwtNBMAWzIWNl
/9PzQPgUYX4gDIzorH48m3Ghv6ZVneS4oajJXQHl2NPzAyFLWMc1LjepO3V23wd346pJs1/fN4EHZx6dDsKjA0uTUqwSBBBVwMkP1QPv1ORc05N0kGnuvhpv
xgbJ14uIxKFK+0cBLs+fmJy4nBbrREpY+sJlwRxlHqLN+lyHIlNBqPPzhymtoOTc+blGjqIOaitIzyOHpOaBBXbVaWOfntKdHckYfb2pPOyZPL5NF1C98u1e
IyBYfr1AcEXK9GX6kzcK49l+SSBuX8z8LyWunVRmyzul9ntEr1etydJREqGOTmuSPFJwo+6v4vsP4BH+BF3Wyn97cXZGLVOz30OgWhfVstHuqLNh/+BeR/G5
s4WOd0ZIuDdvgoKm+Hwk9ZooxTRpaoR6GwROmmncTYSXMTRse1CdW2yySl3UdtT/IslGo9pu6em54ghK9n/Y2HF1RCNBcSYx+mIR5skeYlhiEWY4utnikwb1
pzaO76jWEMsUcC9dC+hPfpWDSt3Jg3SFMDQQ9+DIHrhXV3X/Ns42yYhWbY3WeJz+aHRVnF939C+Q/utSydXgOpTB4MtH58MFPgzwoZH/GZIvrv3rwLvirgbl
NSIE+xK0+JR6IljKfn9aO8+5flbgVvHGynOv9EcYX3kIS8Tq7cMo4nsZTG1eEAmeh0h4iOephqlNLzkGbfItwPQkRGNAc74rg++regp69IexrLKNB49ZAxpM
mMJunm2qZYigifX44IDGrLFTUG20OwwdRtwzQhkipkoRC3qA+PE8faGT52Kkt8gVwnJqrgRKIlqpFC+5uB82q+N3k4nZMzu5L8I0Ks4DZiRzNOY4Gn9MtqxB
GazjqoLhUUH3M90Us806CSvE647KYNqBj7rYiuEF0KntQIYQ+xhMERpWcnwF1FgRc31zRhoBR2U9eDYSNZ0/xJwG3x0LCFPcszPahRWBsymjBcw9o4WzK7E5
17uCVkAAL9XBE8JBbmSweuQYrTM5U5qFZB1mMh/Mdv879nu4Caplsclm71dpHc4wP/PobuMh1mJO6PSon9AHAqhzA1rTaE7whFJbYDXtTwg0eXPfb2SPKTu0
bLe+kxR31hCrGkaqAII7TofUejSGVXXGPR4HKyRs1jPAiRbGPR5KzHia2ELvuaKxpgXNa9ixAcBE63N8b48fZbnT+ZblJCiUBAuOGVbTOlzV1/5oKb80hRwD
dTcbzXjp1t6KsO1Qfg4c2l0jkz961Eswbk4HQwP/+BhTTbwdiODwOHp2LgApWnJoXTm7KIfzGvzq5QHoldMSsc7pdkf5/T6j1m+8HOdZlpuy5ppT8w9vB26M
GTHmK6iEHL/BbnOP/cy9zggqujCLEAaaWdr/fxwhW3+6TLNZmeQ+Ljn6wxfd1fw8WJ9fR0R5jYl0mKeLn8rilsNl0bKeM6r3jyT+CB68FW6cu5j36lyzj2gn
Eljc0dGGYA1FLwlf1EgkQZpJMdv2WcrYV/YpDA+rAzWlmEQ5zTshnlwFICqdxuDhgpHoEtsJWTzUtZGukzZoUoOHSodXp4GTpcQZVETlSB5t2CLHgjXenEdC
s3ljwj2+oWKXLAD+K2JS+cHteQOc8QV1rhF+kc/U0XnAUe55++56vTqgbVN/JVKWPjTvPUSGVRhiqR58TXl7uAFw/YG9NAhkh05rD2KLPCr75SaXPSz5aJ67
6OsTCPpG3kYYdmA4ImAv5Ey5r656Rc/86CnhDDiAP6Jr3PnzINaIisuSOEnkoMhfsHXA4lUzcHquxkBNIXTt/NxTJjmYyPBHjOGAALYAQ3QzeOqSJ+oz8gxd
5a6V+GH4GZrVtFTua9CVf0VXVZrr7M5boCY5oI1lkL4beje16AdFV6kK5bans7ROynpLVHTPsThKZ/Vy7Hd2RCuNRhrRGY3HQWnoAt7YO85KdHX0UCeGxx0w
SrNGBLpbq48hjZIvmTxYlylta0pKD7Rkpc+sW1MJbrWULkfVmUNKO7Ma9WnpVW/1hyBjSEsr9OgYjX1yIhK4f26MZXTMSaZ73TseF/O39Sj4dgJUMWNtfP5J
pbKQhc7NVe25WsY0VM9VNPYNbuvtVGMHnDGDQmim/CgP3aoeLngQwHM0SYeDvYriAHG/DaarAQnusPTp0+AUd8LZ2dRIm1hUtInSoV4nl7+vkh5bKRG3zRT5
1mcfg//ALu49eAymGTzrciZCVe7t6WnnJDTE/YrWmaU3e/vgTkAeguijaOce7LB57APnFIeNE35Q4LboWxgzkllguVNLwOzI54hc2tGlrZoJSwMrwGE6Vy0S
wgsMNic4SPsK7MRNncwuMYrWMAnSKa45VuT0HBw87weWQguOw/xhD1N07j+dHdb3YxfV1fJq5vvhmxHfEqTEeTodaJSt8MogbkwPgn+nrTyEp7rz5A+rU2ej
tKBqRTU0P7tAdOofPgEhXcDSAR4DGhWP2A8yQlYP2NrnipVG983UAcdKk0gb1fCLtsihR+FHQZdJXV1gFkqmimiVYYJXwZTcisASVLkshTQY7VJ4fGfdoTDv
25fgnl5l0/+vYGue//dBE9jYNoLzM58rbwxBGhbT6oe62d0hYDG2F6B2nNezM9YzWW7XRe2Z7vWS/n1gOkhvW/+rqH8+IIRBQ/DgGLQm+706/kyuBNw90THS
oK5T1ejynDBd8OHavX+LBuuWkhGrJhkGIt7aSkgB4dag0Xx3RgltGFaCFiBLTjjzQSHju1iO9tnZhmYnpZ26bF3l2F9CXbuMjUCR2tU2nxKpHSSuptbWYeLw
FJcxTc3K8y2V8+yl3682EyFQvIvgFeNu5wSTFcnACG8d0BVPIxoKy1WQf6ZEdS4gsLWPTKACwsR+UeX9bt6NvwN9SLeAiK8V6qbLGiwYLFdGYCfn0Ze/TIAJ
/zL50o70Xo/UBNSsbQhcCPcJa1A6cX+3UQXLwzHsM3fi6WmtpAaMvO/3k3Nh4+XAdgjYnYJeYjUN7bfEIviXzsyr/djVEuC4ub7+FysAidHkfm/T//cD6Zyf
bRXB+XRusq8SdWXw21FVrSJ/5ug9poy8WozXqIZAVEr0P5HOeoK8Lq09H+3V8QKMArT2zY/f/u8xDhZNSQ0hqZE5OFMETHqWloRCj7OaaDq7VwRHT9TFh7op
n3lTua1swJ32DdMh0DYEWxocgkr4TRoQWHYb1HMKgvZ3MREo4x+KE+SmhTrhQ61lbj9lcI5zQsBh+tFKziA4043c3LDknm4DqlwzxgApyyvC5grsZP86AmWT
M4lTB/zIu9vKD2gQ0Zj1HVmmNicoUPUWm7icGU0dc2tNy4QAgZp7D7HG8rGrhpDUX9d0ticbkIrQFgiwOpPv8llyT0SQvuaUy2a1122yuCiKxuc2TZumRdrJ
Q/0IyRs4bOL3LhdA1vWUWcs4SsyHHVl9T7YRdsWBya3RWjulTSBwtiGLkttoRttMfxbuSE4obD7jEVuGAx3bciNCWdqlvYGpaSj6SvlVeU2oUQrm0boa/Y0a
V89+mAxjMEnOzgQ8ncRExswVg3ax8cCdTQPOS3jYIYj9YSFFjfAvElHfduAV3BtIK47yKDqDK66iS503UBnNKle28LHosAKfwkEMitDD0KKCCGUGqPVt9L23
w7YNx0RVrFjv+DJDYOc0XyZEZGADsciMNtNmLYLCXcyJSVBRziqsD3zcNImPvS3LdQAOcRuhXyw1TVcLI1d1hKTlrd0ap6eOspqrdObRl76Wbe73KNNP7gmk
z8DobDFP+6v0noATKwjLo4jTylulqJzeRl/+61Xc+/366pe7fu/6D198SYglEr1RSKAwXdf7dF5CRcf5S1Owlw7tE0JrZ/t4vabp2CM6zp5O0Mf9KqnjfV5I
DT4qLajSq5v+9ZdB1TXXx/Ostk5cvQMvLNxhMsJvCgJQca75rUAmgrhSH6+UyE2J1UwmBBIgkkytXOIuXa2WLpelo3Pyrb37HP5J2Y8rPiZ91Z/9XnBQLWQ2
7KFbo+fQJa3Pb11BtC40n/E2UYeuS13gNL2VaxdwInae2+L/s7PCfA0f2EJGB5KusllCd7fl5Tofq6r8+dHvmM3mN88D8L+9Sau/44akOaLXtPpAAAKh1vT7
5aZaI26dfv9Lkqy/zmgT7PdKjrqMqx/vgBmNUV0ZEwlOIztVXxVXipWZRDbcJWrw5XD4vj/iDUDHNAb8SAMrM6CJp+3OkqQ6eNKAGk/C+EDbY6c3Ua7BKSGf
DUOA6a1iEtJsj78g4kUUTa/G/6L8RvwLXZIrNsp31p7Fh/2cZgkogm91T78AIvqhTBLRKqj75ood+pDAmleTT2vXUo39nJpU1+AlIWO0d+wtSBjKsiBkLQcZ
orS+vlU36E/qOvN0Nv/s+SjX5JAGsbidHDHWrVGX+NFAvd1an2jVDZr26aYsLUkZyqWHaZOV9F18aGMr5QOpuJWKS1lAOdTCS8oaGylj/wtfM/jpXiqATruE
EdDoNeAg/fTpVC0WCZUHcXKoKq9Uh88RPqOQKHYMWTdDZntkF8A3TPvqlvVw5OZSAEJsMiShoY4Ccc9oZJj1l0ntY7/zafZSZqODKVCxArMz3YUVM9DcqVEz
rW2ZSugwYW+zn5M5iI+d5hclB70I+FK3VyQ/qOtVHTBQaovc2x2g2ndPqE4yAwti5yquYZerK1iVovNByJPhE0whgk5y2l6l1i+ZstBiY941+aQquqqvDww5
XTXpyjcKbL5RyUXrD7ebfG67FTQI/OFD9TyhE/Xkc+sybADhTRnsuovQppOV47iGdAIAAvpJBhTBTHY05fXIgk0wi6602Yq7uGZnlwx6SuHJZlDa+cLUEkUb
SdCNNE+EVjM3KrK8pmD1z67qp0+vT62avRWtQd14pvVxvQ0BLr3HSpd/mUanJREmChxS907p6vxi5HYmLDEFivqTKtIRUNiwDDLN2tjoB8xDkPrOFOnDPkwy
IkeolhhN+AG11EWQ2etDXS5lwN3zNQfRmbkgpRVobLbc3836603FkkOw4qZ02xl9/sbOgR4snRz1ibYHNaY31beJYERFWXlT6A8oEebjebGlH9ql6efvdqUp
piabRtE1T5rBSNTlFyM9H3rxUwJqmI10lNLJCYm6g/1a32M5p12alNavpKXLD58CO45w9PaIZnWhgCYthQ4Z7Q4+IS+zzTTxWAxpBtfMCHVufW0bW44GH5Ry
RCX4RcEO5CdvMoevTFsySlOPyI+i8pxT7th8YT5qtakFHOI8XuVygFJcPDzfT5/q8wEGdKmOEG4J9fkgRiJx9IBST5mK1hO24Ai3xxoJ4S3Lx+Nywfe45deN
VqmqIPzRE0lFk5uwSzUfXUZKe7YAn8AZCibazJumn84Dd2EKv0nhyyGBHPiKCX2isRisNwqJZhJ0YBrrCOa6pziAVKi5UPV1ZD9B9RYr5orX57euNJn3E6zN
RnfguIR2IDJ66YM6CqxI5N616yYWoiZl1K+gBPidOQ/JaIdzMB4fQOKCnlrdRh3awGEM7baxHyxvI8eSaXV7vd/zrWok4rdaH4Vg3W552y+LAgfMJor8+taV
9Qe3zdftLdZycksrdX/bpZiTsARgWVSEkd/fei5TC5zay9vWFgxKpRoTdQqha1axMp+UTV1fMR4rcHt0TtafzCNq1OLgOTPhdOac9nboaU5UIvrgjJhr+WMN
ypmVwDVrc3aiYxYTwdA/+baATncukb7BhIIK28Ho3R1PCFHU0Iyrg24dQ3+4vSU4QdgZ/7pz7fOA4og/0PEh8FFFWpdiqp8gkM8aC0ErcFoprI8Wo9JYX9Ze
jGFqjlcmjW2OKpqaiqT/VglVFVWqp0apJGhpN+ie+BsACb5OYdbCfJGImdqWe1bi+gM/WHRNmTM8jzN4BZpG3s2t0uFgIdiARk3n2U0ZUg7RHZn6QaweMx/c
HHW5TkVQQlfNrc4KpYhMkpMmLy8PRJWbOgVisvGt1N/E/Ab78uFtFZ5MxcoM1yph6Sd0GLGdmHdjQMcGgK3qT7MkJtqBjtjTp4Gjt1uYtXInWKbRzExvQBMY
mxc7IbWdENov0A+jCdCEgdYRaCwEfTfqL2oG2rmYq9rrTW6puhbU+AwgQoMP3t0eXUi5K5LOFZPWPaOyU0vX/u6Bo4XNBMlSU2H77XgzFlSwo9zV+XVIpD9r
A33blERrNGXkyT3UB19qSzvB6Uja/22TlNtLNmYoyq/pZIyvuPPgQFwHJ4J1jaFzc3lLZVMCgA0I5DvKbgYIsnq7A8nvGJJHfAOMBSI2NYhyZvdvKrpOjFov
s2k5aaR+PT+8KTxH7ZitfHowFh2HIgv6cNut+PXewagg5YjTVWUUephRQD8Kg+6nM0M513w76ITINflJtm6VzEGjjMOmvmft8rtqq7Rsaqm37l0EcAUdtspm
yLfWNNtcJprorhtvAfIe80TA4tFkAUh34Tf5nFm/KROLb+DsexnoqsxX+gv5ufls6muzWI2qnm8JKWaQmQ9UcR40pD5lYyINawEsIWc+Bbya7wonoxwdk5pu
LZIQxFJ3EZ1+uNUyyT5uqOroLAva/OHWWJXu9x80RGKlWMWULGF1DLm+3sWMJkt6tJPdFSodswA7weoUprOQcGhCLHKjsvkJeoeBIZ0FhaAGcaRIDZG10pO2
pmDCpgx20mKBtqpDlD5ALLFWfJs8ahJPos7ZYEDF9vzRdVsITBaBBS1EZWRyzGAGUUQ/UFre5XhSPcX6M0umjBJcKXoWD0qvfFhxjQoTkNp56pUCnewVuhV5
6xCox8+wHlX6ZOtLJDQpVjWSQEFFt9iUhlNQDS4bwGLMzTRrN6sxkmE+zFk9Dy96imhShdl96ulPdEnDbnBrEsC67VxxwZQtIzeHzm5+zS44jCTqcBDeOHMt
RUMZt46oMxORyt5r/8bpHp/h3AIBcMBERnVa04n9W74qNnmdzKCqoKuqu2s6sIayZspnwUY2v1oHXhKobHUc4SGa3BhG+febmo1KfpxUSXmblGJv5G2IMlG0
duBlih/YzgseASRhUzh8mUJZottDTNYvpARtJhZs8OVfYT+btz/qcFApArkAtYxHtJGhkxCi5kqeDwzmiNplnsNUU72jZjce3GOByyCOFUyKTs81oGH5GLZL
6Vp0pNHpadlknw5pg5f+KMXtLYAtZf1WOgGx6lSJHIQp2iw0XiicCJFUbLvvxWrbJIU6NBL6ErqFcv8gxumiuIxap1tXeJVUCYcfU7KqNSfULVlVmfy2SYnK
hS5RwJvse2zDZi6Ip1gStTNyqmCnxIqBMFZgl7cTXVBppnRrSw/RDAwBApbgmO/S6ieVrThEXef9RxZ3/ejJ4ICJ/SjFFUdiNFanZRyON/rkjIOCLhHDcm8i
YdoIIk3uRqPinPrPwWWmgbYSDLOHumKYE6pMbsskVhOm08rkSn28JnxyNFIvB1a+P3hxsFM9D3d/++H7H//2w4fGaL7+4bvvv/7w3Y8/3Pz4N/tFBFQzynAI
2knhTtXSUcf7H751azeFO0qB37vRirfJuZ6Jz7fWhBaVWYemGWYOvH0Gs5S5QKqNNxZH8XRyt0Z0EGmlnrMzysD+tHoq22EIE7IY6lRMjqgLKI5SgFMc4BiB
Rk4quhuBbaCxoeQo1Z1dRE5Tw2TkEZ7NczA2GsijOaG3M0CHsIishhE/w38r7u4ZJeTuMLN4a/JypWpZqVoaBR2l20QeZUAqQQAH5EJcprHsjZKEUbTrbFZ0
aKmeKQxpbdZSKdoBk1ajdyBd7s4Ko/tGJPju8rJPKFAMFyxNAAQzu2hqtIHNHhqpVQ1V54ciCfBMn7/YxQfWyRw39iglnaZa9qYvcq2nxkospnm6NbLvoez0
ie/RWAknqjFWnnGgD+kqKTa1AGuzVR+qIHKqsJrOD2aHJt0hd7bw8SAPwSoSazBZkcisCNtoyHQ6y0EFltGvdAvyrcUa27RtNejpuCaCDjPCsemqUnFdfSKb
0ngN1p/Ix0qylKls6AZq8UjhMEurkXAo9PwXqLnLorG7r4/nbHT38ayqxwToCOHyBB55RFaHXUvVOlPBglZiKtZbWobZ2PrOuoXqejZYeqYQhCUBpwVw3kcn
59C4LIU7fGWh+/Gd4Ijxp1aCDaVtwlI9czsXB620ZDWx7Ed1TUETdnbuVfv91bXG9zWOVHFvNT9fH9TpSKHVStABVGQ0/uqL3VSl2+TDyZdvCTgY6njc8LJx
Nf6WULcp9PtiiP6oQzRFmmg9ocN4oj1f8Au9aYSHUizJzUGInvxQ0Mqd6Awnd0X5sTqp0lWaxWW2PamLk/FtL52PT2aECk3rbBucEFZ6QncILpKKWzA750sb
0A8l6R5I4ff+RBw8nqgVgcehk8sCdRCCBHt6BM46gYcPaUQGA2JcxsZKKcym6D8Jxv+72IDpd8I8opP4ZE5Xb1VkGz4P4Ti4eqKs6+hbRW1liaovEbSbMp/U
y7g+Ga81HqjahY8jwrvj6ZKmqZThosX3ebWh7rPvEXieVPWlFRYgntabODOVA81PYu58fFLGdydQJjmBFOKEZkpplPB7nzakMuMen5z0lHcs5VDk/4HtinnU
ZCe2eKrp1lI/FPpWnnmP7VjYERPyJQoGyjT+vGEaT1uTaGTDhDTcQjD6mp88R8FzXazX7Pia9ZN7dyVCsREuMoo1J6rPs6aoHtEKM99886ggYk0YVihcOUdl
JNt6gnYnTZPdOrDWsIxnW78kpvO1eR41eUA5ffMJXaba0nWW0JGT/TIOYRKmnh0Vl3+yD7Q0n9ttR576UAlbr/UcNmLYqjqqJcBX15SZrU63wXorVqffpnFW
LOCgBBanTAq11fZE+Td0s2ryiKj+/EHayNhQGxsM9f7j55WCJiBNRpx9Tt5zg5r/mP+ZjvjnlSHqFurTREMrS2kMiAMHKXoNn3mGBdVj6/IxZwqsJtnflZmb
MzxjYQ5d48Sy1w9CoQltJpQd0bcgaTDOojWGSlOA02i+FQ9jQUZFzn3hXkz1FaJtX/OEYMxMFmrsE8p/lQcZXDQQLX0NFa0+4Z+cB518x5GNIG5/evL09LT2
j+5sxS14oNi5AT8Qc45n0ixtLe8BzhP7aTKuLMU524OMvbytBaG1HrS6g7LHcFSiLBeOyEXZnHnwwNQG+Pw9f2ugX9hJRW7H2aBWE/3tQ7Ggk9UqqSlVbZHx
3Syki7RO6yyRx5liiNLMqG+itabVJ0pdUiekHECJCCSNzMRBbtZBlvkd8wqy4HiFQiWA3200MwqM3Lfno41lLW4sv2fYVoRgt1obazGcPyVCMVODBXvDRCT9
jlAonyX4qsmfoA7JvA4npqUsyEciZgNWh3ftbGCzx0rVSwZBTZDzDrnHj6sPOwf8Qf3hQHs6vO6EB9o/VkuvGNzAIZQYtZBnaxXCS6akve/oKP/sffSqWz/4
Gzh2Aqf7cQUorKod6YdQY/j5uyydfgxTun/3exA2mJu+u/k8Zn5ZldWvBZf9CXpRren1r/3gJnx2CAYvYZLHXrd9ntLFFj4/4BX9Zst+jvpEPFHHFtvglhNY
cyJxYzzzLesHW5XffiFUNSkrUAazURLegvEWTLaRYp9VS4QFEpyOeVhW2+Bmyzb/H2b99uctGM6UBcCeMfSuQu4nW0CAtlNASTZgSwOKVekSJ3inAU+2Z2c3
W/GLczoYcu2jdETVtysKO/p5y80yEAbroVFK1I3FkBgAJOfuSQ2KR/3wVLQzHADpLi9/BiysHL4Yd53VUgWrU6a5O8VD0UQTa64cgvstyO/ppmI3V30YR/0R
rz/mPKRxcPlgBtWhcfCOVvYh12KH4O4BduwHVxTW4igyp7i2OohypO62WlhlXbTmmipS2rpK8sD8GO72X5M54Siqr9ZE30ghjzMNtbpc0xUbqwSXI8dX26iV
wy9pTz3oyo2Z3+IBUcTW+rltam1GbV0Cl8N6CB1wGZ3W2BuxXAVNgb7xfNbsGbH8nKWnwPOS4+oSPZGQbbYnLXJ1Pw/aDM6xYto2/PnJrOTDtupP7lsTOgiP
HurnwTRlZc0XzAGXUIw1W2nvDGYFT31mICWLW9Ht6oJgrClDIAn5XDVWVwp9wQL6/AInXPurjC/EsSP9XuGQXvdh0AoHNuLs0YqoL+yuvYJfpZYpGoRB/4iz
j+wzD8MV8Uv/8s8//uPm/V/ff//+hw8Bh6Fe82yEhnvYJI9guAldBLVPnZr++N1fP7z/+ebn9//z/bsPRg7lmBx+98NPf/vAFo7aYFrpLxhhpjGygubICvxj
GJGExm6K9U6kEFE4o+PGL//y3U9hYizp3kbnHZm+fvfu/U8fwu7STJzx3mGNBNkYQ78WdaC8rzRGWRuq23BWCymt17LyQpxA9tlEMWFNfNw4ypX4acE7a7P+
UGCPiDgqb/oZUzoapWw0CyRMG6fciBgBleBQO1Y98Fsmt0lNZLbsKJ/1y1rud+3MMQDQL6PzsPHlfMT22G5Cb+Bk6dmPDgHIHbTehh7fGWU8SwuHRE0vGhp+
akbpp/Zbsykv3H88IAFGi5yAByQ0Tj1/aaQ4AsOLDhKATzYWLXcWzUiHrXlEY1VxlroEe7fG7Nk5EBZGKXsPAZsO19ANC0Eg9IHK2+IJW6+FrgpodwC8qhvg
iWGRuqAa8E+lMYsGLFjxYSSkGJYnb6r7663gSpD//OH7v34HM0QjStZeXlOmirDqtWjdZSz5FS3X6UU0Kb0djZVgIxbS6HpI0j/SevnjpoZO5k+uOaz22Gqy
T1i7xuqKUM+ziwhBJldpxXn/igq1Ue23hB2oesfBpisjz4jOYpGM2YU1m20pPzqOFpWBHIzqmjgHIGsDMRm5ss6W/pOaSpHzJx3yehj61q1PdV9vDKsuKxut
S5H2VEcmOQoN40xIj9fiegweAoF6+gptlPaMYbPCK1/SVIt7rD4WM3Xy8ZJZytHbeyVziM7O8s/LdorLdnrRtxvq2miE5O74KavzDrDaWKfU1ThsLVmX2t+D
Q7TeD+C2io2j6QpMCcoTkP2Rhu9/ZV9y31Udn18YpQeaeHFTqEkNYd+AjcOsAHaf5SpdsoPBKRCKTAS3jkLhxvN3/D1TtGUSTYecNzlyPqk25F3szYzbIdp1
VWoRMq5izvr+HaL80ciqqVv/qWvuFJSiRLBWQXAM3V2lLuaJCI3Fxifa9feU0D7legSnbaQlcFM5jV7BOGhORBbK+/NuodIUtO84iLXkNDWMAKOXR2dc83qm
/9Z62E+Z6i7tNS0kVYjeruFiGVZzDVPEu4GXXYjOMFejgNYH113NmC63z+uZZmeLqosHSTTN7rxDRNgs6fpnrrAJzX4JlN6S8sTREINBmKlddDii2w3CSD3c
ZK1Usx+r9vHhNmogQpQXE3aZ/PB5UzW0iwhSdtExDvFw1zEQtUbi4XTFnflktuWjeYyAlON/BOf+cOY9OD+LB+ens2Ofzrn8VLZG94LP3IsOXIJmHHhMRf6T
vZPfxWuCKYrByVAG1nGGRUrTUG7yr6GSIC6iy6SqGg5Dq9FUGwCEwAgdVdn1xZESGYPRoQVy6aNALv7ngFzhwC9mP4yaWhyu4ot51O4yTCA3DeVSgiIOYErZ
kaWBL6XORqBjA9BxBGGgptex1xjNSWm9CwJhvL3i7pV0MqplY65N54KV7oIV+TfZpnw83wALxVZPF002bBPFMLxYRVh2YYafKeD5j+bmHoJPqew1hUbJfQqx
8+f11oqLRK3nL8n2Wz6k4y50dtxAXWHjRDniaW1TFKLyiMCJw6sFqTKWh44sD46xJtV12gOOGXHcNsksDhGY13TilcH9558cyJ2U9sQxNuf4FG9WBet5rURB
90BHBZ8iJj638o3rkj2JesakWSlxGCyKHXggn0q3rqd99rnPNjWnp4XBZEw+wQfVB/9tlED3JSKMUECKFZirAWry59qwC+qRg94qQOGbGw56zDiAXucOgkKZ
d7xvEhdQBUbu+JMQjWD+lJ7ZW8DgisDRD+Dnjb4I5hHAcfR21j8G6K6/+3/3+JqH4eGRfXo4hJ+6LsILddDGdPc1gWGwmypoJ8JMzjshIChZHXDYypmde+P3
fMLHrLBkBnO0Q+La6w3AASmsHprXhg4PjMo7DvEZNEYKJSrlxZ19GxilSVcr1zm3go+w4+srWfK8/wiEDhogxTjyvw5EqqX4FAgxYw1bmsz85bkwVz/7ZGur
SLnhdp9fzmqlL86V171jtU0Zd6pGcq1CA8CiEnuwAb90R8pWR/ibaezgd+ixEXrCOohS0q57Zx0acgT/9FALo4iGHa8gWEPSyCo7H73YD57EVY81j56w0JFv
VFybeAmedNPETyB/FgnSMvF2DSdnoQaUynnuRuuPs4s9JWiyNm4Gc5w5mONHbwZZ5jFOeegQZ9YPizNfB1djPTwECeaozxyOORh3NaylnsuLDgfFdJ0jMoC4
5XYdd7MYFz70vSNf3anPfritA+4fvatr12nN4sLlWwNQJtdKEViuD2sZDVcFPXYaWq05kF4ZDOB8nk3AL4waxx+NWA78VPgvb6Bj9rNBxLKiWH8mxlWzGtbs
M3P/c9jUfzg2ZzEuluB9rYWUVovTJn0Ki9o5nivSNpoUKzSpgGN1VrSpoqOIxssL6xVJnOMbYYX4MTi/ZluhnPlk63gjYiatb3yh/SMFtUntb/Jqmc4hswsQ
CbEiyAq2gOD+aOHR4tTiyJY6HDz26iOM6fA+9m4uAuOnfsKvU4BJFVSDyJStMd7u1oLPCMsCZ5gHw+uthiUBCSWZmRLsNSTQfWl+HsjnYMaORRwurplazeuo
9U2qhDhqt+73G1UZeLn7fd0MN9eQ7ZydsSyz9EeFdmQTNniu+z048y6Hzz3AbYON+23wbguFLQiivKN9CFOIY3qOCqV867fMOB5QsZbseSeScOGxaNIIEvgS
wkgjtuzlofgHdSs1HZKrUEVdE9qcuPqIHDDUc0ofW+IdDtBzdR1MnYDk4GU2uJZqnHBVicwO+W/WnJfrVC8s39KnlXWj0pRw/fHnr79/P+a1xf3PviGVj346
39TEh3PvyLkoe/fQLkaDT+a4piMoOhkenD7jRLLZBb0hApIdw4rDZDtsnynOncOeWgfnTvalvoHKKLFx3CqH+YzFmcO7sjMbzE5NzY0BEC9xahNC0qIaoruh
3uFeylLEPEz8kd72AW0N/ehuHuHE1fZENE7KQ4WcIB9KzuKcyLppEYPFh2e02QdhnuTGu4RXu6oEfBC7WnPm7uYzWmPVdfr2U1wvPagzD3mXPNLAQRiUulK2
W0J8j/Qx1szyke8FAioSLY71Kjsj7dl6bjjOnoPEd2QWMmUlJ737JKwUl+q229K06SrP6kLJuZzhKFfWEdvZGWAzRwm8dW1PGe9Ct6CBWW0mdZkoPFghwOkn
2FQ8aQ9nOZq3x2s7nrrO/Gb22ofUuCHDYbttmMAynk1gtE3Zx8a7lhLfqXFHPAsOIX5K+KM2ph8aukpFvxQz8I2v3OkK6HMOQ8F8xGYZwhzBDkxcJkf7drqU
2yln8Q2N/Agr4uhK9fEOo4JQxOxQk4o+bAUbaV5eCCjd9MciwNSFo9aOY8w+mdsM+9NjOphg/gdRiMNRtRcPa1I1L726c7FlIJW+bzY232f29IFZ0Err57Iz
fm1y4IwpZd0ZByRRnpBrjiyBu9F0TzsNQy4OXCF2CKfaVfNQb5U2Nzpv3uQdqE/uwvT9fu6xOqGDb6119CO5TpiN2IFhHa9SE6NIVGi38Yd4IgFr46z+S7Ll
x2ldZvoZToPpOVD9g7iQzrjjw0SQ8A8mtCkuteAqDgq54BDvJj47K0bxhdetJOTQWHkkV6UnykOOa2yl/OJrP/+s9jK6qq9D44rR6gKpNTX6QFodZjwe1W/z
ULRSDuKo1+gjlUfqQXANr5zW8NF5y/QjIsIStk9zMgKhmDrqaESTlJTP72YM6QUDumfrKMK4eW+GpWCFxzUctKXQA5yEG1rScGxJpHFQMp1UxxOe43DcG4wf
5zQU+V8ktGC4/ncT+YqK315EV+P3bBMbjE+IxJsg4euyLO4U5/2neJH8DWHI/0wLQBnuTQZOxWeV830+G18PMe2TCziIu7+4DvC2tb9OeOOmspXYfND8QDlj
Jo4D3l00RP13F64HWEcd1q3p3YXSdNWuIhwFTCffFRcKkn7TQECZxfPm5st81E+rd3KB0RmV+LnPOxTolZr+ap0ZjsFDbgua1DqAA98jj2X6N0mB/q+Ifv7D
JTjYFi5TgvfH57MkUrYm+CwBTreupPeA95+KTYxK+B5SSkyp68QpHZmt9d0sSkPnLdB+MVH4lEO2SA2e1Oc36mHPUk5NvmIbxNGxB132hJRLQHCnUKuKHALS
ClzNCn8PPsdkOTEZPMfRlDE/YYsNJw+zTczXqKZ1r9sB92AXzv5k0C94jeHhOsW4Y04lGPxxDFgV3iUFptZsQDwjFka3XfkzlTCNbMRVbN2wi1gxdlAUg2FS
iKU7dYkuQC/GhlF+RaNkNAh7A8SlFCm+gx42nRVzyAGvosV2wESIcAOOS8JDIF6JdVS/h33XaB85o9MK8yX8K1uTOMmBgzOvYLWoapQ1MOww7fbMAz57yxuN
v4sbTnBsNB7LhniEONE41sbuPSfMi/IDa/wWDxuREjejqw0hBknQKHTtt73yuI0jfJHyzFF4U/A8QE0N06oZiRGNaqMG8DpcHX1aS3j+r75N2LoA1POQprEC
7knnYQ4MtA7m7f0XfChUwGJljU9J723SuUp6yO1PIRZGav+mfWWstt9Hd7eeIpXE56lY9/U4A3zL9BvGbA8XcLKNeSSKamxaukUFo9gpW0tq5iQCeTePFG3P
uwvHRWKDDyAoMLORDPlP9606YQJ38g4vgyOxd5JJ0E7YH49GlT00jCgqWFGmlQxvaUqMU7jI1+0F7WIHpxqPA+bks2mgsOkFQefrxNxvlgopxJrH3DhhcfVC
GZMRMdi6nRKIav7WIhCpxEtbonV/BYl/jMl9Qx1fXcDSbZfOwo9e6lsoGRiZlBE/dWGMeiBcGL3UUjQ7sicKq+gVctn21AXdY7S2Qm2PyTZLuvtDY5KqAkHw
Vpwks8n2iTTd2MMqVxZPkixzMqkzoQRp7M0IXy4vfK/Vf1/lERtNfQLwXVXVabwpZd+ej8bGNFBZdj3pNauqPl0Nbrr+F+zIEbpBSnOHFtnaGKbHNoa0L967
+BDlH9hNcSzOVnJ2NfOU+8LmPhL009w28SbK/8zm71ICaMgNbanntlS3ukSnrWT9CVvJ1MgVHRJEbUNR0nlkH46VJ1Fnb+kku5FQi9k7+uV4kxjJ5nWDMFKQ
wOmUIo7qh1F9Nmz+L4Pr/+fKCINPO2n7L4X2M8qfRttzVnr81btqMpbKftPmGwnUnNXPEDdG9ciqY4a5q505AKJl9Ge7LzKFPShcnR2qN6iQok2FVIoK8Y6E
6pbShaC0loDEmnsmXDP2JmI4Zla9JAfXNGmqdgqTVSmIxEdM1oaXMqdggYLwcV0Aj3ICrl2tizUm9DrMi9oL1RufN197kt4dCkLKl7cwjaPtpobwjmMNWYxf
X/7Tip0we6J8VnbfXyOlraMguq9dAVmNNeOHhb3V14coN2Yn1vFRm+uoGY6notQC1mnZQja0VIxxGmYYvb/wSo1+OPbqyXNc4dDrsk7zcXUftGZJ4Zujldh7
GWBCWKm4jUr3/vv0pf24QhIs4t2D5JjG7z5Xg+qj92HrW020/f6jV/FN/Z7/0kSwRlzXBZOaS88wKGdJHadZv6HEy7FXxZZfotbXmufJzN6h53y92O9zv5Md
175DU3OH7rqYd/+Wi83eYXbNPn2hqcslf/hy+aHI/2vdL//vpSIg3LqpUIwl7V+mUL/VfzD88U5NeF+AovRzQBH0qWJzP2mKKxJPF03utIFQlQuhSo49/Dhg
ooo/CYvQeBvg5J8AOM54W4Dm7KwJaFK4mz8+yQ+M/dCBJecWHHX2xVR0HnQDKmMM7BqUWMUJCKZ8x86cRfVXQvJ0sJ0BWfXIrq08edSwZuwCdZ/qnRbuOuq1
/9EQUMG08mGY9k/Csn8fGqxFi/+J6nL/dfDcY+TS6tppswY76fv9adlvuGqyJksqtq6bnU1uOrNrVEtrTYsLnFA70dLIG3uHUlnq52H+3KiFquhFmlUz3foW
6hzhPdyjHnfjiXGs19iwpixNEu3d29hTVS8qL9OdJmhnGCg6vzZLYH/0Js4SjiHHW1LEfufxSD7/eARXdPInNMZT6/4+UIjhdZMetWiFM2p9xNKOI/atwwL8
z/fitP4nHDjBoXmO2XHYQGP2YlV2+nViflfe4hv9m6Y+nekZiztm7EehABsCu//LllLHcxrIVNJJ3yI2taqthTqYdDB1jeNXrU5hvsLhhnOeEgCFJhmsiz7k
o+6B/MB6GNh49fGa7h5lUrb4fbl74tsCYcOxayMZojJ/aOrIh6WgGdlamY3ThsiSOY5UlWRz4fTcysn8N0nSm7wsh/ek9lzx8J77Jy/C/4Qr7KF95l4hpbpC
tGVc3bxC8s47YWg0IGJfnK2NGvC/CeuhD3HucKrzRyB++ijEjzXE/8aLgdFaBq0A+/IzueWnxsNr/G/Chh7icV4D+n+YidsBM4k84o5ppNY/90II/+yJj2C2
nIb5emPf6SjSZsvVhdopuKU7Ea5HNxqNOikfy/BZW7p7A557Ek5Sb7e6QGSCWo3gQ6ENkkdjiJQ4+MKR+UCaMhFWuzHlERNIC8USxwUlVPwPNhf8a6IhEN01
PipCCWgAdJTsyPQuzgq9hWlWtQt/M4vWU5SaNaYwkpIgUfc+Ek50YdkHDFhQpHOhpx0A5ifV///ai23Rv6aa1HM/mCTeEgHj/un7XoBu1jEnH1ic+p+PFC0v
xg9D1iYypMRdY31vfgoXUvn/nVjQ1eZ5MHsuPom/zpKyblJnfjBvzF5Hlv+XgPtP5ynZoPAns+fersjfse8J47/b+Mv16JbQt1VTR80RVCS88G06q3zuK6ZP
7rB7RJwbY9W1TLeThVsfI1YWlergsdTCY3kw/4/u/FHui8c4MlWstQLUwB/05nV4gJ/xGVBk/dA5+K9AZemomgpwNCBo+u+HoKuHxv5fFnd9dEaKf/+MLB+a
kf9/v2wXD03MP+G//jMd1n+25/l/2t28CoDd3kQNeLnaAl6yV23lRZ6pYmfS6gfmzE7x0ezdPDR7/3fxlUdPU/bv3zS3zyPHQHBK0DrhTvbSOlmNgy19vvpi
d/v8cE2Tp/MafNgKwu+fN+KhNsItT5777GjTKn5fcm7rE/h8WH+lTe+H9dOn5kpWATvzPvQWlRMytnd4MAJHewg++CxNt4Db59bn3nmHE8t3n+od7FioZ41O
Wa+GpkJow949Dz48h6DeKr0/N9TRj57yUQ8KCcER8s7IcgLAYH6ayrPSluXnCiG66cEJD+IhujF/TG3ZQ8MJH40gg+G0v2MFgqZVmFIQkHodK8jZP7toWtxh
ozlKFOG8b1KUiR9tkZ10dgjZSppDrUs7xTul7ZLDQkiZ8MGD4jskuXZ9vq8LDjODsx1cg+daB5T91nM47B0+FWl/sKMwx8v0+TD5SpsODhMaq0RQrRD+Ga5R
2OaF3ziuXDRVedlNSpX+nvhlNBXvfNaoDVHVp9RVtynWxy1gbIT4A+xJmc23lVlN7bc6NXU7pTJN0Y8DvDqokDqTUnkohLNJtSm6rJPdfvDylu7y0hFHoFwR
eLFnY7wZYyJ1kKC6/h0dPMc3WgmWJDexMtraWNaV9oA7FR+M1DwyLbVvAZ64YNHh1OKBsKQccltFfml/GypvuHfPCXzcPY9qOZewkcIR0MZVDV1ZdmkhvrAV
wg9fNbfM6sAC1toF5jA1atJlW006KBHBO8lnfHF43RVqtaS0X8cfk5+TaVHOKpiPNXWXqcux3VkECGNC/p2T4XxTp5gHqX1pfnhugy57K3EavfB3avrnSJKN
UI5y2AabWGSQaMJ6b0oTuCKsn34WPsrwE+SrPB8Lb4YjtYA7TT0fqwd11oNPBHm9fU43zjU4K9HKPTpFa44SYz8PAKXHyqF2zXQsYRq4orUY5f2K3ZD4YTzy
0tEoonH6Jm0NNRUVRgzYChBHBF3ZqAi+8IYKdyq0obVrveP4iKnZwOIV1IR0h6skeGAtk7nry5bvUr4h/VFqCO3Uxmh9Z+60ywyoXDtcUSvWaslzWYWpCbWa
EpJl3fd3GtxkjsHNr574UjJxZrQ9OUAulMtd/fraxHS0joHqZhgrU4z1HagQonPdCi84BsmbHmC1CclQ16C/Y1SkPWiFkInK2U6tWFGG4q3WoFL1f9is3MUE
yXjRC9elKq12alKGBnTRcFMZoZ486alWWoZ9o91onvHLpCtQGv9pO5/Q0c4kYvoCOizXUKHnGdWTqYXNDX/CUruJcGOFzC7QNS5fLDYFEUQdAKUifCVMAjp8
dEiB+i5gllxikSzIr01oEouXxMA7zs4i71NDNP5brF90T9/dRsFG8gwLsdfyYgkL7slqWF8z7jogyMgJJ1uLqlL0LJodoH0awz4d9lgF73SoCMbrNLS3G8eB
4MdAPdAOK8WSJZEshZ6uS5rSsAqaxzhMg+YWp4Vz8JXkmYNQ38ceRzG0BVRYP4SWGwGjdGJCPPO0l1x9/NgHO1WYA68YjQjO9N1lE3suq9NKFegwFcxPrwky
BYguKU2GOft1B7uMOlV3dSpIGQEETofOBZOY4wYBOu5k4yQIcA/nugIalIcOWr1nnoQrtzMdmwkuWhNcNSZ42p7grD3BG2qULuN02EZV/iObYLS/fKYxvCB9
Fk2zuKp2VV0W+ULBxOFdEn/UzwrutF7pxOkU6ZGTAHwitZUxbY13IjQInd0kM1MX4qKWG6Z7mKRgJ0U6yh8tYlwuGNcxjjFgwo88HE6VFuMgD4kqqvtKlTmv
6FrKcds41faXEjklrb7mNNYvTvO0NkineE2S8Qz58nAS9A3CJnNOHSb8nzuaERv/CQR7ex4mp4Lo6qAgbjCIRLyzwGK9WYXGuEOOlnCYJkQPOM0pP/uR42ff
SdNHaDziSrHEI4V3h2pOsQV02gHwSKbKa45IJqg1l+riSCvl0eD/x96/rjeOHAmD8P+5Ckhuy0ALpHiWRDWLrlbJrp6p6iq31O2x2XQBJCERFglwAEiUWuI+
8/+7gP2z79+9kb2TuZIvDnnCgZKq3T68+2y5LQKJRCIzMjIyIjIOQS4eFNqC61eFjRtPEY/BSG1JDIjYjmj0AkKFGZWWCc5mHi9mCgO2fyEkISurY/UgSff3
pRjG3DVRYYkQVd/EIAKueLnf3Jy8GNy2hvfQ9FB3lLNp3zYnQCWH0xWAb1wEwJEZQoY5NIx0Uqupob2iPKCfjQ3aj8/EB8O7b3O5CFfK8S8oR/yK8t2KSBei
pnMAy5X1bDIxBFYWFOEBk9MA4XV3qFTSDDGrmoQ0TqRAFIhcIgOjmRPHbFPmKSVExRy0QNDxMzAQtHpc3Bcbb7rl12HbE+/mQc9IcSKHUaA8csmq/E3DYdLG
NBH4m8/oF4FkjMsag1vQuwLK6IySq5g4UXXFhgwhhf7SkkbRw8ylA26jcg69A8qbc1K5suRICit8UCSYwMv6chPBKCRVpF3MYirUGAMUx/1ZkVISsoveyqp1
IigbfmTCHz51gh7OaPQsaKncGuSrgi64WfVjuaQy8UnsfKBXmupzZkuOb+PGbVMP+0OY3iAaveUkN+qwAyRojLjJelahZq3UqtJ5FApY3i9/+KG/kq786Ant
rR19tiGWdqfb7Rf0HywfRRvdfFYXACHbYpiI+5rICvT4yOOwgxF76InysUPZHJKbAFOXCKIVmXEOomGkVAWRsN5xRL+4Eezvtu8OuW3p3Ml2ZS95Tb2igrA8
VbvWLPqPrmKRz9HzJ5QIO/DcCbOcDXcdzrJ532uu7jx3HoRX80zcrPwZchtQZQn8UBhh5BcsR/u6y0W87sssS+4U1njfw3TYdsO1xH8Ol2Mstr4XRojQ3cav
oXQ9B+7xfOVPA4wgi9mgoQx680e4wpJkSdYt6P7MH0STOHG9qTKDiz7PDE5jkbyR4/CMGUFvGQFtaZuQtp9Ki5xflZR76WvKmagWKNXbsjobGyEKVx7PwVMR
YugzjBLUs+fNH56s8xl0xUTEKjuTsn4hKuoXkqLWRVpaCQBgUkShpxYnP6RxSqo0TtLcyZeJQ4pZsTAORRbjuFyUosUndPZsj95H805+4rnpQOQpBjb1wzqS
eYrloTvsOr4bEwOFW3QKnDdlKRQQQAaLo6jBilhhyDudVxO1opFZY0p2FIUqJ7BjApaB+B6QzOqGhfBsWbkoohjZhXgReXueuC1szjn8U3GaWIcSbUSCU9Pe
nGi2GM2G86Kqc7Tp5y6Y/2+pGCZZAvF5G1IKRclV7+3lU9XLVaEjsig9L7kmyl4YxovFlsU2p/h1/SS6WU6CpOrJhMGAj5TKE2fEvBeLacSzyukEC4q/cf9z
xynJADCYfgZCiy2oQVn+wBCyYtECKichpXKkUyD0pE7Qj1qqV7944N5tRl88RJvxCNVLY0/0NcG4atUVZZVg48ghqVCn2we2s2Vkhc7KctXlaFuXjc5G2NmR
OokCeuHrLNvSNjSlVY8rnqPbGes71OubvhOYsxZodS0vd9hl8THsmUww0RQUvoHh0t/Zv2MDVFge38oMM2jYv70PSIZAAqG1/Mt1yHGbrSNhgdkeeKiVi67I
nuv3SXyzqsfRGQD8XljI3bSfSnk8g6cUW+4dsSZo2OW5Ithc7vY75qdQ+hMlFFZDFHDMOiAGYQJE2cXIdepGBqzreyDiwP1ZNBOXRnKyS1ZrypPErelzRZo7
O6k2Rcsl1BVbKGrsRqu2u2yzMeZ3BXjB1jNvq0j1xaffxq+VvhBqXuXkl1JTygwH8D3iE8rnSaik3bMw2Vp5435GQHwVhHJyDsznN7OC0IOYNa40CzqtfrGq
Ozm4fzAw7p+VJskwNDWwX9olFUGSs1G6w1jL/YwaQHojI1vjObDLmQiAFzKmNKa5SjeDWYi+DtPBacNO0QnvpmEnrlf6mBsqZv8HpsD1LRAHWSVNAd2gRrEV
tf9sMFEQuz/PxO8lh1/TKu9VUZW93AyiNrAwWs9PTFg5ojcswpk+xS9ENKWEvHQ1GAxKz9B58Safj7AY3XfRBoLkVLRcwfzZuZnMMB5xOYyrUDOvbEeaQ+CZ
w6WTy7hUfRp7AkRnFOjYk3mzJhahWHnjkTzt4bnTk7XnQCQXSCgxM3XFKyFOovKNpLwasp9iBaA9wdalBSR/ph2sjfDlzkMxLrFRz206m8w2UENESfk0uPPt
eVsex2E2BeOO4nBL2WUJmCOWASL+tLAYSvRmgfI9XvcrsvtWB3hEl2gduVaeDxgxF4F+hHQvwxxGw6AutKEZbNIRu43Lc41imBO3kAoiGXJWlNDph2gVEGzI
Wits03oKRGYUNVfGwuKjIKZ1gc7BNQg24tE5BrMFYHBKuhvDB0ZEyEAcxIqvZ7O+SPvIgRD3S1W+IxuoXK1aDSj8wg+XsAjIQFXAvS/j/OIy/IQhXyhi7y2m
E0BkDCqy7iwFn1EVEY3UWEpPcyN9pS4VN0w5vqX2x8CIXY608qQGDNHoGuOXC8UOIO4ijAKRiWfDYeDSgHwLdQiDmQ4QICrcrPpXEmb9uUgJaAQauDHjBn2u
26FSmwh9ijHGigBbMCQd50pYnT4pNhrcA9tASNPmF2y/SvH50hhVRMee3G0Xi3h9LuIw/yONzJ/Xs4IISfFfc/6SRXVLKBwo/QqDslWbrC/Xt+Tca8u89gxl
XCmPj5GgLiJjOYKWltAQbZeko1s8AFpB4XEq1p+NGXAx5CXDGt9G8wukKn4bUE180DkRNDpVCnQVSwnTyqgoqVNMwTXAqJ1ZvUw4bJTPKokFnqWeSA88I6TG
whYxG/+KOhf9bG9vQZnBZAzIBQ7VMbM6R8Ksc1sMdXqYC6AeqYjeeGCYJ4u2GTBeZhqlSJY5hiAfDb5608ib08qjEOxGki28IemUlXTjDT0tyXh9/ZALhkbN
PgrANgWFh4+RIZ1Nzd4GSRZO/QUMcWTUd82GxjobY4LxQ8Src6AeP2FgEeNlCuitY3/n35Tmk7P2KBnD7uRmdYMAyexCwNMkKskwyEc7kksUcyYC1qOZtIjp
hJcc3Z4ivufWPSJtbvbM5A+58CVCMZkpO5kiA3YipDUW9ZxQx4VX6bDpMcmYj490TcIkTKQq39sz35MRZ1VW8wLGnGB/kE8RyoFK9AhY+8BnNsHIzvYT59dS
xzSmmKnBPkWcY6tBvNkIRyhgGEOk7NiRGTDdcqliZOXZlswd1xxBHgRxZNcpCG85OYpRCRavsL27tHOh1ji1OTLOQT4YkWTZYM2vyKgJDc7bup5r2H8RVTox
0v7gQbLtDOUiJXqClMzpV4SsMaQFva71K4WMOiUeX1pvPrCpnk3KH2nbpjgNpIv+jBp8fIwx36YknYKyQpEgXcNGv9asYkCqlsquwdATK6LItHEutZvzgNhF
3lCaHHtejitZ5tiO33HIn/4VGvDZD4HclFy9mQs3ayXp6S1c+vuLe7lZczHfFLZn8cgsEwokWyvHNkZ8gLDs8Vry5iZCLtRMISwUPo4U6k2UVuhQEupJI9zv
YWH5ZOyPtoaYqu1l/v+/gK+/dLK9bbv3Qq9zisrySXxHmhhyioLnk7Z7J57/LgwWM1F+nlPjvOMjNO1q9wTj9ffjfvgg73OdhJT3cjXHXJ2gRsavQmuwl0am
et7bSJOVU9O6kTZaXNog5i7DCIN2aEKxNmvSa8NC3X4wVIdWfe8mkte6jYu26U7TKGoNz5pkrwrbmrJYsijOIYpHEekxmPg/Pm7t5lk7z3gEGGYjWPwg9OOC
eGBCJWAWbxpQ2dMVMMBBXv0TKTXPTuKm8/hmMTtD3RMZN4c6WF0y9Ps2JjfMOD9T06388N7eG5B44RZdX/Rzck1Gzk8ygbmH5YO0P5KSoM+7ha6pzz1EO33z
KWIrisHqGyj6oMY16LlZL78yxeKLeoOGm/SeEo1yb6jc7CYItzl/6p5tqVKhdn3+OEzkn3yixu1LPumB4Lhxw6cEOzSseFH3hSG8e+kDN/XyN/6uJIyjhMIQ
nzr1bL7olLLkWWqsp6ec/F8oI962RVJUaUW/s2P7FO2Wkxeg5EbF9o4/xI2Wvqwiial67hRlQ9j+hsVsAVOBwp4jI+aCbDeRn70ZAEmJkKTUTbTGECx6QpFh
zCWEh64s/Tutnb1oki1bnDMZ2GmqNJkaZpJXVOmhdogsRsZZqzAQJj3RpQGVoVKb6tHLksfHRfExgG4l3r6UL8hH7nIg+ImdnQWycRt3rkLmhbPh0F6KjkKz
l7hffyNe7U9V61fqDcSyIVbFC/mJT+LxYhipo2LoproW7UXGOfKteOVT075RrjBqIcIn70UFgLc/LEHVkemkyxtdaTO7FZ+XqT5h7/KL6IWz5JYnz+nDlJWL
1Rwa++9E2IeuyrYkyrvOPPMeyqjO0o1O7iv3amBZMb/q8F4dD+80BDJWAcfZDhz5hHLKNXOo3zcmQOoeBwJ4WyuabmSY/6oMrMfH0Zi8V3M+PtHAB/Eyf2Ig
cBp1OMmAorfJfGiAJUL0Qr858risnsK4oLVQTjODwPjWDuqpkCRlZiFMdYiNE2CZv9nhxHt6eFnBrzTkTHgwDwl5ccoFnTgTkKiuT6DNgNKxBdLblFL2iXpo
CiounYLTp+WTVOwmiJWS/rA9OAWIxjin/OZXipmS6CJnV+ESDWNoQiAhIqaG3I+VazD1WOG3imGdS4X3KVfnJJCJyDM896CGpD+r7HcZLYDmLZUybFif+9Fs
EWAYniRekDmP/aAsJ3TNv9r3pEdboOSPsazEG+cYmM5+gAFSYCoC0UbmkQqCwVkDnaKyYLDCvSgKWLl5J0k9ZTOUBp0sFIzljMzlt2VEFpVcMu8D740AMwa7
XzyIFza7Y88Z1sMoCpILtBOXJ4maZiRosVscPMv2hmAfYi2DSOdqo+7ddvrb4IFtMcOQxTewPc5E4lqAyrlSWCro2ucDaogdmURTlKAF682l+YXY2bFMwATP
an5QsrDAOs1b8NYhb90w/Z2cp1dyqgz/x/OCwsQPjATfFYte7K5MfdC3KFUnfEA6eAVK4uHw2ONAzLxysCRqpJRpIRKh4jFh/a9xGNmehQEQpP4HXdN15+jj
IDg8lPQCmuM1Nmk3D1jg0QZiy1VTk9pEVjhPPOmRUzeigzg7GQ4HebanhumSa1887O9HvY0nA68OElc24PTtad6PVLkMZuYM5EqN4HGKvwIxw35QQ7p0KS5k
/x5NaNzQneSTBKARDzHIIx2sFoPTAqbp0xgxnVheLxzS9EnilgGdru0FvIkqI3USLAN7syn1lNE23e3HgY74rcIlUhMZHwWX1DHiOA9zZIyfn37p9FZO+RPY
eWrCCVzGrrGKqVyxWpJdrcgxZLRl5ocZu8gGyoKv71XyIKopfC93++pdUeKNgeNbDKVzptyilbeATVmrZv25WsNCucTBszQGPJnEk0QMvEIOREgoQ3mh9H48
XaxbwAPM07Zjy3EMvWV4h+qH+9zkShqy2/+UKxd2/XKW85T88fEup49U0VjXxgcl6JUaUmq0q+zuda1LWUvVUMvi2p40HftSsYwAl0hCyjFUkdvWws5lDjmM
zKizlb0l2BhZ4lA4RQpLH06v+xOlNE0CeVgbBi/UB1I4ICncX2M+YbHUpbqzKgmSmYLV9RAXpK28soT2crNZtKvP5TnKTYt8aN7rS+2a4noKWhSYegeBvLd3
Jcn9tR0AjulYrW1HGhI2GHkNTJcWwTs7EhdJ1L7KOaEHRTp/WdwEP0kqT+THNDbUUMmZHeaGpkBVDJQ5dnsdETW7ZypYpToHmLZwim78/+S4Zk8fOZsqhExo
DKJB0FMHl3aS16fnIqkXY84iIaGwkoRDYoGLYLRGEbMeWw0xVBz1zKkiHKUPlGgDR/nOSerl9GyrXNRIaYvxFHUFPkF5D5XXcPKMTr+cQ8zAsmL65KoAvfIY
wO+5sVA2XsRXV4vAPARIc7hYfC4x0aB5L7SpeF5xmLN4fIlN6C9lBPp3yUr2tyv1mJxtb+JZ5a2yVH2y0s/QHbJ5G/TWwIJEz3BI8+KTwSdm80ODTz9vkJIW
lY1TQTrMXWvhsi/Me110AyLIOXwT1t9sUxkgjKWDm3vSE2w/e/gAXLj5rD+jN07+ahc1+ii16pilbvL4iCYh0gmJHB/29jK7AnoyfWawYis6DmtkHBwkqF2o
6F++Z1JSE2cHD6H2mN32VXUoYoLTL4PTNP4hAwilfEoJyJ4jTypIceBLFk8c8ho6pGyQ92pQVVm40/qk/sjXecxzbPoJ6zDI812ljtbaC6FMIj1PJvUWkdJb
ZKy3II2FUJQBaitskVrQ0gBlMKNL1DRMcxG3MyJ+tSs2Vo97aBAskc99Dk9xCcQ5MhaYx+zuM0sI6HTgTs2c0s4D25xKa8tEyf7SplJ44OQnYqGU1ouSg5BD
4p6vd2eS7xIHhLmrtiOlt0KGWnNIVDk3Ls1LJ2zYSOMUjUaOOkfaakPJG3cqxRYB/Kd31Z/BDy9QaL62L0lIJ9W4AMG0LQOnm/4mimAGWhliiAuhI5hJapgZ
xCPtjGJwy8aWrX1mclxhzoV1+6aeN69Ec0rXQ1jLXX765JEh7+tPHRZW7kilLWckq5XcJH7GyeHf1eXhf8dztxWnSfJ74hwsrT4HMzRuU7Rul1aM4gKzW2py
5rkpqnp4N1oUsyShkO/Fl5ceHbqh6rXCKkarhUoMd+K8VIOg1nNU0kGwPI9ca8rMeFpg4xc5pYBm2/VJxHap3kh9UBDs2euMki8ZaqcNGouwPD79eaI39L4q
8YIYH1dg2XxRKZtLMbwgnZtAqswwXCVpj5Ho3SiiR3nsYsegfVtl6bL3HXVci9hbB1pBO1GU9p2tbnuuIVh/niS92Ca95GzGn/YjfomJw9+fOlUadgMl0I68
+mB5qHJ2qSKdGwdYqqh8DpqpE+JcaraKsH/FvL/ycG5+S1rzYV0VbRwiTjHTlpTIlyQfMTAzeTYDJOwqLfInzXgALuZYD8SayrcetEpuRzn/s1mgTM3Tf6hY
vEi+pj2tn0555asMuL6B0LLdXQJljW5U5h93N46+L+4Au/0pW5ZlnG2oXuQSVejdfNcCIivxtoDdQS5gN+oF9Aox+mawC9Iv/0/m2via8UwvCSAnqFcCvMPo
bg/kNpOmVfu8m0do4jPHW9bES9bBC3D/qeAxYmsAYO2qJsTWIEa1S0o+upQbCYwRSymq7pO+NwyFC/jYv6Pm6Kbn2ApYulWCGTeHmdnr9Jbj/IywJWa/FVmH
Zit8aOgjkt+76Q2mc4wvgZ5BtctFcGfRoVZtSnpl6683aRZe3svbK39Va1kUkyXFmCw1DsliAa0EaWtWW86sLLjLaunSuoyjrDaJF1CS+BGHlKn5i4Wl1kY+
61kNNWH6YQzNh9l9rduwRnuf0turcWV9fkZZukc0sC8Hv8Fx134DiNynq46VzgGDrmu6JVUgXKK4LSIHtdswDZEkcMibGuJe4QkWUfkBdK7iUdsyD2C4bBZw
oCkgLgethjXzk+v+07U6jXwzoj9GFeAYxIybK1Evi6saRubwk3ueE3FTA8IdXNGEWXOMztPXFQ+OG55rfIEaMTvV7HJbRpluJDfGbhVkqqDwTLUO9Eg5rjEM
LPjWxJ9ei0Gkc38Wr2t3qe6JP0V8FffUYS4xx04fh7oUjOSgLXojoEyFXKIa5Ypd6E8aTOMIHt4TfNSdQH15Wwlo9fTgCBq6mscp5i347H4X3qBeAYiu+545
1RYuyoQQHJhzII6wFvhN9cCThFsnUag1G5ZcatPYT9KgD2VNa3UHr6/uYf3PgZqMXvGavKu1Pfcuxfd6RB6aJjGAxy0GC05P7rVmvfuS1Qutp0ts/biyU8a3
6OPQKHap8K1WvQvwuRKDy/evV6jb8dxwitGv6PNlWHBxE/YKrAbj2hVVe2bDLxsZN5EuZRPHz3xscbWr+oX7nRLnilRA7/40u+oWSf4sx+yez4PgqdQmT6Qz
IcHeXxQLn8hr8jfmMqnOYpLfyVMaD/N8f2tCk8ueNOTjiFBfeTeeCtEirYKwUIbZ/GOcXAfJ7xfxxF+cT2Fs/MYVFVzMw9QKIxC2omll5RMMe7vqoSWcVuoa
fkS9gn18LnxNSrE1KLKOcnALkJ2HcdvKIDHTNYeZUF/gcddOYmck3sFaMAJVUVIUXxn0B2sLntzd28DmoTYa2POUNMAJ8MCGoyLJ8J8+3X5K/LUnzaoiqf71
h8MBjGWNJmnDoC7q9XFsO2xhQ+/ne6KaCYUbZzBKx8qEP7SnznAqrViJD0TDWzcUvYt0shKhTg9Gkfk6nhXvwG/oSAP8QdjHOoPQJeGOzGM0WHAWVPjryHl8
BDEIzcLqhYoUFhVXEJBa823smRwQpkK/DK9uEmR82Epzp9kvNptrIaAWNi4F2tV92cGX9vagTbQrdOM1HomnOjCubE0+CEx7zJ2Eoqe6W0OV0Yfy4BQOirLd
ra8iGMwQ/oUxY+SfEBac4fuGuI5ClaHSX/gZibHoeHOSjyac5GLFPhkPQRVNEjvBg6ZhGa2FqCoqXtvG+GxlEQw1HI1pujo2ynUAfQRakbpblkkrrb4uGiTP
Ydk2/JK9KSODeoWisRr1SmghIkhRwhQlW27HA/neQxABAUxEmCPXnFFK/bxx+njo8EdCKxJjxIcwjP6ZCFdViF5FR38KK22yy3IIN9MQ6RRKsU6fKGEkrfcM
Iigijw1lxE7sAQaX3Vz29vZEVD9Jt12jLPJvwyu0mTALF/GU9OSaAl/1pNKCgrsjuQ6BPOLR5nQBEkQ/Rvch6XaUki8RyiqYoac/delIbzHQaht56GN4J802
gAuXlOvVXWEUpsthHffEx0f7Up7U2OHgsv4FljoiBregrGEd3TvtS3TqNKr7UH2FCO4YRX5lC75oYSheQG+C6Ql8fZDztVpigdjBMaRYFguIOxtPJqAZvIqH
Ymri3PKMcV4qFuS/n3/4Fl0+0sCmSw4wB8InIxBOpsvRSlY9Sh7lDOf8CyD8RI54syHG0t3bW9lLQJU+/2xoS5GE5IN9xfbmO818znFsiUyNEwx9hS5d8tgP
jwdd4Z1MeUvYMDMiw8ydBONHY0xjeP/xcQFf/4QxFMUJ7gJNJKVJJZ/h6oWH8HJF1OBPFKWY3LqsT2UO7aW5Cn++PuWzNTeVqkYg3JlUMRhsW1LMYFjJttVi
OUruCilPWJcxIh31ANnFcd+PQLzJApDILPMhZ1XXj2MS4crPL/0ZPaw1rHLb9DCM4Nkl2iNaFIsW7n5CTQQKnguQPEl4k+qaCl7zhYlsc5qY2ydP3ggJiklr
P1fVRslLtaSXUCiF7WkYPyPf7ZNo96+VnxZECkDSSCKp61GjjiFlFDy5p52tAXw+9Rz3a51+tgKjp3LKTIzO6y/+JvxmJCXkJOUd/sEEfiQNd6RuZHFlKOEs
jIeCKL5tfcxgEydtXbtRtULU424DVgFqL2dkGsHotLfnVbWZLkKx6LK4RjUrWuZK0DPkEEQtXn/3sALpHn7nNQyHaq1r7YOOJfQ1Cytd9pf+XW0N0rTZKYwG
/aI+YcVnu0SVdI/wdkuHkm0dyuLVi/oD9Z7tDtbh3txBN+COOuPDQpDdmJifnsRZFi9f9HWu+mwHRDXdBy4odQPwP1LU8qFknU/Jmstplq/tWdN5aRwDWodz
NBLlleaRJlGovYzVdsk2M1KFWzHEnEpPhkAn6HYEDnaUpucutfxLTLWm6vFtjUHSrnctqcg+bJiKcFEq1HGyTrPRMDvYMm/EUGSZ1FxzUOAnlepetd1MMtfA
YkU5OqiHfPj0k81mu7pGUoujxT205Z0ixnhurcm7WXNTtauhQXZhQouRu+7LbM6L01H/SzE04VbyPzPHY24BpBNdAsLMTN2uODv5xXmLSRnSv4tj9Bv4mazE
i5Iyv+PMjG4VYC7F53PnZN4yY7JR3spa1go1s8YR2RYYuC0e8l15yG8Df/ZPHPJcfD4/5PJQSYf9eYM9Lw/2BTmX/6XW0GLrGsp4JKXVY6wbOmtMgdnD88Zf
fPWc9gYjb+IjzfP+6yZIM6RuV4GPtnPzeImRntGKLpwG0TTgeLjXIPvBBapUkMMMMkzdg5zpujeYJPbDyr/C4yxqM5xRaCYynPHIVq7v3YbB2nNZDdL3/MUC
SfNFb/Cwcc96JANf9NxgomJ3oqIEU8xF8Gc8kJoLVP3M0U8UZJbAPvjLr348GB64mLsO7WAz2zvwUBI+7Zkq46Hs2AnGOVv36thXTPjaE2qZAfVHByejaKDp
H8NsbntRsK7BI6HVQUXIVQRvujzgBMcaopHVDDbYWfD9d9+cxssVbFEcjZZgEA4zERWs4yiAwEvQtEehZLxgFmIoOfoRoALB2c0mAxnfGoAyD9MsTu5H2dAT
ACAXWXgBDX75ekwGcgAQ1/vVgbcPUn4wsTGwXyl2GAJSZlgIJo5brrGCdcZmVPgc2yF1/n8O7hIAAEgQoncMPEz6iQEEXA3VzE0pGO1FbDfcBownmZBOQ9cI
Nm4oW2EEobSEUAcwI4LxY4ZDMWGbgy8eAB2LQA6czRcPmQHEAwFFb+O5Ozvwcjh7fIQfhDpHi1t7mLhRfFd9Lit+DmceY8o/2UzMGAuvivdQ4++mXLrtPXc6
GTTdxYSiPIo8gDcT9oNM0pMs9mFFngADtAzRqO2C783UTjJLkn4LM4FTGb+tbgutyAyEG/UqToldbE3akLsqjIjI/2TWkQH1ApHKynxmutM7J6ubySJMSYVW
6jg6Pp350zkeZ1EyasJW6q2uLxpQearkIJHx1vduMN6ccCZlehXVmMsgTXGlqlBkQB6kfpUiK+vkDniPJ0bhbCijIKAHAqzw6WR/Hw+e9KeK4ZkxdtkgkNAO
+dyDVZDYsFF+YubeKswOabYxDEPlQ+HRDJ8KhyYUzG6hBjniuCjYK5EET4IPBZWIIkgj3Upc2ogo/H3xidHhvq/r9SORpE5Okf0gnhF4C69hS5jreiNxmXAt
AIBQIC27cpTo543uJQFtTK9JMwCU/3cJcAKct+NJBELP30D2g9xNUL+emzlR/XlkpLYAkvnm0CPBORF4Jf2tOZcboZ7NORsk4gViI1QH1s5JkCRxsv1Nrk+V
PN0M5r65mcJ2nD73pqiWfzeMLuPnXsQ6+bfWfhJRRO2nXxTV8u8uYn/2gndFtfy7wOQBwBV0Oal2LuXhCcbspDeNwDO2zIRofka0pSai9EHVkmsINzohi1GY
0/qLA4ZchY2IupkMPvJXMZNtvMCMfeZBueRGh5henM60I+2T5bvxIAGyFkS2j0HIrYAB4APPJlqDLXnszsgEMlTpE+WgAWmjAs7lYCvDpNxM6GRhJ6jH1w7F
iZNReuTIGU/NMftrP8zkE9t7e3Hx0aLrHQt5BZDiLdgy63y98TDaMD3GQDXPwVO2bTx/2ReMFzCNlT5A1ZlmAFaJM0z6ajtIHh89YlQjvNicbIOgWIUmYlBy
8njjqHgzuak9wxd+HjiDvxlcwb8COIDZZQJkBhWuAIekZlWDEs94QOLmXxYoit5WgmXj1KeYoaJqMdOncS2LeX8GYv8vR6ANHpNTglgR0kjmVBXbL0i+IB/I
OCOZrIyxdjYy8p4wfUDSa4vNI2Zaik/9UWNMin2G/DCz/VFzDCSYf+VMZY5TMMcA8qyzYBpl8nj+4SZCq+F+uunnJcXI1Y8wRjMlNVHbmkxSS0ICMZnJU0xm
RNZPwy1cZvZZXGb0DJeJOUWe5DIT9LzkblVwmYk7lSKaZseILQwJS9i/gPnOF9btJyXe82XfiDYnmHWFrG+FFKT4SAVoZTS0FWI4Cai5uiEpNlB4kMtp5sXX
FAVZP4Xd1YiZBzV46yrW4lItjrizySCPSpVxyRcTtcq2MZwCDBv3QRCqPrwkaSqyfHiPv65g4/BeXLq0XrGAyQrjL97zlWIsoERcKn4LisSl4p+hSFy6guXC
InHJpkpvWctBbuHwTAh28IBnQpYXJhQpgJEWbGIGEuY4RYq0kj3CajLwWh1MrrqEq2aPkr9OBp2g7V5NBu1uz/0Ed133djJoNQyLxfuJjTKS0fjWEEva9Gsy
Mf3yHzYy2heHaBICh0kSEop+h5lrkqFXqy3jSbiQBs9eH0rEJVD5ZLic9FcT3UO0RXkY0aGcKw4wXXlO5vLh4diUch6ikffFQ7ipffGQbbzxoML2yEMtCEAI
ucdN+Xkuv7kgkmwSU14gw8/pGdqf6DDChX76/S0dp5dyfYcS7j5eOP3Y9h2iCogId5OBcDVJwukcNdZxkmovwnsjYA/ZAOtbgduq7jpc6Ycc01/dCl8AeXtf
kxmJZcldqSSXQuYyiQ0nGPgSyS/Ku1HSPVkkHCVFO5h9ItdLPBLNF8zChJN+yeLgbuXjcaBqEURxjLzlniO8ypGOisGN6Ai2xj5Iemhj93SSd0uk1H4ygQ3e
ob8Vr3m84tD+6IqF3Xwje0nPZBeLJwA84GIpZ3amF69gM4YflRSaPLygu+wI9tEoFtN2ofrD3/z6XgQ9L37EaKbcKz44RJJXeCSi6GxEkkV+/1wW+jTiQqE0
WDC809BKnfG1bO2ueK1TWVeQ3G+mRhsBg3wq4GsM5jXMN0W7p2/z2L+D5XJKq+U5g3gBep1VjwvIjxVXCWPB0yYuGUUqYedvX13FIo9dKn6n4nchfs18dw2V
7m6F7/PGUpeApOjE6no+QStB+ZW5utIxhAkxKXKEihwsCvebXw2ieg5zdKhg+VkEmI4PrDqjVzKGO4WOTwo1aJ6QwXbcINDer4UJ5gpZkI8CLduQeE/hqMW1
m8FjMU9G4EldGePdO/kIqgG3RxkGZdvAICnG89WgMcz6lNX5M3qiLPNf0J0kmN1Mmc2n88ro1UBGshoCG7SfiTbw7EFHSpVVvozqQAn2IxXjt4FKxxLA1SLA
INvGLbDixcrbkemcMc8P+DcOFEqluhE5OHmUVfMcQGn5PJW21Y0xIHipFKQX9ybIZzZW2IYaWi3AOO5pdT0Dj8zaD2H6RlgYc6rq/iwwQg7JwJO01OT0rX3a
wXkB09TLgGUq9CybeWxOVEH5BIpWUQjAuJcnVQB2mapQvlaZPqfqzQ1Z3pQGE2DESHctQHIrg8nc6gg5UmFocpiBGV+i4coUc3c6RFEusSJ0ySR2rgA5MOW3
E4NTXGGz4aW9ljgp4/UJ1Sfwjvhl+Xo9jt4wzQAZWDWp3WsC5AWDOm/DQFJaILmv5QDvVdgcEdKTjobeAIEujUZm78S07sJk8tRfYaZvEIqEec43M0fXy/wr
tBDHhJlff39x8eFbD7OSGWn4JDY83PUDWFUYweU/3Xt1/adNLi2QgMpiC1ROVHO4pkS+p2+JAbTnMoER7Y0oNkj7f/Y8B2aaWSCf2Lvaneeo42UPpQIPg6Wi
uuHntni/rcVEAdx2sBlEGNupqWD2uoyqx4NQo+QdBl/PYON772fzuj9J7dg5SE6Mu1eDT5PHx/RVvdkc2sUJfQp/3PxnVIaOV42h4Nr7zKz3VXwpfERxKvse
xigiFF2o2Xb6RZilGmYVE+B6DQAT7Lsvf+levaQzN6rgwZgC1MAPA7E+BSLe104cFHHr8dFmrwmaBw6RTeRuaPgGyHPC4RBt6HPx8hUq12Tb9XsKwyawXRff
AUcDRD/P4Q6HhXyEI9jjxoPA2BygtZF2G9rbS2R8djdSN6jF2dh6b3FOdkK17hW2JM6r5uOjus3glrLACKiZ9YxKQ0CPvncv7CZiXMsNWMMN4GhRQdI8sJv1
7r56IXAOWuwMZyAYvE3aUG2uQfIhYLxZJIREp7ru3l72VaP6BXj0quHE9ftBZkb5z77E/p9gudG9r8yx4WnnRqm0c0sCIGN+i9ZCocO8Tpxyh7kyTE+xx+IN
eEIdvhskZoeTLxH4J1he2WH0xuonsJFpAlC/c141jEmFwUIBTqtOLftZawwX5hcP0O7m56xOfPOe3tzIwOCx3g9W0kNRJ7IHDoIU5iq4faxW6DxP/VmPnfoq
1Z8M/IyLkHvHfOBJ/nbgoWWedyKTK8Ay/xptr2Bln9Ia/Q7WIpDm6pczV6a0Dd3ELoo2D4I37mvOWIig/VBLnk8xwsStSFDp1BMIrSIAcqN+bhiy14GgU6Mn
uhps7+qGzvslkw5kyC6Je5kRjv1BpSDYygnRlIvTEfU11rFUcmMIrDzfjTqzg4YuR/Y2x7+ZBPokqksNAr5hyOePjzMpRSjo+6Lkq3MzA0hQvYOLOicCq2uD
YOMHBR7LfGHj2I6M1b1DY8A8Bk+8AJhdZDD1jo5eI2TPbO7puCVv5DIDsYItKR6mILEnsp2MOeS/5mUaOg1wZcpKedCO28eznGg+6KfadTHX7MOWzdnNsXKb
spP8O6ChoWdkmPYaHkZ4/4TBujz67nfBJRX154Zh6v3EsYXBvjtRbK3Qewy5w25gitlmsSoYCUQcy7rDimeOitIWY+aMGlWkkJG7RU0jBtjhbyZKnzIcquR7
Wsmi4r7dU4C3HVv1VR6BoJmR6JLUBGGRvJZ9ElrMXZlLSBSLlQYt7wT5xSe/TPrNXZlVRw6F9Zy7/TRXLNQfRoj7gt5ztz8Nco/ujEeL/COaZwQUXYhC0oju
qgjmu6ZmdFemfdJx8aReZVcH41ea0l2ZXkl9DxWIemb4nszD6MoECKpSi2H4CirVXckni8eS6iCoMduqIkLyWqkXMUFOLi43a2F1z/D+m5lQIM4D+2G3VoJW
jdEvrU0CNC/OPflJ1xbnYMzO1ow6fNQA2PuFlHeHMuODkCZwV3fpyzB//qLGGwA2WhjPkDdcbOrSeBUPVHhv5T2Fx0YFG8wB8Cbxr4Jo1r/F2P9C/ORcqkYB
ZnQ3bhEr+5+CjTtKArnz7JSWjNpXdoxdYijpjIygJeIA5rI0BPUq9ejjI3uSWBnvbcWwjOscIpg6coAv5WioeGQsjNxXpaK6QOQMYmVUriBXpi5Lp1pYIcxg
+lELLOoMdbC6/ANHgAaE9b5pgM69x5oCeOhP4zYb7vmkEK/QLU1J7mOFZyrBQXNTfhG5z5RDVMLXibmAwbhh+tGn/EHQPTpnyC04UZTb/K/tGQWi0yEZZRsU
blEF/qSetABaGod2BdneVbSY4KXvBEkd5j0rBH4x8ZkSMnjbZxVrVEwnFpNfhfnlCmhSPWPi8uNp6vGYnNPQnF5RaE4wtNQ3XpMGMbnXRGEBL8zX2DYk9xIV
ma+08q9Iw8PcS6LQfK2df40MHXPvYIn5QmdTFVmT3FPyGPxT3j9GeMc+PYWiUtWi5Cc0kYWWSYv7dLtUpYKLwWJqUmV0LOMFV8LQQTLy6bZFpsOVVqLPD/ZZ
sdGmAT7VqKFtfmI9GLUqx148+3CDoMzdmQZNJegYDwlGp1tBZNb8hQGVa7q5FdtyAOTjwurtqqmZgnx14yARyVKp0HkCa426ZTCaTxUDrDY3tbFRLQ6fLnac
TMUGfbi2L+mTZocdU1Odf1QXTYDIIUQcZ7Nxz+zKZoYFsLFVSL9Qyz3ctkPxOWw1tFtlaJeObRHapcInoG3WLUPbfLod2v5UrRsN7WY1tLmuYwCZS/JAzkpp
wR8ftwFetDgsQLAAeFGrBHi5BDo9927CXmvrScFwjkJtTacfVlkK4JVpLUeBm4zR8tGJRsF4kKgjxY17MSF/M/h7t1xEGOIvy1b9g4P1el1ft+txcnXQajQa
B+ntleeuw1k273vNlif1IXSNfkpfxyh4Wg2r1YH/yK1tIRLfACok8TVGjOYAwiS+wYSkGZTWqE2YkCaG79vlqjX0ep76Kygm37/8A7QnUk+A0hwN1hP7YuKO
0H40IvfLSsMwgac0krOJK1YZbioUJNF9uGtCN4489x5+e55716Kf+xaVitD9tSZtcMYbvdwL9H7xjbGzGY8BVY6kZY20fhm70dFAeV+zbJyuKLskvJ4cmaYh
7+KcZ6sMplk0NSi4ZnKmh2aL4i0t7IbzlENrviOSq0FbzRV+uSDJBvJM39iZoyNKCIhkQoWC/9ambEtB8WuknxCjrU38RLiWVXcCnnvouOI2W0cYxG/sHgE8
RY6sI8Rh/+hFOJxHVvxPImsePSWC43OB93C5cWNCt/Dos9DNPzLRbeVnc2Ri8LO15IZ4GKQd8Qwwfdb33jcbVvPIP7KOoIvNRqPW7Fl8A6Owmr2flu36Ufew
dlw/ahz79cMu/EcPa816q9mp1Y+OWotau945alud+uExFB8d0R9duYmVGz0L/zQXrXrXgv+bbTXrzfZhrd44Ol50at169yeY/+kiXBU7XMLylGZj+o+ZjQXN
Rvp5szH9zNk4AmjJ2WjiZDTkdDTx5qdl7bDW8ZtWkyu08IduGk24/un9sZWbJXha787rrW7bhz/wH9WstzqdervRWdTqne4xzEaj13vdxHeaakoa9cPOodXs
vm02cw2iO/m8Vmyxhk3WqE1sslbV5DG+ZB2/PX7x9N7Q9M5+zvSaO8PLpveSpvfm86Z39nnTe1zvNJpWu95otKeA9N0uTGCn3ui04bdbbx4fWo3FYb3dBai1
AP5HVAmGAuA9hopdDDx7TFdvO/VepzuFgnbj2GrACjzstvAxVTmqQZV38DX+1k/vATmOAPzGTDb58hZfNIspXEDjh+NC1Rr8/6dlo9BKk/GhiHAvnuAVTfDy
H7N+5zTBq8+b4OUvvn6PalXT0KlXzMItTuNroxiINc0CfEOQAJiAlqQAAPzWi0F/dZQ3JR27nxTLIDXn82AZqKw+LAbLoi02u0/a1o7d26MXBsB174kfMQxV
cba2pxESFQS/Es7YfLVsiprL7UODMeKXLUT8Mm2bqmOfcxwiGeGs0mJVVcbQPnTUDDgXZ8h6qGcULsLzF9l/BHguC38vvDFwX1vMOXPdZdXZExVMu1Qys5UP
m52SNa181H7CbjYPLHzxw0oYAJvjsR/QvUEYwiogeIZpLWux9cPVBEM9o1n9h8KT5URkU1TtkNK60gRZ28rGUeYDk5wYlrLq/W/jLLwMOX5FuiWfCeVyTwYf
7NFYJyzBo9ihSLdheKgIyQlNrgaDARld9su1doxqGPI4b4IZVrSqbER0EnFtNqKdKaRjPGdXw6BZtogpYI/0+fAYVVkwZsrS0TcfoE4/3xnlEWH5sltFL4Dk
if4iEMgpe8OWwAhCtATGRCfCEvhkzbEuH4ofoHNNDC48VVY/4gpFR4yz6oh8hWhLnNVpwZKK8z7FRDrDCmIigq0u0ZXsfTAL/Yoi27NXSXAZJCmTr1o6JVJA
sfAdz+GqIOl7WOBJytAXPWCTZrYgvVRXK2HuvASk4GUvvFH2DRO0A1jxB1cUMkUVvQmvwowL9THtnHxoFNyjGZvgkscXuUINxeHw46N262EnKTeREYHz00ae
gBkG3Mh2RCNlS8knvgizI20u03zLVFEYMsimgSS0ug3TjhBHtDKOg8SufUFGi6x8hVWMR9jot42p6Gf8DNUiK31ifSnbGMjc2HUKYWY/iDzW5xT3hM69adcz
rRk/sVEmW0qansNvL96/E+mGMAqFMKXELSwNsoLPn3fpL9LAe3xcKbxdaQMRZeNRGIXuxK3ZCf21v7k7tmH2txH2HIFN/mYixgIXyfeH28M8PBSRCKlSHiGG
7ODPaIjQ7iMh6IvAtoK8mgilEmiaWHWCzla1pqS0gxGdQ4q7cV8V60IRzaeB6TIfdDGG28XDzI1bqprtA9uDtCRv55KjHq+Aehgh58VS39HExnmQplvimSCb
G9aGfTaRcSnivmo0KBAboMqYMIsJkQyOROGE7UAVb06y5P4hqjDelobXobMhr1qupJ5DsZhnbqDSjLuiDa5nNrMRMGWzcLk01Rp9wRK9NC1Q9Do3201yOUO/
GjT39swg42LTcHIbS24n2Rgzr5ahNO6kcPCCZEPvknvEUQ6/DFSKIwdlOF/5lKYzmVt2pnwD+uLyJCIzxfJuZ3YKx54MBWAcOcXaIJ8cLAUNgB7MJK1JNK20
q2s7J6rf3hlFyIWNMdzbe65HCKbbI+j6E14BACQyNkZngOAlzgDGC7QADXdOgwvL7wYuzgg6mQKnH05ussAuiRfOvlfz9itrGSKHczLVQfEB4torVNoeL0yT
sn9UR5ob3ZMADbI+G5vV62ib9qDoflM/iMi8Wu7YgX5wp8GeVlNn7Vqk3IzIdBj5BpAgU0VwB7nUy1taM92GDJ5W0H350k2UzsNL5FilNZOOYtWgZNLlOH86
A+hb27O+I+yjdGMWMsZWFCdLf2GJYPzkOLKI166FcUct/9YPF2gZYt2GvsWr3/JI4Z5Kb8yHnNUJOrPWy7LGxvri4dpeOhvPzfwJjbtfa0qDFViU8OYqXoQY
yo0LgS0IbikfnAfri8CRUqhOWcEHWTOcwmPe2DdVem5p1mQnOnPyO9uLF56000jIMg+QCLMpKCO9RWjY6M0qTOWCxDjDMjUB2vqMZT1xIEbyGrIUCZIbEteG
hntS1T6rfJYl5TA2X2+RJZ4wqlWERV4I+lZca2HiaRlJ9eLxcScYim35CoOdL1cYH5WO/uxtTTt1ZTrWDzYYHwgL8jOrNSFku4UX1baFSdGA0DTBSwxnAtg6
KizxcjWaYylP79bY/o6nSxl8aRMxaG0obIMfHxvSQEwefiG2Xk0cWXxFR1+I2nBVYRFGKSONuwmdMbJE72KCeC3G4zHkg8Y5PJgXUZkf4ujrxU3Sv3KBx6Rw
w5/g6n18kwaUB7B/L2/JdEzdLQIfbieGGVpQNEO7zVmhZSiGVqyWSj1fQQyPQGzXFuB7e0igGqZROPk9bmjBuXZkBnU/nfARU6TNt1NllMl6CmG8JZyqQ9an
9KMKh94c3iidjqDEQgMzVGbXZK8qrtV5drEylQ+H6Jha8kcuNVy06RB6NGWAmdckBXlv25w2qdwNw58zZ06X89CWBp1KD5dUKtyeaF3WKXxFGe0VDQZUGynb
BShn7uJz+UD5bFdCOkgrvMlLNYs1KpzNi++UaqCy1zBWzBtJbgWP2ruks7+wdB0l45KTvbQjJY0iEQnt+z9VrwGtbZZ0dFnRrcrITysWyW4/Ckqlu/07WNTf
aT+F/hwIy642bNytCrybs3vcuCIseXDkUJTwXdNurvL9gmGdaiE5ctUBeFTyahB6dUyZqg7axRdNk7vKLxZs8tQXY9lnbX9X+X7OPE+9PZdvm4Z4le8XLPVU
C5eyBWWWV/m6abSn3l2Idz+hcWaz0W4BYHQIAiKBlIKDw2sIS12vRASxTBA1T2fWKJImakkE2MhRIZnDQ2YX9gzyQllC1BlFBXXAAMu4tjBkQqSCkIiFjVfF
hYvpcIsLUzZdXply2NhUYbFhGGh/pcrpu4UlhFaw0jAB7WM/HRn3R+7VEVqpNZsijveEDnlSilajo0iTzofCSCe3wGBzXGlv7N4dDR6ocl9Eo+Y3+ugyFPJ5
Gb3aly2IBvq6JWIxz8/fWtjixj3H7y/8FUedgem75iusj815GG3IRx2DFwXZOk6usVq8BA5bRsCmGC+rORn3eDD9wDBgLgDguhKMaIIfWAeTlNhrT3HneJ3Q
VF5xRnehxBm7axgktt/33sNfS44E80N45/BXlszjyQTG8hZ/ZNkMRAYoe4M/omzjXmCDmMsKWsQfz52ubvrexyTGxY0Hkom/hGdAzpJ7z73Ch79P/NU8nGLQ
ujC9hg9LMPAAoUAMNE7hmru+cc/gS8lNREGivO/4Ai2e4tUKiDE2sqIgOFeYOsz7PWdqCO4GB3+x03Res4f9YNbqdpvHj0nqP87S1HkMprMUuPy536pFIBis
fpztP6bXtdGP69/Wa+N958d03x69rv3Zr/3UqB3vHwzGD52Gu3GgLXxU/9Jxhl8cuBl+ZASVPo3hVXjzoeG2m5vfjvi9MVQXl/ys1Whs5DNnCE/7P84emm53
g62FbnRHMb4wU3nyOrMbDmxl36Nd0Kmfgri7L/V6TcdN7ijAgRd6++inVY/ite1oH+F2z2Ef2ATWU7wsPBLNtNxDxw3vZNBikGQbd0fN5vR4Nu260aDbPmpK
6zYrsTDKkZOxJ2i4vFnY2V8S6ukpzD71Ftbl4eFhr3mMAfN0vchtt51iXZUj6NWrV41Cx+2oXLhx/buBGc1DOKipqFYo6vwOtqQ/wQq20YAS7t/DspgD3Jp8
yw5tY3nQpJLb1Vc+SEd+kgFEvIbnyHBaNQq1TfBhWKI1nG0TvDm/WuDUjDv/zgaidHDU6wRdx03vTLvBUeQmbph3paaOsH8/HpUpnztq8vuLU0y3XmvuZ9D/
hkOOeFDIgzBTiVa+41KPgXzZIbDtDgLzm/MP0oNcqZKbGCB9aqLAwV9+TL+0AS07G2dUO6hb46FNSNoq30PNLw6ATwqmGF4ZuWwMKwhCFdp7UoisUWtchC6X
t8vlGD1djAs6gR2o/Tj7cUZ/4DPodmRTnEcMH8tgq4fpt/635oxEDibulFCJSuPWMfYjZxjRce3ijgNEwz7+d8Iix1Y9Cr5sBm3YuW7oowvUSe17lrdfqADd
xvOp0nwBXs14tlCHJ31xvXPMxYopeAJPONjG2LJy0/+qgbNSyzZQ554D19eamD/AS72NtaB4/iT2Db2LGKrwXRPvgHon8RoKvurB028iCwOfYTMpRmZzL5lk
DR+afW+JgFoArW+2+t49QBDT3IwCYJI9Ui9jCN2NRbVSnGx3dYd7UnTjwx7yjZUECIQws5b3IAFfei5qM4DgY3FqwW4UZlwO8jBsD2fw14ojOW4XyOQKhott
fZSXLiwQ+LKFb8BMLwV9pcD9zB7s7dmj8s47NhI51K+BB3CA0cez7SBZOu5czQCXYGvq66R+QdkBWJdUzo+nwjOIBye5l0ltg8ddBCZH0txo0DyBecycrxqA
0181MSZgtL8PRDi9s1VTrnjtS31enm3cK3NNzxEZaG1Sc/2GqLiTgZj/CufV60eII2gdNINpqkUCU6I8pvhX7EhX6DqmhsBJgmcMaWhihl8CNH4Xr+X+tYEp
+GTCLjcNO0vsJXktlWAqo1xgnEsFSuP1IY0QdVY3gTYakO1Qn/b20LORoFlrw1Chpb6AB46c1wDfDvB5GscYWQSrwUeuoeu31HVEgxmwGGSyjibKeFRGDBLF
8sdH8E3aCtx7euPgL8TG1Uaw6/u1y/HD0UaSM0E1J8aS1nENd1T8wsfH/AlM4Khk0DL0TMZ5JQBHHE2TSPNRh5ulQUIwUofa0pbQ0Ya7L+JQyQ3LLn5uGPRH
Y91Eu8V7l0r19zCJ/WTWh8V8HSR9TO5LBcM6FTgu84lmORbAwENg9IxivMcNCXhFtoHCZ3A3rOOd405jQPh+JAvpFnMzJIE/M8pFAezB8fQa2HrVCt9jThBg
TR9InuurjbLXcbEFeAQV8RFmbfXv+qoQbqDJLJxep/1E1aR7srymBvFj/L7jXk3w5WH9aiJystAzvAJOEBqf/8TP4QI/JWCnoAY7mmgOr+gUCdlo/jhe8Fcl
oBhIyGPmv3wbJkQWAXOHdXEDbRELzm3RVVVjTw6hjQHOHMG6c0PiurJfPejWmhtbAw3lqzkwoNFU3OCVg2mVuatwge1P/AwWMkZpEldAC211U58H/iKbO8MH
vtDT2Ww03IqKgET304XAIvmMi5xNn5Qat/GCh4MXz4PlEsbMd3hF07Rx75j7U5llOMAqr9HeS9YoHXpPiXD7AxVsLitkGMJQ2SqJRoYxcB4wgAZ1N7Fj7i0Q
me8jcooDISmKM/EILmBSGpzXN9DEVEb9ghZTFze/vg/V8QLkWimCwlzCD7dEVzBR8Q1FGoESvsRogMmS3sYL1zzsW8FSooCCvInRW3LTdGk/6xsESk9qS9ww
L74fiy0T6RcGLkEhnvtKyiqxnQ+xl/SQMiHNY5DlsQgv3KNGYZtyQWjsZ3dMobEa3JNNjzM077CldBVM+9uzcdNIL46UaRv6CGEL8NawDowRLKGGMzaTx1NI
PVxTfhSBbItQEdewZNb9yR32em1MmdRAPDFpp0dKDSBBpOHh3iSL/sFf0P44Bdn24McDsTXFdXhC2xONGm6otzTq6TyY3Sx48uUNwtGlzE30ZbrKzfjZEc84
cXU7O9ABuNADQcWJjG8S3LFQge2vbiZuB1nmE3OEpWFAtX4wHCH83ACkDtcOQMag/muLs9FfUL7/sbbfd60xW56NdehksQhRJtiYh2pCfzSsgu2IOR8ftVvI
Q2ZBhFoyb5y/rYA7cCo0vTMMtPBzET4DGSE139uP6lT2+Ag1xVXD4WMERie+BFLHw9FKLeRlaGB4kZu5NcwczGj4k8h+ij7WNDxgmFRSVNIbQTn/9mU24Nww
kTniO7hAbAlWab/AbCDqQLEzFBd5xqPhVGSrl9GfHyKk2vAZNNzt8x0QbCrADWW2yS01eAKE+tyUCRgUNNMB9xYZOdFRZvcGit0bBtxD2SNbvIZfd5AZpaeb
vuDPZasAEGLfJZGSCIT8/wxjiOJf/q4UCMQ8I8ssp3S/yTMYyLmlFyrruacgZomcEQypjbtWRYLFpMxHQH1n/RHlebtXyl3MtrfiIFshBuulp/3TO3FsIy23
PR+nz3PRDEGVVTQerwrtxav+QxDdLOGZj+4EIqITaTWXK7SxIxUqXYw3GGIfvk3Nq9eeU/TCa5dhsJiV+mX2g/ZMaJoWOPwiYYQfRezgmrc8uBBbHQKB1jVc
4KRhx3DH444VtruN2uugGi/4B5kAKQuuyBuR1mD5bViAG4GEVcA+vdvwtg4X/M+9UMon70/xjQVYH4CgDGNN4+g3qSWC5lvw5diC/TxMQNxL58SF1y1SAVhh
ClIcYtXGskEQ1AGhcLOc+osAbwUXAyJW7fdfe+7DOgiu4WVMd4R4BswQNDcPxJetJbS7TqDXaPx8Fl1h4gYrTqxvIlxsaehH9X/7jkkvGav8+/mHb/vWwy7h
3G4fCgMrncdJZqV4fg6kFRvK1AdgaAs/urrBhADWrkDQ3f7oYTde7fZ3Ab92H3cZv+BC4hdcMn7tursY6IZXibvLYXp2aYrpPUQvuCD0gl+BXvAWY9curcjN
Zrz5twt4NbV8TKnJiPdv1Iplp/EyyOaYMBl6fW8Bj+v0LeKPLUQ8BPX5kdiTHj203rMI61yLcc6y/wT/au/f1968gWc47XXrdwBC3xKJM12L1RmuhewNfgme
CkNYOkKy/EUa9y3EVMumNLED1r0YShbr0WLFDDzT4JXVwgyeo1QNT4OcGgbKldQOD7X2Bfoq0L8wAtYM2awVwpYB7+gzAaYjBSnIEpC7NAfZt8IZaqSxb0t/
CgANxLtx5PwbzxQMzpInOBaMchZbCvoFoBt7NYxAUGSLv7jGtRZl97on+tNiL7dg8T81LNdqADBiaF1M2b8J1DHxQZxwMCzFmFyYuOkcPmN9G9xlQOlvZtAL
C494rL/GE4s6iCc9Fp8slXDptIBLpRGID8Ej5PAsxc1xNwnTEY6Zn16rxpFKMcwEdiwB0axwuYKFCZDCXk3CK2t5s8jCGpIt6yoGnAPIIlOAkEARwsJjL1oi
i/AyoC9gFeIfoM7lTUQPGfNgNoBWI0XEOrT/EtauAh9KGNhAd3gqYBhIKy0bbb5woIJk0LJO5RR8d4NSIE/yDMCKJ6oRqlG5NoBIwn43au5SX25SxjKcIVQY
wZtEYoDsMGBpsfN6ZCrjWpLIUANMZqgdP8JPkL0eghC76lIdoGwzpn5shyxJSN16/fIlTgtB4Ke1DjMYBy14qRCFr4tFQihE8wwfiHhmBKkhi0LxslwF1iSA
ERFtE62vFjepbq8OmIofuIIWU0kUDAoyg0HDV6yr8BYWMdk5IUjjm4wHDxtEGiOEieTXrTcMMYIHEEL86DWAJIvr1jcCg+VelsqBoKULtJaCRCemixrLA5sH
FsViCtP6v+E+RRsq9UQ26ycB5bav/9s3tNnCpoi7Up2xKby8l8JeIGS/TDGZ9sgNxg4xlztCwiGfBjKun1Janp2AxCC4sHMs6N7eLYr+nChPsOzEZ9ogQz5k
LOBHzKskggkJiQfxmQWJFbeRCmZjytzFQjASN5sx+bBR4krW7PwSrQ61GxfZPTubf3svkvWUIReg8ejZXSG+xsPGTfBPiNlk/YLxeSCNgVIM8SHnTsoHPRBQ
R+MTP+9pNazHK1JvAHuJ2Rox0tjs8TEB3mY8wL/S2yomUYAQZpiAfN7P4I86Ag2QlPgso/qkdUGVD63Nx8eHDYmyPot3e3sD/IpYuFQEsqidjcTz8VBc9EkH
ku/gSxha83yC0jpIy2Ye3JhHl+v6yCOhQBpoUNIUti4gHf7YEcTJxzEzNBI0db67E99wfeck5ADP3usZHhR4+6xh2mcBb+jxTojFiDRKo4MPYHtLrZsoCxf0
XOJRXKHtx+r6DkHkYBpiIHQ3AXmdpDjMIY+Tft3pIFWuEXM//bCORBpO9IkB3hnESTt1SL2H0zQl7T0DXYgb5LhASAyT5xclu6hPgt3OlB8MDUcxNo8k6RKj
mDN82K4LIWQno5SAOIXe+O7UcVgph9Idd0CJOUgFpiUqMCUqMBVUALpJDZ7jA/W5U9EEfnBabF/IThwWml4mLefUPEBxdBSbCKPYFGiaAUvHiYaMu/B2St0J
xkIHKVF6oxGF6bfRr42YwcIXEqXfwUTaSF+QSAP1kam+lL6U1Dn35JQnwqB7vwPxZlb3yOmVeetYbJ51PIeV1OEIlZ0ghnUHZNQEDGlG3Cslz3zgVGgni/gq
jE5W8BxFL+gUkBE0l88lwkY1bsON0CsvoWCy6LfzkN6sgkQlixap1TK+o2YxuTilrBOtDxK+Vx8ZhNC/rDvQSRt5VXOw6csA0wR6/gqAOweyEAwfkHmMZ33v
44fzC4wAgOFrQEjcPeWIbrULEmHgFXQpILOyg7+maB+0+5+1P5AY0/eaIHhO4tl9v0yd+w+6yfwLU+hxgMGHamjKFHjocjiwMfcJ1ceDctsTceU4M5TDyjgd
fJw6QgkJVFJILLJlPkTpY+30Hzbsmiaz1Q06jSYGmyegOtk8iddW1q3H0Xl4FQWzDzeZvbOTKDBjLpi1FXRt7yMwHMB7YWI7Cw98oR2M+nRCiX7r8fXj445s
T7yScAo66DuyB8xlC96CsFp2ylUXgA7wX4SZEY3+tvX9q0G3oQxgrGRzku86HQVuKOl91MWbSRb7NqM/KZlPhR0N5oTDXn4PssuROhg01J0/7qOOs2ZqQH88
wKJPZtGAFaFuQh/TjbGTtZ/FE/JLFbVrWDvn2fsJSw4wa4yyXVJWPkChumS1I9wRPmKuxul/BPenAD3AjNBfuH5XZK0PuzZQujA9D6Y3SUAYfJe5cZf1c0g8
kF7BEn+9WMQgHp5x4EbvlOwS0TgZmVnEozi+xj8WKiHq1gXIBv4VsMtAIXQ730S3/iJEi40skC1dwGIEHp0kM3+BZ4j3FuwmqDlhVLJQFKdmBFnatw9G9eHO
WB3oygcOnZkD+XHTLieUT+4fcITDOmKfv4BBvJ5OgxUQRw0MdAJ+SFbfoAE2mva5ICkkdIcXrl/1zjczVE1ixzbO0Fg6GJ2A3ReVNhuWraAtlMWna4t117VR
C+fJ9YJBoNyFQYW21fzEjm+UgTXAl25k8zmGrvpdQF3PRW899M0+ofDrUQADg5LS6XYi2hAuTXGC6SclzFQqypXErv4DYOECd4egn3QxAre8BTRf9aN6siLI
kr4mYthi1nisijfon7vBIwWBqR/9xAfWfySUb/ydGvLzMCVX/drhxt32qNU93IzxzGOOvZ1i31VWD9SlokQcYVQMtDZlJalSl35nPN1pUI9/CBIV1cF4A3WL
RFYNVIJhzkG60jxMuYc8ZjqydPEkFOkTNcwx5TL2kO83W0GHYoANEkwsvoKNEJjBQUhZaCTMMR8u0VFfENAzTtZNa2oCBSlKYymty3hBuh1LIZyihlsxjVTD
2F/k9khOQc03JhroR107FPlN3oCghrsYnTLN+Qn6TJngxzponEF+K13KygiTPesa1oVid6cNKBto+0qgcKV+oWkI8lq5hedq2yvYz1xeSIloPnR9cl8OGalt
3X4te9XqBJ1hxPnZ/SexHnfYrSgf5lEeSEioCcoWJCrOtxACfDXnJ9VTQ7swTY5PrLialXjrrNDhX35KgFAiXcT0TlxD3dKx4n0/kfRMeLAG5vba2dsDvBMk
VlDY76NrgGqkl4QirgIWU4OGUt+3ElDBEiAGoHb9spszRVXTg8B9fQVNSjPG8CNa/si9AfYELvD68MSfqfLHx4P3/lTd7u3pJpf+3UV8M52Tq1f6qolN+DNo
4HU0S+JwZrQtSqyV+MQfac9NjRqixPp4Co/NLw49uIOydyBi3RmldE/Vzb0RQwV1Bw+7zZbbRHawCewkXLfpGvNg831X3Vvv/TsuO4Ky8zPLbkUz6wr9pAkJ
HXzY5sZa1jKMQi5o7XLwS7xu80PRetvtqHvZeofrt2WdDr/TztfpcJn8SIe72ebrnuheOyl1r+MeYsUOXx/RtfVxcZNiQZc/3ZGf7vKnO+anu/zpLl/TV7uq
gR4Pvisb6HGDXbOBQ67Tk3UOuU4vX4c+3OPrjnguPnLIX+2hQ27ziFs7lK0dcWuHZmtH3NohX2Nrr0M8plp2hYRaEw4Kc14QAt8fEUUf8whasUgc90qsI1y4
MrM0Hi0JtwAkcah0s5ddEh7EapQ2lbAQP2neKvdiql5ED2qxiDfuLXwPA/8AfddWORGrclDpdPAXHoD942zfhf870ro5YoM1kmAU4763t+qOklFzPEalEtcY
iBUOkoF86LgHf7ENwDjKltlodG8vE0Zxe3tCDyMeu9HGvTe4tu1Eh0YF2xYv0o/hXbD4DvH38RGl1AOg+ikg848HODr0Y6jjCIeONODm3XsO9FOyX5mQusio
azDi3zr50wqrL+Ftq4yho183h4a1QvBldNBsOF82G324BLocJ5lMOR3UMpW2+v/5P9ED3cQeRYNUXwR884RTUkNJV12YFOhxnMI8fDiHSUgoRWUmYkwooKmt
NdTgw02Isq69hSGhIU+84tx6yJSPvCX7uHgg9WTAuywFOL2xKa7KBLGSOls5WH+pYe2mA/hYoa2hFqrsH+sNZ/+LA07bZ8d7ezGMBBXHzYY3xOu+gYq+wh1b
wsmXJpYMDdEfb99Oh2hunpLiMawzrrCPDr0NjC7UnqA+3tvPP9/3rN9/jSleN+6ka1gXV1hikCZBukj0A8KjIVkyYaYhkLIzsr3Kc4og2eHpCyrGTUvmu67U
DxdURkGVop1ClihNeWbouDkfveOedwv6ZqFZKlorw5q5A+bYlRoy6bGSsO6PhFIcBCaihTkyi5E/zTcmvD4ORn9h75/aeP/A0IVEILcPSSmNDgmnXW3w95Ap
QxGmtThLA9bHkfXZbReXKFy5GGJjSJdSn50MsAyV02hOiI+jPuqFhbPJeQDi9WA0Ct27O1sqndkOIqExoM6CbOT4RIB6gmVk+kRWdBJ2PJ1FOzrsH0cqog5i
p+lqg7Zs8M4awTZfK3M3sjZwE2esle6RFV8WLITYKMIZ8m/OPgiN9ARW4pBIyOEBRWyEimZiEdmUidONjVT+QJkjlcwCeFQo/XXQQEx+puVoq7ETRhIyX6vj
aa4IE4dvameTxAEUiVknOvKua7C27qAQEVToQ7kZZc6XM1SS6tbQeRou4m2CjbzOwQdtgyWAxNRFYqYNK9TcLDJ4iqBJn8R2XIR7ezs+quI5NhvGxksEhqc8
ekC7iDEJMF2ZEY71ebVzwg1MkQL6GJIHVd4SiFNCWuWAKdB2KEYjppvxdigQV3xOWfTorwrDxUiYLcqTLzZVxIAOoyktI2eMMdV4CgyqgkfMTiZP8sSwcU/n
9pBsX/Halb0PXLGE6bv8dDNWZC/euOvuYJLYDzOQTuIrtLr0kytSrbsXTB4GMGNAH9bdOtcZBPBOHWoNgGieCc5KP0XCEhwOPmyNAKKCrKUAJZimKCD1bHZI
pD44LGZSfur1AVrPiXrAKCb3rPNAKj8iBRwFD+GIIWMPdWK5wCZCb+y5pKmjjgy9XzUnzV67BZv9rxrTdqPdhbW3lfET7Cn2xcuxgNGhClyY0MiQEH7kBDkU
+DGSA2XrOlb19gPzCR2fIPuxIa3IoWSGJzD+2i1IQ/7hAFj8P9ME4jaM00faRAzeukriCYCMDGmlzhfLAWk+Cn0IVZPXtaa0qQOyGSzwHB3WtEu7AV39NZ7Q
L234+go/EMXv+fLb2Hr9Ddki3KDZwhTD20wzFPonN+k9WSy68SGPLBW/08NBw13gnxtRMjscCFChTiBeYE499/IQT0BWWG8p6s0JsoXt+s91Goa5adP2nNGm
HTy9aV8diuCd80O5U0HpJ7NUk06TzTw94qRiHy6lJ1fNKMqkc5egYoRLAZ6m+QmggzhJc9xb80NE6h333izj87r8p/fpCL92iz5FQMHIrhPW1TFUK35HPUF/
B7NdcQLs5EOsSoMA82svbv8uBzTitozWDVlsZ2fStd8gm4VL28lJXxjJC3kp2dbVYT6mzPKu0Ls5O3dVeswNvWP4Bwsb/zrF3s8F/LLn34QencoeYeDEiegV
otG5uB4bgx2x25fLzl7GofqnOz5KqQIwjWQLiKmv2I31ocEgnx5uiS6KvJTc2w1vzWGW8227Ip899KcjK2ryWb0w2zeHmgtNqttGCIgFOArGw5G+HgPBYPnt
053sQh4uLvm/jdWOn/NBQcE8Ru+4M+pRsLdnfCbv4acfKJbDDY7phOuofglffA+dmB861UOAjTWTiO9mx7wFAq3DQ1iYndkECh6MQBnAXzIn8W8oQXEGUR1V
KBNnx7jyRWzh48awFXT6vaAtLJv70fCBs8Z430ezWGez8Y83fW4QTz1pBLMJnxOS9xafAD0+Ktdg2GuOldCRDTUgBllfSPu6DEju/v6JSDUD+9Mx6tD9TBxo
KwOqFCNEoX1BoD/I0Q8d4tn+TAKgdBFBj50ptIskfHaIsbsiDvbcFYQWlzgexEhpNsJpiPzF4p7qTQ9rNedEJqbWbQvFvuds3YnDQ7dwriw3AhVd87h8SjCB
tq7xJF8EynDRKowhkFrrcLGwJoG1QLNDskrFqDR1z+HM2fEhyEiVgx3Gh8i22B514MDbB9oG/bQNcbXQV1zN/Yq3eNbsbeB62KnVptCNG+yKGO/g5lBupHzk
EB5LPg6QeDSWGaf/XCdWQSk+ADrnGY5YhN6x7uObhA3VjLNNNkpcxsRyAWcEW3Egd1RsGvZVY2GyIcNNEsxOF6jv2g4A/RJCAjs/xrNfQCgS8XRMTbVzJ8eE
6bBIgQE+toG5xyP2jesfm0rz5eGJ5BbQimprIwE1QgswQmuOjRsfG6RPd0/IKblItgVLGtxGFA2RsdCO7ZHixsnjg9K9kUsFENrx2PW+C+JVEJFfNHMEm7rI
Ph+hGU4Gy40biaB27qvodL8+GmXkODLeKFvQvm6K3KnFtUVj/OIhEn2kI2Sy/MWFHiH13/fq3gahkFZDATApvZNbJruECB+Sk9xIpflVRCPUPYjitWmpBX3Z
ENCnx/ng6UJ9ILesit1HKFdk1wQlH6tNrsL/JSpsGKOqkDiCmhmbNYt1aCQVEYtAF2KAZD+J4pj4PtZCm0uQJWUJhchdMHICjKbHcihiR6oAc34sI1mQU6OQ
vaTHRvSegjfxEMJ0Unj3sOsGAIgcMgP6UUyKyEjg6L1sA8tiTMlSZxSCa4yh7b33mA+ZbFvR7gyNf9mxQxi0oriVBsCvp2iRcHNs6JdYnjcwCE95tfWbCDuK
MS4z6cEEWNMPcgiVCPPPENEpGgLBClaEzYjp4SiDHX+D9llUnoj1RIg124rHtKJogLSaOaJmzmbtwZDEhXUa6iGPkWUVeQCqeOgiX6FIguNEQjzPxKiUQRuI
5qUNdW/v/k5qvqAVeSqKctmn+PJS+JlyhY1TOFgE4EWuso4zKQueL8oJItjzoTEqtLBEw4gUEieA87B3kvp7b+8Tnua7YmJCXtrJkK01EfzAM8woOkOoP+eu
GPe37NLu0pyhnGIXJukJ22dByQ/+MvpxXRs/NN1eQ8c9AIBNjvQSzmDlOwUJEH5xyECsAOFZDRUJXi2vNw6WqwwkshMGKaVwQ4jKyhuxV+JQ5zyWPwsleXDy
BNuy79WEzt/UH1wdl7IBGoQi4IZTbQTNIY1RmSw+SgNJiF9KBpWnXcanzWOvjWggHeBWLiT7QebKwUQanIkzTPoRpe9BYeGTmkFhXJmxcWWkjCuTzeAMxBqJ
XM6J5I+HIe7gCZCKPmzDCYDw9tiwToSxHHz87psfXl+cWf9x9qfSqY1iXtdsRZWEt+gPgAHHrW+4VPKyM/JhIA+M6J5cnurWRwzLS2QM9ansd4K5AgLi9oCt
kLFA7swzrCy3t0tlK4Ykokg7GJPIcQvq4YychbEOexJvHFw8tF7g+zAANrTAnsPWiA5FIthbKjry5zoqUgZwRVYIVfw3hYEiOhWNJTZI7fKjJxWtOdQ+ZT0N
uvxI1Q31hrboD4uFv/StyzBB3w108wNhHhhm5BVhg7PIFJZ8uoBvRoAV7DdQqhM0SmiMIq18dUW+TFRXwfrqX5jo4eKhlZ/113ew9/y5jgooJpxIiRuyTdkC
m2mQn/ENkh8A/rFdpIdl0WK68G/QhZiY4vSwABh6iJIC4o+OaU3egFCKObNeBpNPx8LiKD1k89P8SB/Y0JVcejdGzO+cRa7I3kWrmQbfbHbanQN/FR6AzILc
QN5Ot8raVsTSE3iB+TwDf4mKQOzyNV4ooLuxTEcEfVyhkQIazTRgt1x+mmZ3/WavfdTZyMWNdmsJcBF9D486PVcoV/MzuqE0EeacFPDwZsFiJ5kqS9QDTCyM
GZY1OfEJZ7YheZ0pC0Bh36vMbXNzGilLW9E6r2JYgDCD9EhMl7EHRVL2NVJYCwVVQxsLaWKk0wMA0IJPi3AZohIU41zF6PB4b4nMIKn11xsQLoEdrlt/xL77
aDFygw5dKE5aWc6mVAngZCRMilYJL9YfEyomFOsccZbxUXiuTuI7oiHNjZAgHyQtacJ+c0+0Wy5ZDsEp7S1Zsr07VkLoseNOmNavQPzbwDoz7AYQ6JeHwDQd
SirFrHyeKPBi9fhYrMQSCP2zszMYFI3F1TOSeMXNQBcDqrHKGoPh08Xj42iMpdIY3kfr2KBuKr6vjnVbuRMxsc0KdkDbOMosv4iRqBqJI9w0WJCygSnDO8xB
InTluf06wwZov5YNACHcF15RGeVwAE57qyYdheFbPsh/5YPcv6POXuA6ndjq4E1APxukgDYhxk3N7//erYcnaFJ7JBvFpEW5+qmurz+tWBVTHKZVSmmVWVVi
O/h4dSjjbZgwlqd6DDn0V1v5aB74agD1TzDsFan69cGS8GBBaABLfNZFmRO2fQwSRpwvIryCEm77KW9ZdNLPjoq0Dtb+PXpryOM1izw3A95czKlXVn/svoRa
L11EdMJznErchh0lXNLiycjYj+gQwB2DUbBFIb3uRNR9wbgba3kWW//z3/8XPiE02/zPf/8vlG/EayCWs4IMJzdPpkzyZOq80HMW0M+6Qi9IdKhkn0Xa4vVn
J+Qwyhazxe8bGiCyfl+F02tyTk2uoCFmMVCk2PAuPXgSnmKDzkNUUHJoRJInOvBBM8jzY2VGcCqUOzlfOX3A4Ehykw0mXVSkk8FnNLjKacZNk4qnDAvYWlyJ
fyMMrBlfohb8tCvlFjpUxkxfpqTsJMDDuiGwt8faRQslBVZ+kH8o8Mfk2ysQVGkVz4/1afbjow23qETgbGKzie19C5AgjKZWFPrUYfNXWudW0JG6ZalZPp3H
IHtaHHdYKpgRlBddATyXvoHHLfIE5thWY0JpcX1csg5bHLqZRn6C1/QQ5hXo9uJQ6sikgobUjXt7Jc3noETklXgguDQVz/jPdXWUOWDnF6X1zJDy0ycwRxg8
OQXmr9LnRciSQP6h2P6zWz46VeegxsFpI3dwimkQkASx/8xFGTLCEYWZSwo+NEQTMOdBDkmwnUKyKOaJE0Oh8YmD3IH3J6WQJW/hzCfNtW+t5+ECpJjTeQCL
krS2gg6SgzLxEVp17TaDjsNhIaE/MPc+6go9scmjE8YhnuPs2PGhmFlRcTbBk6+H6QJQSPaVgK76x2KM7uBTLPOHVSACaqDzM43AYmhTxdhi+NT9sC6DtW7i
Q6BvC+HUINTk0HGY38hfpfM4Uzo0dO49wSCJ09R00RVOq3zkTsTBRr4RiTMwzv6MLPPI9QmZcQ6zOE3VEY7UmKPavwQFhXoGQIAJPhyiLr4vsTTC8CyYbmg7
FDUPjFNmaOG3nMJIoQZJH0/YGjC/QvYRSV8aJ7ihY7x2IImFBFPzcDYLIhwpIumOFirxRHV/37WFECYhssLF/utmYzBoAFTKn3SDX3fhGfqVAqeyLj3HJIZB
O29vb6xxQ8seaOdFXEMV0EJlH0ML7SN4wxSw2tSt72gBIGIZLLVELLkm5SkT8U1yyoz9dYsaBbUnD6gtVwoUiQwyZCaM9nkRLvOvUmMdBkKK0SXApY4kPaeD
LMUPVfKZgclnkpkS+7PwLgSwHz/B6rpSOpqT7oS3+NS6J4MIYxKxT2NVWcjJai+HHdCmJJh5fNspIBzgx5+lZWmGpnnNLmLFxj2ThDXg09eHHKMF/DYwhrCC
PgG/gIn96MbbmHJKmSN1g/PBAydy8Sio5r2FCYUbFvfFmtdmt3NrXWt1rHQOO9I1PLpcBHdoRQQc1KrWsWJYEpjqqnZfo7g2k6saelBNYCtY1VrWKoM6KIPJ
0hrQoOCKbJWt5ayPrVl3i/661mvgLzTpbdwMupXPh/URpWpPJJ3xrpJwRt9Ht9jofDDy5gnmmeIk0yKrGobu583dG7sJtIjeRw3ZhD9J48UNqrpi7CdlW651
LYy4hmnNLephMKtd3uDB51VtlYRLH5YL9JFctqZ4tVzURM7g8JkeX4Z3RM5h/mt3AEWR5Llh/VTrNCweD/xBwKbQjUmczDAXlryQwOPbHJDvak1rNamNgujW
Tv3LoAbbjV/jL/FXnPFTM8BTDUPwNS5QfwgUTZhCNI+uEQGoTSmFkgLOXQ409BFxY3wEmo5fMkXpi6ao8+wUoad0aTbeQ3dofy0gEYCvhUHAjA7qHt0UeyTm
+yVdmJ1jUnGZNfz1avWtf+sVE0KPHrBLfQ+ptMckyfuarjF7ST9ablxRgzUkss4fxB3VWuhazNJynd/TNdVIdY15vAwAJrLSW3lL9U51PRH1Rn3xnbqnmmcr
VVMGzOB634s7qhXo9sjlUNSRalxRa6ZrAXgwtI6uqe6p5nq5wVMqzn2MtsJsY9vWibQT0xwYmgR++j/pghJjYzHHTeRRwzZ9mMv2+aoBezjrj8WH0YRGaUtg
+3YpXgmILypFcITpHWVeaztw03LGwJ/wiBJjMwK9dUfpqDd+fBxAIcBJrjhaO2J10fXiCiP1UJagDBEfRNEIFzTs8EgmAW3xl6sGl5m6ad0tAPsYQyzGqxpA
62v72v6Toz639O9g8fbnNXSukiJQSqcXOL5r+6Lr2BQbBTYJleBcJObBtm6XGDJ11MEXfqDYJPQdysaDho0wuggRPjunFGm5BGkZsn0IE48zmfFUubj8+t6v
0NiDC3ZNUrHbv7b/05GTyjWGHv71hGGQXKSUCTkE6Z72lmUY1XCYet/KUTJUOYKYJW9pT1GrejmzSvNyl2LgJNTT1NBjl3YB/gTtX/QVVLDCtWybbNKxAFtv
i+lrqxnDSbLmuI/2NV2v+VP8qkUZW2syJxQKhfBmRWFC4g/CayQANkDYjCuarKqlkEtjw4K0c7HNoAah3hP5dL2xsxGT+p19ReL5FFVlipFA4tgFHtSfhtl9
7ahBvu0/2Gd2ICI5Az76st2hzCYZgtAJyIIRUkddRCtcNukKpXHVclLDoFSI3+i2DpJVhhoeyqOEyDd2nP5bG0SNnQZlKIrO4cO9jsNpoiRKhudVWfsyHfAU
pCBhfigR10BTGDrqSlqq3xOR90nsFOzxLQtzW015HzUxSSbklDsWLSm9NJuVS1PDyIdRiYWZn4met6Hxa9C4Yu39UguORicWQdeSAUgKCyw3blwIDWP7lAsN
F5dAm8Nufp39zQtB08+qp/KzzUbjF1sCFXiPWBmfww9ipcilhdOhkKgKfS7skSZqvyywfy6EYRXxDjj0NOnoe3ryAEIG8rYE8qpts7FhbJ0uK4AG+8qh2FeQ
beMN7NpOtK+Poh458pGe59Z/Cxc9fmTWg4+gSNwX3zeyAGLxLvSwXehhsGXbw6Y4gRfz1nqJI5QVjGkfJoYwXiFlJw4dw0U3k2DpPsGqO2Ov+st38GUiVVUP
z7c9JGp6RNTUhOZY7dP49n3PqSCxlU0dy6Y+UNBCwVCbLZY4gGklucXppDD/Yvqe4wWkGGVs6S2rhOZtE8lpk1X7Km9+f8+1Xb2n3ZwXNqXFuc6i5xSgRrkd
ESUxsSPRCPR2uTwv2b98+nQ7nX5YZSnwqyc6jliCccQyJ0Iz50RFw9i4q3N0U17CX/Ik7nsNT6SOpcuCvCV3IpYMYSvKkhsMQDA/H1ye2yuYTwrBTkn6KpPd
itGnt0AnlrynZ8xbjvL1eThf2+EN44URwqPOUvYpzGc2yNxoY3tfAUamr75CiuUnv0+AOUZ2JpwNdtFdqYYn/LvWXXOw29i17vnnrsV38NPcffUV5q+zOJ8w
leM9e0QNdn/VmrY6vR7UOsDiQuVmoXKz1Zi1JrryQb5X23t5hbCu6mbzhd1sTjr+4dELu9mYQDePnujmAcHUc2kFb3AVX+UF10WQZG/o1JFDd1P0cCClvFMJ
W8mNTC38oeLRTbTESfwQvUW6mX+4cYMlWkeNREjAPiO/lJPdB3yMB8ECVS5vCXG0tJXpxMjX9lXHwYTkIp34Iqas5ziAGp+bAg5jimnHpG1ZIdPoTKbHnAT2
/IaM0Wlxtjdus8fr8RNBKIyAAobkQkfOYxUQO5U+dQJwsFCnwXsERgl8YYrq3A83GW4uIsf0GZKjtFjVT0/n4WJWLhYlIz7GE9kE3N+JBTfeiGUuaokXed3l
XyHX1rExN0E69VfBfwT3b+J1RDlNqX94J3oMhcQp6FuZBVWX4NS+vsliSsotQ2Lqgu2TDnQNJ37eQ1tDzs/qbEeCeeeJjXIJD7fjRw03iwUGeRcUkSqOyGF0
gN0f9/0oXMIdbNqW+ZCtWfVj9OWven7pz+ghsArltukh7G0Ny9QWooqw20BeYgICxPUByVO0b18+g+416dO5cfmUR2RIp9zqaFcotrRr+99BosAPQPtCMfjP
GnnVqz/F8ZJePe5WvEtP4V14yGBD+jfqNn49tlAxIi4JhsQ7r1lZhxqQNUgB/mKKaYt+XWsBZ4aa0sSPUjyMrt3VRjV6VxfdyyLWfUtmY3El9LTWqtaz0rk/
i9dYKA+ha61Gw0qXff7mAihpxMm78cStiKZVxMggQcAg8BIYy0ImSrfbyPYb7Z+lCNE/kIYUNJ6BGw1gIWdqIetVnJirePUcbhtuZ4Ks59GZRJwlcDMzU9/N
enDg2rNfYgII8PfbAP+7OKbzKAHzvxlyGlKR1k14sxB47CfgdCl6IUVJhg7x0VIjVhO+RYTVLURUpcWCaylTAsOnwYYscjWcXJkOehtY3lK00n82WOaiF0+A
RYDD1AACOJTG9XOAcbcNGBeYIex/o2X56bllSSnPti9IIIqkL0hhi2d14y+3EM9zQAbe6zJMlpJ1VePdwjmeSxXBzg50/dApqQgypcQIHh+pyrDOtmN4GlEW
l7mKBhx+IHeWpJUDWyT+ybmTPx4grNuiHTjfwvSgiEpdqdPMkA7KlP1vX/AifNt8L687MDqpqAZdrBN/ZeVV4AY1oYItg8FziluUQIFP5i7M0Ak1GWJWd/Ki
DG8Dr69ZdSnTZ8YBBr4m56dRMT96fPeY/q6ZE8HF172xPjiRHfLSANiqGR7yGd9tVn63Ci9IFm5LNcqpMC6u0qDIX0N9UNYSEOaf5jD/b5PWlvHMX/zzRLjl
fZnA/KLC27oCVh8k2/+snPavT6HjzjYAKummijr/i0o6v+D2cPGk1P7PEdg/Gy3cdB6vTxHEX9MRQb5Rua4xftL/LtJ75oYm+k63S+/rc6bGyXYMzwu8WVng
jaNv8iMD9J81Hff/E4T/FQXhrLy+3aBeWAKax5rfKx6rEjnwHaXaoaMsVpua003rwDhJLINZnSVUPKsWOnN2TB1lx6SMqFLLvwSk7Kt6fCsOhtp1fZZ+2OA5
CAmYolSccRgnmOYoWuaNGK8sk8d/wtpP0LRZX1CIGp2HpHw6ONr7lN5ejZ98pmwEuaAfxZk9Inh/OfgNnZv8ZuxANbzqbGH+EkwXHTIj95QBwCnPpmFzUuCT
5CZQWvKeW61BOavgDP71lCczIqWaDdjGB4TbqeS/jOokOC1D/G/Tmrx0f2w+oUiINCCrFQn/AM1K9PMpn5/WpoifuxS06jn5yhM0oPrANxGndiCpWPRhq1pU
yR+709xmFXP7T1P9/FOUPlEFBP6V9D0vpSSL7ZTkeW2PtGEUFiZ/J9VPclowtn2BDEx9RxbcDGCm+kGhziUHzZzDuKREyjTeIaBOlRIJ04AFUUmHFCn9BIWh
+wLbt0XrW+wsL87zRptzzanNbueSV6swwpe6JXGWz4OcBLPJ/S5GxNFjHrIx11ZqkZ3qHqwSYOue00VFpwW9FVmkVulfggqlVL5vCrZnJf2ZsDYPsux+a/NG
U+ZHShoVx61mNmVZnWm97k5wWuzOL6H8MjshdhfNopS4G9QCFedW8zQlJVF4Oni47nu/ajZaR62J517B9dGl3/Z7nruG60sMnzOBi9bl8eUERO8lXLcvp4fH
UD6lCod+99hz7+l6etyeeu4MrjuTXqvXhbUG18eTzuUxNJjAdXDUPm76wOLjR+HdHix5ANSvpsez1qztuXd9ii972Tr03AXWDy5bl2iM70NPYUzXwC7D4gPZ
Tfyr14F1g9sZ/dO3V/BvtvXpEu6m+hYbMp5eTyZP3Oab0t0Yuwt/Jbun/2G1a/WPbyfin7xd52/FvX66XJpPc5VzLV9fqX/XeGv8I0qFrmrYvWJ/ZjM5Kr5d
SvBVdf5vqjzdVhm6x35jLwBfsdFr+m+pbq/ov/zt1qf036S65Vz/oiDDTMkEP9k7Ua9exxnRtxN8NtFP6/jQuNXv5qYIbtfqH98u4X/T9VrMZ+Fpfno5RhuD
TyKlQNIJYZDAWbrje77lO41fdJdDNygxbpf5W/1UIqdcHEY3YHFw5LiK6a2LSnK27+HftbyFu2v6vwAQPqEa9+Yt/F4blQG21+Wmih8yuyHiOFdBr06ryrgV
Q1S36/wt3D9RmYC17enV9bX5IQN6nOYDuldEmIn6x7frde5WTpBxS9NNt0v177qMinUe+XV9KxyM7lG66hesXJiOKc9J1e1nVX5xU2N3HUwwz5SeXAMjaDHJ
bUQtMF6bxcWYuy12l5d0HtfMDSq/NHL7BmooYelWQtDosbxllNmysYj/qjaHmfpHw5mtC2SUb/I9FIsDE91XUhYJLgW+awW+l9xOp1Pjdp1/atwWPpRHvitk
8KvJivgjx3d9LYcLF2L4UwGMNd1PBWzk0/trCbnraw052v+vxW1dgMlEBE1W0vs0C5ayewbqwSUtLzl1V7y8ruSAr5AYXHHn6QpwG8vKt4XKxaYKHzK7MXbJ
hVD1bjo1aSPOzjR3m3u6zuEozY2aHTFXYihRtF5HkexdBP/uI7zHocg7uC9taRs3PjViHnrXHibmCfzMDkBoEu55+y0VLZtiuqlEi1B9P9iHv5jdY3OSj2rh
n2JYi0ncj0/tkRcV/kFPoqsreXcH/5NFKfwrFl1fv6So8KL+V1GkOnGn/kXRdFqqJYruAYCInMaLz7S1XFbWAjFhuroRMLnHebmn/0Hd+1T9o1fThfiX8lN1
e89Pefk89XT7u2bLkf4uPb3X/cLuJv6yegpz46b/64v1+ukH25q6V/8ifYnilXsloZamd5X/MGAuPsKBiyJ5KR4xY8xP5CU/gtvZjAv0pXw0mwJLzY/k5bNv
PfGtp3r4xLgMcOhHAJf5bCbhov/RO5K+8y1yuPgP7ulWSjH6Fgegb5Eab78tVM41Je5na7Mbs5noFf2b5W+5zzAYeMKDKQDgTm+sfCs5MnmLnzBuS09zt/mn
hZbzt3ca5Ni/6Bb2wa2LAfFXYrr4s62Yl8GW2pVtw9cXag1sW4aRXMsR3ahCgqNRiP/SOyAAWJh7/W6Rr7n9dfkh1Wle5/x/pJeVI8FxhGoc99G9pn+RSYXu
U54kQaF4CiufEPOtniCrnZZb09+B70/QfzW5Ly8b/EdbaLrM/asuZAz+2YXcZvnr0MGbdKI7pzFyhi/AvlcoEXWANBXqGCWFdsaYNg3DRv1BRV92Q9cfNBzY
1L9KMA4r6dcGu188BJtd6w4vMri4x4sILsihCW8SuGGfJrwL4S6h2v5m9+CV535hhnf2vpqGyXQR5BufqtanqvlENI1NpKfSD8v7auVn8/zbM/Ey1pyqmkZa
9wdmYvrBxhUnFhnaM4n4rxj+9VTHCP/C9gBefLcPNwt1Mz21D92k2Id0l0+GMWDpYDeJ8VDahp5/2e41Dg4x/HSAf7KNQz19L+9r0Zf1VmfzB7jfh8teS5V2
6CUsbPdU4RFXxctGV5UetvQHRIN/RjhQz1ei51AMCHVqTgMM5cgNB6/+YHuwOIL99n74pR3Vjp2DQzer9dy2m+w3Ww6N2awIjzKunHDlaB9z4TqOOzsdPAjV
HNSdeG6r5TYb7mHP7XbcrrMPhVdQeIRnCL2O22m5LSqETrY7bqvtYjtuk8qmnts5xrJWJ1fWcNtNt91QZdCjww6WNXVZwPWOXcznqt+Fb3QO3aZoLz2lLnrv
mz2rd/S22ei8a8LlUesPzeahdXRoNZst+Hl79Ic23nXgyZ89fm2Nr7U61mHn7XHvfatpHR6/7TTeHzXwAvPyiEHBAA6PEAjwwXrXcaValYEDg+i4vYZ71HJ7
EjbtHo4DAAMAazv7i1O7e+i2um6zKW+gzWZTfgBeJZB1G/QBOc6ee9gQMBKlKZf23JYq/YLgdATT03Y7RqUj6kJblgBwZYnUawI+tNF7lIcBj472gy9bANlG
AyesTRgDSEI1oIlOaz/7Eia9w9U6MACYANkD6FHzuN7lZ20sDcjDH8bXp9EUnvMYjzuqPT3HaypvNWV5Bz+j1J2iu0fU4w4C45B62hFjQdTswavNw3qXegXo
0hMYiqBpqGeAvfxN7mub+wpjabdlnS7Me73jyO4CziOWdgzg4yBa7mEXKrfraHcltJ6IYAtCsJ7VPXrXPLKanffHHbputOBGLWwcCs2duG20xD02scQmOj2r
0/hDr2FBW4cduH7fPrLaTSxpNgCh4Vq1BpjYOaKu7DOkjnAQsCyw80cEqS5CSs3PPY+5hdMAM3oIq7l+pEaMEG5gF+F9R6pMvyAo45cAgMeStOp7NXbo4OEf
2tB7WJvQ0S4XHHXyBT/AL6y+To8XnV6aRzBgHCSM9rgF11jSo5JuB0t6PTXsDsxJSwARaQmM+jAPw47Vbv2h17Pa8MUjq3uIe4VQscI7/8V0BRCF25jJ+2aD
7pfmPTb6X9hoFwhK4y1QmB96LSA97R+6rbfH3R96jbdHPbzuHv7Zk+St18JOdsyFu5KNwqJkdaogKbgWoDIA/1iSlE4b1xtU73XE8sFRHxH25EnrEVKaVrEM
oCPJqF4swa/1Au3g8j90e73aCDOSE8lvHo0xp0XHLRU1Hbmgum2kPvi8DtCpI31h3SuPBRdZs3GEw1dbR5Po3XEPCV6LwbkiEg5T2vqhc/S21fqhffS23fyh
2wCK/EO78bbb+KHTAXgiVHtHP7Q7bw97PwDGHHV+aAHetPEtIFw/dHAejmA6/uxJXMA9qYO02SASU0RXRHjCbZj1/IB6BNRmS64haALG2IV1jlPFylu18SAi
w5ruWC347tE7vIV73I1+aB3JvWYhtqgWVejIF97TzQ9HR56BqoDuzaN3uKyPYLgKgYBedXmyHaWhlUscx9EgYtgzFhCuH8ROTWoOCQkkZKBFdYtkrytu/0D4
j8gO+30PKbCauR5hLKFyy+hyCxZV6127ZXV77zoNq9d5123BgvYkAvZ6uCfBfx1NiaEMUb+wv/WIy9AklhEdSnu06x3j6LX+V+5hMhQYThTM7FhkYmkSMewQ
ykqneMD6IQCtjysYeSjAwfYh9kpSRgU+YMT2jwFJjpAni/YPNz/gT7uxwWjPclZgQXcaeqsFMALQDo+xBBaELIPO6zLWDn/By4OIZqchiY4gorxKYZEEFSz8
r2GnSmnRMjPfPaofETPfPFKsPHzH5OTxnW7/aFPN4AZfwqCQIHd6DrOcamKp8IdWly/eHcJm1lUrS3TeYY2yWhCABq3O26OjPxCOd2CPOsZ3m01gtZAt61pH
PSgEfqz3h2O6AcbssPG23f5Di58d4iO67CFeNXFz+AOuHiTi8Feuqil9DjaI3tv24Q+d9ttOB0kGXHcP37YbeN1qY3m78We1CIAPAgLbETQYhnHcRYayo7mp
w0OzYEqvwDroaCwFGgGz3iugbssslJpsYrtL0zjhmWvRvLXVtDWNWWs1WPpqbZu0Tjc/aSZGtY7zGNVsy21M31f3bCpx6pD61mpV41Rve6/2W616vmtCba5J
JkztO9yRgU7AXtx6dwi8TYcw5KgnJxfF7Pf84KhtdaBS1+ocvusBMjXf9ZC8vOsBYih2fqnq/9D2jF3lsGm13x0jxr2Dy+ZRkf0HUQG6gjwBELHGBbTQPbpA
NuvQU8xtB3n0Nq5nLgCigby5KECGo4HEGQtcUpMrLrWNuzj81zE+CtxPu4M7VrvxHsYP17CrHcJmABgOF4JszliOaCGJbEm6uagqTJk9OETyjPuWpLqHxPF3
kZpqWaNbKLun4XWJD5FlKZX1cmVTKjvMlf0Xc1o9+jAx2QJeR8wQdIyCVosLuBvw2iEJkMiRkBL9Bkh5g0RKWEN659VFehcCkRBYHN6FlCgBKxYg09JbzIrK
oIrgXiWkDnEjV9Iczco90ZFjq3cMnMM7ZE6PAUtISy2ggUAjyaup+WqSQY4QdEcGBgIOw67bbbyjmX3fbOJ2+Paw8w5mt4tTCwJgm7a+VoNujtSNmo1DYv8O
BbN2JJiWGcIR9qMuPm/WUfCRA+3SbDWViLoQXWfBDnEChLpDYsEUFqIM0Xrb6uAFEkq6ABEaLpD3aKFQDBfwiC/g0bFAzf8iHhUmFTlaOQdXPAeHOActKXFN
mVZKeV3v6FAK/x3LQkMYTYlPYRnuiHjFpkbL42bpiVBBIv4Qj9tFPknhjy7S+NOBRg5pE8jzn52m1YOto/cWWDJYnd3uD92jt70mcp7AzHVxFnFLOQQsOdT8
JWBTG2UNUt4LhQkOFsB9RHynEpcQZqa4pO/X6r6Zv292DMEO7nsGph11rcMeolVHb8mwvFFPo6TdFt6SiqLFCnmt0aFHh10Un8WyaiCH1SOGRi0rnM9jfNQ1
tDyHQitjLCsEwZEh3vxB8t6IdS23J3D5WONym3C5TjUQm3tKlwBgg28Sq0Q6eu5zB9tpIo53RffuqfDQRd2K4lBJ3m2RHkqhIAy3l1NLrbjs2NA6zEjR02VC
1dbktlw4Iw6hXLNQyNtvE2T53jGqEuTomo2u22vifKBmWLAOuIJbR5qkz0hK6h67cjK5oHekChi5gXIcEdtxJJvvEKvc1qS2S8JXjqOecumxJoMb99JQzF6Z
e7tyWLJR9Uk6Smf3lSf60HLFpHTcdpFaIfPcRLHwGP4nNyZT5sxVgN1BSmHIWyIKdI6ETo2ZTSiBjZclOcDU3He69RY+b9ZbhEjeVwdXr7yT2Wk98ZeDS2Dt
camTlnzFAx00zTySTWgvHBw3XH8wO6UchfAqCXoULJ4zLy29vT0b6jaP9u2s1nS+7ME7nYa4AczzB9AziswKXyQihY9qAdTEeGWcedjPPJnmJfrqsKG0Ttng
vZ/N6xTgzqVL8hmxo4Nmw3FO/IEUqAHUx0e4GI7kZCJKdQiGLTELQPUjBE/0VTYM+oQ9nf3oyyOAMbAK1AZOu8w69bDuJ+68H7pXfX+zcZcCRNgIniIEZkpN
9GkIxrIEHQ9pXHWPshUxL0mHAOG+OmRI9o1jhma90dKMJN9dhosFvYPAJ/2/1ukb2v25VH3D7MFENBoiQRSHQYNRZGoUg9WpLQGOB0TQPQR9PyC9+YkaN78x
z5YLHDqnrPQZBfwiCsim5PxVT1gCE9b4Eii3cxIOQpmiKUNbDIxeah8s9w9QrWonNP1TgNrSc5SpBiDvnTLckPkMa5jWXU9WaNhz2BFiXwuHkS/q8qgqTk+i
jYzOujy1Qxer1zJsI/uya4Ab00aeYtaJT6cDmYrr6lTmZro6FQkgMGcLDieAufnysL3faTq/Pj4+dH6N82QHfB4ll5o/qDUxALTnUci9E/+rdqvZOGGIpoNO
bz+zew1gCQcRXCW1CJgZWGON2hRnId4fmBjmS/xamIdYae4Qa7rR2BXwyVJmtzFJTANWc7HB/fSgVYOVoRqutXq67bYhnfWKzQIf4qg0QgN//+gk+Arag+Ge
BPsDELjkw2iw2G+2TqKv2sfwFx4dOpnd3dKjoOKczhDDjnQvRmgtPp2hw7f3q8PWtDvz8Wp2dHQ56XjjEY4alpb0gxzs1g+71O8Tf3+QArCPJYJZsQzFbeH8
w7dt71fdWXt2eAR0BIhkG2Zow8WdRuuyh8Wo3IBHTfmg5bfanWPm4LtU7m3c29PByMOELV/HZAox91dBjcMgUkBUL4yiIHl78f6dN3bv8w4piXYppxJ0/Gav
cukB0Ny4i+A2WBgljUa13w5HOp8DteZMFoGIYY6rHEMMkmMNtu7iCoQ2napgCzI+44N2hgoOHdXGkH5q6KfQR+olBt73GlaD0jdx2PT1xriZbzx3twAXjCKc
a1d6m0yTMF2dzSh+aFW4SVeBs6/aB5KwYS8nmLHbUxFoKAfqdxg92fTfR1j/60dtOG+XfawoEHSlcxV5rJWCn7aki2aF09UymIU3SysNMGMQl6Nb56rGPszS
83eAoK/28X2iuvQ87jasVQCvKT/i6U2SxkAH46zmLxbxOpgVKug3f0lvsLtTI5EF9PogotDJNR69pUIpCwf4uZ/WRvysL3s2znUtNy25xsjRZ0UhfM5Pn4ov
8S29dU4vKfSkNC8/UFaah78hPKOIu6JbeyYawxWFYjCqA1fygEkOoIeY3EuAmDvmYbTBcGCGb8i9u4W2kBPm3ak7uvVtdOMWAwccL0UiDNH1TbvK6bZ3jYA+
SUgZlmV05j7BZfu8ePmIDpxEJYxWNxmHYZ/HCyjZ4q/PTaA7oJHcRBduSXNizfzkGt+gzxy0G1ygAhBzMawRShUgl9g0xmxKmIihqQIyhFFtXWtYiFh+ggGC
eAUaoY11GhgjdAHFO17dY9KdpHZs6dwCy1lfUgYRkuEuNeMIjCharDuJ72r8fJwPDP5kXIAnFrsMK6LCh4t5oMAKWwKLI4CqApHLxDFhBBgQzrjUCAd10BLw
frpWp2HlKogemXGlzJAU2zx8myDej0bhiqKSj0WUqHBZ8HssIVYV/HLBIZoHMs0NRn3gOAlWzQy7gTUMemsQ9C3b6BO0C+NaU3IADiKV20cvYAAYnfxnO+Ln
iMjDxs3Run8Q7Yrq5u2mQKqAMklqlanR/gKESDeW9zP/TCr0s5bOP2aNlEkd+9CHwWJWA6zFFkUoHhmsvSep28upmCZgP4tqVaYzeIo1qeBKDNKp6YIjeNCW
g0QgUUSAootp1kOHFSBn4DK7BjzDxWkhwRSlQePoOAgtqHKmqtzK/dgN1iCKMHs4djO8uRVLJ1rnc3gxX6iyiWE2Nng/KdZSmcc6qmvhettIqtv01zmJZzYr
RV5kjviDvS0F8yzxL4G6Pj6ivBENRiNOeuWJZEbwy/djd6SSTnnfAY3gSPQeHk3TQ+h0gNU5A5YnbN7oEZmqQNlH8cv3+EQY1ECZSHUFV7IMn7P9EBS+kRei
BB+iWVpIr5yrK3XSTzVgCvEpZ75C8ZFOWL3xGGgaGgFQDmcS4bhLQ8xFy5dO3+yd/Go9jKaLGxgbgHboT2w56odrgAfmZO37lJgKeDfOLZ/cP2xLZs2QBw6c
0EjlboRJLeVyFXXqQPOXNuWm3uHU6Xt7nI/w9hi+urdni4qoggltThALneHsWTsYyiS8zP4jgNfgJkxP4+UqTmGNwptBXWRieMPE28bMCk5liq3v7ORUhFyA
73BEB8Q9CxOFZHOSyzFIY5xioK+zbkWQBWBOUVesYwypddPGd89vJrgJLVa2X0wRQTE6MQ4ASple6m9NmtGRMVT+HfPbQ0UgBq7lY0wdTl1/GS6CFAorcnOc
4geACFP75iaalVKZmPvVSOfykhMRuCEgW7yGIcLIzP3H+zq+wQxjvrWMbzB7ajzz711r7cNWHmX3Vsu6h5WUYuJQXGzWEquAGIWJqHEEjJKYU7zZsd77yXRe
91widIDrMAkUNDOibEYw40Cpo/5sZccAT6pE0CSKiiELTE6AkoiQJLEGSeLa/rPDyUkHKmXwUAZF6OcEj4tTnp5zhN4uNVm7ZcioVhbFfEvfcGJPz1UbwY6u
LJOBboG3mZ9pfuzYMpG8UxkZtthoeRSxCDl1dupimFJ4IYrf4ysOnRpW5VNRjZppVaAdEoFVdhUarcuJU8Xdpio/S1DdWKgyXQUC/2RSVfqF7UolRDmGnUln
OoG5DYxbI5CpMTtI3gTsKZCFjr7KaZFSWozGBNGokfqUoawTuKhKw2t7tXSQEGDyOkPxJZ7v7XkyeF+6AhproqVSMLgcOFY26Z3HCWYK/J///r+9vvc7TN0c
ZpQ2fgmUuxBWNje4sdtuEYKnLFcCg7HG5IBdEfls3i5kBwTxzdDlYAy0DwlpUPGLIef7Bc7+kvMlyZWTrMsJ+CLXHtFRxBggJUFMk1pIX1YV9FZ0ac6RZnJx
k5oiG+k9snBFAZcSpeqQucBJ0/ZUjiBzDySduIjINVPuNJErUfOBFZBA4Gzo6MStjdtstFsU9U0k8SxkgFPADtcFiiKyO+sYL39yqnO6lUJnVSS6ElnaVFLi
LdF95pxFsSeyXZ1yqnIgxDqbcWWAu8K6eEnP2vmeUZr7Lb26417JHFzfwNacYKfoHbND43xEYt5opRYurmBFm/UuTGJaYC2ZNeYoOZL9nK7zwbxX979D6UKJ
o0zBQK7EpYG/tLMZ6vRKVeyn2MbEoZxANDSYG50wPPJvwysfOCTg9sPVBLB3Vl8n0EWUiIGroWjYgkNSqZuBMU3uWbkXJ7b3qy8eTs/P6xx41Y6cjecM6yx0
22iJLt4K7oIpMD5L4AQQVVb3MCGJypCG/ZdZ0Tm1qUo5SnnCdQBVv6h3i9cF7gRVyNtiJBEki5QKXjK331Q0KLkRUknn99WAIMPTENTxx8XM3xiuEXmzdBUs
FtN5ALjoXfoLIxCnyp6ZBLTOSXibwLvXKJmZaz6cSdWj2i7wO2aU7ufJl1wR4VNbhoA1bBgJbRiYmE2QfvkIcTIMMOndKc2cm18WtAQWeSTG0U/w8Ejg8JMq
Er3JFU4tVj6mLSyW3srXYHZwVSQ3gWgpX49gX/nk5x+SyCOtJPivmzAp9/gfpth+eZKgpFc+b5nK+dmQRJ8/csFzCyunwdkeJpgawjMEQ31c+Xy7JrmqMf64
bPBfWT0kMsCqcLBS5zPqrO7GUu1TqdThwl9ekbMt0HAmtrywV8wLJbEBxjkLp7ghVGVzLeTf5LCRnFjUHBbpZzcvOtfSoetdHRO3mCWzjfuo3H6J6Wl1njgQ
uylsuIrkFnfeEtsmajYxoXlhR2YGZauWh5U4/Es7bsPM0s00VCoTpHWJt4uR4DOYRwtou76p1dJ0bnmOFHoxlze3JI6G9zVZtmrn6ZzOrFUuQT+18zu9MHOg
/T7r2g/xqu+t/DDBo65ksIinFKy6HifhVRjtq3v0t8XRa2uY0V8Oxl9+ceB6bAPDhT8ecAkMN6hPL7+Z7e3h73kwhf6cKL3I5eALe3kNE7ByrL09C7AGBnqZ
nltfPIRDr/bW+s3p72qvp9MgTWuwZSGWfTProw0bNbr5jVVZhz8j6/Ed1EWIbH6DrswH/hUyH6v5ajiLB6h62MNBDUi5VpsHi1WQ1NM5NB9bu19c7mLnJj7A
n27klGDzTJ5T6GxNXJrFG+Obv+HuAB3f0Oj0KPL9pDdwrQoYfXE52P0iiG77F2fvP/74Y66Lq7S5e2J9E93G10Htj8Hku4AeW7Xv0+BrPw2nHwGDkR6+fNTQ
5G8k+ClUbGr99qFqGn4z+I2eh5Ntk6BqyVkQIKl9uMlIUvzi8gQW3Bq+Ax2A2f82/pjE2Derdga84Q1i3ccY2JV76+t7POSwauI9vTS+B7QRMK6dAoCLkK6d
QicNeMM9d6cC8rlJhaYrJlXM0OQY5fx4LThhXPikwYyOUYq5WcwsIMjW0r8OWJhBHrdvYTbXJYAJc6QSf5TSIobGGo7jmmF8DcXezo5UdQn9npSSQMbmXuXk
JTOaq/fdDaqlAguzos6DNEAdVTb3M1XfBeJAgjP0N1n6C+sGxMC6dTEPZK8tdIlN4cVp4JJc3+wi/YSX03pZuchRO4vBll/OlW5RUtbr9YhlS0oao0OfF+Uv
FnnHjlvWcvJ5AewFzMov1o5rGiAkT+oTdeRadfKl+Pes1vS2KvAiVoyVIrmLQ254EUd0Pgem1hLa8dRah9ncWt5bZMGo5goZulI7E6DO18rwpfIkDTUlMKH3
FoiviAYRZs0mDMpiK/Cnc/Ed/CombUBJDOkGdqVuvQv8W9LpxJeXNP8a2RBxrFlMqI6nNfew5d+kWR1PiFlK/tqerl0hq3rvAGvuEGvf+1MXFTY+9DcBQPgw
LSTGipzaLER1DJjiU6/Y3h+BM0ExC5v6iFTkHKmIaMp/rqmINQI/kZ11Uc9UDUdoDNcf8qU3KUL1j7CBMseZIIQAnAKyuIJCnEfsoUUBjlNrgnpvVFDVTSWC
jlPrFjUIlwUNwiIEUj0LpiEuVMGuLDAVs7vSNZeY3sCoHqZTcWIl6i7XfKDWVJF7VQLzjTvPMTlv/HBxv4XDWXfrfnKlzPH+XCdeapRhoCpVRgc4af0S4IBh
yoL6PE6zwWAgNrgh3aMXiGCU/J/JfOx7ue1NnHLFgxewPVj1E51JYV+0rR3cbJyT8NgejTLKpiJzp1M1UQHpjxzlAKmUMeQFIDcbD2PVncGA3wGqY7QAUAUS
39iMZT55qAWd0btKhMdJqMyhU6x8r2OMWFzR6zoucpqBB9W5YsfUbOyo2RDdy2ALu8A9gl4gohHF1iLGDGQWnmOIXQfIPyqIjwsippxaYxtjJWLhlIpwSzZF
K0gbUuI8b/JbWSj52zcx0LAw5Z0MCBOdZLpMMukBZiC38GP4HKhqGhOdwnEgZePNDbpkQV1MKIA7JPQENvM6bO6vsSzJgPfIf4Hep9HDGuaDEjrBCj+cW5ji
APpo0edwowTKNvPhS++DZQyiKtYTITDg178Xe66F2yKdgS2f3Unl8IsHJb8T0BXHceXNVm6scbX6S4kN75lVwSMtXAx97xyt6TOYoJxqx03y0/sCLXHOtkjp
Y7ckhmseyU3+DRAuJqb5U0Ez1QIqtt1fksmADhz/DVxGaAInNznQcNW5hkl6eQoQ4yQGqoOMGHa1yzW1IvPCLEKP9zTsKuaxs5g7mIhiYCm4EeQaMH0FIuEq
AeazWHGfK8hd24WPNKs+gsfK2Duf1F7FVn4P6PImwKN/+MlgbYvv8jlvysgEG2ThNfEKHe2V+9Ha1o8Xftzyr/wweqYL52SJYP3Ai7jQidzHhRGU7IPspehk
rjcikVqKnPf3372TdVvifZ4NP0WzN6RZ/myGU8OMgeByjP3cEweW+F2sJ3kcSkACPWhvRQokVnxsCawcLunC4N8HwPPNBLTKsPn44fzCwJ/CUylxfh3P7rc2
8e/nH759GqiHBlCzeRIECrRHRdDiGYR8eCxhSWZXad9Sy+UGDeBhuRS+0y62Rrs+N9YRjfWNWXl2Nv4D3zcZ1zKbSfPTLU2P2Yulxv2+NZ3HmGUG15m5NPBs
AOiMsTZ6T7YprGvKjeaRvdCs6G6zU4VO38KejAuoML1kmoT6kaBEZ4BNgz3wmwzpGUrEnBXU+p///r/0S2h8Dq3+z3//L0NqgC70niOWKNlCbzC9ECqX1UQ2
D8WbSDNfyD2PimP9JrIU+XSZlygMGxP/LYkx/QzyWsB83GN4Zgqv4KkXEo43/r0iolYGhW6JfCIT9cQCBSB9s8TzcmCyZMUne4I48twMy+2JGuI5o524n+S3
PxSslmtXMRl15HWH3jtYYFJx4e1f2zd3Tq6G08/JVdijyzBR7xA7Up0SlrPxkMGbTlpmClXqLZSurtBukDTeIGoArebZHLufciJQ/tT1c42AjZbJ6vdzUm6x
sCmsV3Kq+Uvu026x83gIadzmzW+v7bu1A9KD0aNcbUxZ9VwKrjH6HV2tWTq9FXJkSylCFrUOG8JqyTNvHgFr7b4M3bMkiX9+wrMA304roauEU3R+3MnqXBUz
D/GVsD5C5z3pGIkfEq6RpHQCdvg9+oDKN4T0JPrlyPjbI+wurNgA7Siom94w6IN8K7R9bgDYxzie2o6KZxToHjT39jDQ91A2BNdmW3Dbp0DgosG+Cv39zJed
TcHlSp64SNPwx8eosGwZ/ZinZySkDOdVSFgLeO7yht6kPTHPw3LmO6xozCcSK3ZqWHky9LBx2XtO/oAcJIYvNeYaCHkevEl6tjM7kgcoimixi22Y0q96roCB
vMTtuspCTOoDCo4/SFXpkxkZgxG1UlZfhTxxOXo0Ka+MvDPf3yNd3HfSSqJiboXCND+37FBmVCCPtlwBkYB17TIU1izKHS+Nbq6e8KPjRnKHlh75pr0aqc4N
qM543Dd916qeK8KztYZhiL+1jjiqHe29+nLcF6fS+nl/VeuIPj5z/H3QtbbXyp9rs9PUC5psNnJr6LN8Bo9KLoNr+EZudtU0IpiZXeIeiXNv4ftYXOueSq2I
aefM7Q84tSyc+ov+yFOTw4AVH4GbukhwimVkLzd2gdkIf0JTcvUiJhkzvQlgCuDV4uwxMkpMYOO7LegkT7Ghsnkg/Gxl/CoSyIE8Kx+7fJ8AvsdQAaSF1R2M
AfjCFUhg6KLzGYO3fruciYVF86JzZxYf5Hwrig/lZwQIKh6/CHTF9z4LlJ/98ktBuzEcraqwzpNY5yGWn5uuIqc5ektKvi2q7jmd7Ale4kp4m+cUqehzoH0X
HD7x5yNwtrWrcCQYsiL6HhpH46FoIFXoghkeY9AEPlSUHWE1dLoKpug5ettFSk63yhrO4vshhk4hJwQMocJleAkdmkhm2/VALsBdFR/2MxetG6Ng1vfv4JMo
/xJIMJW6I0Jr4Aedk5KvhXQqoXZCtobKhiEbUD8+eu/vWZXskR2c+AoMH75D+mD1qWyjx+GninPL9vYkaK4AHONhEdziFXkyh5XQY+KE392RWmXmtWRtqqCM
DTd0/BpXHL+GucPXaztzhkJTgbpmMS4s8MVdTm3N9f+EB6wTPIoK2GI5xTOrNSrZAQOuI3hQt/6ESmrEdixDYc4XCjegHhmqpkmhY4jOQj/Nano+WTLEUOiS
y6d9BNy69T5O8RCPzLO5C/xKGNWtDwkpo/EZKrF/5sGu1K/61bpmhgVqxsLoBqF2YXwyr2X+JXW6MSt+SMhFZ+LF5+l0qdeKV/q0dpRSt8p0eLKW/jDreTid
e1t61JQ9+iPWsq4CP8HjCMSpYYUTzLl0guFG3RcfW8flY+tyj+KR1LMqBwftaud9CyKQQGzUsGzng7c7SoQz5SURzvIuEudP+ETIM/StWUvNo9NnZX/yTjTp
/0WO/p8DXdpC/pnu83mnJkV8D8QoI+N5NA0fFp7VcX8jB9m8KZjcGOD35K/2KHKzscvETvmMneB5pZyz864tWnYnXelYpuQ2h8/ttNPaQyhVPkS8Tzh0j956
qO1goJsaoo62vkKDN5suWYYKL+9lDYB9lHeOU12lo0LAXTQC8MkMgOzkpWrRQh0UHWrQtLBG3lB/kwKPPNWQEkzJprjuiV1gw10/1eMP5AGUIw3J9vb8+uom
ndsjeSINXRizw50bHtu+a8vYaGzIH7A1EB2V9i3ctFIXEzeYGzosUDmxwp8RxfPmuE7s+A6UX9HOI/aUjSWqPdUSapv1C+KgDQ9RoXt+zr0vfsq9T84ZLUyC
NIaHos8aZ8BAXQtuC+aupNoQWr+1QYVwMuvWO58yf8ObKbcfKp3d5J6OLGHvuMUzYDYywhnmrYlNyeR0i2PZAK2IZnT+WmGCRLuU1LsHAnN+zkYk/aPQobHP
a7J6K1IAOPdvAwWrv+ce1P1b9iDto0mekDSfRdcSkESjmCQzXPjeM76bWeV5cn6HE/oeIe/t9nd2Qkl6WP/y3BaIHa3RQcgWoCiLrnNNMZ70AVUNmltg9MIt
MFKWW+wF2n3SK4NyjfcaMqrEdihUJRjnnrJyrNo0LB/Og5IxFU/W7/VMqMHLJquQOjR0W09umea0etLLEOedOvqSOY2951itz2RsZLOfw9o0X8LadJ5hba7I
R76as7m2rw6dn8fXrD+DryFHyM86x0Be5izHvnztz64CpSn8+a4skrw9/B1Df3FEQYXm6W3ZFWXCwzEcUK7t4MKxpW6J/G3pyji24EhhVdGzks+JnhVckCos
jMgDoxxqTCaxF7dSjUicj9AXru7Q3O6+1qh3Wfd9l+bCkLFyFHbdLEhXPsU3osgSymFktPcqvb0a99nZQfiWysKqKDq/WJyhf5SLzDOBTIArvFzEaxHMJ6dU
VCgqp1kGlqEm2TvMMjyPtjkZjfy9sY5OJbWqxw3k/8XWvq1pVUGcbMjb7c2rKvQBAxDbPmGCsymwKKdmTW/I4n5rF/mxelfce+7aTyKYr23vicfqPXEP7AS7
JAkb2a0D9ae4LsxCqs/FOaPkCs2dYTPGyxTXY3ZhEjoM2PE30znFX9FZ12eTOpNK4gp96dGupHZ5WhfSiLhINLyr6Zs8dIPPYCn+4viCup8C4wFECQGwS/cE
i+Kh77SSanK3ubn8wW+ZeEZPHyOY/cY9S/YWOZyU/nAfPTdPZqPStL6myUn/rudd6nizNAU1X34+f+C1JdakVzgtrwyT1uKhJqWhCvOwf9ZQp/LzFUMlnX+z
GNdgtLdvaOvNRuQxAYdgezlQwhJQ3pjszt8XMKtKsOT4rYoj7VKIMuIQoOKyOvgoOdQYZ94yotfC5/BKsKH7TCTzrrC40/vjPvIVCX6ieF+LLy9hnCjyvRze
/sWgsFjHblyag/eoOPrZthiaLn6eqUt5KpbcjwJVzBT9KlC5xXO84dMmLf4FwygtweOCWfF/zjIVckDFImUG8gURcOnI3Yya8hkYM70wzoTxW1aZFsoQdmVe
QvbEOGY3eD5i+VJgE0qsAzKmWFyuPLtJ6FCv1mw0jHBsT/hK/03xNp9mOa/MwRrckfgk/4A4iySDqtMVfM2TPINqayWiznUs4OqWcE/hY+5kLDp0dX4Jr8TN
5linBc8gTZuSLZ4SZhiJ2ESDzmiLRN8gkeMxIUUfD5HEMe9o79NWCeXzGjVDfoIU9ZmzgYE9haf4kURRiYeAknI2RH/7UZzZI1oVXw5+Q2/9BqRzFr6AxgJN
vgpkEJ6G2VBBTMH2wqUU28SxPpfERBgAkzHEzotZ35uLwcFf7JFf++nTePTjul4bP2Dy3Y3zWyps1I7H9rAvLvlpq9HYyGfO0IHHffvH2UPT7W4cZ/jFQejO
LgY6697NBUVhUfG6hkN05ebgdsp/PNvbs3fYfnoff1419vbo4qtet9vuOcMH9Brtoyk8uyOhobuLGtX+vs3vtVrOhk5CNu6l+f3ZBR4py+8MPfRzR1U2vow5
TluUmKK2UoUbC910szp+cfNbvJL6bnSDo6YxNCRmQDZCH7oyuhFcsCNOLoAgHSg77vJiYOPhC5DmA3bdSw/COsjomNlh6Ikir3+w9KePIMxBgfkcSqEbC/Ry
9Nw5dcUzvZufdGlmN+93H05fv3v98eOb1xevf/yRFOpvSZ9e4ftN2Vw89+qC833sNGQ2D9nP4fzCZpDWgKHp88XlpeegfgXg/H8c1NG7bnGQovfpgfmBg4Iz
vCXmZehRS9gKfPoTjbH0TfqQgLfTp8cMFOjLzSy2YHK0+/Y9mVcbb6Dq+vZiIA9Z7y8qAnrCVE8uCpFDDUX4xr0rvFWM89ChEBCjVicJluO+Dv+JLZ9fmEYi
uifri4LfpAyMunEvcnzDeTrfcpIY5MxHopl2Dxxo98AIq+1giMh0TtEg4beOQHp83NkhTMMSh+Nm0tNhRPj3OzynwQMUcudNXTrS74upM86FMuELp3yA9Tvk
HEeOwnicZ1RBQ5WArBC+yVLpPYd1CHdmdY8ONP9cZ4xJ6xh/MufxyYdzzpB/+0ZV6RzKI3YeHyse4QDNJ6MGEDdqmqOl+srjtPiq6oDUjjtuDD19QG4PXnq4
CrI+vhnzY+nCBSRreWH78ogxk5cIfLKviVNMxg3MJpAy8S6Z54hrVzXUDzabTXUYnorYndK3f0bOH+QzfH7+tuDVL2OPpHyQRlOAkxgmNDPIR8ESMzy7c0d2
ruUvUliFl7jh+1YSiLX4Nxp9ZJ8T+41c7Q7VkdiWsG9/l6M44VX0Mz38KGKexDERvLJsaSzDht1fVBkOm22o0wXUDWUXMgwh+waXw9kxi0c0p+qYJrl44gwn
vdBBdDT3rIJMe9viozFVavIsnOFBkBa0kPh4UrXY96SycFtTVB1jHWClvvetoB94VxHCUMmp+TA/HGt+20jJqRWpRa49GR2o8sY4qPELpvAqWuLkQs/q3QU7
29JJqdxlVHC/Z47PYKPjte1twU51gobeeuj68cShmW7MPDcLnzw305Hcw+3nZi9E2vKRmMBbPhSjHcfVOHQMe+vLj8XcvwXGcboNvioYMeyDyQ3q+54GMLRk
Ajd9BrjyUDLdDlzqBtsDVBxMMqu0cTlchnYBLlRDZpN8hqdbq0ieDANViMsSras+kFQLoS5c27+6tjuO6dd1ekExRaS1B/oD75/JTZKne99DHoEiLJMXoHT1
V2EwyDgkjKy5T4aL1hytJMNLdo2HzZJ84330w69bH3AfW4dpIKwby1sG2RQlwhQFrWtk/JpMGJKg11iZVMsuI2kqGkOg3yfWQ6Z3/9q+unDsVJ6xCxdQDtwS
Mk9Utz5ql14AyRcPJkA2lbF2hANpoXUyUGgZlgPCF0O6lQLx0xzJlpgAODpYQEazw+K4BMu9L5FaDOoDxkMILw2+ULpwGhxhYXB1KEh1Hi4lD3gGSHJxWiz7
9QyYcAf2AaMKTRbKFgIqnz4LKn0DQ9eAoS8aSJj1lU0SRaYhf0/hKAtEGD0RgWn6fRAFib9wLbF/iQDmlHItwsjgwCpZ7+KrMKp7joxNYGJXCalAiNqCVRcx
xotYyc3RNV3FGUIVWOOinXkJRAo0+agJZonhTfziUDgbkUIgtRD/F8Flhno415oEU/+G/UjvYWHfBhg7BDjYOoENVjTHN4qTazYro+WAMTiiIJOBphb3faAF
6O365yCJL0KxttNwGS58oCX/gU0gkfBnM2hRhn1WoTXo2/CxOkxHapKIofWRiIcOLYEo+RY+BXDXAeklpuAMMC/N1okibA+7jRmYdguYVkGPyGm1br1h+SpF
92lAFObKo4AGsPajjEPJ+xgz3nkqnPBZTsY8W66y+3+CXjrg71aopGXWpuL50XPqxl7uVERp1xZXUqk889M5Jk6TNcW7y1l/hTGxP0OhHZyVQPjPO4gjSD55
EldIh8VZUdLlFtCyWiMHS5W55eUgysog+mceyzGQPvtcbuvBmoDIAabAuwtmf5eDtqgMQg6m+E9Dsrn4fNWqfR6pWuay+6xj77PyiWNYBs6/wJEjg4nSgW03
xCgcOcZnf9ORY3ImjmXLAPlnnTkyFCoPHQkDFrmTRDzNm17jWVmGCds+BzHiMzqWWk4At15+NvXU4ZJ8Jhv6WedF6lioaOHEfRTHPy/qq7GLveCMqffyE6G0
jC7n6JKgTaISMktidaJOD2CghQqbn3MCP7vIC9odscE2tojb0dkTqqZw+0OV3CKoQ1d1Mo1WA/a71lFFioucaO6fPaH3Ceo07JwVP4fl10bV2dl2By7RBiY4
eMqGGpd4IVyBaj54ovmPdrbVlKr4FSyhM/izwjEHLJquZZyEFGNSLnII8u/x5F2IqcPKBxGojqOXUFwDuZkUd0NPnRSg8I4cOfK+eOhTUK1XnFwM6zHZzA69
8yBC6wMWE6WrjafjutxEWbiwcp/CUPIWv9/HeI4YJggrkEQkNK2veo2hLEkxI5jdcHsNqEzJZ2Q2n//57//l5Wke6a7+Gk+KGlsmgtOzrUpafGebhpaMv8UK
JbLxrHY2fko7uyqGOO9auVw8m/w6eLGmVycRNA2RUPVb86P7NYvb1T4yz2pRqSfRUz1Bpb2CiobXFU57LhfOtX1/7NgI1W3Rfxuf5UDzrKo3H3vjJrdqvsH8
Bi/MUvGvmbT4xYk/Qx7qL5D1U7RU4DFD9FgrbKf/uATEuXwVL007/NIEnc2/OUEnAsd0M6CCee2QL0TnG+Iux7JYGrDIu+ONyZr93ITFz6YA/d86n/FTeUtn
Z8pgQKZHB7J4eWaYAqzOnspv/gbWTp5umHRCZYbZaQgC8j6ehZdhICJXvYAoyK370xRWcS4BOfkWq8wQ6GCMbsUZblwP0zsV0ggjEO/t2coLzhGuwSGZ4xz8
5cfZw9HmiwNpz4KmBwN4PXAeH6FZ7TwnEzjIZ5glk5yLI/1AflM5KWPmSxWHWcaJq2P43Y9As4PEln7F6hkhDRRvnsivPjvjk7ibM3QhUlnVCxkPpX9gLuXj
PfyrLZe1GezbRB/wlb4X3SxheqeeC4IxMwt9DwPtYBAU1OwBwAJW3UqGbJVgepDnD9uMlIiw8X29uEkwfidjJDkhmYmdOECfJM5JcPmJVMYrghXwfMFlPxHx
dikmnpv5E0wDe9f3as0tibBlf5/Kwc25t5FwZlm8hAsp9Uh60PDE6d61Pb1zdDitOCLkNw7AQmSl/eQqUFlVeaydBiyrZ4/0BYfAvAML5qL/uXzhDdljr5DM
8oOI/2xNfZjGGfr4PREJGTuTLR3jAIyIwvJsWwa3+VkxhnourYzYUQSBFRCv0qxszzZz9fQXcm1tU9F/ynE151mwSnPhDIOp/YAxYNAdKO9Cs3E/h3w5gn5B
e+i8iDyYW0nLnK0cTgZ0q4KyoVERWveIxS/5DxkuEkPgCe1OgnLIkALkYGwckDciJxcAXr6L3KT0LH0g0xsYVnMzdjkcT+rb2hW3mNduEfZhMjJ2aLFoeZq2
rHg/xlR3kna5KdHWXILfx8eqBL+xmeAXxOIipVsCpUtycWxyEepktD5JKBYk9CGZCN1qDK4QeSRU4PthVUC70C0nLSzk8x4FdYFQw+oA5ZR1I0+es/qssHgR
UzENzX5zY83IraSaugJsfTuE1dzf2QEmt+horZLk6cbJjfb7KsSU20ipc9H2zuV3CfQVzyf9jchT/em+R321L6BmzEwQnD6RIPizx/Z5tDY/ZDzcxKxm5sgl
NQ3Kq1JEvxBrFhMMhFsSbSbz/JFXYTBKnssfuYkK87OnUWob2CObaZQbuoA22yG7BZjFDCwXQPMqRIayQ4SSG6RTMEkOOUk8x2vDIPb2nnI8yuYJ5q0m7MCQ
FkDw2rh1jY2sw90mhpnUq7KUaHnlwVbjet/GNL0pxi4rrGEzyH/rBflxtbwvyAU5qzy7/95i0tVpLsK6T33akgJW7NG3Jot+jzdzIHtwPTnLZzLJ/NLex/Em
QYiv3gQ5tCzx53/f3TCXobW8CSactlUmj8PwMtBvFQSNIhgMRyMAC1rUUSgdwI9rTLOMW6GyOJaxakl3xaEKUAVdbC8JVoGfQYsi/u15kNmjhtt0W27b7QFi
ua2O2+65vYa7H8lQGA1oqQ7MTiaXPaCnjo6LQoP4SHCP36CoP97eniymJY1hdb6jj6feMBgGv262SB+5sZYg287h6lVz6KWcgauPTw6arQ3lZqdnLeMhmhZi
lLMAt2mvz62BsIKRdlvD6M6+ROnF6XtnFEDcbAvbeBMHbN4sgDF2FJhENP3Hx9FY2x2LmH5S0kgGJlCle0PC8YSQmfAeHxMT1mHRKJzC/w7Q3JgYas/rJ3qu
zw6h73103I3F90cedBaJFgYZMjwbzG44bPGM1e1Yxr9hhhJkbc9IRLuFK7VQLytY2xdRPOX11Gso6td6Ce1zNCcUm4cUhjUgkl3JzbiBGOY6nMGYpvGihiSa
eur17UDjXp1cANI/htkcyXgwrXsowuaRM03nHoi/FAImXfbzzcGkl8LiBBwdWgeEoQrUJh4gqsafyrgbFFYhU+PHxx1NjXnf6ZOpo7B1VA8xxaJuYEc1gBl8
nb7oV8GyJ+cjuE2GqD4jMVZtdeZkx60ekNxSPp1JnvVvCuQjCbeCA+wyF7TJsBwqDgCy+hdIk+XGj4XbovKIdshkahszi5Z1I7mSXV6UrlzLOb8iY/XpzZTM
S1VcH0q1+xlAaBWB8BLrXWkSTGnvx842811puUv8BNrr3p5V2uvqRNRyK3P6xfkmgmSsLVGMBEqD4lSCovlzQNEu4YOmDZKweW5VD2B16wzbMDJTNSTrG2Vm
nKjKcZaDRJVoQjlIlKhCS3Tfq829vgyrVZHxW+Inx1BwPaN36NSm+lcMLCVujQ9XzhZpkeS8rM4kt/czJqVTmpR/GGxeMnCFejfypLb9c0bZLY3yORQi1rII
9ptk4Q3pL5PlSkXjPwx+eZzCDr8MqK78Wjl0WUcClzqxbTuht4sbCccmK9itFmycW9qCexhU8sWS0EmJRVCbvBijyIY0pRUGL2jWqo3DymZhL8jTvf1YBOmO
konYApecp8KJ1qsiIZZ23iDcOdUIJMfoe3LdogykcJi1sH3v02ThR9eoFlr0gWyhmbNpFaYH/9SQhbQZFTJXH/xlnmWrdNj/8eDHA0rJCNPZBIEsbyorFlzp
k5VEdegZEbJWSVAjH6h+5Y5ikHOQAMZlwBU70dg26SUeCBtjVyUMed1ylAW1RlVJlHOB9cQtJ2uRYfZRQDW0HGP3PC+mAh59LZBSHj9jZOyCYMpm4s9Y9ZhI
n0f3nHZHmE1oNSFGe5ixx344EwcATW32xHnfc9o/Qxj4mxYEe86VtCu6H71nvi5kkFb+4NeMf1URg0IEJkBrURq3PEOUb5Sfm9G1kL/AUuQo8u/lq1HUzUIu
exwcBxkwuyWOWmTDQ0+evTQbDfS9licx5Y7JR71GXmMo4y6hAd4YSu6E7eFp4XwArYHygQQpFsPTqXVENHuKz4sR14N83FwRbv2B7NDOjkZsdYT+td73EUY+
N7RI4lneIEl5F4qnw1xCSVPztOHPU7bdWe677Ok5q9RXbYxOk9c7MIe3pBzItyD25FwjomubEz7EeFhQ6NV8mLYYTQtVFDU/vc77q+ZuN6NP+GWVH2iJd0M0
SUuWFO8+SFbwxAeaL7r1UZVUdKvPleZ8UIs6Pgrge490TNaONn0x+JvVdRCsiGWfwXbK7waGWigK1vAdlDRntN3C3/4M2sYLx2yQ4jw8nRZWeJIyJVavSqcz
YUtbyS3ISgUzPUJ07TGaN+9ZnxXj+nwXr4tI7qJwmKe0yvt3Bz6wCqcwnuCJGnicjTHtn6gyD2fBuzB6ospL1xqUoh6oTqkYKBpAnUTsoTwfIlM+Ksqlqpjp
GNTxpaXrqEjWJKfjuVg4yC2L4Wgnq8v+7+2tcS0jrR+7ybiAQ1CV9YtaFo6cvb3IRa1bnZR/yDRuQa29PYVVlDU5X1TP4nfoRHbqp4HtqC9LejMcRXcqoAeM
DYSi2c0iUPWIW4Cer24m9XS1QKWA5TmjxtiNxv2R7hOaF0YpMiHv8Apa7ucaJp2VSwt0b8++4iX2gNx7n8djODriOVEEa1Q8CWb4aO6jfmXEi3us1vwoq0s0
AoDd2XcIZkyqXa/Xw3Ep/9hf4zDC/ICekecry0ccJJvFklJeWrlYIngbOYPLuKV4RFEMy9SpsgRGi9vpNc4bomQdz3pEbhC50M/P8vyW/vBPaKlA+9a1fXtH
xn/QhoNRLkRzTMmlU9wXD4V6uVpD77uAUgFoUu1tCL2pksgoLfnthHVJZHgYH8s22fpQbZt89CiOm3IOc4A+TAw0OYulZWhz87TVM30IsQgoskQybQZ9bK3R
qWm7FbTRC2kHqnKTCgM2VIs2aBq3GKI+ax9a8d5PW7lJsyHpCKh5wLyOl4JO9JUJB9+GEUoWDXFnsHN5VlE8ruIijUeSlzSmuqmmGkUrc6rPbAM9cmbjpe0q
vHjabjx6QfDtZwxmq+zDMeedmLdTWEm0VXGfTUkeI4iOnbEyHc+ZkF8UZA4hw1N3Yd2DDHKW2x7fB5nhq3QrDV3T4GoZkGOC7HZTCyJuRlKKDmnGxpnesxIK
u6GYdgXzWhuoD+EwqvbZvH3JfaoUXHZzw9ntv/ezeZ2wyA7kpBh1YJXs9j1lMMRl/t0u2nk1qg0jMC8pD97NdNeFnEKp/kzLiFqzFBcMDUhBcLk+aHfZLVRh
+YIU8b5RknBIIVxwYU4Mmizi6TWAh85fTDPTdTjL5mOoK6BOnixyBlwMPnVJRXRVDD6cM6fk/QimEg2r0+wezVED+4E+wHAFSNkNly9h5wGQuQLIX2oo1eys
1nS+hIeOs+/92lOmGb3c2fQRoKZwzHyjDK2KoDP9QcVxEkAne5O3zAKkaeVkwyCaFX1yZGQ+LR4SQEhOW8XyfD6j+FHRm7LlFwbzxix48vikaEOf6HdkzO9t
hyphoSrRX3kcw+5UG9d/U9QVxG9yGcv8JDv1E52cdsW+P88tORXTJHijY5pkb9z8NoWNsYcO9DmTBXTjLoCDW8giuslnTWgdKZtqci8E1sHFsA0YbeA1nrpl
32Egx7539z6c/em9f2ctgyArbXquR5/DLRi/wZug7HDEnU+XqPIB2BMt5w7JUymRxTg0nkk674p7orbDihWt/W3uhTOzyGBbMI1BBkO3hFHpZoqvNsqhk8BZ
4yUGfZhJshYur7ZRnPzLJt0JC0QHacO81kH3KbVaAPfyx7LClDT7alDq71OaC61HaOUWrv/GZES29h/ZgFy0GAPCQUV6VKElS99waDNtPhA8wZIjVkzfoPCN
Qf/67G+Bx62pfXGEAZwoBGCpnGNf9MXxHyLb6gZP8Xw0c5+FKZ6kxCnafVNuOl0PA8Lkq6XTJAgwdbSILWhUFjWwOkgYHONAPYYX6E2jvmqKghDomrDVvmGD
UHHgJJjib+EG+sN5+PgJHoKTacoNvEHMeH/Eb2ItnbyebvhFeZQpbBv66Rv7/Ahttug1JnDyvT8SI0dpguTrfHKBYgvaV+0g57z0Q8xZIaesHGyxuvGPSXwb
0vGD2XLOcPuP8xhdQSh/nf7oZ30TJS71ybfx2lrEnH4KN+J0G1CUhY1hWEIGNgKzYJdJQvjY6g6WiOzXUhjJ62NwDrkiuxLcrcIEZ1D05rubKGX3ONkNtu/O
tYfyFo5hJ6cSUk2SbY1qUEiceCwvWhQH1cU2YbPhTJ8srObhh59T8BPZH8UXvuHwcfAN3FT4E3wkLj9QlqplSxM0YNNNfU23Rjs0eFmZzRRFVRkDz+KtogoR
f24cUJZA8Wt7ezv3dzJ8lewGmoeo8D/nbzEKSUKZFbai7PXqt83jVr3ZO6o36+hNIHu4wuinmwocAgLFxs3qvF58m0xW9mWknqw8btgoUE2zxpCtO9M3o4zG
NB4ao6QBZiKO4SgAEg8UePFm7LL25udQC6BTPtoMRSKyudTojLfgzO80NhKqyFqzG00L3twElWhQxG82GMvj9obGQ3orORwOoCfe4lRlfMJZPajChKw1OXxJ
H1mJprCE78SH+EZRaeyoUF79HMifHm0BMVGSworU3fONPUQ4kD9F9aSqvorenR05Y9WwULfptlWBgamyNh5eyoqv86uIHgkY5RcTnTP2Dw7EHGNDo6rxfx0g
VQcePM4TJQV4fml1M9G7z80ECBSGKJKv0GVlNzA0XDBrdbvNY+s1/Puf//6/OXhQFJB1Loc3whJUNZKLHvd4487eSH+GrMoebRjIpZkJL+euM8a4zP1glNGF
e8ktEFv/UN2Iza08Pg4eNo7Z0iCidgbRxl29wfDSKUe6skGKmIEYSAT1EfeAS590XMmjCALnPGaxNQnE9lf/8lGI+xani3yMf6wPA/j/Ev7/SLFhoQNoFzt7
vGH8eUSV0GP048HQf2zsczjqJTF7qzfC74ziudJg3Tmzga8Gx90GjOegGbRR+/u78C4A0f7XcPtVtwF7K169wjqNfhM9xy++9nJKACz7/deeeyXYSnVm/aNt
f/d48d750Tm4CvHM2jjO/nG2n80x6Jd1kH9i2acfv38ERgX54zhxfpwcXBVq/BZgw5kPv/NnQRzVvyy08WO6jy9ZKtS2+4n6ZqPNLfK92XT+erGAiiN79Jcf
x+N958fxwZUzliwxppV0DLX+zsFfXr9/8+PB64tvtAefU1/FK5vc9140Zus0TlYxx9jnDovO3VLnDr5/++bxmyRMH9++sX4Pwu88nKaPPEL7R/vi/Y+OM9QP
fgiufAugqEter1aL4PH1+cezszePMEFJfKfDZ8NWe/A6meoC9x7Y19RfpjeYrOicLzx3fh+Fd3D/HxZd0UK9gr08IkpJVx7IrEnqhwlyCXQBJcnNNEQN/Clf
eO4ynCb41nv6BbnuykqvAbNBqPt9/RyvMMr0GyNW+cPmBA9Lwul1Wgd26syfzhH22SioX03GA1tcPD42nP2mI84E1RsJ0EGAsjSP3s+grtvAgxvT0FpVlxNd
x03KnOoAISXWk4YWSE/iLMDat8hxSuloCKWKrS7nPz0+NoNjFeT9IYuBi+tHAJe74uaXOTnT7n20Tq4FGIM5z6SANJxtrP/n/6TI5LjknFyfiKQm+3aytxd+
Bd8eejVvP+xj/GaSRvtardRzlbYpYFHVVWMQabxBUnTvzOkBNm2NwbM1sym4P4Dw2A05UyBlikUvMWChUDjt8xlWWjxY2bDXGTCRyzc2rsjrIMkTgQ/vP35/
cfad9c23p0jvFD/6TTSFe+eLwpL/y+vz788vgv9Akufhde4hIWENNuKEaMX7829yj38fXvmT+yyAh/C2vAO4cedQRHS2nQ0B5B07q09iP5lRSnQfwG9TnBgQ
Liex2v3ek8hJ9TxO4u4LGCEMRAv1SRinaBz99Tcfzi1v3yweY1Yf0TIJ01qoY1opmr3C1qACa2NMQwDxuRE/hlUcpOgjoG6AkNMvBRuCwmyeBP5M1RG3UEtc
eU8dmLlL2Y80nl4HGZGgv9jft8+aj0DireGPs+Hj+YfT/zi7oGuYUrHcCm9553RF0NAPjOnjAmt4QAR3TAFkEn9ZQGhxujvBXsFTdOsW1RD/axWvnEhokzaC
FXVqDR1VfkRNdrCMkYtmVSJqq2j946ol3RWuoY0nNwBeng8g5fXlckTNUb/iCxs5iYCX4Z0bYa4IaD9i9RdcaB8OYJGCADM4YCOw1F+JTgxhem5WHDxGPaSe
reKUDnzYy8M16GauJ1JvhH/u34xMzc/9G0c5WQT5o2Q9YaP6j7Wx3KC1LwVGoPc8oO8wpXbjzhmOGrVjv3Y5fui4my/MTBBeHxcmEGVFOnilolLsyYWKyLEJ
Fmlg5aa2atIklwgVKpaQdx7Ax9Dag2FCYTqFQwvlwPb27ZJSAgHPqaApuL9IX4VB4m/DBHUMFlfENAB1QuQTeGwT3qLSE7Y0oK8mWxLUxZuFHeT2jcyVWrtF
fKdLxwlt/WDI4w+vDEry9Q00XQsj60rwFAIWn9RbavyoHac+zTFksCBAVowKUSRw4w2HyoqG3gK/ANKB/g4USqbFms7DFTzV95o8lr+K+/+rQRP1M1cT4jqx
CxgdGEOcLnn6KsDGWj/2KRITH9ThlaHcw/pSMSh6KJ4qeIinSMSjMFOUluwv5q8G3SFfYUhm+GHnqfpa7tX1+cbTQxCv0LItVtqhD+P4yHtsg1nYJ34G032v
dxVR4IlzAlWjPg/8RTZXkymrUVeLtfa9XyvYJeFVGAH2TX1pGic6q1+a3k8XvFnkS3DHmKP9q8X3VdBHHW0q4X7wFiZYstDMfA29+Wzm9Q++/eF9UHwS3S6B
Gh18f/518clNOoEHPzD6Fx9K5RPKkTM9qfiUwTFH3LqaGJglAS6dyTbueZH7wd19JxN2a08otlmMIAooJU0tTUiqJPjXChI/VFsUhwFCb7ftCx84r0Qn8tDr
G4gpWmFIs5c8U+BGaL4U5TalKL8pmQTQDff2YDWG4mUxpaK7hMhzbJ5LtzDizgaDAeOOY768sWZJeBsUiw1HxBI537inpdNJjm7XeZEVLZ908pEkOdWvC80V
Iu3Ko/KNe6ErGtEiekautCcyxm07qzwrfF18VQSuNXLq9PSx930NVcl0D5QpXiwozq0P8F3VuoVgJRs3+LAtlU8bj3o/FI5idbIeroOOg7qwbbXuFsY9wiUq
fuC5MScfCsE3cj0KP+TBLM+ZJ0G2Biqs6vm6XvGsONaPVMjKjZuKz7bcqoxH0+Ioaks015qFeGKCvV58qEpQVDG8mw/mOfJ3AfDUs49+hMSiYHvIdof/SSIG
njbchsGaAg7JdDuEUKP/rIezMYqyshi5b9gR0omN1nH8Ptn1w+vDnZ2bN/AKErtxf2cnkkl2qFyZd6JfSSgy9fiDSUIX8cCDPsKfk7/aI+5aOHN1H8Ul0VGj
J2O6edB0HzDRd4A6BmiENArGJ/ku7u3pHg6l8xyl97m7s0XzeHfWA+aYoWh5G7LR00V4RQQJuUYMBZLc2Y7T119C50L4lBq/+tC/n3/4FnlF4ErpkvVrgGIk
uUq3DvGxjUMpjQoVQ+VA8hAuKZlmRlpPxxWAE5BxI1eCUQBJTR6WwaSo7sUTW4aMmipXdLaSEl/rK3dwnKuFqDSVM/r4yKBz3BvphwxgXqiES6O8SisgQ0g8
O8NfeyrzNznuTLy+0PkGWPe7tyc/Nl8P796od/roq30pP/r0a/VbIBvFztBeLOUKoT8gCchu1oI6yjEHVAVtXmhCVvJjZsu4SZZbVhyyUs7QLmZIqiA9bB8x
TtMwOLbxlwc631Z5+ER6rKmZukM4iznuVd7yeK4Cd6VzyYhMdYoDDG0zpFRlyCFidgv8xfMxNkaWOfu4bNMnIwnM6Yc7KapcPpV7zrbHj49GkTAydtxbUf32
Ts00Hm3JHglHAPc+36q2UUWEzFEmENxIaCRhDWeMlRskwnEqNuI4iLEiRbUh5Nuo1LEvgv+ofzl0ho+mRmf4qBU4w8fX59/F02usZdnDgcgz8ZGV748XsfV1
8CjiAjmsMHDICxyP9ModUAN31Txg8jay6hBXlrdfeKbq4i4NFS8ppsjkHgNuQI0ntSaOO9mKXg/ieLfP57x4Esin8n15Or8ZyU/TqSQMgQ5l+ndHBh1AhWAQ
bEOFofjtlzFi6JEq13zCzmHy2Llvfh34xMCID/XE5sDIL4gcMtmFDzgPUHbw8btvfnh9cWb9x9mfFLu/upk4Dv3gxuXzxQVmGgEJ2wfBNLxFGR0aca2Usuyt
fZFXz78NZjqhTPFQCc+TOGVJEM0oswpZtHsnqDyQIsEd5/bkfjC+ysye2VAY6HMBBaXC+wEnoMIwbk7f7O9MRsRYxPE1dOY6wP6rAzPK8CNyqzBLSOcfximZ
SzdJ6qMQLnN5eJsNkIVkQao304NQAhCeIQfh48WAMg6J4/aKj8mTQfwAXuMhIfkApPOhGCd8BzOOUqJBahYuBt4fE2BjEPg+mWclvxXfcLEls6CP1KruaQmS
VAw3YglmeW/qvb3ZGxQyUPGEH57e2UYBfX5E1+N8D3RkQpfh3Gq0DmuNdq3ZwU+TtxJO1VDPnc9z5/0e7eqxFTrEExlIAAamBsyX/h9CTrSMuGezeHqDFpzF
uGdGkLN0HgSZyv1ujUz34AEGGjQDoJ0wIuLW9PiYnlwe25m7kC6fbp74Arc3sdHKIhKr0kLhFuRZyVNs4XDg/fjxkQeRHNoPIpHiuwCTzyBexDe0miiCBodD
9/6IGI0JWKZzP7oCEkk2TetwscDzTdg2MNfLPcjd3AyQMayWEAOF1jcY2u2O4llGgS35pyH0nzdh5JSAGzapC+rdi118wyTmiwdJlchJQXayYqtf5gPAUSrO
BA2aZ5ivhnLksCFBSrlwXGsCQ2fFH5k4gczHgYE47VHd+hOCwI/QzTfm7EIUTpEt8VHL90wFhhGPIw8kwTAgPE4QHO7sGE1dQHgK5OF3BHNy5QN+wUYdrnin
XeM6uIDh2+joMw8iZjOPMRoFgfvYBiKA4cIx0RGMR5ElimALUunqHuMfccovmIRzmqWsaz/Eqz7tiB6nKJ6byavy3/JepwijLx5ydYQmFBXO2AwRPD9B5UAq
0GeO5srIO+OSi45BbFFjfbh8o2JwYImL+woQCL3JbCrSNKDfwazniCShSSkkARbv9qNRU8ZcgFUCCHltxxNnS8S1217O+1SY6bLHyOSqxtrNWQHP0mWfDXlH
eLBw3Lhdu50jQDxnTMI2P+vdoeu1qnq3MJ7BFXu7Y1jO18B0/A7pA/ZchvBQq7wcG7HSFwUmY1lyHKCxyEQmnhvFRJXIJ7MysEIcnd9MMA7lYmVngTvyxKe1
s+5dr5AzE9CulEy4p0zLUb1hYUBYoVZBd5hqXxo2hD0tWF0LU3rXjANPUYcq/YGkKfT6DXf2vucUs3dtibhwbf+nU+B8vwW8xthCxgOST4feGfxYxKHvF94k
bcDw2o7uHHsiRa1J2RGGkyrmMC+TUqWXJjVM+eW5Xm25QG2OjDb1GZH0ANlywYzy6paxUw0Fk+yieyxCYL/c/ZwLtYx+PCzHEWlU5OCktrcEERlFxUycvIsD
AVBBdCWBYO2vUDWwxWPeDv1bKstZKHFRMUKlCl7neVqPhHAnmBNkJUjJIWwCranQXLCMy9FIfAHAUoCR7bFZcs50/H5F7JBm9bT5JW8tozG5Ji7eYPJDgas7
Sq1jV8iA1/byTstRKk7TqXJcJKerqYxjXfS6Mj4+3+rj3FQ+znJPkakydPJcww28ctzFNz9EHA/D+3B5SVcv8YZ2f8CDRljI9yaeG0lWJADPDOeQYiyGbdnU
W6Vs6u7Dbl4d29nt53eXDdHasgfBjdwt1V44OZOpN1Bc4tiNOgJYJutTzEZ/RLXGbj4uaFCMRqYEY7xF1QxQwNkbhQ0uteJsC+49eOUHNncnc2TksYgjdImN
H+jDscNUE4MuupnpYMqhQXTMMbjC3suwPM9EItX+GC2nuGWXfX0+uEBvml2R53HeLiR6lLmdcLljcsdvojScBSq1LPsIfaiaqJkMLZZLbR6/kU4q5JVkrhss
MLvvuKtC1uUV7N0fXE+cnWFSAiBswM4Sn4cs1oKOYfuEyCuNyLngoBrlL5+BTcKw6b0UNucYkEb48SB8yjC5LCCvcnRk/KVNoRSW2dJ7tlp54QcjJIr/gRyZ
lA+TehDjg2t7/gbtDVAZiW53ZF2B4qm3rx9eTWRKl6/tszOZKZg0c4aftZBExBDJtZOrvBocN0rxN8ir0JhfibUqOSu6UY9Nzz9zcsoMxd5eWbNUmrOU5+zo
pXP2IWLxZelP52QIjhO3rEYMzgpUiezLElVanxkJgdg9191FhXUNVd27eERY3jIMQBg4v/hAcXiVROdqcQ5ED0qcKsS3+yAj6eaZwM6fEZQ3UsH0rm1/4thS
peYKDyJBwTbbsvM0D2V6Hg7cKweRz649zvtEU9ruKg57y4GlZAUt3HKAVQFeewIyiX9nN+F7bhDd2ql/GdSAS0ReA73KOZEBgLpiU83yZKcQqVzDNSUhwds2
8mOVsJ1UBaVs4i+bIDkRd1s+03oq/1FhGTHjXgre3NgWvDkXsEb6PS5q7A6k/OiDaokymGM26lGrKQI3S21AddDmqiBuzRLEZQ81dnZy4dHkfsoj3SLqflpy
x1qiYyjH5Lrlfirya89CqmLCIhULkENJiL45TwV7vRUfBvRfOn2KCYVEAbk8+UiFs6hQgKsAF33vvZ9cc4z8LQxxhRopz/Dqwy9yrEE/MOEA5nqmc5Q6xkNP
sDLImp8FMh3tLn0SZCTWinlsi3kUHm1bMMwtKv/LAQM/f1FGo0MpqQUKEKubCeZ9XoUBp402lOHbUDIWQ+mIocDb9+xuUitIy5/bvyPdP295PQsTq7ay/o8D
1G9be3vWdA60wTpsNIyyYDqPrd9o7SP0f/Mb69UrUeUAlv88TmDfmH2ivUc101PNFOt4EiDy4ALdRKMshg0B0YaMuGLOyyItCZ+BVNeE1DReLlHLyZo46cln
gE6Ql6eRf3Whkb+AHW3Ajqtfhigc6wm5ti/hk1eST30WRM8CpWcCBV0QBWC2LQnKZSg3B2nr+Teu4GZDLeGLLvAL5BWpzodRY0oHTtUDuRQDORQDwTGQ5cnT
20ZR0N7bkzKx8FB6Nbi2OxXEqfMZQzt/mgodyS6jWhzDp+R7PN+GPd3Pg24zD12ZVN7bxn+1FBfCoqLFB/15LuEZlNA7gZSSyfXdw8M5wK4kDmfSyFnJzXQc
HafstVUadO/zBt3KD3rmh6gXfHp3uOB5acu8EW/wJSv8iD23OOlC+iRWadrRblWq/HI5JnFLFlEKZjkrqvM4ioywOSHllQgjgGtWjN4J5G9JIXUwIRAlNKQ8
knEqQn9+NIrncYaAhKsknM5PKWJlKU3FHUiBs2Lp7IY9ufBdkC/xR4RLuojRzb3w0VInsdIH4QSq81xuRFgYuOCIsJwRcxIugg/qHrYfqrkOV8GbMGGZjV7G
7DLcHNsDBslrwIh35XCm23NXk4rwCPO9ZVJwEDmqscdo1ohhMXU6atnh3ZoIblWbXIFYBqho12qreIVGio7n6scoPxYrGPZzuboskajafMs1ZG5EfxbepKoG
3zqexALgnw8d1sLDAgHZGvg5D+0nKAYMJrYRCkLKTr5rYr5fzBjb4SSxu2F0GZer32yrLmJTlt9Ad5HKN0hLVa5/te0Li5h187k3VCAXFI6rU+B2yilwsTnC
2vLnky3dpcVLGfZkmF4CvVzGl9oU87cKKy0VpY70M9LYtWCpe7fAMzPiykkkJc0D3Zq5esxQTWxXM5bB9egwNcLZbWJm8WV/hbnA3VXB5LVktXtX69HvPXz0
t4srQ78K+zKIwp+alwlKvMsP1ZbD0qR0XrBkLX0IYyFdPdEImu9+KjTyEmtjeO32QyFc0iIfAck4fsjHkMMB0xt4qrhx719ojTupNLm9+1AO9KSh28R4UE3r
t3kddsv6bTdXgM2fbzf2PZWGuxt3LU10N+5FbvuggAS5aE4cvODJ2Ltkp5FmrL3W5rdRPg9XPuqnziOUz1lDFoHfoFW2ML5E+6hB8BV6VRuRvwLYSaXln3yT
XcszN9vvsd9ksRvC9h/brMrsYur1Lj9o5efqQ+50VIi/KlYixweb19poW99pEF5QjDTPOMZYGu3Nn26v1uyikX5DG+lji/wZs8krbhK2mE9wJRKNAOfxHu3b
mRiwejEXso8eVMXsw3bnLeCNuNmfFWTxM8Iq0rnezwuraKTwMsJnckxFRkQVVJFv9TkdDTSqVLcaajcJ4XtT600QU8Hch+hNepXwidnrxYLD1ZIGpG5R0k+Q
p0Cakif9JGtyb7y80nyCSnNhU4HqcqEpz3cSH3AY0JLSXLx6kH8BDYB1qMT8s1w4EG62Qm0uXxa55jC7412lLjqsOHgx0zWa8cGKJ3aAbyNk/RVUmXIrjbla
XkT68CGFI9/bU+HHD7vemI7uqiK2LzOKlqcDt3df5PlC9hsyhjt9cLg9NJnMIyXzcnv93IDEezIMYl8WTG8SsiEoxEof4ccUf0kx2nO+FjSKNnrZ5ASIloFQ
5x/yMM3HPDtF5T7adaENrXkcS0c6YpWYUdaKWQ+B3qw/6ER9dAZgYrw/A1jHSzJ7GutYame5bSa3w3x26voXcOfqpCuXG57NivKp4YW1EU8jXpk8k2YkYIMV
RjYm18WmISuYPpl6nTMmqkTfo4+YDroQTJUBTAEnr4tQeS02oH8KbGq++HoeRJR5DNcsRfZbcxYycUnFTYyEdinWtWR8qChAbdDL4ZGV4HHKLO8/CyBT+fk8
RFbAm33OuKLSuN5Q6prVP2KyV5Ujm5kdyI+uOtenkRD0pcNOSsN+C6y1oZ74B8/mXHw9P1wtbh0YtXjXwLMnPApMa0ty9wZWm+5G+OAT/hmXzFDQHAwRxJr7
aY36MCKTZWOFjXOi0mUiWhrVpQXfuL+afB6KhSVYX6B5788FtesbEZaRMXwC+JEZ6J1yCPqpUwX/jHuUB7+UtkSqFvTlDJYhbf/m8MtRqqMKaHDA6ZzejKDj
56BzHuSpLBtCo8ZIL4rnItiSXdUHLeqzDyhsBd0t0c6Ta10ZD423VAuvnaIJwdZ8VdTvnIUjsA96CJqRiK6fjhqee23LCZ4MCl5nFNaNB9dKc68s+e5Feu+n
YouLzUZHCc/HKW+LI6gsD7f2M60WcSEfhDy+HhhtmbYu6XVeAk+X5hrleH42kYPLMHOBGqAg2q2j/bELK9gRRsjPv9PLvfOSb3TN+qxuQT/c68FIJ6d2F4X+
C5NquRtXGTBMAGFzIahXGYH3pgAkVD4oE9e0oB7JK0UAalRt1Gyv7hgiGsSz64LnMIcSpwoyM83GvbwuuA9Ly9yNu8qvYo4jXlzDNNIqhYVIi4MqL4qdyClx
4JLcM4C8gwQ/8/H0kLLjREEwQ+coDnyKCXJQTBqsDyXZS3Lp6ZXqQIIur50jHpMoxARmzwhqjtzl7xOMw8lOzFJIw/Kv/TQ0wlEVarSdLw/3PcANCmw+EvJ7
fO3mSIPSF6TX1RGeqU3TRCyXoo7siSp1AJyhi/M8V6sp8/zgtmRZzHhz8c9O26V1AmaChVlOMFxcF2KL4/GSoXbpodqlSThLkRLwAkp6puaULtHoP5f1ioDQ
54eIZLBCORJChbX8tX1xKDqH+vb42isnQw/LyeE8pVXJYjTSQ+VLbTT1F1O72/j1fqve0Y4QpWfH/IyExxasZFPQ9Yo9WlAKzmJE/n6hFi4erjX61eVlZ3Y8
G3t9eRs0O7OxRZPT5B9OO9Bp5AJ5a5n1BqZGiKDoDKi8We2RX/tp7PxYxyhIXzT/57//f2Rv1kQwRqI3OrWiBxSGLBDlIzbGfAnEuRuX1y46l+6f2dnIeGtM
7Ywp4vj0Oicad3hbWSItDvHk7e3F+3dAjed5SnV9z2Ffi/yENM7NHb6oPt1eFaPAKyRgpdpdrUHo0LDmtW5LkHzPRfPFr+O7vtewGla71WhYncazoe9JeyrN
6lnrAmwbetJ5rhoZwPLTqWNr4+HldSHF1dV1WZGNK+GTLlfEYluOhRaTTNhQYjrPUAcStxWN5L5yf51X5rdz7gNCU7NAwzVrBttGTQjty5nauDqkzJ/odpYo
3pKVYi7D35Wh8jk47KqURbzu74o7XeFEQh4GnBf3OuHf1OlM52PcKlq4058WW9OxNtbFBmQ/2luDilxUzVA+eEkLb7ErQExGe6/6GI+8Np2Hi1k/yuZ8Zccz
WBn5rOTWixigpsH/YGAX3R89ruD1oONmr81FBJth8BGDFRX39dFIReGGvbsy2jYbEIzHLgYkQyMDqijsDaj4dWbNY3RUGamgSK4nAuXrePiuR8EJ+ZU35EvO
Do/C0ZyaLUeAh+r6rKQQT5v5lkCwLVeHpUOTrBQYHGNt5E5VTLbAoRxsbI8xOdQxOs7FtXKqh43y052dIeEJ5KmMG+qAvh5Fz4Q/UKE5xIR6njpT2VH9lLGN
du4PC956f4pvgNPEjCJhagXLVXbv9RObtxdnGNrqGg9CkYmAaoo34yIOFycLHXyd9h3xOl+Luuodj5TlN4EwtIbVPxc6+v+6CQFh/IyU8dgzDyOWYHC+AtQz
hDpSbIQNjO0W4eS4qRh9bFOYcUrX5rjTwemhCjLy6bDi0EtlkwTMWq0Avx0demQU2vfld3Y486OcFbL3sMQ5kXGTorey/fQ3ZQZL3Ziw5rbkE1WSqiLAIdsD
LthzMJyavHZJf2/lGWPW6VOhLHOeDNyQz8eYU9lcXTO7JlnpT8Sxza81E3t7XeEO9LArsqwfIRnn63Zrt3DsoZjkpgf7hJmXl5lkoBMTLL4xPJJQsR49YZ1/
V8lTRyXr/NW1+70t+Gla8CDDJsHlJyDMFAM8EKm4mr1tRvnnwJp8pIADZNiO+jhgyq219CCP15GLzscYgoGS5sbkGXwVZKmVUqRFKM5itnkEwUm6C0s1vbvN
yYq3VjdVjpJ5Gt+6TPiUn04v0rzZ2cUHyb/wKXJacl5jnB7n08n51670Tf+WcS1DeQJRAuDGagNTZYJmXsqk64rTM2hHAyUYjLSpYGS4FlSbsmV8nkqeBABV
5QxRdCRwC69e21O50lSwmErUOa1EHfw0NcGH2Q23S9GcFrkj7gaIfuOnfT9e7OyxvqZcIkSAkWiGbBYb/f/Z+w6oJrLvf+zYAOta0A1gSTT0IkQRAbErKthA
JCEJEAhJTEITcEGxoq6KXeysa1nr2nuXta3dXXsX7Kuu61p/88rUzATcbzm///n/PMdDZubNvDf3vbn3vls+l1AeyP0wWiJkdJoXI7mR9xWSQZECjjcQO1fN
IMUOlr+E/DNIDyCdSSQ7GeOIiuEDSwEHvcIFwbgZurFEKZS3G5TmbS83/StLhF4b+InYNgq4P7/hjPkG6uAguFZaZTHOAkwh6B3Taog+KdOaV47U08PbS8qw
4PAsJioJkpfQFpREq8NTAilJLyF1sKS8RCFQThWWNS8vUYgzeGTQjbEIZsTtiV1aZgeSEpxNl+XcouATE69d1ESMGoJ6YiFIsgc9nntUTBjXItYAoxKugRCn
SRCh1Q24ZDox/8BJGa/RaUyJUshHEyiwkniAqQCL0NIRW4xyUDqWOhqpT0jQqrujID9sgwJVg3QJCFSAGwapMSnitGqL8Ei9UUOwNipCEocsavV6A7elwhQK
NXCL0+AGOCYQnUmmVXPDKGE54Bxmajg0d0MyU8df6yMgvygQZAk+JvAX+LN1CbTvwCOHEG8pGjMAw021TB8llXlpFmhEcAik1esC1R3jFCCYkkHlLGaBZvgL
datzA3+orolD9AujxBkD49PEiX5inZSKvAPtiT9kZrKE4FV0QJCGaeI3+YEQT7YvAw3KFQd44kvEE0FiLxwJOoWfDs6Sw8Vt0fBgc/STERxKyFvGBYJ4yWKj
hB1hii1vjFEgRzXapVpEu0W7kj2KUfAncRKYkhnbWeylQq0C8dTFyNBpPPhAbJyLkeFdcwaAPcYOGhAiSn+0aqEqonFqcWIqKhOAPTUwIJKiINi0MUhHHuKB
wWpJmVpYkY/p3DEGByoTxXINTER3tYwg5BRgRBGAXAukKYUuNQx3zfiQ3xlKfc4GPag3ZHSFgB0mZLikLpLBHb4eJIWhVg78f1RBY4srsEN0jdljdJtYU1pC
DG+H6JpMpzeLoyFl2gW2hca+tgTzkuEYVvIBVAQM25RKxgkDVilgZHX39eA3yrLMtsw4UyUIFJfG6TOwpSVGxMRfQLczrIzuXoBQxmSZ9VY+HuzH4KEzmgD4
cLMaLBs1rilNcw9YTBbzLcrBSUwHA9mD0AjQG5HhOqzyhSJ2YxH1OXBrVTNXkMWEykmeSTtZXQOQGQlFtgYQGkoKOOsPzgIHDDrvL5dqE6DB2gM2py54egAn
LcXTuS9Lf4VI8SEPofNYSLSBGvWWNXiFhJkVEYVkCluMdEvVIW/4v0Py8ManZnBECLCNqKAwMAsLA0oUaKQKpijQliMKoIdDzmX+wBodRAoAgCvEkQVQbqBG
4DfEGaVlCCUqcAssFSyFAnEiWCKmJluwV0gty+6INSBPR2jJZFw1HSmXQfpdZKPAomOzAHCK5NOUBPGIoQI9EUfkXsXfDP9FbmliCwFFtOHUKuZrIiC98Kes
dfWo8C1oQOSNdFgCn9TTfJ3U40o6hhCkpR47lCE4MAuVbTWpFUZlolxawah3YHDWB1ta0LGnmGAq6a5+wN5sYnGDbtCUE6KgonbUSoBiRubSENo6MvYQ6i+p
fAKTBjrZV68ClbeMKGUHjpfTDp1ktgNhDGyFET2LIAQ+xi8ew/3kY5WEIinHrQE8NDqBm0v4Hbdwh6UIpu1K+mCUBxLByAPhk7psj5y7F/LJeYuwvGW5A8Fl
AYM8inKA8E0M7VxngbLGhHzRULYM3I7gdhgkAK8JFgRTBD7JxmqKYC8fgxaIHAhPpjBozIRkBVJCB6OOEWiZEaRQYcwyk0Gt1SoT1cSuWR6v0JpYMcQsfJgY
EJWC1wsNW0+HpgRz8lpNxJoHOh4lt/BnyB1+N7woSLXfkwOyY2aDmFEfhlyQpmSyI8DAxncHYgOAWsKfSG/hTccvKqUt/OSLasgXVUsx3AnD9+xBxwhkwMLz
FvoiK46YT50UugSXHb7IVCjJJa3UA4RvGcDdEgg0MvOYLdK46D+M7EQmahAbagMyMGVwhRJ1+BJo6JQYwMy0wVa8fSCOJZgPb5/HJaYSHBHaKwBXGKGLgXi+
6M4MF5gXoV0zKowLNWknQ8UKQHBLMLt0eoKaExH5T0LRCCZGRTYy+BjKaMMWb20wJyyEJ1IMWQRTUUtOQBgrOIvsQRUsFYq9wnNtCOZ3B6cwKZ6qUbnSlQ1E
xH6V0EFkXn4Axgtkh+Fp9Jby3+FL3eGB70gIFnSYxgZ/tcM0jTVnPfQphOCM4/VEhovljKoE0dFyWBQeGAVRxdJQf4aPhnLbgGh55HLC+c7A80PXHMe1xXFd
g6wEtVnGTGuCd8NSjB4xxL1DcQ+SIPKXDI0C5MQa43Is8q7MJJ4GBPFll6IiM6xiLf1jZMoKxDQgnp+dTQ3fSCF6iJ0IBTMaJeAQShOoC078STVqpWEdiGUD
sRDogoFyTu/MUsESZkYXHjlnBG3aOLHfhZiIBMuBa7h0Q8MgngLzhgiFGFTv4VSkYmDuE/tNaDrFMUTw1RRxhIySUbjmQTArH0GeUydhjXQRiYUOzZWk241C
aWS6H8lRoTAmCXh7jaWfkKAjfgFq2yJSkAZXmJIvBSOWkxXWwBho7F0FjUOFXkHOGJQiJ0amy8Ee0mhc3o+qvQPhuVinckTBPUXwjMUlRpkaaLMlG5pQJSdo
t0G49gSjB8WmTASlAM+Xt0/NwKclICKPmAt4wbqLUWqCUK6WYLvWYXb/OcCukoEUbQmvrDEpQVK+0kz3QSFAA+hkgh2JgGfYJALBBsD+ogC1x5Vq0LVJBJDp
LUGVsfMOIx9TXbDQj4mFjGmgYjQQoIQYkIImAoKVIOGa8c3gfTMCxMTX6KYEtWHFxMszAIMttGoD1KTjgyl3HmaePHpGxbBBPKxCN2iiPSoOVwGU7kQA2qCJ
psFd0DQpRNSNAkgmpEuJ7tmTDVuG50qo4zTUMQmgAly65B0sHBkaViuD9qMIuU/64RVLfFVM5QGg1ZvU1CvRJfgYfECXiZYZBHSriKILB8TwKiWLzZEShmPJ
AucNiFmhwPhI7P3mu2iK5ITDw7gNwSh2QvdFpUNYGquXD/sAzp/OWrdgcnlcyDTMDGQqan48EILtaqIpILrQRL2eoD+q+s1wHiMgD6b3T2C0HBW7oog65Prw
JNcHXt5qFb0W2CsFPo2szELyecixid0uzPMLJjkB4yG4lKMJ1sgDoYUcCHgI5wUcycjdBhgL8WwVbE4JAjd+eGqUOx3M72amByu0EMFK4NlHUhP7L65HeptQ
/sokFyVcehCPlxwXHwYvM/JW6Inl4+8yd2skBK+UAinqxMYoojCCGTyWDsrnXeL+5BLvAacBBnClmsHGWiUE+GP5GWqEqI3c62pJBT9li0nhGbXQu9PixfKb
10R7fRUGkiaaA4EkiH1kyWesCTeC9wBF2AoqlAaDYQmgQnH4jbXucYAEo2ulYNe6RNQ1hbvIUDUEO68Is2PeyUxW5MC2xloIRlMwxtjDNkieigXoArD5kHCj
RsqOhq2UZoub0AVwkw+7WgBxE2kP1VlEOFG2S9IyJ8dtuejjwqFCibwMUGERZUZyfJSzgeJK0QaFyeWJ/QLQ9XOkmSax5QdCsm3egSQE86eQkDeVE2Zi0CgJ
TVH9NVi0scEo1ZwKUIRFAtUqKibJC+bMa1RBGEyDzGCO/4rwH7ZdEUbrUODDwoklvN8+wg4DHz94jKW8p3uCeNqM7wEQS+4hz8E1z0DOATPGRsr9Brj0Gghj
ZBDKHIyUIXEJ0UJgfShUxFcK0OLVJrQro4hMx9Kw74ok5LhCByOgRWhZwxpKcF2DKi2W+jOU+FAvIJ+tMBiAogk3UnGZIEwnxQSjEd2Yi4J8ZzAI8LLYmpQZ
bFHQ1J8PyIHKb/Ni57dR9UzNMIMujmXY6U6Mi4VLAFetVeCbSGDFAM1QsgkJfBPRFZ+WCEWVMBNH6UwGaP3iJkUYAHYKSBpjOtahX93C3+zu52FFjcoM5qQ/
wYGzc6CgKTPd1dtLRGXv8yYxcfNZEXA4dBSCZI0MSN4KZbcKKE3/FIGGnY3438GjEb4Ku7LYnzIZCV47CK0GHnGLSiAFJ9mKkhTNmEqYwIXTDoLkfXD5Oxmq
jcJoB/RAeAAJZb3QHs9+1MiSVtnZOrqcBUivonXxZC6ACQNnni7yYUqxsmwsBY7REtYeQ78g9wq5RIypOiVQwCB1oRGbjEvU0aZDy3QwAW2YcQ9OkWMD0JPK
spSROCSgvONM1HB2JmpXoUzUfsyA+xyyNG2MlTobAoq3J86CzhCwykcEcwr/Ctnm/WG6YQxMklbgFC18ydMXG+FDyzHb04Z+H3xHOosf99GYzLxWdsRkeTJl
nPhybyyzZ4BhGMGaUf4WMvQUuyBxkKlCpZJB2wx5zAhAhQkt/55YUykoai5z8pACZAlo2yczQrACi05S7gSoWUB/ArOeXro/j9MAZiOBLS+F1a0CuUtQ7Mtw
iDaMIoatgmDWiQwlnwAfKG3cV5PpMGZJdja6A6Kiglqg+Ao+kyMFlg6KsN2h2QORFWEf02RFJhFIVSpVC9MVXGbnNugpKyRXvwCrgqBpPCibR+gaQNBrdARZ
gTvVxKKr2RpZKS9NhD8r++qrnDQ8pCUJiO8jFG8yWYwiEubTyHCClrBJiGhUSVOYzmmWZYHnyqj1noPoSR4y6akg75XiPgBNQQSbWoVBrKWogCVYzxC8Fxiy
U3UmUarOrNG6icKNhMJoTMb1IYkdv0ENCqMQpKYoHNGhfBIzvlKcQgdPUkOmyAFPk2oslbgHTlJ9E+f7U7/BFZCoBLcMkFnGCE8IWt30g4IQpDyYIZRlAJ4U
FAvmlTyi6/aA8jkofYSaw0G4UAWaNbJsBTVtdCEKOD+wQCxzcgAdzGodTE0Fq4CQJoS6Z9YQmypsToMYcilIcwZZGhqAsWXJO+IqNAOM7oizfRlH4KoRQNtD
4g7Ev/4BaSH9ANhiqppNOMCuKLIByG0E2Y4IB1HoKaqhI6EFTfJdWJJWAysFEYscAMjDurRCPAPC8mlBTVFEUWLQzCWcxktA6m1B9iOIaadQLqOHuhkIMRUD
tCAkVVDBeLlc0jEJV+UEDWDhSLK0OrgI+JaC6dI1siSaSSz5eueunu0i1VTAuUv2CgggljB8kOQF+OLEDkZRjl8XqpLEX2h1NcO6BLSMgreaiH0RsBCjwuz/
yAdsgoU0FXGkEggruUsRhanaFCZCLqX7R+MBx4CC0DpCMce2GRndGkqgNm0Ijk/1Q75lEGKs1E1kf4jtwjewksmYwfF8UaPFyX8W3q+hEu6gksWJvhKx5Gud
YGauEwzlPluDLUelGKMkKI+YGEwC6DgmiMRwh4m06DHkh0edEAALYr0Q/L7BC1UM/t/623la4v1bQ/c3W3j3VGpoiRAuUsAYOZXWbTlOr3LG6cV2CGIxjqU1
WYbcmnvQzHIPkiKzYv5Ik5XngtkmlyPBaHn2dwwTDFQh6eR2Uq4xtGqKXhIww8oArjWW4ZDx4PHFkEhAuObrf9hDyBwgSBNHNcnocyBQAQs/5Cc1mTWs7E8Z
eRk4O9BFRpEpi327hjE2aKQgfqcYoKlCLpB2SvkN++rT1LQqRiXvooUgJXU5ZIED3xLWfckC7hoTw3+vEJkJccwptKwB1aU52awMk0N57lFryz9ZrA3gzZhE
b8VHdiCKCfJqzBb1IzluA8ZAGV8AR4rxewQ8SY+AQtAjYKY8AgquR0Aj6BEwUx4BjYVHwEKof71vgHwE3NC0aaO34iqI4LXQ6y2LWAZ/ZcqwtU5DK9gpn08A
6q+0dFQmU14CfkZMMQxs4sXpORT7YL+DVA4eCQBA0EP5DefYHgtt59aSTymuaTRL2WKdver4zeutslhKAHgrSvkNQjKSrSawNaEchlleoNty7PPkXVCDZlAK
1MGUck3ujPRXaDKK5ASumkzEiLtqFFp9gpwK1yfECTAwCOZ0mgmtOVwc7wvK0mMVWaog/jp5As0VHZvwsZJRtR7jBgQS+xw9pUB3NBszsZqLYq5SfSnLIP4M
JR3VQeIoYhHB0ZoC1dRPEgyD0DnRoAEEQxgxMCkIg8KvJ4KX3EQw0Rzst6A1AvBPkyZBBzZhcLusgUUQZaTmCEaJBmRSgILzemUqANJ2I7T8MK0a/AzJ7Kki
9LJkVyWhDMklQW7QgEwQJQdFVaklWeRr6n2B5ZLeNeTEg8pM2kyaJJ45OTx66ECxMRTXa5dT2dLICIBJwAkSisBvpMcFKpGWhF4wEyC5EB0TksRgJHaKUlG8
Akme/j37QaFihE9NJz5GFONBvJcIKAp0RBuwXwLEpFSDGxITehP4xMN8gZiI1+sBV+YIGFbVQykAXZPJ6cGTKWgUpgSvNPVhloNkvJilZ458INM1XvGqQeSb
8I3B10rFREsBJ1hjHoRxUq/Ptd76cMvMM2vKK/lKysemW5HvccD8DcBJwCqFbh+Bd6PcnaDKN4ycFCIyI80Fvgl+LjMj3Wg154Xe2NC+ekZVcej7EsxAQSNQ
cKtixaYL46Ja0AF+rQJ08KbmGCz9eKM+BX01oDAdgC4hPmwQVWowSIH5IY5QLFONaqymEQ3LoRTsmaesuyClPC3UEZi5ChrJ5DqCHxk1SjKrB9mFCZWcUE8B
kyN7o0nboVzKMpQVPZfG5dVR11tUumfBSXCqYWHWQSbDhQl4MtRJQvkFvhb5BeYkTrYATAkQygbQJfHAlRl5H2HItPIcTZL1nBMcMKlIYue4mFIEn6hPYmMc
m0Exb5NAokI0KIQBbSlRPPXXfMU4MpgZ5EIJTxDz3FFhEuskUmTgQo+Q6ki8BSvR0APVKWAHQMVXMCKhOTHHWMYi8ycKIkSqDRZNYANGNAHARqlmMhIaPZ4T
Ba31RTEb1Ctl8byTVTWBqRQYYReqio4L6PtgL6Rh6DMWVIHSl2gOxC+Ol4QPo6gTCbgqzK7X69E2DrwLpYcoEhSkNkIJeGj+zOSVzSS1qG5hn6hOEJt0YQFA
rc+BWppcztTSoO1TkaZJAJzNTanVGOL0hArulm4kNO9IYtBiA4gUZ4fa4zKlsDuoIoOIckQSPCPgJiluCsND4HJHHBXCtukzAE2Bfgjv4+iDKQE0rJeC1pqg
XkW3jQSeJZVebUJx0Hp9MrGdTlZTKgrZHbByEZ+Pm5ypY1kAzYdxo9zJT49ZrUedBBoxkK0iYfEvgZi6YFr9EcyGZOQ9suKX0INZcdeczEiINyogO3SUlFUD
e465g0RcTgokG78qGoGYgiIjIE4JcGyjJgEorcBzSf6MiaETJEPKz40EkQH/72REMss58uRDMoL6heyhnCLgjFWDmZBJQHuviLoONGHASQCrUSgTSbYFtjap
JrDW+QIDk8UKaIy2AM4FHq8kKeJPcWA/CrJFFDrwXaUoiE+K4qSoRgz1TcE4J1Gi2WwwQQYGIvsAZAZ+BoT5pRIZk/jsC2YL+8L/kiQEVgRPRWOdwQYFJowB
y5gWBusojWoQSh2rMEsk7TEusdqNmCNwCmdJgSPiAnkLvghypfT4IrAa/HuzIbiBlGz2wxXwrABKI28YMawc60dq0KQIr3joZDmhxFIz23bFt4aNSdCzSa5W
lAjDBDyjvoBy40wtQ8h1XKcFuY0TMP+rUC1ZX4b5n7FtZ+cH8YWNojllcA1SzluJDtQkSStk2dUxHBthARAKmu8VUtArUIWVyQHwFhhnINTQAVV01JzAgqGy
D4SUJ65xW6g6N4tUIVAB4LBXqIsQ+ycTQ3MBvUFOS6s+oj6owCitRyhUKpQXg0D2oQIGGB9UkqBCZ6JDLkxgC61RCaTCYCsAd7PjjTYKX7v7r5h1gywkCXDF
6AkxCUxIAL0HJshFU4pncwv33QjhBoM4OcucnLB+lp2N1nK5W3JQZ1cuMBiUCgFGg8qbk1PCM5jQUAllXTGz99kKq/tsHY+vAIYRyL3lTEDvRFcffz7EDMw5
rVGAb9stlTNvA/Yq4T23xz/ZczOtYowpsrSMkba58tcOZa5zUlix15EFx8G0gW+Jb864xjqmhQBjE4C4G4Kfw5g+hECN036weJV7+lJVBNJ9JW4qaMaG4UCY
yVIAtsGk51KvgwKamHOL5A9qt5hjiXVhShJArEcoxaq0xIpUy+DGhDPB8Q2g2IpPWiKwZCiT2NYQ3oeR9XK1SXwY9Whcnp4ioXId4IcRRtxQv1xRCW5iMP+8
fkeONDXJ0pQD4oFVHEMJ/wgRL6RrzcSzjSGEiOipQ6YQHN1PThoHrMwy2p+a3jZtFL4QVcAcpCJ+yOC3acQbYqY7g9woA+FiwsdK7NbQMowjStphYGJvY5GB
QE30ptUrITioG7F8iC9CzPARmFg+Anq3K1UyfAPSVLhP1opp6wPdAZkeTqx+EFtA6It0shRpNKBsjcBwQDFEkIJO+gRzGGMyJxIMEDg+QE+Crg+u30Oqzsmh
4QtMVm8mNF9inK7gK5WBX0bWg4j9uYqxP0cxE6YkEkY8RCj3goHiAstBoKhmVHWi4sLYhy15U7mSl1S2lEnsCsBkjCOnFg0oHC5VIT0Qw7iwdiFeHLwbBscj
FS1iS8QbQQTEHUlGTnkfpL9qE5jD8aYzXHl2yd4M/o7XHqUsqCh7ghZSDxZnIcWPNf1XRYW/sDa3vIowVyYwlDvT15qjTdZEo5QucgcpS2isZoVGC1N2iYkV
2ELRkwAyFVJTYCVYgv9K5YNMagETHas6K7luUpO+yncDvw5eQauiw0z6QS+MsPsBPqTiXhoVtdehvTRokYMHIZcP2+/AOf+PsMdo3GN5+V6gr/F+4WkRoqI/
Q8lEDa05cqg2FfbkqKjdloZDTfph6Oulj9nUxXWGXenr/yFSCXvHVMydgXXvmDXyWTjBFOWQzlI5R6RDD/rXHGJfTUVhpRkxElpzZgC1crmqAHnpvQ5mlZYK
MwNmkqE60xwOsBhsW1FhJqNNZyMS6sshN6kXk1Z2tRBdCNZOZYtHACgb7C6xjD4A/uQAMhXKFZWmZmn7CGMsiQPpxVATCQUboI3RKiSJbooQ2ZAGHQfSSFNU
oMgUrJ9mcPWX53RMMYgZGmQwWJwcDDagqkQGWNY6QMBrhMYRgY286AXDU82kGIpPIgUxpYYiPAuFibTwMqhHtpEzk6MRwA6cK1UEnD+k7KQkcRHgQsTaMDwQ
iFrEY2NmxVpB/YEcqZncAeXASmqMZokYy4dsmUYG2Vm0NJH+ELKpHr++Vw4dhJWObweVOpklx+m8Zk/+vGbitQiVnljSKdnZMDcKJ2Ch4kN3c1daJhbHYMue
VZqEiFPDLXeICpWKRlhJZ9CGEUDMvgNCxVAbynQGkQRvoSAmyNtU6QyCCd6GIrLJe0LTaYIK34OStsh7EtPJMDirb2RKpF8oEt3hy4lHjojg2tmAZwRqd0D/
NuhRJjNAUDbgPZxc6qwEvn1XpInCUhT4ITmg4lUKsQk1i+UuQE5IOtr837//jf/c3InpcUtXx6UodJp4YjvyH+jDg/jn5+MD/xL/uH89OvhR19B5T08P3w42
Io//BgFSgR1HJPr/df6zaolEzsCYKXJ2d5aCAyA/wSG9OUXnTYl6ozlW6CrD/g4ugzRSKR2HD7dJKNUHPwwYz2JTjVpGxyal3qBmHBOaj0GryARniOaEsqUl
2CW6RNdyjIXQCqCNi5eXp9JbhRqA6HQ145pnnKeftxe6piE0NxNxNpo4EImyiKcblbBbcMHVM8DLzaBLcJYS54ldDWjoTJzLIP6Dc0AnBKc0KYSwdAcNRTlS
3gf5elo+iDiXQfz/Dz+IOGlINRIsG55PUZiSgQZJPJ94fEytnFrs758QXhqlq1Gt1ajjXYF5Refq4+HhqtMbUxRat3RiB+f1H/3+fby8/Tw437+Pl4/f/33/
/41/6eHdvGwqgV9dX9o4gL9TVcTvQnTO8l8zsWOv6nKbPK1tXv2aRXXq2dbKe1gn72Sr2mP72VTyq9yqyoQmVUXV8hvWENXJ6928SU6jp/O+39Giy8TiUd8u
XzWs4MKxc1+W1Pdv6mzOShyUPsB5cteuKeuGHht1unPvgr3SMS3sb865lvixwaF7/nZzCl493/N2gJ86YnHh8qnd3rn95dJu9IM1sUHfFejDJrm0fF6v9eQV
dWWTl7/dHf+qaNRH26k5M2t/f2v09zf6eHlvsMmv1WPe4l42/W2k18LOnlyjuzShzrki35+bj6t6ZXmzl/NsnJwc6rcdU82zff/iLUM8o9ZU9t05YvWO7A0J
b9NbPPzJa8NyrzE1B9Q7V/PY1EkfGoZ8ijXH+jV/9P6Vfcoc+6eH26nP/1gWEfnwz0obU3zPB/W2N9u+rXeux8/7cl4uLqxfb9+fBYHyOw8ney5Y4dl8hTK9
zqT9b4svjH74bH3x7NPO1yYHpNmUdJe3WLrmSI3IEQNyxqy/8/mnEVcS0n89lXW+UnCaX+3Gj9t7PRG/33putGjcsZe9xt8oGTC++YiihbU+3vxycfbNLgMq
SV7O+vbmpirm29P3GGzfB5dd3h6WE7Zu/ahXmzb8HdGx9byJ0mH7cm9tDrwRufKDZsXemG7Dt/ww+FDaDodW9R2r2p0wb7h7NfNZrSEr55S9cTMMn/nCkB16
IiJ2yP1ffn/zLiE0Z+VZda3lil+lGzvutplbe8HRu3XqLOk+Rm9TdK/p3o3DXxbcvnP/pwd5etHNrM+/ZBY2nftL92O7RBFzZA1+7xE8XfxLo7ajXLO+M7hk
xSZNrT+26t4/P89NDnqW8Of6hVkPF/xh2+7gD7a1lzs92Loh7en29xeeXPVKatRgVJMut3L2HnWw2ZrX38Z7lF3J310iSp07hGzPGBv3fWLfxg51r29btr6y
g03J06PD3eVpVcsa211fTbCv3Eo2+a2mZcz6eXPzKZ8aN5BX+iNkSqUec1cuHqEM97vYKnGvY+ThHwufVXmqujW/qOz318b5t31GtFDuXnOoUsMgVXqWzfq3
qZur/VLdwaWwLMkupU6tOoqMpfazlnxpoi293f76XMe/2z56PaCzZNXKcZe1t+ZFnNlxu/3oEvd3ySM6fuhcueDdlw02V71bDHCes18dZbNmgt/d/G8mdLz9
6Evdsg1DPl09+uh83pfPf50ccbN31uhHQT86pp9SmLZdU23d8Wv7X3Wdd9cRbf18sPDFq7u/7mvYNOE306cN2xvdH9Kz2P3L7PQaUR8uZiW9vbT23lW3G08/
Z797WLo9LeK7NzUdHR4O+TDx5soGqR++/3TvxU3vuEZHagdFyv+u/KBALRuyv1N6+s53Dit7uD+X1HMPdJo42rnGsSjntrqSpVXG1Rvec8xeP1eJQ/ttxZWv
KremrTXUreJcda563chMn9Sxhxa5bCxt6Lfph85Bj4uvKA1Pw1sOrbVw/Z6buz/bNJz8pHLdBbfzM57aby0Y1LB+zNKZ9faucGk1uEanXdVd36WM3fXxceOt
R+6oevw4qnejXX9e2+/mU7b1jz/+Luw8LKXltmmdsvurehyfUzBYvUqaMrlv8CtX+4jioLie2YEey6+0/ThnS/jbRUvfp9n12lhS84+LDeyfp0YnH+u16O6Z
AXtWneh6u6HblNLIa6tUa2Rd3pi9Vvq7anKdVrlsW3oyvmVM+puQQ0OvFaa0bvFdRHevuTc2hbbtd8Xn4b0JoTcm+5wu8fs2x/nPfV8eq28WNR0wt++3fn2u
D3RPalQ0PDOhafKhlY6xPb/Z8jR9ukcD91u7GjhcCws7kdFrX0dz95+TKyXXPlk0PPHc3rKbN3pGTJwQnDmws2x3uynLslIS7CQZCTOHde3pMS58QPdV03od
tlu3PaW40jLzDbe2LU2rQhR2kZERsj1zX4fa3Go+8FjNBy3mzqm27vT7yxMvXdmmqjZs1OwX5rKZg041O7DOoMl/fmjkj1KvlxdXHSu4KFaMWF1Q2/W9z9Oh
yi67Nk/dJxq4fdqDFkv+PN5lyWafGS7jq4YuHJ35YdOV34bZySaUrOqwOyowJTRt2taLkgethq/vFJzquNNp6eS+qi/DLobr3ldJunBpxux9hms+n7ruclnb
bVajabWTdv1ec8ygfrZ/zctr7iXqWZQemTN6cpjYq/h5xuUbipLNHecU7QrIf31ssP3lo1MPBXS3qZnQZrfjmQ0vf/38vMHWTE+v5aPbTOp6fnq+T+uwqJlt
VqtKiu5P33Z/5rT7M9arrqzvUrqh54+uLzKCw/b91FjWN+aZdmKVJb3X+06pEvvXtpa1Bp8/7bS5Y07Xlztq5JQetKkzXu5hX93Fo8nYg5WbSMccrN9EOlZ9
JW/UsZlTDx3oFuqSvqKm5PSWqZLklLhzxsvd7t/cXE0+JTG+1ZmSGXuzKymK2l776FR48mffO/H3Loubx3z7fvvj4p33lrwK27z7QNuTV54uy10Uucht/rZ3
r70nhvfXe79r4505xGXIC9cPXaZu+mQ3skqZjzH3cb+cZ+fv9C9ouOvW90EhjUdmjG+344hh6xTpyqBjox86f8z7Zde9G6kTTvy5cEPKHc+J8345t/bewrom
44Dn3o1/C+rzxO5imYPdvWL7RovDJtSsvfv2oH5Ng3a+PH51/V99Tsx+4po6P+1U2/P9D80YcECzc3hYSdrHn7Y0P322Vl3l7mLfFcuc9/QRF06snLrOeYW/
Mr9z9wTpKE/XK163u9mWOk90qHO865QGK3ZdPGorMc++2CdqefLQ3osHLhv7rEM1x9UJUXUTRr7/dNW2v6SbZ9rN420OT1p5KqzTX42SNrV5JZYPibQvTV2+
ZuietDvBb/qm+UYdepT99G5zl9h1XXccmG84ccehY4OJdj2LN40O2a/YdnHF5Xb6pN++2T2i48c5v//2d+rvm1s/f9r89sh2p/bXXKx6vG5e3JV4mWOvBz7t
dXbTo0ceKdM0vruo5O6hH6ct7FvNt938g+57pj4Nn/Ak4MyjN+5H/Seda31KuT325JRNZef1l/oZE1ynfSguTW+/6230zrCETp1zs+K3PH1m13747oPtP6xQ
7wx6ZdN0z5+vDvzw7Zju38xf3OTusqWHxHU7bn5ax3uB3+6TY7qX5g7IPV7/l8I2tTrNjuzUIG/TG8e8PYnLD/TuWTv2ThNxM/sNarHTDN9QG2PT+kdDbERi
dY/I0w65UeNDVjQYOrNx7YFnq1YqbSV+43xgdh3bI79VrdSw11nx5trzjJ4ey/Jf99DYNGvTxeOETd6sGqLVtgeU7UL/yptl02xQnxcjHjdcVX3Bqj9k7XPX
X/Jb3j//YrVlw7/NL1Y4FC8PUYoaLai8ennTd7W3rHIv9rXtGe3w+Fn30GbmqueXek+vHpPnUzo4701Vp7K6IXvtm51fFjTdrkqeuUmd4sPTa6kUDjPviE5N
y3/eYf/mddu/ebTr27FLf8qO1Q/Rz+8juzxizEj3XaLdZaoYlz6OuV2+TG6dei/IURRrevjZxifb7uxnu9xGuYa6Zz8V9BtTb/EGc0Op2NDuvM3MbsHXjW2c
Tx5MP7z9UnClmnNGz3O40T62xfVjXRrVU791mnyo4fUIY2d9xukO+/rkD9H0P5ilSx62df/4XoWP0uJ6TytZOOTem+IxQycFXp98q8x2o80y73tpx6vvua+u
5ji91aBKNlW29b1iip9YciwvpXuaTZcDJeE2Zf0ebogTlc6bIa27puqhkp71HxbJfQ8VLW1VeYA817Z+rMNQWZ3zU3KnhfT4eKRt97CWDau2dnw5plqDjIVb
G9j0uLpNfK3kuJ+m91jv/raVom4PONG7W7cWR3JtbGfsrOfgse2JTfH+LR5H1x5eWr367d/3HKp21ntbdMsOWxzcu8wP2PV+1OPHdWKaFdntuHq17ODny1GJ
O255nL0SoUyeFT2799TvJxsq265tMa2f/tw3dxY3nFqptyLy4A/+j87clg4WaVZmPx7YMrT5D5Menn8eML2RbOfhJUk50fU8GjYffiBS3K9/SIfHHbfLfmwV
llvVa0hui6yXn80jN07IE2XusH/aZZjumbSwduvF8rsdktLm2Pfcfm/cdxd62xx0LFokX6TRnXwdUcvfs2Duo/O22pCYopFnjV9axs57kpg7/tido5ltn1d7
n/WkxsLVy9ZWMXl/W2mZ97PeM30kdnXlG+3Xnu129XzIZf/15vCWF4N+aznkr6p1nyR0WJmrLdtUOOUH/+GNH0pl3pv3Te43N7/yHAf34WdGHEl9O7DaN8vy
JqR2u3Ehp6db/eyhcT3iPZa7fHIQr+kzNnxF6uhdKarCuSVpD+aM3Vq7bo7uQfXq1UqKeu6YPLBq/Lohw9acrbmlfbObZ2rNPH9C22zu+23Pn9mZa39T+uyY
X/WfnHQ7E1qvWeteq+WcQPfsWfuko4b/veZdvRXPesy8lJaRML53zJuMLUXPYmvsGCoJy1pdsKSl85n6e0LnrNStGVd3gKJyo62rp5ZENqtZV/mm6/UeRVs1
EU1eJCy4NuDFmGXjnHsl9DuUWnDA/DQl7dn01o/KTlzrVJpZLzzc3/5w3utP64IvrDo6eVSnc5/6v1d+HlvivWLLpMBv18fev+Ge9bzs5dnwpEmLHk7ZuvWT
64mZjzJndYk8EftMPeblgcIZcY1OurfzHfD9oVoXNjk7rezcNqih+FF9Rzu3uLIJum8WlI7s1mOB189VnaLaTZyz3evET+0uBLZ3Cbz5Ibz1kyZR58cFFFWR
vck/sHGxps2M28611tY692pZYJ0Pyxr+sP1alSbJfYKuN4sY3d2woE61fKe2SSMXD4sWGT3dZsvCyvyGl3ia4151aHnHz0Hr1umsjZf971Hmdvojo4d4zWh8
tPDI+r31t8Y3q+dSdu9z8P2CrinVvBf+0fnM/d7d5uwMzbw8ttOiMOWpdQ/klVYMODqw+OK0/GMrThY/HD29z3u70IKPTfZHKxU9jg3a7dzh/avCzoVRrab+
XDNtjmFY6PHqY9ccaRhx6t6gJGdb08qr86Qd51UXr72X6v6370lV4MieTU5tOZoV3nfe4KbNw5YHNf3ueWn0xc41juWO0j68ta3kmsfMVS8XxgxTn97xqlWr
SlVDHV/PWD1G1fdI249+ATe/u23/fK6mdtzjF9fiPmT9WLeZy8ofswY8HVdDcb/+/tMrJu959U1c/pJ1a9L7Lu2weemxMfm7m2xq0vRxrU2Svr99qJF1pOCP
9zdD4ydNeVJ6aW3B7EnjWgyX99m0o3v6lfiS69KzJcXjKj9/JV+53W/js/CA8B5pE+YviPhu2tFP0+webu/s1ODwu4DLL7LOvM6eeGh7z6Ujz78f8vdfC0Y3
LT16a8ou1/29uk8Pj3dsGln6UL084McuAb+vShtxpuqz652uRpTN71W4aFF015yRP8yr7vNaP2vT3vbfhgweObNP2uKyqh7SrEkuyUmXbGtO7bz3z3Znnq99
bI7d1zoiuWyj269rdhYXmR5GPdwfMu3FVfWg+4M9J/+U73hv0bp9vfv8vexK/4TKsx6czrX/425L7ylTAs5fmJs/f0336G5au+4f/bdM3jP4j6N9D/7eP6p1
oKn28ehO425P1C5oFNuqwZuR5wa973PKqeWCBRNj3I70Nbfr4PzRfV50nMuwp1m9XKcOjQ+sHDp20tnbF3v3Nfml/PbBYWHcpXoDEwti3n+ec7ty6fOtgQlv
60cNft7zcY+kaXWWNB3m1C5g6cI+v9rvHX/m6shVLWM89juWrjicpH3TeNTE1ae++dwwbFCvzrEF0zL+DPy+faUVpS2nPit61u7Njtl/1HQaP8llSbPMzVdU
55pOnJjWuNGlnzN25itl3hfPHN02N2/obvu+U2KmLTp54cG0Wtsn9m66yc/eEHZvja1/aPHtjY3GzY/zP6wqaFzj+Orj2o/te5xe9SQ9cFK7WGWDsM+XWrd+
s+D+kdDiEo/BP9z4TqOKmjV1565rHrscF/xQsHfVwtn989/6zTy2eu4Gu95bFi1/MniLcdSSDwUvY3Y3+jA/qVvTv2xHmG4PPDvM++6Iqrrqg7u37bbkQtiM
W68L67W9t3rDjbGfpk49UH18/Ji3n25M2rd45V8rO6958eLZ+rRLsfmFmXU+1tn54FjvRh6z7+y7cTk+MO7M5Un+eTV6/A879wwlDMCsB3jt/da2bdu2bdu2
bdu2bdu2bTt/cqugSJUq3RRTzZkzc97mqbyTCR3JOOqhzVzz7HRrLBBMzlO4UBeA8Lr9F30VvXMfFhP5loNuCt7lqM6deHrdfMm8WLd6q6NhF62/m/TUNPQS
GiojxKOj8/rzUxHQm8CrX6QDz/SHEG+TbzFcYzvp4jWRkZPrrUvT0rKYphk1sKLmhNe/EQmb/fJLi6OoPge4dpqC94WpIkQaXog5l9E2K2a10WE1t2HnewLm
QoS36zUXT2dqkUi8UjdzUw46gmM3J6ZwdrZEm3Nr68Z4LG0i8LtjNPkwxTEUw7r/6AlbH6k3Cn5jhUPD6Et0fNLJeelFug9C+m8Ds8qZHlAZq3SHVSMQcYwm
/XQUDPOQEuVMwCrQ3BSbfb3pkzSJ05Vm+xUH3isEdcDFNQ9whNNyK5vJSac6wdBdtLvMs9puSVU1blaLJYEm3DLPoqIIbP38/fC71r9nYw8Hj5nZWgszPath
25ZkJkQ1rcGFabXr58yxk2jgCg0orSTQ8me1syZH4TqQinVjR5tvey9NOvSI91UatAlHmejIiR82PKY9upLWc05OSN0XYk6mEwETy60xAey+/8A80XoYwkay
/tpkYCgtcX9ZKX/HI8LZKkhlTRQJGzqslYDELTBccHjNdsc/gbbff4HTO45oZXGzcHzZcO3tfQKhreXwggEKHrS8F1L01TX4Lx3mA4KEnpYYuF8UBHvR3Pb5
AKyqkEeVMCgMgZ/90EU9CQq33TML+dxY/AqAs0f7MJkWLIYst8YbXxRAbJ3h1s9v6xcUypPP8zNKrdccGc7SjvPU2wgUSvSdEErPBbeCqrmdmgVbwmD+6Oh8
HiJUtFhE02Rmpuf0bwI9u3cE3anEbeem0svOvKmXa1/4JjhRE0VJ+4s77YNV2vjD2GKiy7HXnJcIOMkTQqmW0DQYXeC9MLQqJ8/ucYLhO2pmBmUrTuPKd5Gf
P7yjiKV0tIu1UxV/O8ob7I9HmDRQUeu1B0o71H0aZiOvXYA1QLKamdhrcA3AbUlhisHXkphC8bkKG092YDpHoSGHGIVbJQ/T29bUvH++ZeBjw+aANelMLI0L
oz6hIYhjSml3RUWtTRzBmpaNkmegSsXDFNKDBIIPCZVAv6Q5IRKIMEMHxTKnlbj9fKlqAGdG5VRMan0d9cOh4SubPRTLSNYtDxxilJtBLOEmt2WtRKfAL7JK
jSb7Lr/sGlgVWCz9n89Ds5dq3gSdS844SKBJAJrpndhVKxz7V3w3t9hOVyVMWBstZCswQmVNCJ5vwy+CrWYwfge8OAGI6+W3dTh+pLV+WVJYYl+ESLx1c6A3
ogiKo384PKwFrshKr/7f0NH+HT1CziZUs3U7M8DHSYVfmqORANmWwMkB4RTcB2ixttFj8UCSvmO9GThxGeBaY2tzM/uN0DOa7w6jW0GUWgrz8Vzf9tThXXMB
URFwVpPW2h9EZqlSkAO4Mb5QxbeBexx7j2Dnth1JDPEQvzCIiC2GLcXyNXdlFE6CbW7CUA2iJ4swDgA8QAeQ8pn/N6Z97dxu/PMX+gfcoLNXm/jjwMOJHN4u
1iahSC6DVtD6Hx+xbtBQ0AW1ftpnVY5ZzJ69H1rPktPbNd1VTvUb0gnl7XOAUKAg7t5cEOaq/9MU6ocp3T1SyKnBTkXEEgK2ma+/Seri0GMDsN2EQMGKztz5
GcZsBsaxda1TdgrT2/WndRTv2no7Er3nQiEWIngTSu4Wh8Fq3ZyLTO9aZ2F5n4t09l5ks3Ub8Sfh1bdkXnuetmO5xDNyBuwsGwHlHE9ExnB9MlkXyVhXBLqE
cuT2Y7aY4iNd/eXpzB50Do/r6C8btlHUIes261WTIAOBw0dMzIvGZv4ZSZWsmfnwRCGxqO5H4RFCj9QaNsQGcsNd6Ycf6mjNJIrVn+RSRzFOe3Gnwj1AHEdo
9PVyC/ZLHMLDkHmAgNu7wsYEplksUhUQFT+FeW/v0bvbA0dpLOxIO2ThkuDUNQ2ZR2yWFgo59eBo/6B3vBayGm3pTs5dHM+hBW5YqZgM7KwNIoRGt4uWpZaI
meVMODFTJKe/r83NcKcEbolwsJffm7xVRLiYBluHa6CvDI6+KEGi5cyuZU3q64Lu5h+ZlyU9D+W/F+Y4nsCnaDllfnxwF1i4EEQ4uYQ04UOHmL8ZKLCrBzjt
3QGiMdkypb+CshIltboOwnivDrMuCShvW6h+rJCqrgFdsOiR/HMkefJ8aTBMfh6Al/x/kyj8YCd8KAGG+gAejEMy9jPong1MZMNySldXNCbu30iFN66PM/04
jA5MH89y/KkpBa+DdY8bbBKfY1Nhxr1mO9DIPgybieXPI4Y8eD4sat7xh8Tahf7tI2ty33Le2vkMiXhqWtbM9FxxTQy1BA0DfTFfNpcAjEhDjFr0fskycQYK
JZYccaCo75Dvnvlp42ewjioK3KDov+XZCQahUbmogPmAUEpQ4oDsNi+lozt1Ub+Vowr0d302qUqq08nFEYSWohQwqCLxtIoqrk7YWd9ViJZJ8arTRTiG3mf9
Fw1ZaDkL+vEcQrHRDe+Svq9vgVO32BUFJqRZ/uQJgaIXs66O3Cmo8JjwLFpJSG9aRurMfseXk2yPgGpXAoOsQgKErGhDhoc3VsIayYLfWFZRL8clXYF0wrbs
hljdzttyeGgINfJsAT/6eRLAyP3K6V0QqPifIgEBtySi8qD7y4M1+l6w0zdNvzeQXwaTuE2uDImQXZvNIlSAoJyhHjZ3wNAxPxQajdJp6BInA3cznjsznw95
vAEzVppAns4i/HDJJfkjq/XX2WkvNldiW/Jez3l0bQOgpDrcZcvhJC/dnLam+hZCk12fsDQFBdYc4pLkhDQ+WzUrrt4Q0TtpyrXhavLoOgXr9lpYgUSqq2eH
fm9LbVF+ff1fSkW47jF5JyDhuWZ+uDx8wbcgDnQ7DEzBejP7TOcz7GY/jJVBhQF2AP3pZBrCCr0n5b01iXApezEM7J4WPMYyunwwMrGld2B9IfepGT0dZzNX
bnDZpfH+XOSJSX9EnfXY4r3ChE/7eqm9NjgN0e4mlFGyBolI4R7d6JqWprR4ZrxPtHoUKKf+jiXdpFNKm7kF0pDGKy5Udi3QyMoiKcoy4OfwN26L65N54F5i
1ll1JLKtZGd/HSYMXObVSvbGNSiCr4JVJau0wAFqdGU6Em6dp5+m8GRD+U+JRgvCtCVc0URDBelAB1WZ93034uy1nJmrU2S6sox9ctaducvmA0WGgx8RH6lZ
20pO65n5nnpCJORvNJJ8rEzm0zWx1bGacpGvXOQPmUZubxcvE0YTQ8cmFglsQNKRfLLeSoS2EFqJ8pz3Tz57ncuNw/Qe8cUMlTyjPeM0YuT1O0gLnfUFc2f0
GZDu/JY0T7upWwgD2mvlWU3vG1/Dkdnb9cyoQvu0z8goz/KJKpKLB5Uoyt9mj4/7eySPJe8xwTW4Fsm/2ccyHR5T7mtccEShUNvMtOfVu3+Gn1UsjgWbKmeo
HM37al8yaoz5QVK2MND1+2LYboQlGlwEFmg041xV/pLDvVAUKQJNlNVJKDn8MnuK15E8XFJtPTMc3lxXKYnyR16LnAv/eLrkQ/MIaxriydbMNto20MUKtwSp
JiybBL3L43aSLH3zvHpxmLLxhkoxFGwFwV2ajjvXhPKaWn/IqgSujysekPgO4A5WF2XNDkBRgTWvVkUeA581BMFV5YtyvX+bzJO3SFtZfknDPsL1IBXJw1zr
ktOzwhGWKsl22urtyy/m6j/1Ybbb2FL/Ivh7H2yio1byghsG7GBSuL95jqlYRnlJav42dAHzQRrOCDwxiOFJJcbmFfzJ4zMV9AXHFRbGyYWPp1cDIAbGg7zb
yyUsoRFtWHlSBgbi8eBQ0/HpNWtVgeOtSITQr1ie8SUzhY+SRFx3atxmuBxCfho7//rQaIxeWEuVSVHzl9g7WhsjEB7WNW6pt4r31O/l5u0IpPJovXRBDVHz
MrlfQMUIsDc9TeO8sHTrwP50lOAXCEpZ5SM6sdEbfL8UAA1oDfPi0I3nQfQJKGoAzgKe/PXGhOQh/JL4TRhuYJxo2EGNR4/SJW772MorLt9xdxd2cAAyL2PJ
euTBZWaU33Non0854G9ft4oEOiqG/p4ycVz1kGr5AfsleV5/ztStdj5vleD8LdXXs63nPiUADXAN9QLRU3r89RM4yofNG9FhKFUyNIRm2RzcuWnzskgkVhM4
5E+cKIdxhV0TWPLbhcHbNPrZ/gRcHtBfpBSPuqxN2pc5srAzODive6i47WSI3xiqQOu8W8nzASN2jZ32S0mQQGdJUTQEXrHrTWufdUoiaSRedWVedwRXz75q
VPUFmt9L8F/WQlmWAXoMoeF7sFMFzYNdLiqknMtm0+XVQfyO+E0asAUjKDxmvaZBu2BK+AiY6Xrfmr3yC0/1J+bwzFa3OY2F7b6DI9Sf9943o+bWI9T+3icC
KeR/Vkb7vkQAS8LzsDl/usYKzk6jhSz2trMC/5r9qHwiI6omWgOhN4Iv0uSboxeSuoQ7q/UFBCmvShB6HjCQ1t++3iep5NC/RhnjrunJOzQomHs8ZxTtpuUG
8lHOR8ZGsxuMzB+RQPxJjEbAPIslzBdlXp2yH/Nc31SVb9T+vm2HJoVTU3AAeKo1ly5ewAXLs5vgpKaj7kdob4Y5mbTEvjCZh3217o/ujERE7G0HM32jeQeq
e7MVhgyXLCPsimGfdH8V/1ikxzCtyVj1Hx9t79CblXZJs2zdYoBpJAbx4MjmNUOuoccO9NIV9Kh44V5C3uz5DumkudRnEI0tc6NbIswHY4ctfsyJeA2SLkQK
ohqyGo6qcQ4BppzkwJ6kOHn/4Pr1+Ph7qInpSu1+2xBg+EGpzy207c89eQLP8RsXuXONL0drRwp8wuHWK8BF6ePYA7DtePaB041sEOI2FJRR3N/tS5XeNbti
KHf59uxtNFqbLLdiLLlQ3Sju8sYwhlQ3J2WV/uEgrotNb49luOulRQfwaBFM6tLYjsasSzaFuGLfIvZ/ySVB7cUfzANixKJoGuTBpBRQ4cz4eSlnDyrMmnlf
yk7qj02kT2CkOdUeE0Mbw7hqI0qBUiqOtF/fHxZMoqHQLTbhjEV54ceEUy7zcr9R95CzUVDRMk5xifampnHk3OglxK/i+cM+IB0Ou8albzjLr4huRVVUUduC
OWysEwe1UjVQ5ys41OQre0JGZvHD0d5/HUJDA5iDPSHl68AdAhRomyQH/VsH1Me1wCNfQ/+eduAujeNiYYbr4qfWxX98QQth2ecuZ8/q0nMMEFDqtSOXXE4F
LmqFUSczeoZvJli1Wvj4aKIqe9sUaWD0nUD+Le4d+/V/ieU3h+5qiuO8od3lovEAjG3/C75n5DPfJyuZ5ytSlCFi2nLHkdE/+s0nH2gx3NplPWP0mjAuxP0B
RLqcP53fOHd8AVL9HnJjayWCHI9ajwJa475mYUQUeW+us6Kb6xzWyEJs3XVT413bs/SnC5MctgOnThHgGa5Kw3ANsNGvNzOcvi4EtfjoHdnCY54otJNO/xDK
gb0SL1upYBgckVli+iWZ1S6oBtgJWIaUae6uP+9puwoJSteFkUvTCXgmigI5cY5Z96DsppWb8pgIl15oZgNFdWeFp9V6zqXW+vl6OlGigRXr/+PvkBwcU1J2
tcj6YIQ4Mba8INNwXoo6uIkygxT+dlNS8uHhGkClLxk8gSiADGR830Itb7qX2uFjNNwwG4iXoNRn6WSTEjNo9bqG2PS6N4JrdMtpXQayGaC2s7i+9RbzlcTt
kOfwubnzSTJ6ISOAWqNJNAujovCzKXnSyEg7gChftiBRfa3tDPpMNcCJVwRJQPX4LeZ6heUHdzZh2m8lok4ZYISY7I9+uvthR1Jd/UNt7iofXMVrsGVuWlxX
3R3YGTNRRo7WB7IsZD3+2n5GxfM057E7kXT+Xh9mW+jqA0yPPf7Em00vkdbsiAWNBNfyEAusl00EnIqZPZX79ryOC63Etn6sZtzY3ZtLpP4ezGEwWzGNUV39
BQINhhr2BaeeCSOBp2kqq+X0XHfkgURMMMtvSM4fDSJ9tnPuBdw2ryKBKuCNF282eEKBn0T4whGvgMnEpx4Cs9bKfVJQr1LERVGRwAvROLlHz7jAVhoYwRgv
D+PUy/L4XOmAf3CGRYvibUWkNLjhLE5LIAxP1gAd1dmL0AkY6ESgI4gJASHBtWD8SzkX2nKAbwITAa5X00+KKB8cIv2Oa/9AtQdFL2uXqh2Sjacj5s/ZdDwK
XwQjz1lQ7HC9oXco4phd/T6wTMWR9P1IWoBpTbsYJxYee/TJ8YAG9bSnlhpES7XyEJQ9zcT4wVfZdLwhuN5Z6TubkUvxqYl6C9grdPCwAH8PSX5Ik4AqZ2xr
AnL+dF3EcLyT/jHk59zk2W4yx2MHwQkllCKgFqrXyt8llKVD/afpprkgjIG5DoqmuBJYSWFIomtlGaObXayOR5fvbT6SZ+lJ/58zjHOxeixst6dAD9YK3xfC
aW4lJMN2MApRCBQARCvI5WQJElLzLmDIaBXXtYhK7ivTiqlGUXVthWNMwZJBkEO7MQXSMeBTD6MqaW3zXD3gAKqaOR1R7RW5mKgBmFFgWbEEsQ7y/KzaYJIm
0lXgUcrNuSUnY024UYaIiCGzTumsYXOynoPQ6B2tgssmccm65uCYGGQFFIn9gpujtj3X0Xw6zlnYXoH7FPXDPI27HKgZo5CmtgfgMxP4k91KkiH9EjKKag+5
bzvw93zgUMZ0LA/pxSaUBJMKUDz9LTctzWaTrTSMODyYt09tTU1QDlGP8BM8yzZ6CZMhkAOod4b/EGPexgOPpZ2agqCsOh/JeOQsYIDzx/c79/B8XB/bkNN4
N2EK9sKdU5XlhJ2WiGI85npolSnkpCBr/3QBSgItjiMh3xRDQ9PeMp5ohspZyZ1j6Y2XmUObSrVl4dF5SE3KpaKDSM5eUeKqTVqUT0yit0mpKJKLL6KKXMKh
B2Qc0o4Mo4oEr2O3E7+SupofnRhattaVP/5tcrp5qF9B55Rzl63nzENrI4k7532cntDRiDohNmWFJ5YrcXoWz/i48RleemqLyTFK1EiokxefWC03ORcmHhwQ
O94F8xG1zx4Mh0BJjmuNYQ02Mm767hjdvtqNGk5mMh4ed/UNiDEOoHgy556LBFhJTRaHAWeMxUiYBWIo3zTqHQ2hR5glsKA/pU9FLlh+f4Ce7S8P9YLj6Axi
UB4inPgeAotX5XxAGUA0s9suuMgCixkQX5VqWNkA7Bgc614+iAaZYMhsZWB5gk8OBBahe6h0R1jWZfZhrD4b4bfwepfm/0H1AaDcbyMWyBmHVpf9Jq/mUpP+
RJIgUAYFQXAO9CL6NNj+U/nzeqNyvE4gATsHs+xYVuZ3sya+dMg0eB6CKMMGeuIPgw+A0kVrlJqvJKoWQKvS7qAxO2hcM85qyrJBJAYCA5AwoA1MDsCpn3GT
f0SavXPS8rqGbXfAnnaHthO71c8S6lIY1qBDcgmzqNotKYmMOK7BCotW6rnAWUztTaESEMU9lf6C+6ZrrCQgOI2AM66EHISPTVvG28u2fo3DUJNd2ONHFHxE
Xnm9TlL/K67pbL1zo/xXsbCUDPBHxysc6N1zOKXUZ30z2lTnQwMkBPNsngXwXpkjVeJkNmeyV5PvVTkRyJL178QC3ZlUqHLHR7N5ZC9tzL6Lic9NoNKEEf2Z
eybgCQGjPFAcYNEfhvZsq8uZNm2yaMF9zK7+u2kB0hBs393TY04n/4H51JeJea+5c/cWijxgMHLpYsxNdkMzF5jxWEjITbKhY716EfqCa1OxJpU1/lNjZd07
tpK8jg16W8U5StgawT7cvG+gs6v712XDrFTrrLiQZ0qpO9LHdG4nGHiFoVVkDdz1OXOsxapr2YZK8bVePRmspmo+ocqN6g2R08qJkdfnTnpokSlDRZDO6B5s
HghKBJhknQWCSDVZqAXt41l4lZSGG9eKBH4kzoqx9Ns9Chv5uCQXqsv6gCEzhLpLcGdqLp+xjXvMsUajgvS1tlsgS2+tVn6Fxc/7SBHOHcWUkV7Qu5J4Ec+O
7p78PrHzzFGymABv0IIrs6jEFzZ3Z9cbSapPcNYK8U2P9PVgUlkTgY8RKYljdbjSyH4zPYbI6NrUVYqqKaA3PlInUtnpsr16NjlTFxsXw3SV6UoTg+YZMKpH
LAFlMaUxcOVxJDgpNTWrQ0kAMTV+NGnkmiUXH77WsHWtXOlIQ6Jb3kbxzjGKfmojsOSzBMtRFdpt/5y2Ze8ZIc28rs4USjS2n3U5+IKFsx1vGiq6HKscpz+H
6IEqNsKmmOre5L1w4B2GQcHs1hg1mET4FTiC9M2mFso4QNuPG1VAYHewsbE5fMNlY5iDGAkh23d4RKdo3IJLp9iYeUoqlEZFkHY4NYPvNUCpDtRFee+6/vox
leaFl7YTxz3WA4GRO+OK0IHOYcj7gWCm5GzNS8OW2zI1mEx40qv3zw2IUAL3AjjWIPW2xqYMulOoQR2vVG5sjTPBydg6bvIIIboVX0nA0la74GlZDwUFhzlW
pKOvaD4LqXAyLmn4nCE5h+GDPzsnB3yS5BCzqmnO9/OjTSaSbmnIQ9Ztml9XoFonLaGK6F+ixa+GAUWmPuaa31wETgGKndMOzWP4MtGnE8krFzUXF9dUsDdS
MXE3T2RylFIkY2f16jonWjcaJzVs5PyHyb9PtI6xom+FYYAHMGqivdr+AJOt06glo8ZardQjqSTKJcvUVganDtXfEDBdR6AvTkpGSbAn5rwFZE5aXOPGm5Tj
rawcqap47H1t1lq0t2tBuKJWtSJqdxORpluan1Mpbq2r2y2TAJ6tHBcda7GSyXLpPchnDdzURrlswB5EygQwVkXKrs4tYEXxsE41si7BDEDTtX3dQP7dP4Uk
Oe6pFjQna9Jf5tF+7c0m1lLwnR5PC5hc1io5moHp/UGYRSaq0U2sTYYVXgQPD/lVS3kFrJHH5j8xyfe9/q4FBTDS/EkZMFlLBWcY84i2oZhLn3ZC1VIfDSN4
npGt9BEUyEmcUMH0vpSvhuFt7SwoBCARRz2ff2Ljlc0vT0f3UAiuDk00PTNE+1pkl6XjyuCn8UJALxYQkRF6zAcCpohBfV2fUr3vlIY3krM9vxYLXpvWn6pQ
Wb9XNLHheZkyR+FEoZ/UawSheTghyeI6gJKyjkCz8fKEL1eCyfKYt7yAn20Xb7/DvxxC+Kt4scVNIflQlPoaKF2IFMLN/zi6/GpNavm5ed6B1TwkQDeLxP7h
yk9WTCup4W7z1VCVQdSQC2lQyjPEYU4Za/fa+wpP5h/1inp72jbIE0qbjESVcKyj6pIGjR4JG6z9GAdf+Lq0UVMvCzmDNlbA1CRRLXAWtq1wcF1zeJ8C8iYG
QMyjpNIpsFVjRmUGvb6qrJiawxlni7CBr9T36hyvW8n1hs1sMNKK9wl/mdUOeTFf8sZMob1AqU7Z9wRfiL3C4TQ7bYcoK87v6kzZ9Q1ldePNhfcg1RQhPMNv
BhEhQu65UyFcbX7s6KZMfRwZs1UR8JDyCfvTcU2NTDyeOzJ0YWvoWjP4eZ1kxUhNAlkLFvG66vlZR9+ZgJuFSHlq6MDkqqeTmnAyCvbyxLtSGlJ8PQRvgDDI
y+lUbWTr+lLwLsiOlX0myTVbdjijM1v6F8qoW3yv9bQurn50wVUhYttv6vWc08SmFsezd7r8+DJCZof84E2S3jiGP/FMTX0LoY6xf1xdC7A5n8DhTJd7aNhB
sQi2A/Um9Xd6k2iadZA5+gC4Ms2yGaIZqKmT8bnJ+SD/QDxGtLrGgoU/C2j9W9SFWrYH6C4dlAUt4RsTUlQ6o3XoeaJ3FD8rdYzRfKcy9FQp318DlWaIm/mT
MixLqV77+Dw+5RS7hr/xvDzoMIvLyuofrZrVgJ4qMGBolFy5bZ3vELLlq49NQdTO93jMNTc91Yw1zN8xVM8VsR+XmZo+bpLgzwIFCeUP3LlmWoXY8W2wJuhz
RSA3WHJsnBeUToLf2CeEvDQmkEzewLQzB3GMzyNAcU/mjGxt4maE+E3PCeWuyv7iPcaCDu4glYd4Vum/WrwS6GnV5QTcisnXn49KTysYTXoyQmnNyUD1hn6y
dePVjSVCacQkUMpkvDrVuFcuZFzpzjuYpJNQInz89IM4pPsgimw59S2EN3u9vbd6yOjvUgDpCzLSjbpxX4cUmGFpia7ohZK1z+bE9fM2XjOX/q5V2QrFRwW2
FMEbbAcRTPZmuFDkvrRr2e5RenoI7Dobgju5hETOQCU+DCSiV28TkluN6SDC8kz7GXYiD9jmT0iqgTYiqn72UDWU0hJSbNehqNX3JWATIE8a/omjKS6Fdrcu
OHZjJoJDu6cEpwAGPb7LiDnG8met2sckBxbNr+Id0p3j2PvWPaDwAXjagu4v1hjs29fjJx82Lty4TwqBIRLcaMzZHnvCdvM7MUwRPcEvPrjWxuhy0W7m2MXT
aZayprYwtyNCWquoTNs5Y/2NHB95g0ZWvBAuEly9NWm6kbu/3XQAJkgAE1XRrrVUzsoQnvtmWAQ/Fnj4JNJ2WGgk9gw+APtVb1HVH4Wi4xEBUF2/uOg3cIAp
pjI7lxIWzWz0+HXStHfwXLkE3CfkOebGJ6YOEYQI9mpde2E8JiGFmhdE6pYhxRcLFYX+FKfJN25iUzLjJ/ioOdjyg8lhcozpmPb8aAma1Nd00S5UvHVLrie0
bVWTqqQG71sQfiLv0wfbr0vLOxReUKC7O3QGT3n1t6E7yM5OEeI8x47awXnRjt/4V9kXUzeB+AfMhGlhch7CHSVqkeYFrKCG9y8VR/lgYu1JN5E848ykibwI
GZlogDEJaIYwTlE7Hg2UYlSVg6OjJLfPP0FqPszP4inXKWqir7rIkxjb8WKPbzWF+V3CsMFytglYge2VJtt+wXhh570LyV48Mu695lile5pNewo/2VFHYohv
iU7sjdSPXGOO4GWtD1uoZhcfkZFkRa11bLq16eEMtJFcou6pZMZltKL3gP7dydhjvITtJtEvvnBRPKz2k0+gomu1j0Hb997IE4Xy41VPyYCkWqWg5T+Rtz+2
Um4KEPA1nl84mthRo8R61lbZaXQMeE7G/FFowYB4PpN9vJxVmE7GWavFYiE1UYs2eVQYEm8Ea+q6mE/uNlFOuJsXNg7ucGTCkIoHA0Xjtppo4oJPtmXrFMCS
8ffT83IDw8kpTccd6G/kJJbLsIpiXy1ttJki40kBO1ZupyfLkbp3IPYFUQtVxZHMbw5qVIlcaPLJj50gMoXRx9WSNmfikdkMr/0H+euAlpISf77F7pcKUzHX
ER9DpWc0iQUrelO1HL8cdjmP3zXs4A1Z15hFQCL/0Ye8a/7CbbQR4PqFyUih2gKI623mT8dxavJvtJbmWUAl31e79/ZvpyruEVgk+S5VDhPYw9NF2zHUpzCf
hSzpl9fFIwtChqUudxwuY0/VVxMqgIZJtMHvXmE7jyDy0ZBCxsi372dI+kvy50aBP8mPLG9Y9FrtqtEA/tvi4CwDF5Ghxd/2p3SEV6vN1ISATuPH+7V+bEnR
r/7qJGU0XxR54Wqli8w3dU67F9X0r6h83Dvpp5KprDmlj8GSJ3lnsv+67pt+ySRBobJZrIAZN49HSWsqq2VDR4ZGzTyIS0sXd5VqdiMUFBX5E5EqBtOpmD0N
yUOkxOKVeApJZJtojP4DHFkDSuAwBX4fEUQPMXagsf5xMzLUv5TWG+qNfqm2dFkaBZEJAKfRt0yvoSLX1WlpV93jrfbrnKpD3jt9JRxrnl6KzCKL9zbou2NY
RySwzgkjVHxMG2lF4cazvLLSqK5mHPqKIk8SiIkXFdogub2HSZKmpRK7h/vbPO336Pbw+9mc5HVEgvBys+1NbbfHiu9TstSsEnomOW+pWI5W+D1YcqGMR4eb
ie/+YktjcGSu/aPTH5CSHb+kOyq7qoJwg3aaM6UkScN5iFwdRCzD25hdRPb2Fi0f6p9bnBot0+HsTVTRT48HMndZvfMp86zH7ZaVqR+nrhcy/KAZyDayhz+G
mwCrUhjFB+22VU5JEgkEyeb9NYKXtGOG36+T9u9bHt/fV9cb3BBaXs7tm110W1cItconiKRbR4hN2sTw74DOw4IaYygEE8CMcku5kPufEADjeH8OwV5t2Iz5
uhZV0X46e8ax9maLbhmQ8GBXEIYceF8Ay1NdiRT7vynH2xhusH980jEkzanEThIAzvu4CJ4JAqe4XIf9StVMxUqiOEMwTGH8VYyFGcPs/iGEHIqlt+kx/7KV
J89yhVLwgbPTzQ4guEwp1lDGn2qLK2d5fLcqHDFtSg2s2jNHldGs1uQza2hT6V+1C9RCOk9qLQl1dgPMpzMgasSSZdHOpp4M7DOSFNr2hbbzOKlPJEgOM1je
I3BYc/TDc/1c3XnZ25dvZlDiXsHp69DVACzzpe8eTiRYxL01Ck0kUkvUOZ8wImX3jwZv9fNsi3qEh3giprddK0sXOhRVPDhZmz2EMHv7cSg4yVb6lG4riRNP
shuQZ61hy1jZ4WWsNriIr8kSdv0fmzbCk+0vEOPNiLfDU7cylvGfqkQz05ydjhlJOZ2SiRGocxFbpPN47O7PHgvW8QLEDORhwdFI96jT0xRMY7+tLsQMUkU9
sqNEj6yJlOLbkYGsGIiiC0YrE2FEnKC9NkmwlMzJIVCaxjaF23JGY6Og5sQijJxkAg4Noq5MKa1kMkd3kHpblLIqAfovXOJMsNGkOFYXPK3Jtba82ypoDBrT
YCrF5Nytr5FgM5tXylAU5FMC75SlfFmvHCPHaAfhSlZ89alZWQoNQ8eVCw0e5EhwKl0KkTUtClPrzLRmuj6MSOn2fgwr+DNQLwHhwjAQTg3sJm2NOQO7Yiur
muL6/D4forZ6hkptqb1+qHANpWeAZ8VJJWZoWjpdBKxp6sVOWeMX8DmKGpQuiZ9uOppOhPr6LNavjLhiuLKhnCVvS0lC3hWKxZbNKhn/wYLZ0WcIhOcxNorM
xcJUIR7HX+k8YqrTNmu7dxSeEE4JTNHgzOxZd+zf3iSimwfDdBS/CKe33iDMo/pW4y4yzaWcFYqA1F0BuYfvppaPGKBzvNbOYbMq6yQyYYGO9GywGzhwE/57
EIyotmu8oF3phjTXHsgv+Eb3dyWYMSmemkrtupR4YZxi9OkZejysrJiUgbUBXJHWx4fJMRcrEgXGk/lD9q4gESKMFQSJOqlHZV0fHx+QB0SPNYzBHLTVsmkr
HuTUtHbewIeBPBrsaGI0USJrMKz2LCb8yKWURVKoD5ZN6ygZKG6BKigDDAvxT9B3VWU1rR5Ffy3Df1qtM3+E6AS0TEmeKqljECoqf/dw20ijKcc8oyzdE8Eq
NsVGB1qjx/KijdJFMgscVxUnSbj1n/Z2POrFRDQrqGewjSqQvrGR0/Fj5h1JyfTUTdaxkdmCwDNfkZ/QUcHXyVU7U8llpt8KIdf811kt8lEfS7hLmeI4Qxxo
QeICK8ntxVDFnRvF3BCY/B7PHz1l7zXIlskUhuJmb+MIAuPO68cPrHOxLGjdL5/lWlFNPBq4QI+xCDiHyuC4u6gUEepgSKkRpdQfvZGTY7rKMoFaCG6UByiq
zpo9PKvaVltFbSMdBD8WCQ3EWQjzzUho2d8Xaeer8sCgMXwNOSQ8bxMsAp0Otx6UCQ1PPD61K51NMw4VDCQWwgY9l4SoW/1O5HQfKb6+EiCXLWR6+63e5FBd
/iOOvDqIWyFGlOkN4wqPqM/RgtmggjCyva75GMVJ+1vxWHxZfsi4ZEI9ST5C4WxNFTt8EB2UX5vwdQk0XcIoUKPIqwMGBBmdU6QOM3cFKlvsGD55Wky/NMwJ
bf5sZPe5jQdhjpaCF1QyasTuy9PeaKmi0VvQimQHIm+zcMU/Qqdg1Q2shy8nfgnylTzKlTmqu6QQ2+JIJbVcRUqdQa8xXyXUHyXLVaPm+HPL/gRbbAXNEZml
MC6Q83ydhhDxXfV+qnakrA6XHwfPshyNvECJfR2Z+jn07e10NLIiGWorqF+YESnRV1TYTbQSYJ2eprE6DnukX1XQoLlpXfeKJUJ88ls/HDGpNdoqP6A8pEgs
S3jJZSsvQMSsFjjq5t/VcbwwiGr76Znp6G1LzOKTuWCoYXscC57Z3nzcTRc+ytIq6oK0x+J8B/Fv0QnxKaQs4eUxfKG+1riya3yEvBMHsa4DkkJub/75UKFE
V20Zz758ojTOdyuE1b4e+6axRWeT8SXq3lxTiQ7ya6Wr1qEc6wHHDl1rcSG30Ga/gVrFiEQrF7tE47vZMo1CS7/aGu6zjXswAqD9LGRqv0h9ySFjskYOKTU5
44w735/BrStZeRu8tTZXMwfY9J6JLCW8Kqdl5Bxrb3r8+qk20b58bUYxwt80geZ3EuIrEPNGlHDaA8JY5HSpVGKh9nmkWanPH+eW+GS/ngdoDiYtdJEQhg8p
hv3xuNnAl2n4cQCsGQSD2LU999I7gUunuoIjyjglu7Y8QiCQFlfC2KJ5XVF/ohvPGuHJ0O+Lbqlf2YC9NB+M5VOmW8LUjcOhAfIxv+9UtFnHhrMrv7bGjjEj
OZO+DWplYxsbJPzNXtmKecNA6JmNMBcAEF/nIyg6Qm3E4iQT9l/HHsuYdT06kLrpbLuHKqLLySEUUPP9fK9KCNlFsOCCqvgO+R7UAm3WgYB3SHh2mRnmbJ9p
zvAYUU9MS2N/7aQzlGAg7QBgZ4oxjR0RfnCRDxy+3i7x++fpYSoqcLhK7e2HocrKwC4JNmO/kdvV+zW8iMJtITWW7lHRb3PHjyYT+z8vBmxsAC8/EVG5XZ+e
VfmI4Y0BWzOIGrhrDAM0axxKCMNIDDXcUL2tPIGDSSB0koo1NpE4PFyboUQ81KKPiaJeyebyYt+M9jsEWiGG4Q12c1ou1zrHoF7z4TT78EjFs49LMIgK1u9w
z2E7264TiKvMW6X3gsC8QzhRNA/u8QcANZT2TesvXD/t1etsy08WlL182+HfiJxQrdf4fFDIEUDHMqxDr6vHtaStgvfjoC22x7IfFocl7bQPWeCsH71R6BJ9
NSWgI6vSpNYSqaOE/m15+5zsmTw50DsGRsY2mm4hYFqv+gDYm0XbHPN8WHtwaG3GQ7xkux7VN96f+5Y83b8H+6A+Tb0sHa+dwqONU/E34Mx1QaJnp4IF2YDX
zr0sMF8dvd63Vo3ZzOwsHJqFoe/1LobXDCV1JfUlY9A89NeqwMSbEII/C4PjlKMqdlPUb9US0bsygMAHztacdBLckyedb/ge2dqvfLGLlJIvcOv5Mytgoy3A
JWZwoHXqsEBNKr3eHiZ2FhP7kDSzixvaWswAGXwqVObhsO4SOfpuj2X4TWw9g9cp6CeTyoo1wZg17JzO8HRuU7gaPMfzdlXTBp8mzUHpJXyP4W+VbwqzYMza
+FOTm1PG3JQET5RUWQSmxIb4Bbkqc7QyTiKT9XNBQFtZbgtSgkHwy0mxNetPuTZH9qiHG+iJMOpUfIMjpCBO/41BLIKdGqTdM3hJrK2gXb9697aRFe6M35gU
rwC7v9FtLY9DU3BTU1BYbl3oPeVfZZY6CCU9CDmnkXjVzHBSQCOwZ0IBfVFDojoPNzDjFPy9NXh1e6TUvHiQwWgWTo2gTDmlekkBz0NIx9Hpt3tmpFfEM9M0
Ad10uUb4McyPi8vy/Y3PDQmNgcdUct7hiwSzOw7on6wy2SEAuWsQOTboKgLp+2sANzFo05M6UsWIt6dqCHOFWQTpYALejt7MVgitREhe6dZ8bT2XblI1GE0G
9xFhqtBqCM6LT8KByx5p6N569lMVkB+vkNgqAxXU8/qIOUPGud0cUL0Tj95kbOLfYVTh7CYJ7T+DNOomEs33NegJUKwyizlZ/DPk+H4LXeMfJ8hMN/clGExB
vYUsw3g2REoZfXm3ZxhQj09QOXTyWh9qkFqVRoVwhFlJVQ0dAiUwSiLZj78oNzP9p1/IDzjYgH65hxm7Y6WRQKylH1Q460zGxTxO0Auh6BdwDJMiLvFlgtw7
g92xVFQVLxo0bo7Z8KmJJYYleKHb05RyuhZmDZOKlqsyFd2LmPCdHOJWSd8QIvl9OSF21WO7XqQfl0lUZ5Q/WdPgAGLVSYBSLmj0oWTJaFFvR+0c4+UFfQ+p
+7BIOpsDlxLECondca3prDA7dA8E3S8tLEGeO6djlEh6qt4GGHJ0LOYAYnZgYUssRDf+h5Xd2zo+v6eVqK2duDi8njfZzOX+3VIg9vqRnlC7D+ANCyCBvvdS
Bt7PerFSb6c4+VK2KHBgoxUb1iWAkl4ZL5aPvmAFH/EsvY6gzkUkuyQrEhDTWdpoFrh0uVqjpMlTQF1brae7wDMATTRd1xWXdTIs8tMnMtw5vnvkiaMx8ALd
6vElDYrbRNEIzNnBDYsRZe52pxS9vszUdRMXXdjqMADeuAbJLgm8DA2kmoCobyEwnzZt8VvXDGbWjsx01hDC2m5ziH+d2jD1e2Z5ox7T8busAQmAre81Fu3I
ggcLj4ZfaMlb+a3ZWk+IMgFaESLG/lIY/HY7y1+I/x4hJltawfXzqBlvbprNQZU0/DnAYD2ftKOkjDIe+8w0AG72mp2+IU4fzuLkhP+4N2a7ytoh8QOc61D7
/wxbLL11MefKLvg/Dt/iAOtZRhlywPy/pTIwK2TIHGKL5pdAqjhB2VxQ4u5Bjd4Fi0sQi+HCIZFjVWlVHvGOHAkXdBMqqS5mPeWCJcJBeJQB0TS3uAIDcLSe
UqJzNojC9oI7UEOUaktIeQvZM51GbRMQzjKW1OoF4jZ2VYyJ+VSlgIkiDTasbDUYQjagJBYXM56XNeknoxu7H5xfyIt0RHy8u5xwhAQIBBHoEnBvfvZwRSrI
u1TCJRRerZi+sI7kVKRSOBBMytATsTC5/Ledx6cztaXS9HLXGDIsplUS7RLSYTFGZgvkTRKeyf81OJg34J9/+ud6RvXlEu0Ekq+yvQ+bLl5DAKJewyWLSL0D
zbsUQuv1b5ARL6NZ3vw1k2XcUjykDp/zp5SKqzYXjVp6pCqfxwjWrRqUwYWDHBfcXBgOBSvIRidtl9ct2/mNBgI80C+/E1uWpO+1LhyG17v82nUP2WGIJIh0
0RlH/sAbBTjcI0Pgosc+8YZAEtTAhU8SkqPmAhlggRatKAxavNEwavB7/veeGoIZPnJkFs+5c4uNeHDFpeD4VXBhswN4aLuAfUd1bUPtueWe8F0qGAdv4QSO
hFoJX2KWTWUq2c+9Bh+ifJhwcYoYtlQ2oRDe6gqfqlCIKVX6kkx3+cACmR8EUk4Vfugcjk0R67RsUIOmgeex5T3Kli89TxMfZeONyFZkF+w+4HbOsxm3/QpA
6EBwalRA9nv8gAuekmhsZHMWAG44aS+E4Yi5KHhq91YIkhDYKHqQxUaIKBA/HLRTuHRhkpPkfLHoBEZJekXxdVIFYR4mTX5YD/4kXarb3kSo7nDCbHPCuVfj
7vIlaBdPH1llxe4QynIpsEX8cjLhcJ1sQXQH9Fo9sfhTybqvofvHS8ppfnFaaUaPLjL9yaXwb2GUGageYRvkrVhMinMG4TR6feqlXWFWFsVyZKJJTGZCc3pK
CiH6SIrFqkphRIQyXWN5/SFP5+AisdJq3VSKIiziIvivT6vw+U0WaiwQSR8RHxwv9l8NuoGQkFkfeFyNBrTfouHNrlfA72Ez/Bo6Jn77L5CxLAbq0nuaa6bS
09yoo+Bj5MTtwyGmvPdZzHiCwB1wMCc56i8Alyn9WTV+wCQ8Gn8h6Mc3xbDHu3ABKGc4pH6af+PV9jtt9nluyfOgzDv+uosBLxfFmQ2C2o9SsQhKbWdSvjd+
X4Vilqh8A5iI+rJg/1/8+l/9r/+D/8P2/9L/YWFiZfnf/R8Wlv/v//y/9X/Uyv/L/yl//k8t8X/v/wTmMAfcGfzP/k+Q93/5PzxxKkSU9rjk8BxJe4giE8Ww
9JgYA6OA+e5deq9/a8AUjsnLtDSjXkL40YQKRaihcYWlcwpbLBYk6AiRexGttn6X7LFBMZo6b5ltvj/Vn+PKTZ9lTxSF5lybKtA9v8/Tg0unK2T1UYwAY79Y
USeCBhJuoFOsY3aTpBA+YubXSdq03Ibaz3Q2ia4mc5dJ7A9QejL/GLn52nb/rEYzx9fDAY/qNtCjURYIwpMjCSODXyPK1UMW0PWJ8svNssnVI84z+MM5pIg4
LK6BArdI2I+PHzoI2L58waTwg/vzBcAhDRtYMsxsT34+my/ztBtvVnbCsGmJDwTfVqXFeSjKYPY+gfr8ciw5spat+43lf4Crg+/2MAJdM7b5XG6uJLlDKmCL
rtvexHP+Nv70QNMEF/ZWOsxro4EmRumCo2tEmwtREPURBFEV/EPGRw1cz0qW8/4qqDrKEVX3Kfiu/wf8k4r4aiPOR77z2VreVr6iIscZrdGYKiTNhORIt1Fq
iJDUlXZRQHEhyR9os2M5Rj1QVf73x9nkdef1Z2UamA8QP9MAZCzGgaTG0fdIWUy+Quvm1Lx/cQlaadVqTtvHn0XIrnMAoT8jc2iqqJZqXkW5DY2B+cvWMnZn
dKaOTEg4L74F22hsCC8r3EeafdL2ZaNJVhN2biEsJ/y7q1zz45dWDPAIRDBB0S+xLBJWmMCefFrbFPWZeXr00wfwemcIec1IjVYPQ43MT29IsUHsHgANj0v6
oCg9nNiIQRwXHUWgzODa0a2tvJas1tK7uKPjRptZtVUVuWxSk9okQSt1MWge/L2qYB76ADNqwDI49Kv7ZgdRnLRLLuZAUEpw86b1hL50OU26NdlmraZsGEGO
j48vJNHLvPe9eloS7jIgp+aYI02nNIgYeVFmGwqwwxAQ/MoLOswkbLjPIQpcxwTLPmerNnoE6ry+exICADduuhWinl/CI3g4SrT0eDGnztBOmhOCU+3MVNlX
soS+fnJ6swL5dfLYsp1I2XXoVEdLcTZM80zNnlhlJziTZVOB4K8rGrfSNWLjEPCpaYkN2w62I9jmysk/FD6xMfEjkUDtf6rjUftaKraU5nl6rKr8SAVbBn6h
ENp4mtkVextnc30EUeYe23avEIU11IAQ+fw3B1h0gSKnMCn3DYt/pvRlAN11lnEw0ycaPXf3seUQtWdV9/1h4reL9vrhY5r3y/f4rBTH57hmw2bM4/F8tMbr
Cxh+1i4NwWsaZmB6SDVsG+BD2WcUqxO9bWyQrddAacpYC1NsdDjpVZ2ICfdjdCj0wkWkYhl9x+OBUQQgo/S2vJ0WvTce1Zn0E0whEMOHvvYtHvBGxt/pI3f7
W3Y2Sfq0Ri/W+So4efRXu09iQ9o1qhmoBSJmrA6A7GvPQhA+1U0K2mBotcjfJ0eXo+EIXCkMQaskBZwmFkQ8Ugctz6yIPZw7PVMoDwwME2vwlyiCjGrh4fGH
eAt6GJmJamKIDUf7yUMjinkOywDqLF/2NhwLU/HswXI+8MfJ+GE2scQs1oTQIWQn0SXr9zEqmGRLSbfbPWm82PGw2vdQOa5B+jqt8CnIbDBIpn7eZ5BO9KNx
Jx4vNMKQCW03iKnJFGS5RVmcTWgGksYzkEG1kaoQFHj3PHcUQd00KZRdn1i5KUYCo3KYgEsKG7mUSU0PhBHHs34gyeI63WA1q76VS8PCoYkUR5jHhRMGjV5l
GfqvL9N4Mp5gq5Vqjivhfu8N2YPx2vgxFi4nQumlUFXA8Y6HjTohtEF55t94E6X/IcPlv7MZSIjTJmHFHA6DNeMyHnVufvOC4Q1IooqrAvOEwgyEULQ00vx7
pkG8ji5Vc/k5GuHKdQE4mIRFY25kYIrac4oa4DAsoeEs4mVGia7Kf1t5Un/zIEk46Mk7hJCiTu9fPxQCOK67mA2ea6vY+ErAYd6WE8vJDMKAq/53//7pyDhR
9qN5ayScQVEci1I0UsuiS0g5lAz6P8szaYg0Ug9+1fEy9RTomvXRRUFVcLl9f9GxQRqBK9hUEAAzv6OKmJEZuCgL7mAXb58M0KSKIdVCiHutATVHJXm0LOZt
monaam0g/srLoBQKRuyeJQPLeh4KCkLKyoT6WZkCoDMSEw/oBlDs9Gw7U5uUD9XljmOLJk832BlHCrG3rqaGtDpbTnCweRTTSKs3saJ+U7HWUcSyxgforjA3
ASSQyJuTz4+joh9DUDuC/vMQBP8QRAMF6isKrN9N0vb4W4HGHJwLEfyscJngLLo1mzLV0Xz7Qh9SN6xLP5Qd9HQHzrCyZB9GF1N3iEYhU3+AoJJtOIShmm04
BKKibTDVykdRZaaFaYYCe5wG/wYBPa7pHiWTL2QQ3mobG0fuB2GykNqGr+H9kLQljTW93pxdHC9ophm14Gqy8Di+uwJJ4bChLJ+tBZAL5/VDkdqgDhtrggiK
fiTHQgff7xC/F2R9lNTMPTUyhjVnINghZl9E+Klojj3V1nIqwp0QhmmJ3RUuFb4Dw2yEOAxJ9Mr65W414h28wwzi2tTeELf4eNah3gYKEHCSoPctdEmdK7xf
N2pJ0wTebHYwN+kCllFzcFRBXwLCy0xSmajZM3PWmeFNWmNbxtjgDRBncNUePao5Lq/kRudsJVQxQPckmFqPwwhd4HZ3p47YQwIVraM+ajcIBhqrSiG4h2hj
1Z8iSRI5DkDiqR5TbgwVIYXjt8/glRJ1HnQo7DTnso4ncG7kYCrZce+zXcuXR8EBfoZgKr8puBBHT5JwKa3qFaBaFbZlF49kKIGcjbKwM4A+0teQSDONzGqX
2yETJKpzt7eVjGWb1kvip+7nT0xlu+BiUolTzeKWkEppfCl4kpVh+zowTRr1DY/z11rQelCw50JcVe21HWpWqPPHxpKFx2HyJ8iyNO3EoIi13r6vr8sXIcLS
4Yojgha6vdTbPvzmYkjQT/+XXg9ubTKkrnHRLEnI2QBsrQKTIIdqfNncGBTRPhonV9E5eQVKfXtOMdG2ajt1sY1hDJCHqP220NTZ7SFwRguJTiQQ5BBJVeQM
LATBpAG5A02IjBDnGQ057NYfXCyluqRGiQS2yKUv+pg70hu+HtAB8uilTyChlgyREjwpiLKgMrWgQgNdfucPK7EmzSRPBbzJpS+26EazIMHDeY3mAyPNJxzq
GwyDjiU9bRVJPRmzNqfJhtlzxtw1wpKLVGP64UocoxK/CsjqpoDS0TKZs2IbV3hQYG0PYw+1+dS46t4wWsWyW/2gCxQHMJfvM6B5tsXJt/rRMqsH+Q2c/4dx
/4H262Vn+UfWppEeMCBEt6quotawRdazRpNb0beMwS8O0sO+6TsjonvcNgc4hAsszYmVD7lYYv918lUH7XmjZwdBf6+EdGkw/2eOX69KHFdgbTxmQ7Ia7JQy
GU05Zc2vPlodEAinHeBgPRirTr0V+dx2qSWYsFG9X578CZODlQn6IU5EWXGGa9YTL4K4DnBnxNu9KP2E8sQD3YWG3kWD2azqrms+LhKabZMtm343Zrwn4mj8
DtGxsCpmYXuC9JJV4O61Pv5kwZAt3Hj9FKWw++VQ/brmSDcIYWRKn7Tza0Fq8zNUXa3p3CtMV+ylteFNuWXeiiAKcrOSQOpdF8QkhpAYN/U4HWPv191ItICT
m29409wTE+2I5LWwSruDGRmUSz32HVcQ7b2XDe1Vw7HDvD2TcLNKW8oitITIaJwmIWB/MsEhzNcZ0smODmDALvzlfKlpa0c0fp9HvR0U5eK2eQ4qmN9PCaJ7
WlegVLqFXFwAiDCgzZoR3Dco2AL+GnLRrI9yRXibOYMc5dBO4qgFdOildso65to/F65xNvm60I7Imn7OTHZWxle1FiOVl2Y+afVsa2uZaWR7M7pOtaUSUZhE
MiJKZB7ltHPaaCpUuWlOjEZKQ20wLUcwy7STsuugfeAOa43hAtA/sdBhxDrvChUst/cKyv/7SvLmHTuN7+NEoNgm/Z1uBVEQvPBPbAH3COxseAvE8zDOgxSH
ZlKcYu2fnTHHVICgQy0N9IdivbpmNycgHTxhcN4jCCUshiihojsH3fEeYZH5KXyPo7yoriCcD4XywGqBWZhYG89ztB3opFXckBUASjBRWjybY9HxtRAIKMNa
MIi9Ra3Rq1rG+KIgGhRibDCt0aZb+sUnwOcd2noR38LUmIoohpEZAkUeZB+Q/ZZLvtonBsnwpugIUo1U2O13AznMxJK13MuQSvotT1ZN684OohO91Yufj3B3
w3aSK+GSxQBKHOl3Vo9ATvJuzYt5/LZ8009L0P2v/fvH2U+vHB/3NCzxPq9caQ5u3FN44xJ2pDA9D7sAnDvN9EmuCMDr5rKybVsUa2lbW9qNH59Jdc3fTXDC
vKAKVxc2lUgVH80l+qsVyCVRvP4wtHjmBOPBA/W3sYgYpulOgQuO5ut2b0t6bRhJNNXdHdqZ1E56UWllXUQNKvymTbPUiiIEqpi9krTVb7dynIS6iU2IpLPd
KTJHR6Tb4Ut9E3YFct+mfxZNUOTXXkvt1N/9VvL0E1OenOT3OZjRtMQ+kQF/oLKsiEJ+/zM6y9aZxG3BgZwsdBpZIX1OoY5mhhplByCz28S9m/ENwpJNQ9oy
5CJOCmz6WsP81s5MrVUZjguCHTVKdH7ueNmj4+rxktjLK3Xai2mORBdDdhv+G7POKw5pjnoEL54iW4hGqroS/xJizIO6qOzl2UPChDCIvCmWZ2goIM5rBT7k
Ru/x7JW4UnEq7OKR0YYm/HgN63oXKNhadN9OUAIQ30L8L31gTrxrSGH/IHstAxYJdU9DQwcGfKFevyMO4SUiiglZfd/8ZDe3ylP577px4t9flzaAN7JprBHl
sKUFYGLO9VhZ6Pyq05rv6+gLHyWiT/OZ7TuXY4T5lGTIMcoxHcFme6k3uCUcBBR6IMhoPlO3fGAc4eeTAZEPVW89kKd3Nr+a80bMqYGVrK0ChywIDDy5aR4P
aP4qOpwuxezFX20shcgmLUBAN5DIfvCTUzICYfSavuaZJuBh3c00dObobvyMynNQ0PaK1Y6tkkrP0c3EmLsF83zuh0iThRoHoMaIHa6dbWqJmytzTI+jxqzA
IN5CjW1TBLLFaUvvwnoJFm9u1VpPTs6OzmqQWWycnFyWzB5HHowxtXE3NVBSweadeNeMlzjxGic8S4Zg32AdaB6oywgnrEAoc0b+O4iMJYo0BZwsyL/11VjO
kN7jIf74XekuMYXKSxaVKFSxojleKSGEOQpSm1QuSwHJi2HCtg1pofuj+/eoGhD7/rQ9fdSBkQ54kbLPg9iy+PQ26/GHpo/JkpbVxxNLliZp7Hm16KC8DMyn
PwBOUnJZ0mgmbPJ728eoMyzIB9kNCxovLL2Ubpl3z+J+mLjmyfarjrw02Q0OMKcgRND6oIbFeF7B9UaJ4YnKeW4+pH3ZBIiTQpNlXk4BRM2PrKudmDrbDHFB
3l8ggCHm1Vk/BIkyhjoWnVrrvDZeqrJyGiTzpwbvY/fjXsexMeBrtrivsxxaCpYFZ71B560Sq/DEtWew7vBwEgK8RH6Wu/vbAwNmz59q2RdfsEQBl9wE9TKi
cXtYTLVOX2fhNYB9XBhIdckjNae7KXqdU6MmjGrwV/TbNK5jbOflWupKD7MDWYnrWAPPjMR8jb0X28N32pqlGgIannMUs8ANKvQpnlM3oHST2zaGpU1LOv10
5iKmaVNiRD39zYdiOhnNTlNNAiQ5PRwDejdt0MsbKYJaogcl0jOJB14+bM6kggvHbSRX2TTa+NLe6AySKj0/+hhFtX3u8FRO4ioaFXw+whbopWlsnFsNbJhh
XJ9v3p23UFEicYZZJNlBK/jh9mT51Z/NX1Hwr70Oxds6wUhi1o1/bBFWZudtcNoZE2LzpdqScmNuR4F1I6tyzJ8/3hWq0KhOriHeZ55rob/pECAMe8uXau4T
Zw0rX4QO0ztYwZ292QOWXnaENMylDnYaoT//jiDxfJQIrlylQfzHLz2ZE3SyWJUAOPmdSKOwv5QQpOWT+sqJHN7WV2xYZwa2GRbwoSajxzrF9yvFjUXSPqxu
99iQAnq+KmACvHZaly4EUXVW8VtsK/t2LTFUQpPqWXDUGUQ99z71IoeJSC8quOBWuQEceILv8g790DW7iii4OhEDN7+zcj5eqF8UT3x8oZtap6mrsB/23Wzh
PPx11qAevNyS34tHergNp9zucAzikyCh1uwUG8gZlSG7fNrUWa9MFQ5KfP6hH6mMrxUKgNoAv/ODSDN6XHNvXL3ZDgSmJJpDOmRQL0AmxVF8rvKC9/vxvzQV
mY966/cNttJRO1ktBFk2VjSrMPfILWjf+pRjX+DB1YL4zheGZdWsLWFhdXXhBnUrEWhs+X5o17S2nPR4nPK8D3zszsqifrlCDRn8GbysMeVXDuwMuJWW198I
UikzghfZl7s3arLK6HkNGHAOAGxdhRv7SawASkhhgLNf6Fr6XFOBjDkfPeu6OirKMtObQ5OCFnjkbb+2VoKd8dmOAzqRqXr1PCGu6tKRISnjqoRplcW10y56
MMNxVVqIoOFzrTqLhKErebLpfh4YLPs5GsatXb0J61IPBES6c9l3lPbfk6TuW/IxGHR6R3RSied9QW9Mki+nZmNTf2xUb3ODAwjch+3BMFUuRDHMuRmdwRiD
0sfrHCUh6VtNvaVDxF2FrV2IBs7ntL26G5VKIA3h6i2EuBNznxqjCEUcps1nzuACkr17nisjBdroS1MpxN23PcYo/BSLEDg5j1/P7RizNTScGNal5ZbonOX5
CybW8gMaII5w0JK02zstISJw1BNvH1MlFBZE+To+4luqh8MAvwOpuSHjxHAaBo1agX2PXGNTmQwHO3Je/orCNKPTAq73P2OQM1zY9KiQGbcKr30ADyR7CgYF
NidISY335C4felOrI5tjpCgBFKketBS37SUU9pLakggXbV5P3KfK6iFGMNUEYdVqixdQPIhonzVUz0vX0Rqu3PfHHWlmkpFZWQnT102tC0tqNWg2R8LSIdu9
c/8wT3n9C5fdHQiYPogQEiLvQp59HVHoKq50SAiYHzlq9eIu/Uhno4KpMJWFBeZ3EtNLwaGlhcYwLn4BAIf+fhFAaK0xr0mlgG9X6mhWHWbteJN0Htc6Ru3q
wjfwQrN4EoTBD9gqQQFeGA9y/wQlpKYvupzNOiu91y1XfTBNmnDyT0FqIicnexp9yXUxSIqzIcOsMDmtwcow1G1tmWcJDlzZn9ESQ56cCPZRZuKV6vJl0goE
vZwstFVtdXPbjs/7aOeygRK+tYcvA2PkXmAdNhKU/6fn+PPN2swF19Cv/2jbCXCXerUJTKCv2HML9o97yEutyh9YR41OkE4PniunMZqakPC2s1NHWdL3yl8b
grGxB/eYxH43fa2/N57m3pThb/+QM1Kbgc8NJen+KhO5scQiEc5+x+s6vrqb382NIwEbju+wVppypvSON/MEFOKDBZuqI9myhQd1/wOzaKSRoy6kIPjQ3S9v
SbW3B0v2pqjZm+OTXp6wmg90IL6FuL6F5BxoQ5ow4Le7ERHEs8MUWgWWPeRCGfCrMFAyn+jOuJK47Y6bI+KFkAgp/6xDcvMoKCA9Vs9S6ionZzKx0pVzO38b
oZC128H8tuJ2yCFBP7iPSJdbTApZFerfbztzyu4Gw0cszrFv2uGgopiUmCWX5SK76M66us6IJy3B+tV6y4phmTufZNaYdqnmzrY0cOyoOzZjgi7hwcS5Nz+A
bpuarnFQcB+FhM96Dp9zyTyOmC9CVhqQEH2CI1hxU34beXG89eACfw50PfohECD4oivGRCh8bpAdTEoB+ZC0TRtRi4Uoi/3Y4Adkka7lFFB+qYY2+6Vgz053
15YIZvDQECbNxOErtWHyw8VQIkc6nVj3bZ9PW7r1rvOMKBXVC+S7RJf/roRbjOOcYNd6PERavWmiJjnY3oKFfw3aKj94wtFyplCLp2veIYLEgJjvwdVdgH2G
i8F5oBzFFiGv/LiRcalXH28Y1HK6OnPXcXx0989H/R5cCmUKCiyo+smx6VlDS0mdr9mqhFznUyiBObpQ8DCGopCchAkg/KRdln8OCQH2ZDhC1ZRs+aPRV95S
QyIL+gsedvLw2hqFxScUr/wmaKqpQraXctRpzrMSglvGAvqMGKuAJf+QYQVtKTWSkIKGnRhUDAYGZxOasLv0qCTrKitjmwnsNSk1KkKPnxtEc+rv9/d1vnIX
yM4IOoYca46EHUNFkKPuqWs/OIi0SxmeEQJxcD2Ar4ZrpY26qDlKHDs6fWBpwdjtQzvi1j5cRGISpPplAHn0Qqj1k3NJlLW55du59MUoDn+LhT+kN4aP8Q0p
4golSQMvevHk6zeNeO5wBMEjVYiHO7od9u1S85ERWmn7LFPma/uOWXdW1hi2jDqTpx4L5Af7MrOa8Egy+Qq536wud8HMaCiIcAHAjrauiXcZ7608DO0Qj+nC
dPFSNqwpXTE2Wde4kCIDu7zntjjJ5bRuP7qM8DR/YKJwOG/I69qg1waY2aIU/SjnRVMYQvBvNmdYVdZWpihkVdWrZ4WHoyFbY6h5s0aGqrfi7wIuDkWDLBlF
XU01b160BHrS6+b6vfu9dF9fv4ZieS9A1mUiy0Byo7C9dNTwAwgno3Fp27LJxqEZwRNEmLIbb03G+qdpkan1PUn3pxwywAruRlJSUZHnjk8gBVeU7Io3YuIz
n0IcYwSg8Gt45QgRQM+eMKJip/DZvdf+Yqer5selmRQv3QvZ9JGR/61dLtywofGBdUoYxlQNV51WxQ2f8PyUwjorXLlfDT0F/0YqUPA6QKEP8c2RC8fwxroc
S9ep66swS1etCJ/dMHx2vI76HixxGcXzLTxpsDWBi9SdG+nN/Inhzc5X+RwZqqJnLNll4PnC0PQ4FIIFhz2UunuHw8A0+eQ32dyybTCx4+quu5WxL4GWY21q
4iooEKjc6JD5LXOJKKU110pnf+wknxB+fnvYVc5S3R8a6mrhv6GBqzOMyDGVUDUCSP9KyFt36YVUSy6BYOi7GuYTUEC5AJl8qBMuNcXrwDdeM8Xvici6QMS8
JhzHnPaE02sJ3tacTEEpqX7Kq0tRzL0C/4VKbnQlFbtUm2CX/RzZcOTHJn9WW6w45oYmknIiF+ZL7W0EOdL/LCuqgPFs2UR9BWy+QUV7mWnoemKbUGDJP5Bj
jShqYJDttwsgxMO8bsFzLGxaatKVo078uWwhTCFL/yf9G/wVqlf8qW8ujDfq2FDHfwjtCI5PbbjW8irxBDRue9NnmlAT0cgUoNgoVC9p5DGHGS4f6v8kqaPA
wSuKoJYGNTdwTw4zpJNG6eP1BKhCA8+5dbyntDERS6uOnhQ7264VBJsPvrmXNq7nCE3db9EFe595FvPwRLrbJ6mADSoUtdW0SlzmcBdcgaEq09AoXBlwxt0Z
sRSVeJEd3sYHaZ03ZVSCMIf+k9QMdDJiRKImHVIWLq8ZDqpxj7wVfdK+14kQGcJxQn7dDhv0yNn6QkAIeb6Sm0DXXQv0vx6gNixZ26hOdQBW71bJR3/1yyj6
lnbeLuuYKksLFrr7RdunaRv94ShTpu5uRWMUbGuWaKp+ZDPGcX1cnY97c1XlvLjbw2y4A2yh4jzRAELn9Lv3lGjxhdtx3/NMHH2Kf4V2HuJADK3ZuLrM5t7S
UlXb7crspg2xqWf9s5H+ZHNanGOss/I3h8pDDRMGjejXIQKduzfb49agn5HnqfFQxJugAFhXrcEqAVH8xzf6R1nnt7xIOBbBB0F+3yEfxs0cArxP8adH9aXF
h9rxubZM8t1/6MK3qOFBbIcNo/36h8sB9ZBQqd5xxQVcPUKHq3cimEwaA7e0NdM02oclMTjf6Ly9bsn/Wv+1U1s2TeOIvlsTmcOUZQ6FT42Hn5tK7vcjFX5m
2/EovejyELH/FA72kJTJNhiM3ddZdavusLLc/kYFN+3xkDBYuVn6yMLqwiayC7TSdW76cEJb21aKoEz0xGrVoJpKSZKMQc5//gYh/hRxbDiwEiIpEpNQCPko
GGmcOUKQ7APXDufBCTMg4qrvVeeNELslKATvSKUNjy3A/Is+rbC/SO1g9QZuYZkjaXE+iZjXUZcPrKXLPcZM2Wuk1JEPL4fBnL30O4hobsUeDDkcURAgRYSv
z/0TzCBz4nQsDTHvtOwys4g0mqsgjM7NIfCid0LhKe1fBGaMOf58nkDP+Kcb4zCarb/Ci4RBCfPP6ZQLmliVoBb8851oB+sxmg9v5aksHvprSmK1OAV+pajm
C9q8jsUk/rY7WrPOrFmMfFGGpo3oU5M0+Al50DuH0mxgjVhJAERNdCo56wmR+tBEW8KedmZVdXhFosXdb5RG2JEksKANPivEtTjaTqq8D6e/X/Ob9QtmYyYm
Al06UJSjxmcpNDblhINF5zC91SuEpUu2/Y5BMuFjXN0E3cfxYqGahutMGxT9qJj6RzBI8M5w7jvbn9oVyxttpYNPvNF285KN4vrgYmfWnC42bPmyBdEkBahg
/vMT8eLXSZ7TYIWZbVDP2naW5/uuCrcgqkm6hFlX5XW6Hx4f3S6ybkg/PwBwEPE95H2UGS/nbKXOa/sjqk3irDACmiPEYWKLdXqB8orQTrln4GofI2L224tr
9TX4nWyi5hxpiVKXHdCr6mUaSGLgJhySyjNR+3BtqU/z3a4QZRfxq1FUzKej8+H65Dk7eht6jIkqbRl8k11nzeOyHtKKVhLr+KGlqJC1YaqsjKhocEiLs7vJ
UW6p2pXv+dW323RndOaK2nystnB/BzRkKoNmKjWkHmNVbO3d/yaAdRogDNB4eRdNoQJMAD8PD3nfxmmfG4AJye50X4CX7/6RFYKCBhJGkkak1Q6StV4toRXj
52MLA1HTtAYTp8noZrOldSH/uO+vHoVnekIidW3fo67N2qM+T8/QwH/kgKDN0qdldKNGceTxop9TYYIqLMjARkx02zImS8c/7vxlKGykFhq8s7pcQ0Fv9FOH
OWwonK/+1Q33FP/WCenJ+sk1x6HatRKhabj6UREn1KjEaMRBXZ2ifPnfjn2lh8Pc/eUVlPvO+KUVFSXnrGvOHzadQxYO/DeWSGSK3gZfsvZxpnN63O/nCROw
exszfqa0P4g9D7AtQUkFtqwIUxr4IlZ6ZqcmO/M60TFkXXW2oK3tKVF8AnEBP/aHpRByVzElJ8Iu2AqHxTUKB4Hl6+yDp/CFchsjqwIvSgtxJyFJhBk+KyV9
56yd7Lxsg4gaBKo4nkwN5lPqC9UzY+AxbjuitbWlJpJJk2zv+AzRkJeM8uRgxNmnvYfVdQlpCp6clYlJpaBfGdLXZze+WECNZmocpVBKxSST2v6FV3No4+Mf
ryEYT+9Hit+XYLpTOhNeUvSennx6ibLogqLLKQfvRpcanM7w/ezG0D95yiBuAS71Ud1mIYjhlUB+JDOSoH/B8fNbUgZcgdTbtIBaAua3fUyRS/sz7dper4k/
guz2DKr2p9dm9lLGOINg+43kqdqCaqCU6/gxs/k507HTsZvZ2Zq7Zzmm8aUXdJryff1Fr5cwCgI8Hbf6ZBt48wt7WZlZWTTy7t7vlfRNXRPdk/8ZrRvLg5l8
UhriK9Lu2upsnZAAufnL4azpdd1oaulpWH/THH41P0rJ+MM2PoPkrst7LP8flS3z7+BTQh3fc+0qrarTcvbjZU5cVhaxdYSfmgNn6IeL5KYp0z62/cm7We/J
AXTXlg32XXdpkKiVGlvHMhkGClTuzD0op7Kqj89ozsPtu9SK7Zpkk2TTtbhOCc7I3Ob30reSlIbB7b+C18XkhcxoUA4lpRU+egTUEePmWAxKI48vbuQE4gB6
dnjQh9rbETJPSZ4SLCDEGkTB4t/84ufxBPdn1O0mgTFXl97PrL2LgwNI4LDz5RooMA9fPbY6vGnDHmehrdA+dJ7ryxEdGXQamxs4WJcZF3i7Mr6+UtUmwJ8T
6E5ssXVkZETyXVb2jGDE8GRMQ6qCfa7DNf5iziXzXDcy/N6QpCQFnif6HNKKFQPp9N6iPlLFmYVoGQoLCzBvXhExGdhmA7DPonlfS189skBsbnIYNrj2RxfW
ghm1Cgco9LwMvMvNhYUeyBIjWYaCPlaft+wBddKCBbg1ppjsaGr83o3ZP5KxuuicBnuFNRh5a4P2AnU0BjxItmCCTpOWkSLNUlrBjuFGvxdLB5axrapj/b0i
LJ+sPV86Atg/7y2RleiYCtgnGvbFffkbIGo9ok6mAcwv5SghuSOnQr++nx9bt7CeP+8+ziPozy7HosfCfwXh5hmMLSMfSMD2ZHyabvAZm1Pu7xhNHlRnLoa+
+bEoxMdkMAVkIh7F8nWR0egGuD/hIewimbfaVmlqGgZa43i7TYRkpZNVm17gEXZ+rLOf1c4Pi9nYsnLy4B94cHVfsSUT9/ejg+Wcby/XiyS6fxvTQvBV0c9k
vc5ViaMPHrp9SjFDxISeeU4aQgY1I7qIQCDxmZUMdzHlnSia8F1BzLa+5UTc2xZIYubIhoQxFe0XCKQEzzRQtGoGmzRiIAIo6LiWx6XlG9vUgzbnYjn75Q4e
a2JiggqTGU/oOkYDl40+VVOpdwPa5VTjbQsbOOZ224sjfFAaSLiCIa2sqdANcvTbHtPN55t7DZwOnFYRml48YHwfCzUwBRpeTXd8Xi2RFmD/vJ1w/+Cbpgp2
C3o5bgRgnD8DDnO+Ej/rRwyKmqWWvWDA/t5FFZGlDKy2hCGrnCztaVdSD5LpC+RA09xhtVfm4bvut85VlJtHM7rOfwheuKLuVtkmaMqgABYdus3mAdhCdwKG
tfIiVvcFP1n7dKb3qXYMM8DtQ8x9pb1/2N0RFYhmo4xMQM8Tnek09/VhhLxeterG0tCXcdoRdlIFOoVKz1FaoKrzVrfsblWwPlX+gOLm3/YfI1eHOkgrQrcU
uAjKrSBCfGTWpAXHAT0QUVdJ0K/WYxLBJPL0OezdmMKEW1krCdOdx5Ain+nZuvQIV6FGZzSETOSFVxxbK9nKdeVodpYcYayj2Cj1zhVond3HgzPfkSJBbm9N
4+dXWV9xgr+uALnzIfZtVw9RvhGQG4Jqp1ppfvqgslRxc34AqVXr4FXUPpEZkBSwGBIqWXQmAnuCgs7/PlQccs+csLWtd9q6f8w2cSDW9Ha9p7DRovuc3ldl
l17nveiysO6X2t3nt2Gj8BNychDbh0qhF4ufkFCGQ9JSNOtpB5TXDJABh8RiJPLGi+FEM1d1eZsrYQTzNaI1PKDtmOh08rilCPyI4awPcI4PNcgsAuPX3kyk
8iucRhzDSeN3+/Baub09oSD8zx/rnwOYTxbPqFymBmteUHPF3AnUuV6MOc5m4Dyk8GZjl3Zc9JuLifm/NL00PCa9Jo/Ltt4nhydBBiXCFdYRf6+Z9oEHhoOL
2RRFln68+bFDglyazkf54PvBr3CzFEl9StsiFXKaP1bRbeW2/oUpdE4RyxvwabBNLLju6TRTDFeRvcqxe8Ek8kYIAQWxYECUkwxwUsmM0t3/w4fCrrYSWH2C
hnq80A8uiGVNH+3l3maUUbz2wg1AKXybq62vx9fDZLq7Cz6ZH+b7dIyc1OniKGF7LocgGi799RaU0SvGwvjGYPiNjMql0+l7EbojfXux/lgPnptOapcsVyMe
HWxF5Kc81JHolQ1cHPW262uS8gfVv+GEYqZarq09BY20mo/a2PnLJRQVFREdAl+oRbqDPoXdqaSWkNoc8HGxmjlsSebAVAcex7kSwy0blfX2kgLN8l613a7X
AKHjlxhvXQLkzkWwftraHjBADgjVE4Lw4K8y2NQ/obVLMB2LoU808DZy8PjEvbGtEeH8ritGkRcGpmNtxG+0V01rz436rCRzF2Kq822xfUpiSyFbhfpXe8ut
tbcZidmyZNTIjVUZEqhXio/gbrfTaeSFbQnr2U5Ci7oJudf77el70PihMYgkFvqVV0IyuRIbd0nltHQZ8+tX3/HDcMG4UEP9vnR008Oxm/pnDXVW6XGnOsdV
ndaDTzyKv4EfsXOUvqaQTgC8HDUsj22I528fo681CvFrPhQS2wsG8Tv7OEcuccDt10qWqIlXHrSV5w2pt2q7pjRmh8gXUDeoQZpBilftiNWIcFpvAWiSYAD1
o1pLGZ2QpAdfQiIVu8+IgirlMwYAGV2ckElBPBhbAh31CIAaJ2Jv+D0AzM4QizYU+7wXQddf7WyHx2voiS9KkMQwTXcZlqXWjjcMoy8bDDOJ7FJhxb2AEnTK
vRDV1VhjB1idZIeJMwOsSM8M8pBfN8KBDxMIAHdvJs+YZZ8XT4RViA97wJFaUi6rywDxxs+xM6mYHMEAyobKzml4OumIiRdmzoKhvm1iPfc71nXHEaQ+z7fr
JGoV9urEzoGvDCbsn2MB3uOlZohrr96GVffbNSpidG2C/Bm2oD1CXlUobrjj3tFACG+IXroVY3RH02gwTNCrfFnrYrNAMSqp00z5PASF1ZtQlvJm1vniwXk0
qJ65GDZyFLNQQzdfQyft6eXxGEANBO0eGtFpntIgiNDkSzTba/mwPLyss2rp890KvgEzXTR4QgaDG/JRhPDLYykhOZX/k++jJknxwitH64Puuo2PN2L0y+7K
lrezmNNO66Dj1Nab7OL3rgOvC+PB2krDSVS8nDtB4XGuv2rSPkL3cswt19HBzzfoHrbDui1rjIxVMwVG8Ieb5sBXQMLlGikiNLR4Rp7X2PRqUHhgQFEHSIXV
SZWoy0H7Bc1kllplxMHaaldNwEsGE+xvgIcPewTBj+nev7cYgd9buGAdD4tvIFhVXwIKubrWRLKN0vdtgHhXyOFsfS/l2spx7lrDrv19T5Cq/UAAYYQ3fXOJ
SA0WT08CbhykwKUHYkFxRkRrzgsBB6RIP50aOvHe6lqYuIACE8dE9OehXvtXftj3ghotHSNrc/ywa2y+6uG5/WlXV3vmyCXjaEINNN4AUT8/SLpbq7c/idgt
5FPAhDx+dEWdZaZHaluABOrNiZRuJo1d45WT20h41J2FiCu2hCEi/NBU5j3JlzYtvP/8okOP1E1T85+snwOxiSdqkJ3gJM/la+jlkeuPKArdUL9joot22CVk
Li9y3rayEMrwUHynCdsQH+Pusk5oj+Hc5ky71ilKWrPR5MqWnHoi4w7QzgPN4auJ5Po+E2V1msWmWUredCAin0qdQZMrF7HcyNCtGHI4MXi4D9QuiTgGmcSY
un4KJZms/Rbx86WYmDI76BE7oloTPHecOrD9kjeQpLIzswIH8A+Z1Gy4c7Js78/h5AHKPbWXzlrzRUIv7I4WAvUP8CdM9cXy4iiMzaXGCgNIQ7+HXQAQsv9w
BNmcFRM/A+Ub2DP9FDWHKlOQHLFFA3cEYY6IBKELs9+mhsnKsf03t64uHV3IW1pPRkUKSfgzb9mTxe0IIt2qta68HQ5D0GrTDxa2xsP587mtwEZM5GlW4Ekg
VPDcjZlbOHULEee2d/WW74HFi92Go6Iqgy+vGxrxqWfM/E0LIM39POX6gjxwBCyzM3QHFHKUAMwbSCsGyWBauiVep5dQ+OrxzCn9cHRSlWYI86EgarDPooCL
Se54nV++e1PbOjk2QpTnZWFy0BB9TPIHSv3jW2cNxr7+hRYIZqGSZdQOfeajJePf2XfFN022Ctu1t6Sd4qQPPab1q9Act2PcrGoZ2SPocTjq0xQnYlORsNdo
6adKiiezswYx7esjENblzjywdABrNZZd5dytSP+rn0Fur6rzmIQ3eyUPunDhqLuLg8B7rAaTEuMl4zNDE2OVIyYzDcKRGQDjdh4/vnzDooCvkV72RtcoPhq2
F/BD/Ztn5gursp74pS/PG9NgX4/YlsXOtnO7Nst7taPBQx0SywR83j8Ct7DqC7cS8HQgQmssuUW2TGT/kSiAwQYqbyJGzeFW00tBi4bNvXXYvMZVAe1Lp6H1
LiQCeTv/pzm9kRJ4uSpYe5loPgSvjvR8fPFqnvChDElubmR5u/Lo965mmHD6KlBZzSDNHiRTYsZXzEsHTxPPExx6mEmqRKo6fgz+g3WGutIcZdpHs/VzwUqQ
GzTRkaIoOUHtyt/N1A92XEk9vBZ+L6xhaFgaUlz2xzc4DDck32zFDMUPdGe0jyo46jy7oXp5oVptNNru3HJY17Dg+3YKSVo/clpgHYonH5HQxtEeOT5U2uw9
J6x0QRYsR8x+sf7x88lrT+AZAUSyHUfEh8hRb8gDFI+L1coUAK/OEpuNSC996HiMYYK8RkZAIJ44MPHi8CM5MxTqYgQSTHkIFLCqEQmbd8Fq/moflky1652J
1zaNQj/V5yY10JMnFyd6rDfqjWDgox0qLlQe4Ap98F6UQ9wN0UZSWqJgSkFjeZbsqlkoCA1/muFr0+lePkkKtAafn5b8Zpv0vTVShHg2S1E58bNQpUUXQW0p
Ok7f72R5PrOcDjrC1QocRYGOWuCxiw4+hrDqLG+w+QTziG2mYZHEOiVQ2QBuiZzQRUnddFW3vnGexdbwfq2ezkIRs+yO4mT0GKvJk983NrJGk65RrQuO2pUY
qlSKn+yzjbMrM/Vab8tMEUnMsxKhu7hieGFyjkyTVxnMalUrqxspMMk+O3XasxOdU4AaragRUX906z3JwurbM2NLkMBIR5BqsPSneWY3hTgsJ8VTs3y54MlW
w19tLJFDW4Xmviy5znCRYu4e9UFfLHkgPNOJPTAEzlIxc8B7rHMLSQ3DCWMFhCb9tluQ1mwFQwvQIukZ0+omdMBsKQ9TVKZS8uguxsPKoiIOOmUzamviaX5v
8uzR4z6opWOvV9vvkndR5L7qNAscrQ4LYOv67zpWtxfZhuN1LJ7dRFkBLIXnq8pEp+nlXHY3kEbHf268FdMD7HU63+IPKeQw/TD5QM7y3X6pHlyQzdLovrZW
TkwumP/SRVaAwJOFstZr2hY4mUxrvK6VAjNY7rhFDfgm1Wax2c1N1apmSJusbGY8sarjpdKjYEh/62LzFFLb1oLcVqLdPTzfTqzKnhH0wOPW8RFcJKKE0mPg
WRF+cvopiZI1EbZT90cNmcKzcmPH6aSAh+TjsIVy3sDQ2DIHCmFg7UZ4SMmSi1aswcTEKBT7lKH1YYtrEX1kFUTFhuIhuXM1sxUdVVl5SI6d2BH6i5oRhg0a
6gmS9XQ1VP9B7YNaYFiSMYsG2aj7/xs40Ga9rrAxypWhkKAIGL2JCYtzDQ77AmSQ0H+0Yl5XlwK5nrBeI4aWSsFYholp68aNnGs8ndlqEuMCCYIELiry6fA4
pw8F3AZ4nKSaohLgrYZTRFOVT5Gvxz4E/F12Np8qd0cYh5iMlVTxrkD992Z+YGYySTe08QGyiT83quYy673T8ar2WGiUjzI84WjEoEK+EManPb6YItQ28V7t
79EBaCY2yE9CHkstv6WSieRXwJgrK6rIVE/xhiXI8KuWmcTRBPuDFlvuN46MXDKBuo6wQNCTJOcPIjysYLTDpNF5/nLQP2PpI68vu3ETdYLiGMdAJj1m7Vxf
Xqi9M4FISYj4hdoUteJOvd/rg4RubQzyLn8FYPUbcWjT5bDh8qR24+RCAGRRH0LV4mGmT6eoaWqomPhowYT/ZHFwvce1SkU37OnBx5OD7HA+P1zC1+Seu3LK
OK0pEDBmuIxy3dj4bb440a72hzcTHnV3sLoaMlmdupz/mM9chkscsq9utFytJ6HGPQZSVgoCxpbiCBi8cHDVTKWcWc75LFMdNnqddzJn2+fr76ms2zsmlNtZ
fqNN+RP3unmVRRp43anIx1LtvWzkP+T4bWpYFLOgDJEJSfXtllXxMaeGtSXzq/1bYeX2mtejtooJUbIqSRg33wD58+0heroNXhA/9DGMXL31os+6xCto2vsB
nzk1I172PTPtzRuz6zyvGhlZLPTwb7LHbO5i8/e7Qnprzw+bAVLAhlQSv8DgbuCnUhkj1uXktyUM6xhI7/dX16byZQMBOYUTqiLHOWfu5uylG6J+4eI+K8eU
b2+Cigb2carvC7AVIyiqQdOhYeqVsMBxoPFq7RaPz8Wxh1Iepf3581bk90ea36DxNJztc8Hcd/rBAc/fxUzhEa/fYZTJbAo0+yTTMJcBjYilFsOIhZRdflAq
ra3ua1RDdz13oT6lCUmAO6mYmVybbSO97kl8FA6pokJhZWOX3SXwu3WUcc+DTR1IklAtTf8tnSNcWICTsYs1T3O3UkEvkHzZ6H04Ag94xRmlYUdYFgVaUKjw
ovA6E3jhfcq4983iPsqjocWhOWc4m/hUOOr9UET3fl8g4fkCPY2NdxQJjzYE+P3ij8hzEsr43vBddUg3sCg2FWYAMoOgcOqNKtGruArO283Ja5/C/GHG3rbh
tl5FZQrqi+lEJsIq1/Jl37LR69pZ7nqe8JtPAj9+iu2DDY2wQ2B7cT8w1NQWQVF7cAK2HNTdmip5ZOqIAKWXY4VYmYeMjryOuJy4PDUaI7CN2FpicjO1Odce
JR0PYmsfm0gh4liCl8ypbv53BEa5zGlDMXaahqjcpimF48V6lY8j61XYTgkvIbPi0eohSnD5fANLdGcnh6UpzMrSH6xS5GSAkTlT7FTxs0cbs/Oqy96NATz5
YjI67hNIMglLNCTm0+WJK/AIsd/Je06QJoRx/MLYX5DhPCzzoWnoyCC3q4s7r82RBJzjGPHL5mz6EbgSMSbJd5lDO9xVoZNZo31u/O1oG11prN+OzosnLI69
iKiExAWOUc/5odJQ/UOczhzQ4ztCNoDc6U9DnzWJ4XYqFPYdB1UZHHxd565QI5zUqiLsvky0rMbrz93f5waUiqd6d4m+SXa2lXraBZqQ4NRaeZMUlAqPNshw
ZIGwaVDptptzbPsYn4VpqP5K5QCQjDg626QMz5bCMfwVouaNiW2s8fRQAgBCVxevf7c9QUqk5nZlBRbIEd63e2gxUSZ/YX0M8BzhXBUHVjX11+wPMAhBwrpV
EKEd0hriOxSyOWf1GrqlJ0XigmgVSmSBoUSTp5h+jJzNdrH18pKlwiRttQZLsJXCrleXlQ+Ziy1t1a49z8oePg7e76m+aBl0m6fLR6NLFr9/Lc4FXSWPllKt
tpgCknzZsfso8vBwYcAOaPJNzYmM7+umQW/FOkghHQavJovPOVk1us3jbTxysVOYL7HXL6JlLARai6N/coA+uqlckgVOb+DDemifRgIaGnmd/XzE5+mUbEdQ
hjvLYFO3z9ZEJONLrtwjbLJAwetdfe9QmHTFkt+r9MA2nHm2q4CN58cniz+9FRE1kImNoCC1lWTDR8Bzj0fM9bzHdPmnTdl2ggTnohXlLAQzyRfLDnrXoMCl
8AcKHxBiRJ6bUjcZk1g/sx8lj6C2YLUYQHMbCnI/+g1eMcOjdP85l8nLJrrLk4stKx3+dEibbEhSm8bydyXcfpCz7g9kev59yIfTHEimyKC6Ql1BI+GxxZ1I
Bck6QRddPoI36GXqKbzMCh0zRt/iAYrZ8SoiyKuEaVXtu5MdQ2+xXNziVrXy80vlkmpssSp5KVTW1jaihWxvp4sKiDQwv8Rmt3RR/Y9bViunbC0TR8Aap9Xj
uBBGKkKbemmmwjkfRL10UoTSIuHWEA2hUMmYKDK+/NwDgR4Z1yipGpXynQQm1SZ8GcZ0dcVH/gqzrfM20vnn+fojMoUuMnoefnRbcXw7sOxAB5TG4mX0cmRt
1e1+tGjGZ837Kwk+op5DoTijPSl89uHRDl+Y0DpcyZHJh+rg4yUibp1VZGkFN3o0gjCwqwu8RSJ2MUQIB72EimQ7GIVHApeIR5Si+hweD8rFXj6QHfmBGUee
IAXl5ksABoeZHy3ERwnogh9B340c3GsFJ/l15Uje+T2bnMi619eKDfXVRQF/IBOHsCG/D+9QQHxOkCCgj8dwm+Fs7dHprMFkL3PFSq2sjMQdrR6NZrPRxOwv
8OOjACov+rlGC5sjCYtCPGV3Ya9NhICS4RseKKpd7FzUrn/S5q1qagwzyg+nPBU6Qat+0BaZFoFfVmybMATH6R9zz6HvAYAQVPsg0GGPBxo8/3NYRzoOfBsy
p1JzE0RuYEHqaomU9j4wdzMGMJLC8+lAB0pe+7zAM5c0YOKcSAsiRHrCl6ZlXca/o5uEKZwFbstIk6GHRHHUG89K9du7gb2bcAnqeSqx+supVANZinJY+Q0P
INqb0cSKIYOdePhMzPxPkCZ7NNJmpcUlxpa7fMGcwhtCxEq1Vs066FKprR0j5lfLLlVB6le8gLrUYPQEH6/9FLYAf74BWXxv+oTWGCtrmfposgwGxLLTEmjg
4wpd585iySoOdevS+GK+JFw2HaNOawfJlGpYXSgWKlWUdYQcn1+rzA9Favsvu/OE5BlavRIKw1DxwZ9/0g8xPUgrgsfxXlUy72V7YZkMq4AzDlNAH23VZoix
b5qFOsNNLtYcAeV1vFvuOjLc/Tdb1OuJqz6eYQyjKhXtBrLn7d4nmwv4OJVmTyst/8g5cV76fjtZmn2g2YY1zh58UN5CcteUt7gLL+TaAQu8ilBH990DqlJm
qHsy7OtUEhI+t8hcxkEB1anDg0NP9/F4DJsiAOvlp1CTsMFfUWypg/GG/C5RWagZw7BK8+2dQ3drk/pkHZZ+R4pBywjKSUBo4nNPsm6+sJHE5m19UcAjCMDA
IIyQRPj1D6CGi/v49a0HgIH2/d2wOhdue46vETDbjYwKbmdfNQ1f6b/OdmTvcBXE2E7DaN1a3MUzOo3u/EVnsumXCIVt4Embx7mZ9rnFZ5QcZRpd20FEtkpG
PsO8SC/SbNwqxkBD4xNtXEhOtbVMyk+0mCabcpI4pMKwm2GylBFYjx2+oKnxRjwTQ1oVtqg6RTp41ajBIJJr/eMjIIHjVHjEJgYzM/WL0roSo3TcbTF2TR4E
HrJBzXd0TUIZj5BRBcX4u6upzbpzSbfMYovfjsvZKOwFCvi6enKO9sMP4D7MfOF6pOAgs15NWHd7dTJclJWaMJQDIAQKgXLQvA+HJ5/s/HrbwrUwgBqS8sZC
oJoELNUdy01257ro2IpUq+U1mqlxHr76QHVLkIzt4kB8vmZXIVRpjp/irFGAoG+GjDmgSI5xcOHFXPznL7gECYII2vBFJbsuYBgAR4SVBhkK4NzKVA5ESvWg
obDqk+0SI1AiXkqZ3A2sNj91CBNY95DpF7R2satGDRrQ+uhBk1lxfj95RCTKwtfweqOsVouTjSbW52vhe3H/qR6FlOZ1SaQPOk0xLFLvEiiuSlHp/Wzp7nGi
uJsPW7PcS8X5ecfGeQs9LOZXpx5POrJVFRIVCi7zkc1ITNtRVNOObT3mPWUebNhh9/5Ed415eMP7ZnZhEgkvAHWe/kN5YG9ueu0UQmX2ErN721LCRc9KWIqQ
kaVfeC3icRr1ReqsIdsbWGfmyfPjGioHOt35mnvN3dwxFzxrIvPl2YuTmbJu1buzrjL9cVLVO4MpYTAR5fF6zs6Z4aLTe2wwRsZ7frYHBdYSpmQfn/0HOXj4
rYj70Oh3xboAQfnn9ZiT0vj3fZ6SgDwXVfJ9cIdrocd+53bCUXjCDu2xaTb7pdVViSTJKQNjT7wUehsxZZ7VkEyxk9AMt63248opp1T671e3CX/UDu6qL47/
6sAl7qzcVg7tTHlErxF8mdVEtUWj5XDHyw8K759qCWhDT/dG3LDRWcf2hBwitKdPk7p+d/1YseHUPszldoeLRsmV7TYEtFbT7e7C7KyuuhqccNOo3dfnLq6Z
SFP39YsOoQIR+owbdv2pYpDvKFR9UOYNqJid/QcCqcAIKRxUau6Omf7Yx78FAqQoQ2Vm2De/0wk2oWuGqGcgZNFIJnyOnvAAIYs7sCh+cFGnFg/Cp0rGhDM8
YI7H6WUOSB6m1KDoXSNAGc+ASQoqNKH9qrT5GrGyR6t3wBgQg8HRIxNFdAfJIJoIymjuEw/VSRGD7/kBmCneENQ5h/Q/g8OB/gWyukx+jFfzuwQ6x+qWC3cP
yqAszOUp7Xt92imwBY8lzNvxXpkxJmLgLMwHbaeBoKOuVX04enR3yjZO7jTk1s4TGEiLoweLvkZ4XkhQ8ijHwEMSMcQlLlFF45xzrmbRYsdUVhw6KI6mioHJ
4AuedJxFWBzAIuEAgI7wD5/ZTBteanQvaW1v8gO/qgQe/O+e34+7XuRfTT/7vrIQvlW+taxJvlrPp9ALyEH4WOfNPxlOVCK21hwS13kEpISLtq/Q/gHgXfg5
vJbTQLs1PL+ZOWtpL06jE4RAcLfSOxRkwNdvumdrZenVNeqkMeQR5CcEFopSiAoJhi33IyXAkL+smNjyEZRW2ZG51E741ZV3qF7hxoIHgqLHUz+xbYQxgUt5
b4j+y7qbVbnzm/RitQGFQA5iX8YPHkDC52N3/FO9InVeSrL7pSSrTJzG9YckWC8WYFburW52V/oybnAvwrhQbGK+5O6wYsZH7JjQsEcGPyBSkqt2gzsgpYmf
WQsP+tiLSRKz6ZyvXAk7JzdQM5d7/+comdn5kO69jlmZznBoI+ElVgyfrp21a8gE5wsVFWjN2rm/EhZHgg1TS1qhIV+cRaBAzq71W7Oi9ZHNFdt5RLUlJRXq
gP1OTAGj+iZWB9n6qm85K0ubh0Ru6BO63ByYWk4Ul22zSrDCXDU1R39DQL7bwerdJM+8zsSDkeD49PRGzMykw0FhNVxtCM1VfUrjGJHaYH1jD6H7gOkojMn2
tNfJvGXwNZWSKEDRW/+GcsHAQ2ZCOqF89D38Q59p6NEOAt0BgKRDh0a/hYF3DU5USoL2JGChG/uoLXuf3eLeStuzQFSUu7vwXi/Ay+4Mo272ycA/L73qCt81
Y/sjUoFZMso860OT9rbzOl3pZ1N2T7yu0uDaKRUWhhQG/wa6fOzAUF0JlclhuENjpdE5GRMvBm7pUG5abq9rn9s9aVw5FxJm2SLaoucK8RsftSfoy9c7jXVE
xIUEWaUm8b8R4zybFQU0mgkbyPLY0ubmzwqouEBToxfppth7UOcTP2UaqNezPU1+peh3XY81ehl4wut0/HiegHgaUGcaGIQgaXT2m+kAWgQugtA5WYAgBBqb
SuyKtCBBAhHf0656Rew7MayuiJE9gYMwnqXIYXCyRdMV1QXLxkjgsBfww87chIAEYZRl2HOF42Ht4N3lEjZ4qqB9boQVVguOLkasroTJdbue5bs446i55BqR
AIzLmhP95PfKixJU25CKl9AiuyGqi5mrsrgfZum3b+7or1934ssVDJsBW0ID1hliMfULxYAhBP92fWD8Na5ml8OGw3SOtSqHB1AyUHo424IQfHkaeo9EpLhg
9xdm61xbhA9qsboQs4Pzg56dhDvX74L2b6vCZfFxqnoQ0YXlWn6gwHsEAVShVf7rE24GT9Bue+3u9vqRh2/SnaPVaYCBtuGa1pNZnbdWfNhV27d03OvzJ2Kq
ubCnkyfv17493r+nk52wL7jbm5tZ2hm6VpV9SKbe030ns/U68szZwIpvrRErIk75AsGCtCBWVfiup/tgFfx4AVjDBWFPPry66UN5tYySABsdZIlr5DRKTVlD
REqPXpJnh0ko14XpH8zHbc6vLhw4Qm0b6wwpiNwKDy2sfhnqQHogqeG6rfZUIyT7MZyqrsYBwbLoyoVQSttHuek7Rzd9cRX563ooWKXIlYJsjY7WgglFVIcA
oQhyP9DMbFn1vqhQGUOURE3T5CPyrTZ8M+cbOHikIdmgC7W2hOygb173mJZxaIUGS0Jge9cbjh/G1wWZzc0Nf8atSyh9sMnhSLRP/hNL1AZ4t6kVbv7OFuk1
xayHMMgkk4jXm34ycmcM3UMuzOPFQokz+ld5Ysdh8lIgTJ3FE8TPH4eGkFNo2+ABEsYFn3ui+4TLNDphUHP2QUdUS/GkhfKjJ/FgtOFX4GEk6AyIcBuJetjY
en5BMekUyKbgNevHFMOIo4/xLipCSPqwLFPcwiAsuFpOZan//Dg/LycfXZRZ+qN/QVGYxsVhpXS5tb690+ud9F0Kg6sgxZn0HRWwhinOUfdp7JFL6Q/gRHoV
5rxH1+IO4xAUfviJzqdEoxnqg5eIMZmb8msMm9w7qDBwTByh6Iyx8S1ub1Ux1ew4MVXmPLrQ3DopnQd8wny5f7/nj/x+mx04qAb0keF1l8LI0uBQenr+wPVM
qBnVZq+wwtTY+XIN4AIcjMINmDSEBDaOwqBbrtY1VggsnYYHcCuvRMiB6oal8RKvgyIVwQNh9IEQAg33fDmcuGD/hGavLrbX5gJN2CEyJJWnCRtR6eeFoIkE
GwYAeYyC0kOCg3MtIVj/TreSxNJoszla+raUTzTTqPXQgRaSXSfaRhXv87PT4SzZR6XZbru0nVcEAHGxmvxl3c+ZOm3uWatixr/pO6phgjBCM50bpGF0V9eY
W9wqs4ntWYpK8AAlWkNn46RzHPWZpyQDyvnREkxkm1sjDvNZSloWfs1l2kZsu7gmhpKfs/UoPT60k04koCG+1YHSty2J14E2UQhb9HbPSi3Se/lx/JgTzU+p
w6tEA9QA31gn498njmiEJCY/iO7jaoZIsUmV3YBPu6g5H4OTpfqc1MwM5p/OH7JnQ6qxmIKbgJv2BAYiGsnTjWPvs2RdC4fPQehIJ0A6mHs2YJeWkhf8jX7X
S1vbIeRPDoy+2C8Ue+qJ/nHfxJZJeI2P4xG3GhPWndqNLztnI4S7ArkzlUC/miLFGzKwIfTRgFUnxbtV9SngA+pT4ZShiqM2qmAzgjGXkbNSm06HfHuUk2xs
bqldVy8wgLfc4T4MjBjCghApTeCJTN+bOgo7uOB4ae1nWhXfm3zxE7iLBGpVo/sgCQs+K07p0HXeChFkmbcLW5MgO8Gtj9pc7kcQ8MPGzixSA5V2AYhlcda4
heLlZXLqDcbcjStGwTqXNqifN6IH5w8REllLX8BzkZV4Ri38WupYV/XY2IKGPT13QygA40026NBnfhjFMsrQBSnbCFbczCErWmStucivcajnxQLbGasgTklG
A+DZelG1dmiuyBQeLhDuG9cKlrDv8jV8tIon8SbLutGUjJMdeatKJ403SP8oWj3k0PMD3hbNp/SLj/38rHy0AxZxu9oQQ0Bd2ku13t9ve1hYvNKtJRqrEDpk
KpujTzgTO8nD4nj3nbAib7hYq6pc7Arj+lPQVDsU2MPMFs/oCE8pwxgct1hpVsd4i10QpxsUOhxlnAbq7eQS1Z77E0cMLhDid1BDwZ4j5Uq1Brp/hwJmtnCq
iv97gW25c9A+o/2cNU3TetmehbtMTwZuwlBlWhun/iGS8TsW9ggMAw4lLmadmQGIo4fBCSa8Wb/sOoYMqXoP2AqhW9jW7UvpEEUi9S/NPCdO8LQSwJ4jPWym
7ZjKQI+5mzHzRWLORYJvgeFRO8PR77jPbS/55FhOr2iyYA6LvDsOhITpOlxeZ4exPz7XZEfy4yRvJiL+MNx5h9JBzuCaa1RGLckxS+qUrFZEn6ZMSumr7Qxr
ssn04PEhtd9dumzswDH1QaCNMw6QzNTTO8tB1DLQM+fygA2ZxFhIdYwK9Xl7fYwMrTN3i7QjCyGyDQSWxLo8AyYitmEpCgJxTPHGMbUNPtt4mVcEMwBNY/8B
oL+FFr1GwYrFb78HY1mtsIxwlQK+e1Hr2EZkSKiN/x4sfjuDLHHIR/+6sTVNZBLvoCQaTTeU4SqdXLJm1ndtquxmGaZjiEbAyaGXFec3pVkqG4u1tmNWOa+K
jD8AfVoJaK9Y9dfKEQZjGOlWWf+CpKaJcDZZlHXmByGgwqhvq9jz3HNw5GX2ys0VPCS5dQN2wjzgsmax6t84fSdv9xYM5G1G2G8wLfDS/4hQQWLkp2fvZ5Uq
1QL3QC3hvHoqb7aCm4Th7ivSZvfvSPGwlaqoUG0CR2whJNga6OHpyeKa1hEiEIP1YkIsZbfqQ12YSm24j7Y5577KlTpjsL09CSVV0XebZS9ysYwg6RfW2wKl
BPZhYYa0o79VNOeY/wwpLtXTR4pQSej/KjVhIhiyWE0wDxPuk+1etb69k+56AJaTqzuvT1A7puoBnQ+MAoBU6hKhWhTjHoc1bmtn//i5Mfc9uV0NB6MNQx77
b+z8c5QvQRM2CLZt923btm3jtm3btm2bt23bvm3btrV93/ebmd399iz+mJ0z50z3+VVXV2VGZkY8GRFP/eKUY+LNekkjDeqdPM0tm4N9RdhvfO9emGDt02z0
Z/8KhqBBMpnF9H2hqsm/fU1TGTFgLUvFudq6j0B8H2t0iO8haE+g82rXauG0A4J5dQ0ta8qvaerltnajDc5p9m3IkX5NPygnrV4YIwYlHGRoou1UShny0Ihq
yVhzhZ1am9wjudk4osdraZZ1RO7swDm6psYX5rw/1jAioQRHSwOluas9BDQbsy/IEzKSOgQBdnZU18wG8KHaJsMhluA8kwaPnRt8ULBEblDvcnmQLncE4lDM
4WxsttT1zlMDLa0oTrowGPSSan1XIW9G2R+zuhQUUwExnyVWA6+iucCRba6/b5ib2Mxf3Obt9rqdLCcKbWadI+4/DdKdsOB+vOhrCkKMJdbhXSnHLE5WKDyZ
iGPV3/cXQZLyqGO1kDXn5fa+O9nd5Ap9KqaMYfj96q+Llz+p6NK7hG7vCCooCmVFyKgUId4MkWa16Zhms/wXuLx88fZOcp3dqF1kcGpOPAEFk2gLDz6RGtWM
feiyPjOZjDNTc/KKGVqB0RqUF0Mf1/S5tvP87E7eg+nEhu1Omxpk2ztI/SBGAqNzYU456Z499a5xBqnDiDz0zSEPxH+jEYLk8lM1i7brFhOXorUkOOrAH64v
4fz7QiOtJjd3BneL63u3/12oo8HxvsG+zIngSB4RTj3a1lB+cEaPv0aaXEOtvz1BkLKHmDIXTVPiolJJcfiy28PlO2RZAkesi9lWA6v1kSWuA5/gWwPq7eNq
+pWJ69nlunq6fvbvAb5DShRM2S/qo3w2v1B2CVOQCylnzGnM351DrFxqReD3vxqJ+9jQaOsk5RPUjgTa4a2zSxGbaRqLbYaY7fUUx/MYdfLIHrIgGvO7BB8Q
zmnJ+MWyfs8BctO5zxX3kiRR7sJyA+8hLS23lKpv/N3l//jNxRV/AjsIDYtLQZbtCrxHQMgAiH1bXYHs/5xIk7rxCcW1QjpAijtxt//XrqXfpzeM49oRlfyz
9FTt96Afga1PERpRq/BRE3cTJPfK+SCMsYVJtT1UuXnuE2Nbu1KOH+/BClwWHiguCZtQz6C8Cbaha0uGnKwRZGSc491M7D6nDC1JG7wYhAuPT1+tpW/9uKUG
Ug+Kx5UGUSXVH9g2frfQ/DRXOuchykYnecU0XW6hz8WC8lvZxnlWK3YMX4yH/eIgnrH+csDgrw8skqvgSrETxHYzh8EAvfwA6ezWMSvqQ6nB2yx7oi2bBP68
RO0hZES7PSzWhyWcjlLgJ8fBzzUSC9lOjOB8G929kZ6PnT0eaaYBSzHu2aVd9jujsiVGRDdErZroBaliNYNZ0uLF2Q+zTWs8T89W1JahHdzJvrUh8BtZHdt5
c875DfMZvER4J7Qnrq+DOu2BPPZQPWsh2fXUKW756OVa9xsYAYPGXrSI+CsTL4AJNcKQTRUVKexGCXNrZjoN0/WhLTibYBoR9lqQpKv98cpJ74mUPKTCfBep
SVPe+zV6MlwBep3Uj9+iHH/FsRriCIYZZ5S0Ordq2avyQ07wMdAPEgwZ2eokqZ/ELCJYNkGD5QOHEKVYR66sWjM+d0OR/E4YQgCnpzIA3kX18AGlsu4O9d9o
S9OGzzrLgWYw0gsJS9sD+1fBELT7xauWtCfpfiUZvv+FjOXBybvBt0VondNATg24KfISQaYUJ9TWrFEv8WhH/6YXKeDa9LuczsnSybPMHSZLydItNVYimc0A
3Xj6/O77XHvcj7bdc0IJad+dxnP95XlpcCjdkFmN5/kYvM5YcCNZeOnh1fsSAX7Kg01dWKEgFOO22B8mE+eeV6zgBrAdi5R6MeiyvfyOda6/gRwT1KLKOBwi
4XWbTuwZmg9tKq8U3ovYGc7eVGaTEOeUyefANFPKlSlzyCWJJgtBSf2QV1rpvzHaVn8njpauKaoy66WBmhNowCKb7eFnfELmGe1drCPEYB1UfSGcfAkcWFHO
Yo6SopGvss1nFKH5Jo4PxpK6YMVOl1tgZzYqUbkAiZbOrLR7EyhKi5GUeQOKuvpgm9Jv9BsQUPNLl3kfUVqF15jCCZEvXJQOXrDEfTelpEQowzHuNWXlMsd7
GvyUuQ0ZWSFdt7QRRXZabd9Gf1K8HxCnwqpDQum5GzK9hQuB8hhB8vPrqSrxuaN0X8ErABeUlOPhmRX/+HhEk/CVQqHYlxWlR3SA+vDlAMZwh9sTqrSxO1G9
Dw8j48TfCg/W7hFUSUwSqwTmVzJgaQ2Oph2ETKGEsRSuhAaphEZTKln70PktESmJp3B+PUJ5PYOysvGnBXRPgxT83xrBIa2LT40lt41+FLO5IbX13VybT7h6
1iftnhYLbPXrdmmGBf1rxTVMi7PAaOb9BDlcG63VTi2Tq/aWJTOw7476NfRjPuXdRDVpxPjLSCWc8Zok9PkpydqQQr0FdS1/Ev8O5C89vRC33q3r/PJqtro/
S8LSsAp3Xu1dp6vkS3s6IdprUWGVIkuyrEm70iwMbMlsEgJICCtUYQb4Rbm4XI09j+WMuUkcT21JVBZQ+NW7bI1a4dr1asARmNLWnB0ipn2LgDbRkdRwPGL6
PF8Z+ACd3vDxPt/nV1BJvT03SeOON8UKCrm9f3Q7v3aX+OCv5o69cYD7c53Mer/Q8cKrkVEvmJHdfFZ9qvyAo0SMq8FG2W4cgNdfVltzjR9u4WKa+Scdm16K
4EFgDcPbgaw/sxxHK2fjL5Cd/OUXARo0Soh8YirsSEl3IKiHWNVo3g3j4ivc/XryEm3nC/4OZWmPQ9SBF2HFOzqDyWGZpE/XZfMSj0fM2mtCsUB2U9jPUzCy
YMnmI51EWx2Yg1DhbQcYYDGJWUxg6FNh6s1MJDMiqoISuMB6z0fr3q3kcDjmmBBO2K5bPmB6h8SsUxD9loKcc7zII1U70yc1h7WRHFAJ3CfLXKGzV0tZnQ1F
krkrGvJGLAfXMt6tNhg8g+DtkRL0iXHG7R/isc3ijs5f1Csgwyh8vU20658LbV2X2AMHjnUDm3/2i+U9Dw/nw/ckXZWowbXhDGuMApTrrbnStiQVJry+xYGw
Qj5G13aaJfOAhKwXjeXn9YnBtXbqIxMXZH8bk5sEgRXkhNW/cfPkj+wEsSOy2avy7sAVPAdgsQP1g+6wYm8WqAabHEJtrWdTy53N5eiBs9GQRidyDigVJOQx
7e1ewfJ89EiSj4oHX+4VESOT7XzOfxJb7f11AiIUA3QRU5jcKtJkaqUMGHImTrLjoAOqAS4lvTU4j53iam46sRfxvlnzJwUpY7Uui/EN6S0Ogcd1ScXMh+Iv
0h5hG1wt/9Xyn9hjFcXT6PiNfvSAD60pFNkqXj505NIZ4vV6NZhPXA6cMe2eCHIvHy8D0iLvm5ubcVnsjKghojzwI6ZJgGAqBqSB3Vm4rDUlLJkomgsgqFna
WKKro5H54L4NDh4F99uHSUGV7Oqo4g8nQy5qo9JkQEuKAj/sOfkEgS99K7D01v5C8qci5FVQKQoiMVpmdI+9EHTcET0AtKRnkwRBEdKMLGsIFMUcpzxF4neS
yY0NdFW1om19ypjDEk0rNrVWaO5Ho9FZfPzeEub0LFa7rqEFeQ3ShlFWSFCI0S02de3dKIlf5+F5jYmO0CQ0sY4j2IQ6B3DBCZchWloPtfZ84+pwCURU4kPR
zL8JR1/TlR3aK43OxosfgwI0O0xwBOydiPYz2oOL2bpSTVvCecn/DnHhxfnO7XgvCIxndKhxzJv2LgwBYml4PVYv/W7J63CZJpAFvLogbVZsYYF/9BdGv6BO
sgF8PCuyh9l5Vr/RcF13M9/kfOMvdC4Fbsyl53DuDJABP3dh7aZZx3WpZ8W3OF1T5RntttAQT1OzOX8LueJompnK/hZqAa/f6xyYw6nUBP/f8/3P5oa2NjQM
7PS0djam//uM8f/+/c+MLCxMjP9P73+mp2f4v97//P+Xn3B5WTFYqF9QP6ewEuLCij9/G/99IIB+jvU18cYAAFQEEsICym5rl97mcdgjzkfP9fV/PEvAe2HA
nsegQdyUgIaEUCT6SM01dDLrDZZjkn1WKvDg1B3cDFWbVbsbdTR5jYIJjWxf4tgqm5brdEKXUzoTygKLiCW5BSJCzXDxKRIAwt5/YTPxbGonvz6Jbf5WZ1nk
4dkENogIM/i95Klec3+obNK9L6XB1Y0sNTKnz0nsn6Khf0qPCwRAfoH3JXKHrSscbJQnXSfcVZVGWjCpwqvMMI55X495yNZT4HsHLw+DCCUQDo0BRfGHQWxA
fFNxNK14kgGpPhleNYoDozzhIwr3cKQAWQgJgBQhsDDyBgaMoBUA8IsoCB0R1h9x+y2pDzohiWN4h80uw+EnGJew0TP6tR2KCUZVHzwbZ2p+9YULnJPZCCs7
7qGWa+7Huy/ojueHKQx6do9u2zKAYBz4mvZHvvCJOiFm72tKopdQJFJ/+QZHmY/rRwgYR9nrl39QMKDxfwlEEATchlK0h83knfTTt9q308ukGxHQGksr0UIx
SP8/tBsoL3evNiGvFJzXHSZhCCEOoa5zUMb842GiDjH+qurTPbGtyyAsQTdeWV5BzTI/UVgPqibOz6xqiluEURxVRspHU/sRiExkfJyXozFl1j6+nFLDbRig
TmwgX47hOG7rJYJ3iJeGkf/KXVdQMmiRmxC8u6oLPEItkhS+3j+O3DQlwKHGEBVVLnd7c4BXhAEkcQ9P9Py10ZtcapSRGexR5RVnYEdB9EdCZOGdrorwG2Ao
7ib1GVtldLczSigl6DTBC0sjJKH/KzUPxAAtF6ltnML8HJoilEL0K/pUVbiLygM04XGwJk/nYEaTJZQmhD62AyXngwvO5nPRIQUJpcHOKRzGuNtheySx0mvU
gF4SA/he8A0V/89dhOSdEskrOOXwUfL1mJcVxI7FRHbYXG9Ct4zzKy0VXgyG+3Dwd3EyJV4eRgC7XbcwOqL5zUjQjoJdiD/jGBLP+LYJpdxS88qg3ymq6DBl
zUnhBzCq4cT4ekqBRkqMIJFavK++TamQvT4eZuogRgpGo/PhpZQvoZTY8tF9gOAflRWxf6YgEjUigE3lky537Ebg+GX438YJGJ8vDjd7L5rpPRjSUlXxzp2I
oazIcNHEoNUZequJ+TBRTqBoaXGMebsGsct/h/IYh9WaFV+BGTzi8JIP8LIwYNrdHFSL2cc5CuHeBTm0GCiH42g1Xt+12yAq8bJcuIyhVg9KGThto6LI8yj0
sSMwlMdHFw9GgCb4+BmKvlm0M/xpwuPpkqQEEqUMUFDHr0bqioHRZQkfvQL15v2FhSKHLgsx7hN72vGcBApj3vFDpEukCjJVChM6gCT/aB3bDaW1fCxUfERK
wSDS3CBTeVNSTM5jQL+PsvMz1C78GhNst7qrtnpYxQYkWCT31PtBEQoD3GEq3G8YhYxvvA53CjjtmcPv0q5ufQwss+oPXygCMDM4jADAcAZww+lT65Rcj2Tf
23DEVQ5yLRAlP9Md00XCaWs4Q7fAyDTG3sCw+7jEO5GkMvlXuyFyU2kTDyXa2451XYu4bddwalIGYStxOU6cCOh75uF+XkbacAZmhuaqtzr36pAOnEH0EzWk
wmsDccZJaelRxhDm/RfpkH7JqHLj184p+8jBrGVwhjTHdDUh+Qjs7qql+jzMHPCpyP0am5VQhDgkQf7y3V9/jdNemGNpI7bayZEh6c/nj8t0Sn/vHywgrVgD
oxRR7vMP6h25ZMrJ5i/21SvE4R/pN4noYtsmQRb8GSSnbuSqrVyb2Trf8ExdacdMmY+Wubb2oBdyftj6vPx+9nPdDqzUWsCe8+CXHEOx0X3s9v8upw/irxCq
UI3xemO7WK8Jhr4C8DAXhrSSOwBg7Qz1+fvxyHewX1p2VXtUP7bb78VpNvLnGXbtgwwiR7CL9y14Zjw79UYCHsAi4UCxBwDgya8Z3I+02OMtOh3eF7sKjZoq
qxhuWkdr1dgWBpuRNlOSPPB3486R0yefr/CWHSTeMz7NLxLng0peh8qbZ1128Pgml2i1nqzMSTLu8xApC7zP16VSXjGqFIFzxrgw6cBU1yQHnKHswDeGP/LG
okgbV2qp2lY937i8A7Ug0XMX3922T3TfYFWsGOhPAcH8/FWsb7O5Nb43ZG6iN+rN276x777dRfC4BCOADwHkxXaC48og74oxoExi+oiF+I1cBiOsDOr787g0
qdliubZffcejdfrrJyRhT5dPh72Tk5PXvrJajUPuzyxeS8iJLJYjrJ/DPgsWehoIxSgoEUXXYJCtcwa2KmgfKASVFNJRSS7HCIgMg2dj+E2a/d4XFOTB8W83
IyhQcPcF5Q8UydzFL2WNGpjlQhTPdaX4iG6CS5VQduz1Os1Asdr1fZ6LpMZRegS8LidREpzFcy0i4qYiSbsjlE4RSxduk/fcEIg+dKGrLGpUxSz+4mFZhBJU
Q5PCCP3jTFSHDAMfSermv1+Yfc1CEOw2MdD66oiqHAy6MD2x52lybW5wmzAzZyiCiZO5TaEL66yq+wlFt/uESC1v6eGrujSsF5otATSqMIu1COO9NGpiJcyB
ubm4qppkn3BNeDjbtSAi1dkyj8lPofRM8mbVBIgbVaaOOAiEje/dLX7FGshMaVIcCaovVEVAxRcyoKExKS43QAGBDCmRTAU7qgAFiSs5JPcN3m+MjUW7dj6b
YpfKEstmc3/8FfreaachFBCuXt9qf/yTaduWCpESZ4vjdjgr1o1xB7Vsre1+WLXcsy+WdFfU+Hzhfpd+7au0BseEHH/szrbhNnOYur3jnmOsPsP92ZvDI7fi
kq3uyqUk48PxVoXimE++mVwMk9fQWZtWohmJIMCUa3Ou1PC2QJ1rHihUHp1kWup+xiyXfcQ0//fX7y9pAcm2ChVrrTqD6G3VpcrNOQwsVclXR4jihTVndJbh
FGB8gqWaniIVrFkNcDSeI1gsWucsRMJ6as/9kIkgY4aG78Xaoib9AeMUY+Q+e1FWq9ao48d0LfziNGiZmJYE7rQo9WZJIBlpTG/cco+ZHfVY0cOT0Or6Gk3o
oexrPBvvfefWXyxULDKIQJesVuuvYx2HTaqA8nSdG69LRGZN8jVC51B4DpczWGnqFHQNBUsallVe3lSHh6HERzvl0zy/x+97kCclLW1xLbX+JGUlmd+4mzH5
ZUSp9E3uZpClmo6Y421iJ4kPYDhE3aotctGFZVZvMLTdyflOuh+3m4HY8n0sLdBt18BlF2ZE1VFo0tSZC+0/f0d2OXq+3Pv0ez9tpW9/NK65+olSPsZKo9jE
U209JEkKdiM/bMKXp4/ylkD8nktbwTgPe8+bugDPuPPdSlKjIkgmQVIq+S5OUVXHPrTYhwasRttv+nG/+9PTzm8LlTkZi0oN3It/tu1nB3O3ZJpRH1gIzaI9
um7Be4y3W7PlKk5yuxzXV0p9M38Vyp99uJ4qkK411R7GQxNf/s7s74SIERkTO0jwZyQRBAT4jc2kSVHib8r5+GztWK1dKDcpCKUGlOKH8nYgfcmTaXG92T9f
3cN5cFTpvT71xEW3mwg1F2DcV49Pw1t80KSZ/bw1PmXSNDZScPWrnDbB/CYqZlR4NZsVMA7/iQCTvDtsFoKiO2w6fZ1aubCumdhw0Ryc6YKKtE8/yMtij/bi
MhHbGz4pYZ0WkgGZiWZ8qVkq72F9p0GAwE1URQys2AjK8y/pLALrfrjoTIRUcsEkD6HwcELB40QBFO7FqkQm5h14mgTNm7+06Ca9SlYMI+QZtyfK6JA7wopS
Nh42iaYf5mQtzXUwj7xRb7Henc6K0tE1r28JlsSEV0+yAS0Kim89RNtPAhAi6DQQJulCP8R81Nh9p3Ee/2nwGzgnZE7+F25kcvTqu46try1f9OpfmKryWbue
Z7fjjplZC2hJIYpvvKrmDTEdp557chbRikoVtBaumFo/SQb0iD14e3fbAS1tBNJxm+47NHsxmc+7zyqxp9m7DDUOQlJRs3Sm92i8nK8mWxKrkj42gyPXr9b7
7GNz6b+tIvto0epXA3SyvnexahX1Asfc2Wkp3kB/p8gVS6YKAPYpwVSVmxcIuy6hf58RZJgL/wE+lv2aRLdssa6rUYedyjaNacbjA/DLCkKMSscOLZXNfV+x
XWHToatZA+z1PEW9HjtWc1eu+P1hFdQsxfqLgaiw9JRCTO5+X3Wwnzv35i2JzpqWyq25z3O+BAbpj5BlQo9IKAUQ/kYXcLmmkhp/SXPYLJ1cr/TvUzxnyKkq
226G98VlAEIx+QEw8vOhxV/NMpNXAx2b19xQAIpzJxDqskM5AsKKa9VUQQgpJI5ywUkuoUHGEhP1juc25uoJ4uIUwSSJAhSTtdTm6nPPncp342gu0QWjWEDs
+UlOgTNCmYwPySEU9PHnC37Coqf9O6xrJyQi6QXhLSpkfm1YgUkmAI2TBL5mf7XStvph/IZ/CVybhiwtHuVTF3s/nHwZjjwtWxLh298N9p06KqWQpKcDTCSE
wnW3u8+7IAlSuH5/8Vy6KEEgUif+BCxPcy8DnAbF8c2OZ9Cq5Ebq7dsSbtvtLXTLdbEkxR8v23JtTHg2JDguMI/aO2CMxa0subwmjQamG/OAKxHu2P3X9tmJ
4BA6EkOgC4MqkFdh7HHLmxEAmmAmi+MpuuYbngLHjyub9aPxl196cSM8ns9+he4ndE+HE2eVeN+khuTx43LuZs83ybbx9mkjtTkZtu3d6zHeWsMx5Lbxdbs1
RbaNdn38fhSaOAVoMONhXOCYlKrPOo2hDw0WZNBuSbqEyebp5FuguMneRSy0ZBvAHSBmCgnPDCgnACQBEx4rQdG5y4f+5rVOcrtgAvWqGXR+UoDgKdn2zPWA
P+1bmW2wZcftjA1zHkqQn8pAs1p4gc44ACrWjqPcfTdb/IvPDOjJIZlgTPSQfp81m4YObZgiFNShHx824N1AXeJfAMhWO5fNtbdM352Gn8xLCH5bs3MTKOr1
Qj0qhrPDRgQcAegXu0tCv3g1oA87/mwstafyTLVBns6+rzdsaGldfR+Tho6jxH6sj+XTvW9FbC7hDWhOei++5cRwfOxHlvfjEHehAjK7V0yuL+rjLwYMYBl3
LLc0fCYLFl474e8J4D2+T+YYShvFyxzNrHXbWbGYLhqv83uppCbqOhvY6IBSTA3D4AXfTwA43OLbQ/kIMCxS8jEQlra8tq+/GcOirzXf6TU9CVsdOGTMuQpx
KSuNpOZ9bTceoghOwKmvUQEktaJ3Lc836N3ihrAgCuHAIvTNS7Ha84utIsrltVEhgFLyI4e2lyWLlqdnNGYQEEA9OFll901RyDsIwyDEtz3cJb73jgsWAymD
0JUoSgSXWu99r7IcHnpRc+Xa6Ndd8VfdmJps+pWI1NPoSDyG+WQq94iBAEtR6ZgXPL3w3P7X3JAjIY157uQ9iS7VnzsIN6X91+AA2LyAE/3Di2lqiOCpWn4r
NLzRJtLZff6GesNrY1uTHp9AoEyXxtuX4+wR8lXTo3qRZfsMTJ/vz7ulV3k05wQHSG7Qafk8W64Qul+0vvcMEAGGQqcC5CSq4myV73/z8s8xEIBw0CdGbjzx
CjuqQ4E2SG5SQOxqYSFugGf2En1DGpjsLq5o+L1fnDCoi4av9T8gTte12nvqEkvkP0AFzBcsH8hye2lS94qAmLAlnv5luC7+JeCEb7euNxFyO0Q94HJ9SAIN
9QTtAciSEszsj3+mdgRD8E+wOauhG54oLv8W7yl/SVsjGtoRgExP7yx/AW95UwjeoHk7qOBw+Qho9hJKvWf8NnAIyozax+16Z/zo7xkw/SIbTgXVnwPlfS9S
rIfdqmAFh2ORCFIBR7ftB78aXAXoLH6cgZ/+ekVv5ehY4OAXJnqM132z+wR2vYvqVR/+acLH4zcwsrtyiqMMBshy6ooRQ5tw7JVvC5zbUBuGKCi/fkhF22eE
Y8qtQbu5STf9MW2KDwLK9yV4jf12sDDp+xnVZF74WU3lpqH/G4eLtqQrtFWHqBhdkEIkOGEO8ZoDAS1p+6kXAqCCDH8nsMUJdwt2uTgZ2W5TH9wzgYGk1yjz
fH/+Qsgi6q68fHpAbuW6G6iSgLpSPXwuqu6VakiNHDGQN8gxswyYxDQhZBHeQZvmFkJ8E2ysfte2ksNeqI02CELlnlv5Bm3JByOGIS1W/dWuTtQveq60sumJ
jRS/nnKICtJflswmOiNxPEJUQ0yYAmMGwxj4fqGEWEiLnWDXW0ILRd7BKkem1m/SOSMhAw3cLdJ6uejSb9ZmhrECxi1yP0otBaR10cJkrtx7B50PqXLRIkLZ
iJvJsWsLn7Dqd8dmJYpohg1CRHM7+bxCe9/+mETqmrTWqBa1vleMJc32XsocNbYx4S/GvjEEYV3YTpKzo4hjADi54TiVTCCPnA6Hw7d1m++WpjWIeHb3vb8D
8N+6y5cv/DrV66ud7u9TbN8oiJBS3Y9LOWS43w5IncYjMZnVHV9ijSpz9c8Xq58bDdsRfZpa19lc151e7x3cM8iC3O+TgTXdb8rPOzT6hYcG4tBYWR6LJowT
W+D20Il/yCFuYWbS1wEeqIXCYWRC4vudqkBw1VV3aGB455fIMt6EE2dcoOYfvHsmH6QBthxsfv1+7iUq3lisYJORtbnZH122bW1kYM1PQg9ocTtf0m23Gioi
KbbmymS1nvFrsVpr9HZyaktqVsL6mb0YWKfx/BFOjFKqYkwM7XajuSfdDg1Bq6a/Yj1nRLnnX5M9woAMGLboiDiycogseg0kJWPlAfqenI4NTiGEFu76odH3
lvXlGv+R7FL4lu6uWD9sN+j8TX19Dtct0po2JPzrodTN68sQBwUa2+B0npl7R+kkB8f9HPjLfg1LvgRmJmLzS77f4yBbBU139toeILa7g19eyQhESrBbDazG
fGjD7tLtSMPjAxH4Oc6HQ8jIuR0Tbe5E6iBgVJsedtensXxlMWxjdQaaVh1Cliqxn1c17C1a0L7Sqna5XvZHibkKoTGKm+VInTpwW4pvzIAnJmC2EkJ0j3of
YR7nP2yRPp4zlzU8QUuSUT7AIT2dYxgFDGIq/ZeEX6n5ZPpLpKdFi83RPA1eT/BMo9hVm9WHo2t8Hogb9EDzyNcOWzZX9aEjgduEuvG2x+99eN/MMxZy7632
B/IWOSsVMVD36ZPfmbfB9MaaigyDal4Cv+vG6vGZfoMnYboeeKcu2qjVyDEz7dA8amtaulrtYi5/03CvN247Jnrvu/DmAx2g4XUeFtW76lhs39rYTOd8f+lI
DtQYJSXY3rxazj8c0gsNF7lmZCUicYxLV3uDjqo11+hYg9ki9nc7oHpSnpzk1Dfr/iyWIIWruQtWUIlisfY1hc7yRqdJwiRuLYE+Oci40MJLCuytMZKjHCV4
h4awrdowQUU/+dg3gqeYfhRWcqyR79D7kMfcEcOz8/d4sjHSAe8PmtROX7yLN9FjwHdoAIoedDxQ2wE6D4tVZ1xv0PDTPXjZRzT5nurF0NdLsI7vjz7eGEyf
qGqaXPFQKkQNb9BUf3LVJWDb5u6G2GEr+kAWFtHNa94j3ifCqvod0FGaGxQZjavEmvZtnzRRsZnnacSmPUHy4jJ5hADr6MLIA45uWIeuwqLrQY7+DXF5UnUg
0SvS0AzASLel7LfD93U5PKT9R4BO484tD7PrhRG8qBF+sCC94hK+V/PncFWzYFS/lsrazuse1s9139FqdLHxrG0/e3pLqNGT0byks7WDNIWQ1ibsvaUS7dbX
/hUh5FlibYGhKAUtiaHfkSa/6rrYZHNfTn3/fJ+IPLFY5rXdP8Q/uT43lFKYg8xnWLB4X7y06b78fl/COlzkArjT2djnfUNxXVO+RusEJdmhAZUjUoYAbpSK
WmWEv0GLiPuSXGsG/2En6WU0MPRwNOuz3cciwWOfS4FMipmjqUwukZ38REg5OZ97VFO+Xpj4CcKGcMaThQLfdnnOx1+hnLrfaABqaNExL8Gol9IpSQsEeP3c
897hP2krIZIgRp9m0E2uhvsO+kSCoFq3rigEx0yfMUGSojL7TXYGIZ6AsxGcQGOBaB1XFUCFEFOY2arahdt+RBmulfrT7T54iSyui4Wzif3FyVf6KYrbRPxA
jW7jIyUewHGvv+ra5Sqx24Q/cI109VpZE9B+VcuTWXGRtUhMC7DtJSaO9pG7ToP7009DD0Db/KBsQz8uljGkxkcOgpWKnT1TswSMLW03NOUmeMbCUG5vk2Zq
DhbnA0vdd6r1agbHOePrwBZs7pc11e67Y4lUb6TOw0XVnh7bban4ia0ExlM3z6s2256Pu6tR421oN+j5AMofbPyyP5OSB5yFNdGGfPPFtu2NBO0cutdatn7v
400aVkcRbLepmGcIvYcg4MpeDdDDIyxQsRyGfxoT6piE3Oo3N7or6jKQPRh2t1BSpHDmwLBDlUw8jy7bF+kDZeaEKgYeRPr1h8QfZOhIbfr6VGIo36dYTkJN
xVWCR7KQ4ZeIjvwIUUGEW7b3QoltYFQHEQkD/twqwwKO8ZzBtZIihAkYJy+qf8tKyzb3e3DP8an5n8WQrnms5wezHDnHHZrjEgXXn2zQHzrODwwnF0khyhhI
ksDySfqM3OKH3yv1116DBUvh+u7AlHaHV1AX47limO6+Nmz4keTB0GI8ZnjdTk3XqVPXOCqtX7d23pbLNfJ+9zyUz0vNHuPXN1f+8T04vjhved2hcWqk0HVD
fvyVFggm5hYv7Sl9FgZcNSmWqScuQHEtyZ56RM9KjkmagYON5JhKnkBWFCXzy/weG5hF84LPwvcxfppuS2QEZUbxc+t5yaVLDIe7HkKvLyR6loDacp9Tg9Y9
JJ+FLnF6m8egyzlpZETcnHgBXYZwAEz2hBzLYy6SFXhE02KklPnODgqalE4ZkR8meJuIsS2ksUS062tZV+G6VWuzMVnWgrdQT6rNGjkFzo9rhwk3aGdxzsPA
9hNat3g4zLYqHStvZGWny2K+3em1A2jG+6Qf3hbWPnRMPhvEOIRkKCxogsfA3zh8tfn+b4PHvIfzEOcCKGIegHfft2EvGBuIhdH2t9c+Gy9dSSavm5RCIJEr
F5+1opOUq83HkNYZE0Nm/pgDRwdvMXz1BAlHBwNkvK26AcGoc7765wlsdoerC+1aGVahFAKMHtq8jOm2wPFXaRV4z0yKH02+818bn0Ci4kKEmBSpX51Y1m+Y
K9IoMFTltyEGUhkE/jF7IKRChJUM97TIMGgwdhrQ62D0ntuFe5axcjGxqxMjihUfwUNCNPyqYIZ5tZUcv6o2HZmYSmfaYDyH1PQkCwtuqkbRA+bAriUz7dul
6AmiSamEyZ/vSW0UVjdjufGTRQ5CrbbrjOc3EytoXSxYTJhO5oODLgb4PXm6Zs23fe8G90tl1YVZIbMBWrKlKIbBrhUyE0JA5PYYYyFuqdC1vdYP/gjHoKPr
GWtDlOnZ56wdie7H3IZfy2R9XGyxmTal5IsZ94rpcoq54jOCzOllniilWneYeAm2VYOtEyMQxTyjLTCLowwHl9FomFukNgFsdls8tpL4fobWWPATs5ZiYNfD
izRk3vSzP4dPz+Knsb+rj/7GBKW/LI+12vCaepGsmUcTXOm/KpuefZpE4gYHtLxEFOPU8NQpdbwcHAxdsn2pALalSVUkyDKi9VOMCp7NKrQowv8jgozGgLRj
saVRs91hAutZjY8k6PM4uMXHedOvfkjrDAeUovlUY9v+RqaiDeKiXu6pWvP6Fr5PprUMp+/5Vp1U0C8wwwEyauz8ama40MxTXESSy+V6YVjDV97HQpDCCQ6o
pHNsaMvdVr7UarNKKecOu97t1WjvdqY8leBRi4EaeIXts6x1yI4/pxf3OFUuJPO0tOLs+oLFLhrpcXVLgd62Op5bEnM4x7tkvsnnfNJ+aMmihVDlktWrPxaY
GzftaJwbCkJh8nCc5Yx4aTpBU0UTt5f/vgGh91S10CbDFC4emhmQzPt4rJwVGiyAcclwDP97Ek1BqYKc9A8tCCDhTcOTLkUwF4tCLR5GcEeTwl0WHYy0xZjg
doJiPGJIFwH6gFlBk6n6XLMY47qbSPqdIueYdWfCrI+ke7N2ZPPteG+D2SWHLM/acAWUG3RmNzdIGKiipEA+ivdqVVb7SlVnqLIjAcL1d+nxiuWYajmYU1Ms
IiLFYbVa3RPP9St/Fa8ksWwO+8tJoe4DNxuQ7WrrbX2mzZsEn5/b9xePHI+7rhkTSvX6WvNlyHn1N6KJsbrDzETH9+PrNWmv5sZ59bbz6xNWkqLwwwXTtsfn
o2k7qG3+KJ9gJ4IkBSVK0kSP1oovilWANk4HaG+beRZ7MHIpPU/iVjNXaAB91QayzXvQOu9x23BNUt0tz4x2h8tERpMmTqlOxSKb7SpvMzXoVr3+/iFy4jn2
zzWWZpuuPypYMgEtVpseh/XGyDFMjJztHwWR1WiEPylSStNjQYWoaAqHrPfr3ViVZs2J/od08SD8Ta7wMHuqlKRIPOaMke0uNqHuYxnLPnjhJhiijxV6dQ9U
Tv88Xy9Rh74EO2P0JtBZ7dxkh0rlOgcr5M7qqdI2lycKf3QlZaKXyRP3spgL02GO2YyjNwQ6kVukIm7DE7ccFd0rUXie8sPCosaUrZin456djpg7kZqxdckA
SGIbdRiP6eqFRcS88eRJyqmXFrGagQT5LnpOg2mjxkorYO6ndvfhJgiWXl4gOO5gzRdbFgcwVxANah5rxe/6r/RI16uMFYSLvum33flQvq+j59j2Ko+mL4Wc
2vSJ80lRRHBm0puUIFR/j3M0QuwkfRu7ImeUzOOOZZOLaGSBL9bgMm1hRA2U4B4qsAxCYtq971L1BAy98DWIA83RCmMb8mAPHN9HzI36yAXmToqyeXmZDWe6
r/dSxXlWWLQ8vo6HYe2KZvJDiprCzhjFLevEzO+7uUxspDNuMdEnLDXiNdb1HXWc4OD7v6QQhBvxSLciTiWDIriv/vPBWlGYA5DDFjwD9fQ8gb6O6NU+6D+p
Exo0NXR/gCt2y2X/ZYteOySBHqIM1fX07SNbdM09ZwOawsPM+WS341B7x8iyHNUMIeeMQI1jIjwtmOJeo+IPjar1e5L6jHzJag2bvqUphp5PSiqcTFL1t+h6
GsdX5GO6qh9kUe19DGirGnlbm7VnhRkf7HWOTo5gyT7WhQOEkGwhSE9KML95NWcSlxmFF//JzHarGv9Oii/25noBjdAKLgUmUQgV4/TFHn0dEHfB9mrGQdyd
9yhGQJGgHgqZBHYi5ZeRj9YLgQWsxhmT7QjlqohfEnTWkgUZT++F7BWr6k3oXTNFngQfmUM5rChVkBj45Luv/VLkFsbzDLXt2e0Hm6EgSTxfCWQda3E0CiFH
iZV4XUeSZN0Q9atwjKGIBut+YPm4cR9NvukEiB9yJiC7XSh0u/HEsPRjYb5nnPh6W8g/nsFNdtk0rEpDbRjRWHtMncluvV7oY5hYsg2NwhjHioY6jrxfLunx
9HzKtdeROEWXZ6gvutUtYPWXXNlW3NuA4X2D9Pk0HoVU268d1pfb0c3t9/2gUeFcsUryJgpd6nkYVvKczk6qN5EYSYhJaloukfN+eNyUqaJGyP12hBMErC+q
O5wFtx43QGA0FLcAgUgoiMJ/lQEcpvCMDGMsp/LiFhW7ubN8+ILfzcEbelQVNOd+BOa+wZksQVRndhNW89RkwnN7XXeVs9pYVZPo/YmJV7mcTipthQV/Sjuw
O0lYH5L9WzBE+0C8Y3dodrcZejFlhgCHtf7u3P816QtiFpaCsLmzK8AcJ47kUG2egDSv92U2vXX9DutZ9De2qvTnVond5lub/Lb7mOrhewq5NjJXcyhymIHY
VecXTiFhYoQi8ApVf2HONL6+Tt4lajzo0/QKhY9fxHKTYjwfXNiZRZn7u9NlPt+DKp5Z9aGJmCEq3C8a0NhFIpKuFx4nyogoqhDXcGLymsdCDb1PRc/hn4yM
oYt4PZVQDKLZ2+pEerlWpI2VGgP6Z4lppf4CmQwuh8Nx41uIz8Xpe/LBfGKkxbSZ+vwkvotp3vSzSgkOz4cIcEtQ2Onk7zkvSKDiVZ8Q34KkCJ+m+9nffDzK
Q8bC+XQep5NQ4a7KnCDb7Lt1jqrCv/PZZmdGgc9FMj3yEQ94XAoW7znS14wFhyYuHxTjIvxpwutVsOmYkr/F3He3ejVlszkfmt55bblY6P99RbgB4hZ5v6Tp
GYPHh18Me3Nx4QTWeZis6nK9jefXwpx5rLhDk/I4OQ9/4f4KuW28bZVzDthJ0hTDwuoGGHTr1Rg+xzESQGwRhq2FTRezYI7nV7yYQYAAGQ9ua95k8tGrjbdD
xUTMkmn6yZ9u1QqGCMjEZDopVyESgz7D8VaYVCDIFHALhNU3KvXxpKD/mv888ORXiy8lDt0nG5yF5UGNMinuvVG7lfNrwIrFkWg2mvsIROdzJ0qvwE4qtV9Q
mYp5/oXgl6kW3QZj2DW2rm2gSZLYwAjfzo4fpgWjl4VGxcMb8/dUmkqOzN6PM4FQApDztEFJbPoXghpt0lo5POp847mPoSnEDKmpDR5MeaxVWmSkVwRrVbBE
U2zrz2fYSk2aNIgJAgd4VNabtjc9NrOp2CwPoerXxt/n4omqTQTq3qt6foTBDIDIKI0uUJeEkbagiyNRjoorIe+Jd3y+LCxUN1kmrxNcfl60T/g4OMxnVplP
eREEttCrJbSWLWE4n1Vyg0FLcbvcvczKelJPStGzuomKfc6ZmFsIonrVT36U/5oIq+32ehg9jB4eFhXyzLnbUNDXZWENLx6Ap77XAlSb42Vnuj8sFBPzQpZy
5RwvFlJZJE0oh1wgg7ZF9yVQ/Bul4lv/PAVvu1VvuOqwCxwxRRQEZ0unRk9B7feUxfMe3PI0Y2GcuPPntpaHqpjeFpS0NVm5QAgJpQx7DMhxPwgBw5lgmuJa
7rnbfj7iNnt//9zyUYGA1u0Ejf7vwptdx+PD6XzHTJZJHmmQLD83JlYWkmR6KWuhIOH2NGJVDgeA5My1yi8ewZyEOaysI4tIckM0P0w4ROBY6WyPj4eFMmMW
aokQfvUkseFfZBS/VZ5IkmdC6wiN4z9gJsltRSmmuAmpI1zqmViJxPJ228Dgowm1LZkUzKY1y7vPpUIaJSOEj2bTSDBvmHPnsnfzSpSNsMMwuq29hCEI5ybL
N5spz8kTW+aaWBMhhges4eEuaVLgBf25tTwdMu8/Zhj3Oolu2UQoJIUOX5dYGEziD+PDRLLuUZMP4btRAGOW7b5ViLPB7ch/y2dUBPqprq676KndgElqMGOw
/NAKj4zAAO0P9tnyhKTZmxS3JJlVEZjGzDWfGOQmWO0oGMMr1JDLe4e7EeR2m0MxG/Qe/UhET2Ml4N8Y7sNZa/pIrwQ0sBkZD6cK8cesMhLkT7dwKlFuqXMr
KtkFbIwq7iIkr0JNGJR4nRhhhk8OGCHpnvOmDUGMl640lZ0AnYZmBvIUht3qjsDD+Ad4cRjkTqtKLwQGRbaO/sbK9BUSJosETFRSC6KQojrYBiiMDp1CGfb4
5J7/arOKMBSFPUFL9gQVV07bNMflj7h7koR1a3ReCREK42ZfIvom+MQZYNDmnBSF3pb+djlSIBn1rsoxmVgU7i0u7QyRm2QZ4lXOqT4ofAFGEERucoS/jTbe
RupfpuQVGZBLj7+f/ZGHE45CGl4A04D0qu4ey3W7LkAAToBJl+1LKdTPt/U+rlW1L5hQNJg8IiZBosY2WTSmlGOgRWKIwOTYmGITMI/bfomwuBPz7Py5Ri4p
E6bSmZ4UkNBb308dhG1IusGi7h5iHx+mr8c8dId1KFZzN0+ITHRYX4rNbGDjJmVs3p/ln74mEBVhj15+49Jq4PQc8UHjkeR7xX3QF6HvtAp+bJSB5kCUZH+V
mD8mT6jqjrhvNzTaOcuuThv/MzDlnalaCC2YgCIq2SY2HNT4lfBWslzg0fHnSSkGCXL7WXVyEAbPVdVaF7K5/iAE6z7D1YIBNcwx73DShA0mbLAQaqB7OQtS
sIhobX8/JfOnMXYlhpoFbJGrxzkpbnyIAAcGw7Tr6ztNyJgxnrEWGWJjvLalSdeAuMLPIXx0kJhkjveZIFLAOKrOqvgOS3dW7BWcIuS6Ht61Igat78vEX5/d
oHVWrJWxJOiTjzJKLUBQWK5B6gzEWEtTmEOaoWDSCZgouPAJ+19Xvn9di+oHX5w6AaCQGu7R0JmMq+8+hN1fDPIuUINE8L93BjGmwfykRtztUSY5wDpyLTn2
EzAGkApBQhc++gR/YZJPqZncyIXiJ+2g/gCaMidD0k3qPtH3xEA+PJgZLyq3cyqNdJ4aBLi4zYHoR4nk7kP4h3jtGOx0isgpgxg6Fv1zdU7UMuKpgycughbM
7xjR9KKeUvr62xjgpGCBg4QIhvGNw68JcBz4DGbm0/pZjg+1gBiqolEX/g6tBlnXd89SMBwzH8bUMId2Q+zbh9epGEP6Ad5yYdOlkCPBxeb9gWiBR6l/owOC
TgCPk2d0o/Cla3sFDeCGzqfkEwWqxJeGHTEswGhEAQt3UUVfo2tOcj8CkQe2q7kzi3Bz74NHZ/+VobUSD9cOxhmYu3QTiwrkExPBcc0Es1tgA1EFdD7H188Y
pEnOkL2+U4rGUU1ADurDKd1FK2HAAU+xx1/LUWCPURMpQS3FQevBpqP7Y1ildRgPpin57FO9kX/3DuolKCOFK9fbSm49Q2dE1kseCqEDB0ctyGit9o/x8TOA
dW2PGwS7aSENyL98AxIyoQ452kmS/auolRCRFa4W1Av4P0f97/9S/83B+H9Y/Tc9Myvr/1T/zcjwf9V//x9U/9377/Of+u/N7nd5AAD8z/+l/ts9iVjM/fg6
MmxyvPLsPc2TORVMIkxkyR+xEi6OP2/XDQPreuDGbaW/trd/beIW7cNqiXWpn9fKysV4ayCSv7bWshODph/IiYgBaURcHII4WnTZDC766KRjejLM9nt0krO9
wuNPuymj5mXYcs3R8jzqPAuirs/tkOsHrwaXE8FFrWG5EKAwAPAsFXVtniW/X97Bu3jCz6kngmVeCDsDyZyxP6g2QAA/sQBKOCq1GWCtHgM/voiw3mDNLDxN
GbABvYLDkeZfoLA+hNtdY7yyZj9kbWVdEui/Rjfyn2jD+EBicjmgzno1GmQdwbMhu6mapiE4S/BGAik++PU6sNApB+CEixaCmg3uuHodENmAfivwRqlFyPj/
zhHzDOgI11Hr8lwR3Auqcpr1yn3qT9BE9ZpdoaBTHKELB3ub8zB7afsNAIQb3Q+QVo7LkfVICTt+XQIyhYGI7DLIGmCjMQeeIJmoFtLgE/pNY7QtvO1fqt0h
uEBeqKlQR2ngRLqs1IHAGnnPolHDrqilRQfrq9fRi0xBG498CDwtbWESY4bXxuSJ+OGQ1flbETvbx40mgkIDMqDYF5aEntl7QP9V3huw3xkJePU7a6GXVZkM
MNFDvR2z0W+0foDKRN7EtEtca65ggKf3T+oapIMapRU05Zew7sRxoX5FE5U5GwGCbgefrajXWAsoZqRaqGBMOGBknuOmrt058As7mZxdXgvsnN8B6wjAuUQX
ow6LWZ39Bdlg+nuES80Jmkhyz0BPtiAUTTjv6hUfeg2AsPHN/8z+N7Rf2doYrSCZX1p2YCYHUlVoE+hgpLFqIU4YmtgCJtK+0FSACcCPcgUm49PwK0FMpAgR
ENWJmoD1/Djgpo17dBn6FqDsw6EBypYQQCat6PxwqoOFYwKzoAGGjXwlplLyKwVWyEFTqSAE65wbVprDP7yo5VyY4Q1blRnl8OhnsIMqRp/Vzyct91X5mXUk
c9JRTbPTPWd6HGk9gzGuGnzKRbJcTQxYP2a9F+m+C30+JH6diBEKpYMyT/9aR21wZN7UmAeSVsxIVz9+VH1b9hGOOnKHg4BNs+Z1eEcOhJCUx3txq3sY64Hz
cSvFOAlkjUpig3NOz28YcSGggkwIOI44S6ab+B7wBQWh/AXSmoBNRY2DIg+wwIxxQ6wn6fsSfrOVq5SPsC6kLo6QzfMUMplDNmCnvJvpS6fbGB/5S1A+5yEe
837jnqpXUMtdCKLNJ1tteYYkhHWB7HE/NKLnGRAEMGhU0JSJ/0/xsmSEP5D4WAPTNNcW5czmaCJpQs4d23fxxxCWfHmvzuCadt+O59f79mWPNzo66Iy5+5Wo
6XJyH1uPkBBwpfNZPi7hH1XjhWcWGgT0YZ0XRfpAFtSsNe3nVN5P9/HDvAOv0Dac2TSalK8724OQx6vD4/sowKD2m+IfAfMHY1K24OU66EsOsFKQCMyJqYV1
iBgR40IWLZuwhjvHlVlO2Dpwwws2HVwmy7Dhw6Kj93qt8QPZNioGJj74AJUoDjbYi4s7kqiK/JnJB82WXkYmDTcjNGh9H4au6fPrHQH4oKkTfyWU5ycEygfZ
ZNRf/QuWCKPBiErxmOlnmCZU4rZlLXGE1ycnJTmEaa6m8MsYmBDT1CEIih2hSulM2poFLeoS2LXjSLjEGlgvNnH6T8b/VvMd8mgcDqcJ6u903utcvn/iT05m
uZ30cQXmacgdLnButN33V63r9FsBeHhd5wCD4/4eD0cZYyx9bsdWr3dkrihkdgRMQFPqMssO+91swr6ALy8rAJDBFRGDD0IQSoDY5yywUOzqJx4k4D6Rkpp1
v6eqTClCuFZ/uFEolut9F6574OBuYhhlj33NNt1TUGPLvsCyfOtVc73T1zX7ROf4psgh/EsOsjjtcm5QOdfGmZd/cENIsAofZBjF0kFbIOa17OxmB8Yi5E0b
w4aIR+PeSj0qNiJef8Hi7eYeAuiMyolIKD4gURFMoEmlAokhPkmQtaM2CAHgz2ICQ0g0oAAEJ8m8p8OgvNQWjcL4BxSKyH7box3Ppx8/bGF8RwJutcXsNYzP
hcG3DNehWo5l+9O5oePyZflWWy6UzQQkCcQigHfwB/jWZfeTIgPndNOfrY6aj2Rb0A5fyWAvLH/NwQhZUTJtkcH7qEwlli5w2MHZ+9HySz1tEwPYJP/HNSu5
3IcDqCiMyWifw+gtEk3p8vF8gpFbWj4i19Ojcr7uppdo3XCfmt1peGYwqE/fd/PjZFN9NOyAu+77iNQ/qT2NL6a+qp/H187loTry6d8S+ipn9u6zo8REFmll
pViNRzXZWp9JAV/fD5ltUs0nho7YoIHM907JQEwv6KlcptEFSAv37W2Kt9vPNs/JprezfsBgAFPcFYj437fwoziabYrazjHjJVzyf1DYiTV82YqBzXSGJveo
lJgMvPs8p1iVKvsRYSmUA6jyMW67KpozJSEE8AURIm4VnutV09RDFKNVPBQL/gzV7mt9SSpXVFBuhyU8Srcdak3Gj6ZrDUCYFZnQdnNiW3BcTCDirU0uY4MA
LRz5B82GqocamMnDwArSIcgDpR0OO1dQ/0W71jNCLnIPUlBET4nHKuOCRamSHa1Mzyqq+tvZsuA0wfeHBUsozllMoAHGnqb3z7haIWkyf3mHP+O5Wiu9fXci
AMNhES87zgWPQHcG3oleLcNiLjYhKgMug9YINm9BrlsGN7UXE0ww/AeSZCUryUJ9UfkdVdigT4zuPBA/sJN9xO+Hje0vmMkDiiCwNX6sINEoNEo+tz8OE/ML
qZE8EYJ2TSpfoTVMgQ5IGiO6+SX26h336H2xV8VePk2b/RkpzFNVwlpYuTKSTsvHYfpnrhMtPDyvdettvyIQdWHeDVZKBWoc3pUS8bq6DvFYQ96g+jafUb/3
OKt/m8nPxRUJSADXuywPDPF921pHUKmua1M7l7y1a2Ykvq+ag8/6z0fChPtrnYboLl3xHGg3yVjjMToKXJKF/nG9NJ1KSqTpFjAsq5H/XIrezQHfnNClbc7q
G1J86RXqu+Kh/1XtebYAb6huv2Msa+tSPjTd+eBSS/Ir14ccGMRgT4fZX//XaPCM9JTP7vGsRSIhZSuxCNYMI9Mj6qR/4OH3K8oKAAgJxbUQ56aU3MF+2Bx9
mFl+jxrE2ORkSLoIkaK9RclzicteJkIp1njaiHLu3c7W53bGmNIBV3SpiqOY4wpGK627DtEvW+nUZiYmKQIy0pggfZrUe8A/yhHz8yNBcQr25PEQAWeDg/Ey
mTooIf6KV+H7oU1LCuw8Gbwc7sQwKYzeFISD92FHcSYdpaJagYlZo/Nw/HkkVcm7uIMxHJSZZ+rN6cn7uJyNz+9svhSpE0zytFOycniq41W+ZoaTsdevT39v
NIBg7g8GHeNFy+X43Oyup34aHh/O7j8Uu+URnerL2oKf19WaRCacrXu+CQzgdTngdO4Nhg8Mp520xiuyTFQjFKhQ4fE+gPQKExcz0RlIEpOSpvB2sQGT3yKW
tgfaM+dk/hk0AOS6xPcwwNioFSeniNWVQCpO6hAfp4h30m4TFzxjLHVVZhdk3ubMzGgtbQl8FDYTeTRTOBMWUYZWoBYAssorWmvrUqkShKvO2lCxydxYeYKN
/HaSmF8Xj00qUzmMnA4CrvVPSqNSpPG79k+f2xQgLaBe5Qjip9khg/tr6QtM3DrYtt3d7nJ8tVP6rDQdjGMN2q7iTNs96nl+3jqKDwjocwdgQQBlYL60dZct
u/rbGOMoa4KvE/x6A1QEgh84+Ovb3vqxgw8GbzOUvrFY/54ORLLc0eVo64Pz142CMXl/5RHeRmCWVIlNwEeF/jFAoBc8PJ+NzUf8yyeVHbPwb8W+5+17tKDm
Vc1QMR3/SP7kfBbR5LYv1q9F3jO6XjtSEUT153G9kOv7ba0ZrJHTP76BEqIyjkPMj7q1hrht0EIQ5OEKxj4vUl8fqhTXbMVzpvEDLn1rLciITEoJypmUCEAC
vZLh8D2BPs+UMOT0eVWVThizxdakB77tQ167WCghF+xGZw+05tf4iLPBlr50ntMAhvKU+50NJ3PQtd5MIWA0Quqe228LzDkeKddfoD5t6O54goOQiqvZL+rQ
8g+5sYOHKyDiepsQYOAaIKNzZ8NN/GBKTOyMgCZR8IG1SOO9yCUeRsIQM3oUZVq7WjFfO1Vu88aN5jhB9aq1T6SFkK+9jq2nNt2nYsrl9dfxrHmTaR/h/OhV
nmIpPpwU8n/0zkm13gXa7cAF8QGo25SPSdftAMA/GshuyJb1vwkOuiYT9gkl2s0uuZgM/8RSArBFzafyBdMUps3Zq+ehPCEt+Qw0hjuqhhA/5e5YfkHD4YlN
h38nKJKpASKF1B+w+MycgoubUd2MPRusk8uaiQvwMvTOJ19Fin3/dk5FCcQFoGUiZWmO3ku8LoT34YygHHxloLjS24wXX2VHCu7VitdxZKD1hSyBKcoDAn3m
U3l7r7m7RVbxW4P+u5L27e/KhZ4zJOJPIZTaBZLaA+P6kfR2N6WwyOwvWT9Z8LWk9f3UGNAaxs9E24UA9TcEitLrYnUV/hNSTjrBVGJ8Db7reeymzht42Vcn
uy098ldMrzH6ztJ7QlDejw+iZUp/HPfTP9DSYUPrgHUs83k34fUJGB5BAFFRWePigQLldel8m9lW9X3TQcH8pcYmytEia5/qMw+TnH4fhxkjuBUajoGoR1q6
ww4xkKzUKEJM6AvEtOawsNjQWyC9pMTVNQUhxB7DweAPgA8IjOLF/if4iMuaT174LI52hp39LpgOYqeyyIPPpHpRcrYbigCbrEWPLZA+Krl4v/UeaT+Vw5vB
9u8HM1EEWuJZlBQF46LpYLw4yJFo9HBEJzNVscsFO1/uNbCZydNgwzueuQquRqihYSarFTeyHqvXTq/hj3MrUg4nVD96wIWG5jAvjEriQCo04y68hSoC/NW/
UTgghoRBj626mCGSrIICz0Ba0sG0URxChLRocZrlON3zUN8SrE/DGWnTdRgCPMN71s7boM8qyVHz0WKLibVdNJDh0Ol83rLtMaF6juI6kd6dlMde3GR/DzDi
k3eANozt65khoA36pPE1OM8CEVeqxpQKHO+6M/6E4gowM+UP4s4RRKD65+CwvZIyKk3Ju4cOxvJwDhsiZ/vYM9goMHxV/LS9Wpdyun6WEYKbjq6Ym2Q+VWUz
q6i5tDEQEb+AU8l7bjouHu4kuIAaiiSgwv85BOe1JbtwGmNHUa3tWu/WEj5zwFHZTsMoDMCwFY1dVSfFc97yYFhGizb4mU/5del58l6M4tr19D12HjUI30Iz
eBAAmgBGDaJO3p3a0aMGJnPBKau4JTmejDMyafAoxXHT/VaIyemy4u3rxouenR4hqeMh6mN9Ot3reqrpPbZxFCGwadp3j+/tuvMXTBBAX9uL1XO06rT3RU2/
Lu9cF0yXnodZXtsF+2IVihmJpjh4XnHN5dglbk4VajVHzbU3enp5RHq1HceOwRQ23R8msJDv9/PBtNjewe+UJG7Vh60vle/nmiPzKaYQqkmSATLBNvPK6xpe
iQEhCBXVfha2jlvFTUmgcBiIK7QXGrmjD71fT3e2fKkTLAgCUBAB+OwJZBVnlQrfj1zSdSEnPUghzMxx71XaWgcvU8IIQDF75jQz2K41rUETh78Ta5fGaZJJ
+3BIplQypLCULpvnWAZM8g7XArS20bO17uewIOSPo0iunH8SsDqFNhNswKlUJKBei+OnxSWpiDCNF7p5I6liND758VWABaEtSAGn6Q2rFEoTCMDVfEDNpM/W
tZOxjEAF8+dxhNGybeT2olYm6eq/MzOnA46NN8PTAAi8DjBAsBEdhSOP8YV27t3FkwDxPh9ji8l2MtDtbaVr1xIL73CL+4wUfq3Iiqmc4hI55Og9bwjucGn7
RZQDEMywHk26eFS+trnkxLDwSXvlp2d8X3zjSvOZsAFxYEU+F+KPSx0q6zTUOjKSjuDnjInazN2efHGszHFUWze193t13ZbTYmbszAj4qsGhJqTfLypM6tZa
+00lX93jLTZJXC2e151QgHtLGhz6cDOT3mcN3DwNZ+xI65QFCwW3qyisSjWdNgfj5d9epo8j4J9s18qmMGkGau+vu3NsPqi8TDzb8RBx+yg1n1439+AOqtqk
rNZ7ihReN7tnLb558NhqxnPzkkxD5uis9/1mXpT4+Q/nQ/Hk/BzqX0+Gh1jPCaUr9KlAd4uCp+EXZg6baz0bKu9fOEkTfWa0qmOOngk5ZS7TGMgMbnQ71wR+
BTpcw2nBF7yzTqwhqcxdqhH4oiqzbtWup/iSc1OKAGYNJWSlGvn5WijSJBLMF3153neWKAvYJ8Bi1oTZ7Od/1vHBwsq0cpTGo/tPicu0KEjx0sLFzzWqVHAx
sKML8kdicP5qSJUfyTx75nY3yoI/yhLcypYArDlRVzbolADUFoGQT8mQQHkp7peHn1eHbg9ZabE9P8zDA998+gAwNZDFcD8n7R8gzUkjhvR1ddhaTY+EIQ0S
bkkvT/HcTw5MlpU6OvF5U+SctHOkH8EhLVYwGqCm3ZTkuMTZJVWZJQqe38yK+c6xElHv/ebx+diJJ5IrpCCqNH+ngBkYwdW8e9BhkZf6RpR80ZCjEscYz2CW
tyjhci4Q05EgoCQcP7yLPCiiPGSPWacgc06fl9sCbTYGpPjUVGuMjqg3W0KmytMQT6aE9sOEG1yzXwAib3JIOGtL77Tzt7vnthlgtVVbemguii4DNdjUYJ/V
BlSuVsyLdyzgJhIlBVGCVrSQ49ILSVKumt3dpxYA+HPjc/7YdP3Vy+2bdYd7YUb1d57JYLP1OWU5HwpBTRCbl/YPy5PjX85FHGkjUQWsepiiuetUCYnjavD+
7TYQRbvgw5ho72Xv5rtD2xNTuEpF1am7kDiHc9Jvnuu4dTa7dAIQC3lXHn5Jk8FrQYCTRaztbaegYklEaMI/S5LL3tSdHyLM+fkg7iCQTOqBS6tzW5XspkzA
ihH66L+09INCxIraLW2/AnMN6a44sOnUPhVd1gS01NJ+90ytEN7z3jfNLcVmMIWYjdvN+vHnWI6hrmkaNXB6lLmpRXwmbpl2L11ISXFFABLyX2G4qWMrRY92
K4FVJ4yULFzppjc0p10S2YFC6qPKifEcQE1DHwSv3SvvFuomvcf2ziAyGdcF3rbUrL58Vca6CCT/wkbtvEXdRUUP0lzKTOucqk9gwdkDwSCSNG765nB+B56e
es5Hqz8eFpFaNWaftWTr5mMo2zfBOQVGEqRPNT0Cosje9eFYMeVAWi/Ds35YsGJnOTbbh0WJwl8iJU2bMNnnB0H9bUuWDTcnSw6IHxbFIMJ6XKnrOXQzKst2
zDQ4vuukwbCUBij5afi+pHyVluFm5TIdGidMOk0/pbdfwIdqLLOKRk9VEGu19RZyyyJZnpxs235nE4CO9Dmd0bTN5fIgBQ4fNBnBSAs/o+I36odD8OXwno4e
FeWAESTQy6CZgWOdjAAdR+gx8Qab6biVy9M2A1DQ156UDmCcqEwK0ZD/NZpS9dM8SEAGSBICIpkYdnW2WqQTchUDBwQ9Jurj/eyoZ+tbukcxpKGgLSqgHDZh
sIT9/BREAUdyKO3+7c01uoZBnzxMPKw87y6ZKJZbO7sJxtXaUq75+G27y2Ykbh/SUBrj6peu43k4cmxKRDcC6SZO5Tm2iIwzj/P0CYofPlSU++NoWBIjjBDF
oLK898gW3nUOxxl0cPI8kxVJMW+qjNv6g+P3eaUUeHJFtIJkl4fRwW6bOoVRlnF8mjCFHzueeKMOy5wl5oxd8MqB++xsdVD77qvYVTZHM0Uq/GqE7DuD5NVV
uqGu71c4vDXvTBqUn0zOMVSfXjy3Xbm/OGKZNLlGYZ6abBgvRR81v55PAfcxNCLjOaqwvVjkQ6XVl/u6Vc4Pb+TiJnj6fdRLqtHoQ+EYPkPtHbHEnk2UaMMT
L/YnXCHL/fB3VIh+VZPlVeekKg7ILqG2YypHl2OV8X4CQQJQhxnJ/PVSobCLs77aaRXF5OhoyFH3psT+c6utK+1xjfr6yTpOiEDFuPrSQzUfSXiJciPMWX8Y
o6Lv/WH5utd0mTGDWJfYpMSkbPzKBTZf62aOlkBVu/F5W6r2UwcxRB5+2ZbP+nIsrveS/YZHxj1J6tdTiQwd1AA/hev2vqfL9VeMouyDFq3pGxLlPuRlxJDS
qkDy7rVobDRkMX9xhAMJ71mSoG4+UVMF8R8M7SXONSSRAro/baeyfo2zAwPnSfspkkzCN5/+fX23RGI5MXQAldrLeJjqqlUqUZDp7k5WgUn11VupTF2mHqlH
pfTOInHJZO3HGP4IaTlDMTStb5QXGwGrhC7fMK4bwAWsg6EBZpwwLm7eqrFWa6ePU2d2z5OzXCWxCKMk+u3vi5NgO2HnHJRL6n8BZKlEhAPComZLXTyuUQRW
g7QLguobNXEe3nxRgRoc3ZbXb8Jj7/5mqB3VvAJvOJPx3pWyM4Aum58QAGbABrpG274PptyHaPG9ySxX8r1XjwnhuXvMhNeeJXCLdH/rmInKfj6YAEZsup+2
cCLYq2MsfksDy9/xOLs6TE0bLCe/XDRhnJHxQPKA/vyGqmpHn/MCrw6+EIWbONdaGu2bunZ6ibdzlp3VlgxkLPVVDE+32rzbjksTiZWG51PrjJu5J0r2oABA
EB6R7R84FgF51PtG+R/vDlwDQrQDleMbf6DiDgyl7v9R1a8OCyNZpvcU9HH7XAVohCSBlEDxDm66GxrAqv61RV8K3BbBjlQebpxYFt594xT4khGwQMGayc+2
XG3hB3tud6SSF+B+CRDWGxQ5Hbh0q6iyamV3b+rxqUcjTk2s1F1G/0cVU0h93qXkTcRZzACMFcF5FT0QgPXG4Ya7tzG1TZD3qVKszT0HISdOz4YqF7Qco4JS
V5g5yszo75XEZCmZJEXO+sLnFTGFv6S+ARSyEoY6MJSGcZhAEHAo8gyCWnwahCWyvvXgYxgsjV08dllKmBlLOb7FgkSxV2Sso4MBndOaevxmHRX9gLPdC4RN
O2gBnoCfh3nFEgJHUsxuiebuux4wmBYB3LIkmww2yhwsjFgsNHCGOoQCFCWbDO5NqqRhreLpGHnJeP4BvxSkMEGSMHiJFUB4EW1R5F94KHevq0i3F97WcwE4
fnzIVfi7m/KZu26yXU8GuTh9WvHHNqEeH7cjd7Zj5LET9fg5AgK+pu8+70PM3CJ1bbG0PDeJ8kN5rik/fACSDLVCisf6fhsv/El5KEeRznO+nditUCq6kTeG
pAq3AwItX2DfZ9ZfJ5HRJy+jgWlMux1PXy+xrN0v4/mP5zg1Vv1iR7Javge317LY2HHVOqjLbhYsBceIzEWAGdjh5Q2OTqYATRsHjmk5fSPf2OdLBl4gyb/g
cAVZ8vy7X23MgJ/EZc939mc2eqZvR7K1htICmwwW0wBPMR4GmVHrqp0OdPRZrbsmS408anJOPNwxiqemZ+2IFzRtc1z+Wk5FMchDDQilZQ8cEIvjH/dPsKiN
Ho3FEf5SuaqEIx2gRDwUd5N0cfeP/aVgXoVDVuosLhyzfyba6E/kIQTQpsX77yl0L31IcN6hnG4EEWIQWv+LUzPjEv9CUYCiNfb2uQQS5rRkf7w9sw/iVvuo
nYowXDn5fJnnM3yDgqzN95cuLGzN7ScvABMTWQ7Xh1F2oSwEIkgyuK/9yJI1nT4rAE+3K3wDQUK8aHgpfPS7D19Zy6mUPTFr/R/yw+HbCMbR8pG7OScPBG5Z
LaKuZc1IA/ujnI5vijVsE5Xx/EEmTPuFy3XX7/3Y63CDYkEICqwxjNsHz6/ruRK6pm0oxZlyMSousYwSJy4iM5HX56A4GW0Q8/xiRbIyoY7GBWLo+FTWrkwA
qy6NwCPdcyWgJOLFRPG0AuS30nnoAvi8dCHW+DFCCRhJMhCQ2QhIFuZrCrqvfVnWB8aSlqqLfASMJDhxjFoQINYQ9Xhxq/Gkf3S9QAE916Ci/KQNckUanEBp
Uui1ZHYKiblUaGVW4HnyVN5/i7udo92WYdYJAWwy4Eh7RNECDQ1cyZBNGbtcDlI4vbMnJ5OkFqQOkhZX6znYmm5958VZaMSHpRsDxsrpo2f9qz4VvtoYWRzB
vtHv1qCkM1CBUd4kRhjsOHiDiaerQll931PUMu3G2tK1095pXil5Va/t4rvCmr6BaBCuZluJg5WAKShJbKKYZ37enaCwvbYRJzzJWbaRmBLz0zeH6yHfeh0U
cgqM86aYs8V2QVIanINRAxyAGHLgowcerxrjEtq8V12bn5FYVQ8MSpGXneu++HOm03LeZNteD4YJC7m6PipSSRVXThHiZ4cG1OBx3/zdkBaQHJhiyI8aQ51z
EhqSXeel8OXlcW5VdP/MYKG7usZTjml8MMqWqz/FdzOyeQIXi8X9o/JGeDpmsH/GWFjmM6LldigNCDBJLu7cqNLx1dtAFMN11C40jqjyTW3Uaigd0heu4UwI
gRIeoByS/jdpP/sLzmFSGa80VYTM/A1gkkOAo6wArlTK/9BFndheGvFRwrgXVhA0QJwDuY4jiQACW8kFISGH8zRQPAslXqggn4LD8K/eki5Fbiim0V+19lH4
LMiwMnUmw+MTkFYdy/Ekjt7xFwyaXFOSS1UU6ELR54hBGUN/0E0/drSUh8xIqmbq2jxN/tV6x0q7v/0QFgLvXgCzymviyrYF+oBnVVYUh/iH0GAIv5z1ZfIp
m/UAayVLacI0dRSVoJ89IPoCMNSk2pjE34IXYQkrLNeALBldAR7lRc9w6HT1emOmV5uqWug97ZpAl85OD+6LwbjAE5ofjfq8AKDX/InLczRWOX4Gl/pr5mUe
iqMGNmaiWDW+MfhpBFioYG+jWoiTR1zOi5aPotmlVsvJnzRncY0aOeJ5YeGkk+suvO+iQH0CSz5eST4QgM6bFwVRQq1Gc4c830HsH11mXQCK5gRe4AS31+rM
nDDaCYqWhS3M2LCXcEbjBghowY7U1jdr5g+qDVRAXt59JS5NTQxNfQIXJ/OnRQ8TXG1ybk3cQSZbZzgAndaMHemy1tD9g99lpQ4bsH6ZHjrFA1bJOWapVZ9l
JYAz7FTporiCB9+GtaBKfaWNJFo7IkalEbZEo7ZT74+afhITWmct/554I+VJ0UxGVYIluLKwCpqrP6EoSkqLHq6eQb0eLgAASVj9yf2dILBRn2Cc9oQUtIqC
qAHyYQAL5DrAxJD/EMXVX+F0M5xKaP/fzGTmzvwK+V4fGfT7agCkQA3aQTF5Mj9djnJ1jdDzifAJd76BmSJKHRgqyyP/z1fb8/9D/Q8Lw/9h9T9MbPSMzP/z
+x+Z/q/6n/9j6n/+Ff4AAfyn/sfzl1AVAADP+v+o/8l2z8r6nX6d62hxTpO9Ve+EhJQQFxeUDSKIf1GxPokzBJrKFRjoimKEjWH8yEle2ErPFBD13kWpOlLB
GFOomq6voC6KHFcLDgJEHOfUfFWU6uT6qHj8dUv76NKeePbnWdm57P7T+4M7V9f3/bJlbzfreME99bhMXeYnxxdOIicafpbENNy5OTtqBNi4zck1K0snepca
W9nfuaE8/Ll0mlPT5Y6Pl4zEYAiBfQVUCrpzZc/SYZ58awpVKAzK+2v3vz1nc2qiMb5Niwl1fkQd/1y4zKkxYatCCkIQvJLwbImIDiMPHuk4MgfsnODRnbLh
NP+mEjG8wh/YvbLTALhCWyYU7XzvlwTVIcSFq9GQhe7FuX7dgtKbHMxLwmDqCyyyc0N1+GlnN7PcZxSXizGZJgEEV2Pxr93Va7h5k2N0/AeTkIlV0EBF5jyQ
XahnN+uwJ+9CxS8G2v7dxSlzwNYBHt0mtlxsaait3wTcWzhy0DvZV68eFwkAsa7j80BupZ7dLUBpJwoKhPHixCrOC/lKkhJfV7UBAxU5P/JGPLt7gG7gkG/L
e2wBsHU2NzA0wK4cZpaRttDRkr+1twZ2Fyd+xlj/WZm5Do40zBctIBI14v+q05ouHKKuVfw9ULgaj/8u7RUVQBCCwN6SD4CIMEKcGCm8WoSl9BUFN4wEKVwY
vBDtWrbO1fdnalM/Uwv9z9T0vjG4t0B/pq199cr5xoR7nVEKekP77MXS8opiE0wUFBcpB4jpq4KA+H+nZWudhu93A7dOqhy0Xq7Ne2c3sZV3HNzrmJ+eMc9e
tqB+CIKjfWz+96qBKLjXKT9XbX7k1bhHIyoURKXtjMf1cPr96NPzEdEcs7WBR/e9Yyhy7BqbTvSfjVT+uxALnftyLQghCAK2bWD6XeMf1bL8d459UH5zGG4R
gLu3MY9el9s4rH08BtxbFD83/1lsuP3VoFNmP/BEBlYBKLSj90d5hlqRDJLlDArDiOwboP+E75/VHs1HhUFVQ7knBrk2QcDV2OR809AAu9Yfe14DvkwEnCAB
/q8KPatNmV/5lfijSpwozjT8MGHC+BMV5dCmSlhaiPCwnVs4dw2Aa5eZWG5Q4oCRjsMfBf0zlq26JdyHIjH2FdwPrKvtraPIbdXxx++Rbu3cfjv+wM1pBl4V
4GvDb6RjX8bIllsD+FrvB4CTeoO5eDduqtw0fq6dxxWvNKVKKFgEQYNDPP7RkNeQO7ey/wZzmzH9p+DpaoCPd+Cf6Yg7UZ2dwN3+54zMQsP/Z6qbURYCE5j/
UZ/YNaD4waeegqEPbKgq289sfkyrAgBBcPAAhb9CgxvrOvaDhB8Yavx1KHl5BvlIBsS9jvqxmOyz1+Ulgu0gOYlbp+F/zby4S2Naz0L6g2NODGcnT3HuLYb/
ov3sJoVJZHCbZM5XFiLWdfi/0MK9/x9Ygnv2cnY7V7dKhTQl0vuB989KDaTZGV62hLl/EJ+F5se1cf+J2guCHhnwzzX8Q/ZhTs1QmOJ4B/ZBF9aRJ/sG4I8t
fkxvoX++uuWkF6XQt/CjuZ0fXe/z6GaOXkvfdPwd2P09+WPsfZ5tTUBhi9C92yu3/xhm2TAHqn8/+64RYOvHcaA159BA/Gi07xMgilzhPyqj+RNcdSyPgzXj
A9AItjX2c+MHpAySILGuk//dvhoLHnDo/T+IHvIEIK3X5sa9TvuPfj7sQOm7jbBxrwN+/r168qLZ20R80oWRj08F+d82KFpTzkQwfRCCwx0PAAOlGurO7dU/
G9rMqEZqzvDI50P8F5PZl69rYSDXEGV/xYj+h1LW7xf3lu5JM2j+QU7tUAFrzPZXyP+CsJ9F4v8IvaXI+/hfLE+qcYY2JnwdIQL6XzvbONiCIlyg4d3atXL9
yOsYW0SsOsa6dYl8zkEa2te+3epe+Vnvak7NQK4IJO510n/3rrPw+ivK6EDH+c8wP57tWBfqaQnia1P/RyjPj9CY5w9hqc29HVdSN5HeChRKO7em/wHnHCCo
K8gDnv868h+TNxVdAiX6MqhNrkD8r7izjlJ43U4fRbRze/zXy2HmWRVgK7OP8Gfj7P/XmFhEku4dQ1T/Yz//eAGJ9eCFIdIf34X+DHxjC572wXvr1kn0D49b
913/9XW2P75OMui/vq6p8VKwOggxXLggUMGTZPfDe+/Wbfnfdmo9rii2RpfoFo7buaX9ZwGnmeX43M/t9LDQgYqMH0/8Hz/N/7MvdpT4kWxQ827cSv+7Dc//
gp6Dcm+h/ndCnE4KESNce//1gzirTyXAPPCAoR0DP9AL5MacBBNoMvMi8TYM1OkWZpNNDAHjqdKZM7+SzD9TdRm9WDf18JC57o4vzVUCBjYKlHzXsxR3NlrP
PIlLViHN5naUOftoSKiQUz5FufTPSh6Di/34mt319OH6uPFgYZYOVFY7G21mk6n1x6iTZsiW7HnvKeazq8tZ4j8WIudDvrgc23rdv9DukRcaOIiIEPknuDxC
IT3tIxGa8XsfOLwZTZRLEJmypYLp/ZEr1NedDrOQkWFWxTVIUXIQYQKdJLG66zAk41m38twC8wAC5yZC2Fv7bJLFY/cjPtSnJorAM4nLg8pPL9ftugdwq9o2
Xec9lo0slcbEjYhZItrGS397e4vYs32M2PhOZ2E293apy8ay+n3a2sg3KELRYGgu5PvTeHFJmpQi8bngiVahzO745ZOQGyzVqf4p10Z2MqPPTbRM7fQp3fn7
BTNROkFivF8kCtG6c0SAZIVMh+IaUMHNS8dxniWcBBpzDCK5FU6tveypRC5OYryPJyFNoWUhFyVKlQjIdoSMjr3jKPDaBIYIxRJOjZnv2UPsqlh1jFKlS87p
wLRv/Y40fVTLnaIQPf9lXMunfKxo9N+thFdUwFkd6Z5vA57T408x1yvczTuPq2SaElu8QpzfXcpC3ga7AYP6jo+VzRKbMGmrGe7LuXDe37QOkY9pUdKQ4xiB
LTuZWPPfn9qJkp81rg/eZykbUjUJKHGBc1LobBtOMgY6nn1ESqndpiffmxVPLon61O65xGtnqRHPXOHYx9vEIan9Sug9NM5nfwK8OT2fP72XvYcvzogR8dmM
OZ+NfJ1zc1ZTuAt6G5Aok5mzPUVzfXJgDEPBhaXYmcIYEeHp0slUcVXZ37ff+b9pWiRcwqj9spZ69b5Nvyk8twNB4aUrOWNgDKPBhWl+DAPJGoPHJDMQuQup
7futTelY+yu3sKPDY/sbcZ6v90ZMXFhZ23ofvic/MxOuWesEb8W1z9OIWeyobjjabL8L30o46aALopOZ9n4NPudTpOibqSXhE/FX4gafq2afhOCUNdmA2oSy
qHC4yhd0/14Xul/sqbNmBUr7LdfdIFOUe1DBL/XvlZMYbdAjvyU0xiia62Oq70u/up/w/ELcZmNNywxoZdhIxNz31836vA/+rzWNEQYVd5TGB9eQYUEU0Y2E
w28z0DhDIH6z/vxbjfz82TXpkLr+gbKhDqWLS8zY2GtLSyitq4tLwzIi5tkSvU1QFYBHZyMMS50opOLkuycIuD+gu4YewwyCxhkEo/QpXuKNPUxqX6L2D2gM
nSgxCJSho/TNbuKNUE9hmJ6Oajv27IJl1I4AmMNozzlAjIgBLQeIgsYawHH6F250Fsm6yBBbCWIQEm1XQHH61G65xF2efSFmFA7oO7D5T09DEym5jF11NNmY
9wtL8i61HabP9zNV5ycrgxzwUx0AB5iRChV62ghbOMMjtxug7A8sptMJ8zOtbsNR7u/G/IgSphYmk2mub5joM+kNQY64GY4Aq8MqJYy7SvzgbhoQOsxkXbhv
Gt0fKFQjdtMU7fDSR+FTwAW/X5yqGCQHD7bR/VL7JWpCu0tYmtU4Qhxlh1jwGWNBcZGsiTfY+Hf3PefO82uc2ofHGbIa7k5zYQyHQoUrBBcDwkREguKSLgnw
GaM2y7pEYbeg6eNDhXeL7YPkMXWB8e9XxpUlJeY0VUBTa34fkBi4mX/ExeXwdT0ViKSzOCI3YDlpVoUduDzGOj0Y4/nwvK+riume0i5DZK/n8HpaWyzaexzB
LM4dXL5zthsejxLFwn9fxW+kVBEzoNyzADDG4lQPYki8uYYOaBOG3+4lxcYP9p9GL2drOL592CejzI8NZFosTSbKZTG+/E3JmfmevmLOO56p6rirXzhLfv8u
qGa1X8l6+LN/eCcVusy39J1sywSbl5D7jSjUXY+ZGP8ZALsVkVu/y8DDdFlYcbbVJUjy2BdbyeHtYzLV6c3n1XxdEZt+ZbUBb2NV9rnjyeR7R5osjf3R+yM8
mip25utCFXj7M/9BHg0LtQ0Af0Dt4SdRWCtFSse8uf1Y0Lo3tzXr3u9/e8bRpn9/bxBRZPPaSTtap5W3bqozyU63hs19N5pa39agfwfPzSxre7GGZdve0cYX
LBtlA/hBYifGNQ+AsbSPdXLsjeIrSlRUhtF91bGJSjP6u2t64jGz7ytQuUTKS1u604DMclGMtsLFdrEse/vX0TlJIml5voEKgBEGFzfxlieAwZ0rWNLxLsn9
eMXpvWmpXJq2ARyfvcv88TTlpe25TSen+0P93Ber8+Td2/l3SFFIxB9QmZ89JFQQaE10vw4iDNmJoqNuPK0u79lXwG5a1mVmf5QFOvT12+HybFK9dPh144HD
MtFSNXFZHvEaME6/0gFHGuErAsC2T1UFVrUywjfBXLWS8glPx/PUc9/X5lJXy2DUsizMIM8IA5qXeE0Xhty4nwSNN6XmJEwch42qq3Oq3z2lpTg2k+V1H5kq
RppWHePbMVEKnUQVW8JEKNEH3g/GsC9UOPL5oOAnLbMdUH16m2kL1eRaXHMXkcYo1aTCSNfwJkyHlfFR0quPBsVDqLpDDQhDMwhWBTg1rlqS/T0Jhe8+KKiZ
OwEFgKoNnWFGYWH4gbP3WRo8LOw229lPBbCowUVSqkgztcS7vFUehywXkOBObZcbJAdIgViYFJbWGYo+Q9UJJD6dzUpSOnfJNLRGZcU0Zmk2JwcY725143ey
M/b3huBp5ydEjXUmUPlJO0iKFkjewqFnBEDz/zMK/pqn3WaNHhNtv9Q+6vzJlY9l6Rl22kdfG4+nlbdNtSVdOiyqAvyPgw70FA7twPB4Drtt/sCyARq9pNxT
bpO1RParc6U8GC/5sTDWqkQ4CBVAjx3zVkxNWkjuhv6l8sw1rcHe6ouYpeOKFF3igjxDTUC8/t5bnJlt7uGozW3fPPWNojsJi1tL0wXHTQM6qe/N30/41beN
/O/W3M4Q0tzPMXqVVrFGJJIv3tvhZ8q9XRHH8hso/He10GDqTv330ftskSqAkNw1s93t7wfHQrpuQQuhxBzgUXq0H0fpSrcCwnfM0ymsc0ow6/peeCs3dw9/
HqHj5fX+jpaCo/sOJwErgQgfkKBPfRNndqiL+gt9l+ROEj48X4zr7cqLcgnF4VhpIBbdm07/INwUzPfuXm25xufuftY0h6w8v+AH1bhcWp2lfqTtIz55ntc3
e+4kC57nbxeF65Lv6z9HD1tt3bvn512yHIrbvRnkmZtHvCGvXxC4iefhUFc4ZQh4nSA6iNEHT1rO22ams7FBMVbnm46L3owJVI+OYu+8j8EbOQV4B3ibdRXX
Srpx8QpzGBEKv1BwU8/DVaFeMHwsRIWWe6fvv41v+mhEvJ59X5q0bT/jT3+FPfZ5dnRsO6/+bR+JeLnq8RGaeecj9OwY0y8Lsv38h3T8sTpXulu0j6TomL7Z
avhtbcfpgBB43Fxe+6e+3NfT9+nEwOcei+PtDJyzjqP58qYKS1p3z7O0Q3DfI9Ob76/1G6FzlHKY5AeeUBjDEXDiU1U1FhOtoNT+0g9oxaflzIaerSw19q6j
zuB0pWMSk8VzTGfChPVFvrlZtgfdGtiNFo6W4vUr6WJhUVyd7ecbDx5fm7MHlvLEmGWmNWXLhueC65OYbKJYXt6HHc6GJsOI65Q8theoXoj0ETQ2yfKiltBw
1RE3q5/x4BGju+e6rjXlLt6XkFG/Nn689SreRvJnn/YBpXJ1qd8ot0srEhGn7yzhBhP19Q92QsgFjWsgJY/CJ7wLArVh7j1DxtI2YXeH7EPIBA+1geP+7a2T
Hc+KsWUIFtI7bzQdbrHQ5pAQsCrsAQ7jCNZggvuVHdGkFjw/Piy3d7ADnp+wDOf++OSk/i+KzUL5TRqSKFEwFBhPEusPy2DcEHJwHjxuOJ5X/nQvPdjUZYyt
ki5OIl47j70jC68VLbsG1QFaJsMtluOWhNMQNC1auIMcnYbKa6mosPTU1jb09t7/UuWrD9T2bLZ1u8iJiUmV5DKlTJclTpTNnk9JIMNO5NxNC8SO8/Qq5K6L
nzQMpWIQTRCFe0oirzsR9/EmKis0VBIbIZ2msG005XcM8TJmsrjOAZjVOOAhCyqysgVK1K8Ute4f8muR4+YtORalFzz0AkuyMhzynP3hqU/hIyMPlQAIlMea
ekZYP5jpU+LfWlbZx9vt4YGh8ycKGtcGyZhETgQXDo0N8linwWL4F4uHHIPkX9lCyO4Hj/s8AXSs8Vnsm/Dd7L3yejWT/rSFK0T9BREqLG7rRQQONMLI3OgA
1/vhQaB421Kq/t6yCWLUBj+pkU44CWhIyOmGVEjdnlDBZwtw1O0EyO7+q1Y+JD+dTq+8mNkHcA4oGcDp2n9bBLoGdL0C4q2jr53KLy8VbXvRAuPmlzHacuiW
JgST+tkwRvHgVQIMK6tDnVn3Su23qeqwAa8Guu6vUdEqzZcyHCHeLW4oe74Wg6ZABAodNVkbYUhtkHGW6R6hwiJ9q9RhuJlrxUZliOVS1kKkqei6LophPEK4
/+l5G2jP7+4FuemAtXBLgjEMfxcG76hM/3FqPylvzsRALOrF7anj0pL3m4Z5xvSOGK1UE+vytpf226QS9Dax2wn8v/VjkEhms5/zmFwQNb+k8apmSnwdUP1p
uxHJ0bru9rf1sT1Zhpe45nUAdJCKhj1tWF76WsxF/7iiIyypIHO9FZNxSYMxnHg/CFK/Vti18DejGCexlfF68E7EgybSbI7hfZW2cUU3B/z93fKVzqQ4Qi03
mcv1yje26WJ6NeKaqFkp5guKsIXeu36bnvS17JszSQhAoHxz+z3r6qUMG5ugb/UaZ0b0RQu4d4nq17LXMNB2/ZmUHynvddh9r8SSRVSh9kAwG+8JKpw5+3Hu
e8TKPXIiQq7y5Ptgfn/9nCg3juJ8YE4Q3HLShOh4mTpJpYk5AJGc9slmPab9HUuZSlSx8kgg0cjmlmlHWfDJzm2A6yGd7R1hUWZMT6Ss9bQ9a17dqv54QZSY
RHc2+t7HeBWt72bV7TlzorsV975fEWUaRErXYJ/4OoFFovsZDaOElpM2bwczI5jMctZndXUFvqh/aTHLDcYqGNzzvt0zrfVOssom/kTuKt3Ihl2YxOhTLG+g
XjCNeZ/5eDduWe+Ub2GlF0TEfIv+vdx8zPst89iVO2YW06ngX6Yy7VHTY572HYHRncWbnMTHpfs5lFt+Kg0MIaL4vaVzv+mbmLtFVcjBKPraJbcwrn6NSjKc
ptej57XaJUG6GD5xeGC4eLa/0N8G43Ngs+X76qz+XaT+neR+5475i1RKmRYaszBJkcq0J3UOQ+lERlv0aFLxkqnIO0S6olTGyEKy4O8v1Afvd6N12gbvUqvN
8s6108YxlMcPIzeu3kzkzkWBnV3j47ncZBnNg2KaRrlDDhr6ZJ7tfcF3aeMZucnbLeCbMuEvTxC+3t3F8aG/jHalnj6M3DFqr+TRj/VW8RZW9LDOf/K3ipRe
15mEDZJFx+DGugFPTxO7fe4foD3wpVjT/pSpTPng8dTP1ZEay+oWT2sSkeFVzAU/CYiURdgCmYYabyYedW+nh+ItDwwchEqOJDdsiVEp05YonWWjj71vl5Qs
Mrwgjlva6l6986X6domFiI6iokZaLF48K+B2MG51PlI7rw79qQrvi/k7CB2g7XmgyZeiyys8HBdhBRGXpuRbeXANiTCBJENa9fVV8/i+9efMAuMAAkf8T7dK
drck2jQLPE+Jg+A/y06mu2R926gxZ9iD6FCyTc0vXrKVIavSdyJmLDDX2uVU8k5zP6SNw8X/0PfAsqEXutBys4dczICRIxqZM19vURx39sJf+YRHfoeRCy18
hholiT/8XajgZ/XfaYKIs6lDO7etEiSLLbxVMWkzbqJlSZpAdFasvs6JuLgEA2pHgLN9WAYFnfvEe7u3rW8Lh0a+QZK64NTaeV/HYqPET+78jYqEBv1YwG6W
XwFKi6tkDCGIESzgWY717TfK9RHaeEjW0kYtbp0kuVIkPxQBowtCvRXhYfdZnFNGpe5EKOHBBUqlIGCz/4b1w3Ob8fV/fg7wnfoW8jbYDxo+cHSmbp3I6WPS
0Hkv+Nr3TTSwcs8rIXqFRr79LgfXJ3VQUq7Ae9MsUfy1zPXG6yx1VawqATUqcFociWXTTspQ03VDuEP3pezzmre2LhRSNxIdNhfPNZBQg0UGRJfdcwjzO5Fi
pbTBdXvb8TTZyPeg0oHO6ux1Itb4+54tGB2wCbPtRpkx6nf1oC/UqCbOBfpusQPHbVn/6vcW+Jttm0y9kBHgQSMY2Dvfu9zqOy6118F44Sg9a1sYUrFIOGKh
MCYD4Y//jCZrwvY18qfi6+gA+9qtiPIO+lDfWfKdvlzV3Mnbj2WGFAmpG+oq63LvDXKFvLnt5LBqHi+C20p853OsOMXTWyE60N27xlt5bluH0gL9UxHf1jBK
v8SY/ONu8Yyc+alJmplRO/8n0g9nYU04sBK9JmyDtLPvaU7F/r+xfcs+SL9/qY7w8TUsVt/I88+GqHWQBoCQYWfWoaJnjmJrHWW99eZ3unHx+7ZC4K2uoZG/
3X54YlhAzNAzu7hMEewA/SEjL3FmiLbHbj2i5LzNYhDJcv8hHRqDL9fgx4VRRDdjP7ETcxnSCDdSC/y3EJGCSEV4f+Q+RL6DzzfZvdpO/rKoMAXqKrEiJtEe
sttsFkGE/OsdH+YwFHy4CqGBdKst/w5sJ/M0hkhZ1LLvKDdrG3EXR18FvGk/D/FtscfwCZbg5WVkKg2fsYehJifTUXlV/oWe68zVca7m8mxduCNuhKqf8Cir
C2Myw94mMARb2ODIM+EkYGj70aS6wz+in8Zg2wNDTngqPRWFeS/Lt7/H4ZhiNy1kB8ofUnfgjdQJrid9o0fOWy0W2ppCxzf0H/Lu6jf2wx7lnG7cyiK4KSNi
d2cJasyjaVRidrNQv7/kQupOkhm2fAC2zvzMSAqEdE6dopMN2Y9RNgB/GGy0BsXtNUyYwq42kO2Mmxtk1keE/Oo/JknFTbzmS8rsxse+t0tiH0IhaKz5j+rd
xBHf24JlMjgH7JDcCe076/H4elyKRDJaHpGasJ00ayCOXZ7hnZ5M8H54PLXUxHTPaVcTcLbweD+tLfzZf5jE3FqCKHGc+U/myc370SHmoNmcMCRfCScaUjca
Tfw5tRfevKdMVWfnse9cupTF6/tNkc+bzd1ZbjLF/TpIEQhvffr6cX0hC+zxtdFORSdVpdP2TXdmgRw6JVHDqUPb4+T2afip+8o6DxDhihlmRkP6mYUqSvSO
7KbgBdWDLTMj/X7yp921Rl7C+4bIUjY3V53Jdhs+9/L9zLCEC+s5EAvLgu9lazK3U4IEGZyPvsnDeH98v4HvfbHX1ZecJ2lIlKQbSvSobsj5xoUfIXkttzdy
T8l5qrQr/zUG+nzb1anv4jq2sMjmpZdhqkU7b83CMHrk/zXtl7e7lg4i/aHdR3VjTYpb07fjbj+c7/ZjgRrEImGqJSdTfVXnYttYNmf+4xC6iFR979hkDpZN
O5HTRaTON5Vz9+QtsyZVOiMpJMIbOc3KkEyJwnjQzLBzcy/67goxlGtkQGpPyQG+9f8L9v9PBFzYpCGVUvB/nu1uSw0ORO4n6wIa/X/m/4vy9ov4o9x17uKN
kE9qEDa1nnL1VG7mnXdCBbsRv2/lGC8jfg9Va1nQedt+zFR9Rkq5OQKh2sP+jBYYKkzlm8oSXglNjLcrcgcVG7pg3zA3sU6dZequ+daqnsjHW7c3epAQfMvH
1uak4DAUf8DCfPoMMMqd0nqXAwTV3fInT16+dTogdZzK7fN4Y6Aq2+Kyk5A0ar4KNUq6ije+MySi6h8FGRAqGMiN5usKeYTZKb6NoOyqXFwrj1AHJI5VMzt3
VAfMM3ANJr4fPCCY3ddBGVVlDkwdpuL8pWFZeqD8p3h17XiNC9XhgISeMZammsyjbe2bFJouWvUBt7fgiILjt8EXt2au5a2y+AYlsMARRbbnliZgGXc0LxMI
XXiPgpiqi5EFr6tb2EIIqftjLoxhpKdCqC3IC8PdEkCnsg5H9NVVi8ufaf8xvKz1hpGl46P2p4S1v8Q9NHH6Fw7W/ckC3QmAvCW+QrIAbdoiWZTL5tZA9E+y
wVpuyD8Jad+Pl8xFZgxoOaYq2iVzVeNavO+ITHNj/Zpdw36amyBmVXbiYffCxkPI9m0hRDLG9pfLUVUMdNWcyAHm89S/A4ff/I6rmsF5i30fszC7iwWM19+7
pz/7WF+MJ9+H8Lrr7KfyuzDEQau/CbkkmnFFawL6YcKFwb7f8zPR3S9Q6bAyTwz4jFGwuKI8fdP6g251/Wcdn7MvZKevoc4idLzdn97QEzE13qGNIRFagHGm
lSJVAdkBXVTCL2ndd788Gguvp0sNZAhceVk+3GafkURz3ExuyPhinT/PyPjwvI/c535RmnAB/HuWg3R5jaQXRf4TDZQKtjSXTfE2Vda2TfA2lzzP3xJ6euD5
bqXD0X1z3EJqvstOsHqNsLB4iT0m4fQttILQx0pN4DDGLtvOumenC/AgcVaXOo7/vBsRq54dxzx5n0G38YjwjfK1G6pul3bjExUeMCtv/COXke9ygCKscPSv
ocKonU68JEKFlnrHr9+MLzsphN3vfB9r1S1fo06wg287XZub1+1WZpuGIl7Puj35x5948V2bxMzKij+6kfO6SjQ6YC8kxNXhzKWEjXHxfrnKcERj9rp5eQhv
gP+alNt2zcHu/P7N9b1yIb/Nkitbpa3tOLauNELN98LEF/j9vB2Cp1E6alw2aMBvhKGpFc4gYSuC0MXEH4VcagGK4CM0/uXh+LSciQxdupzVQu941jlY6cFT
KCvs0PEmxvkW8nXe5P/OetzstO5tLhAexd3Zfb37+OM2F04tFclwakwby5dMrkW2Z3G4xHC9vU76nE0sQ8PiPhXKO/rc1KO4DWlIk3to5YdzIW/sP/PplUV1
T7eeq8ievM/DoXxtbCaWLuCvxr92aOtRKSd84n7Y3FbkGsg5UDGI7RCTPCLl8v+4pvHKJFTry83bbJpHqFyCCoA5HAEfPl0DLbxb5eYUZmlm9vc/IYwKgDEK
FQ+pKgmJQdgzHsSzrKKldOLnjqPFFXCi6YXI5TWyrbTPjJsXtVwAz8L/xvYZEVZJu+ElDHz2/wCBCoUPDW5ASk1BSh3mkTiJStLk+l1UAnh0tLc3Ly+yLC2z
Xfk+EnGtNJm+h4xcnZ64lTc6liScCjOeLnBYU7j3M5Qjx3CMAr6Foz8g0yWYUg8XpZ1YAg62xqP2Ygni4GRycrLay7oLLQUSzahFrvn+TjOjuMtAFjzsgpdu
RG9iiOfZv63joQIIGk/9HqNf6gz78VOMX3C3fThPvQNSO/2G/BDJl0AI/0klWPtm9OtIZgak9jdA+Muyflb/78H85QxMwragWnTkT5JiA4SvPO0QaoSbqSUW
YUXl5VUDBtUpUp6RiTEMIUPPrJEBjU1PLx5Stw9ccM+HFdiy0+EBvxWe+H/P7c8uCAZWbgFnF7uOP1EGeUBJAbrcAIVwCFa/n6op2QFPeLqMMDoUQpkCb4/A
vbhzV9aV8pD/J2avArD5kwvwEnN6OSiIbMEv/aSNERWqXJM7f/ve7S9RU8tP5zHuIV4tbP50fcwBjRiFLi5l/zd5qKkpIkQNSLpzZfFHn1m8MdubjQZFA5w/
O69+gyjEJZB7VPVVY1tAx2Dp8dSAjf6XWtCf6aUC/PA0pNV1NB1Kua/leVBPr7esJufcbpWMEqaX+AnFqqlHNt1U3vuFADFSPJ8EGMP494PKNjxEogLC9csg
zeteqb0S0vnvwszi8ny93OnHK6yXo+cQn8+4hysidPyWhZU4Xk/rS91P977rL0JCT4/zrU8JFnbpkLpB74LpjPtdyq17nz97fztmcNo/cP7fM3yJbXvVs5Hn
fwzf+UmLVnQ9dazo6fOlIVEdBD8IivdL9/kKa/GGXEZfWyPq4tlKHmG32JGFPan7XtWJLmiP6rNL92xXgTHK2kb5gIGAhbbf8PahhycPzzd+NlK+sqbM1433
MTJ0jN54h7IeaKVGNIjcTbraseQqpKZctYUpBJHydm+mpOqRzUf7EAZzmPW5EM4WMfYz23/kuN239mu/pSLbE2MMArUq2/OM7xaVhV2YtG76nkNSuLFsNMZy
VjL/ppW7rqPjS6jlBF3HkJ2I2Z0kZ33jJl/TyRQ+vQibmzh8KJos3Z4pEJNLqnffjoc96WPGuW3A5BCtmakWkbLswJZ1Qff792IuSWJScqS4gcK+xGvLEJxd
DQBu4nmWxLdLoI/x+knC65zaDISYmeDpsuuS1+170/cx34JZjLQiYI7aglvCt6MazVrNLwK7jp8cwvMIHb4852vWGJo40aSRKKmHebar5ijzW8dzIntMtSWR
gbL3021rI/ZGVCvYkDYdg0f/9EZiQkxWo8+Z4OBB9UuVUzHWSpr7zuqsXIaRWdqn7CGz93img7sMXSArIK2iYmzKfKqp5dCkJSOEcy1I7VHhEuvvusv5ZbbH
ug0Pu3CmtL40FNNukugmX9pK41RnY/ISPlJ4sg6gFkI1ALEiCa2GBNx/a5M2r14rAUoYZaVIUxeWWEgTH8OFhQjTVSJYKOrO9uVtnLZPzK5HxXVpW+pqXP9i
1PclVQHQZrlyuBZQVjYulcraclaUuxsbGkpa/gLhqNid3SDi2ezZnG+qLvVkdzMC/S3dB9Wri7Yzca6k8a2+Puk6nbEYJz33iiBJ8mA+NVXKwvYcFfVhJjZC
53L5a/xwFCP5hlBSWJv5+o4BPfLG+B69ufnredVRY64T0O/v4Bn2ry+dkSXPds4xDOPHVzb/WDNuc+nisLDQ9T2KYt42u1su06lqGeL/kH3n8MGMkhJQFpae
66vpHwI/fN/klxJVBUqM/DsqcGRXJvwAPZWax0WDaAArf8xMwPryj3l0z3aH6+jBKPHhzqtFHmkacoClkFtmN0l6u/fq3ZDzwrdAGQRNVU3P56ixzBhxehE1
L344iQ4NvgKhQDHEDw1XOYuUSp2uKtfnJlKuPEsc2y9l2VpuWo/7Pb6XHDbbN6lHiLp/4/JBBqfbWtscEx8lb66hpfp8CxqaKDG+21WW7PZ7j/Bx1+gn2M/M
5Gx1NpenM0TJY2dvbTi4OEJjlkhrRfIxpXlFy2Oi/2SZRQnw09kTJyLk3bzspjYaieXjSeV3TfmgthO63BXedzPvrjCwndwr73v8ctcnEP++9S8hSZCy/IW+
yDw5LX0GZG7J+VlqzXS91hQIYzjzHqTB/7T/YHSm3WAiU2Jqi3nRsXcoloN3QkCBD+6sfPmwjp7N3FOSvxN/nb7pY3t8lbNBjjnswLIH6Qp3fwzlJvHxsbQ0
Sazz8nZ6NWW7+mJZz+egMgPn1GO9b/vV5SjVR2SJ9Ja1pMIYxZKzjbNF1WskHP7iGeIeLLhbfLf/qwT14i/ftdfl2lQsfAa2OkBbpQ/T260q20fB+WOA2NtA
BMxPkk2sBRh24AqbMkoNSBdDlsTb3t2b4HL8t3fb2j2hLzauVM7ap8DRrbb3sSAE7BKeizEWlZaw4PM5UEaNAghvYmasSCkcCDWnxucQ3pvj6pnwoIKOzWGq
IhbvI21N2ECWVOa/z45dB5SLFEF4Q2wlUN1eTO/1tt+6ZYe5BRV4VhoMNZu/d0aYyZT+fQF/aAn4eg2+v/9+JBj8pTt19Y/369QYvcP58EtRivzjtwUjqhEI
8ZBU4r1kA128HrWQerWx+THykEKFJMmEA2p7Dr0a/LMQdCnLZ0Dwfk9RcEwLiL9qquMJKGo1+X+CQaScMnQYBpfo05YAhDoq5rDLAvJCJP5wZJRS0DiBQ+Rj
GdHvPRDbEaKg8UYg/J/YyDsbT2kf0LKHWQqRbA75H4Zd8NMkDK3g241GcPQLyg/GkIN0COPWFy0w9vJzHOvkr4rn+57xhFz61krKdNRqrSM518pmw/vr8ZKz
k9VeVugWFP8ovYrXSkI4qkzF52RyDW4o3SbeJv1lWUjgIpBHkevzW/dm0Q7FQhaH1A+7x3l8jA63t70kSRh7exsGhVa5WG1oaGmJdFRRrChtqspZcokDzrm8
XF/ZFmuu25FRgyZ/Ub9b3P+/sfcl8E1UW+Mson2CICICskWw0JRMyNY2TVgKArKDUCiWAk6SSTM0yYQsbUooi/gBZXUBlV1Qn8hWURGBsj1k8RNBZZO9WEqR
rRRk3/53mUlmkknS1ud73+//0/4e7Zx77rn3nnu2e+7yrq3roPtu/bi7UrjEn7cN5gbAPHzseSn1XALppRdNnVg3r1+WdZ2zTumiBckgpJ2TZWw1r9XMuPJH
nxV9OmZotalbf/n9RXxqoH7K+fwDO9NT4gcl1Gh54qsaKSv2tTrx3e1OP3cZIlm+ftqz8QdfAeHnZuXn1xsW9/3EsGjSnqLBBXdvnPuxdMHBob3uyw4fGd3N
dNR+bNMrLdI/G39j1PmSH0vuZe4/cGjbRvoqPUt9/OB62+czp11+8X/tza9OWJFZytyyT0juE5v6/IS6kp3Dir//qL/7iwEdOi1Zer3+l5ZJG8uNzt0vNtzY
ck23T8ZvbdZpVH99r7WbB3W847tx7MR3VzVfxB10FJOvLlXm3RpfuDXR47XtBI0ULMz5Y/KpE53vH1f3rRln7i75sl9Gy7dNirZP3Dx7rfzB83Vn/j7rvLHl
u30eLXz5vVqq+02yDn3edn7LB4fGlUzolTPgJP3G2FY31yX/IKeHf3io1q1/dTDeuzz4sx8f7FibtvWX8nFJ1LrXeuVM/D7xhcKBz3ydMWa0xvf+uIczrk+a
MQSs+KXzUyc8kt88PDx1eJ/VvbKyN926NGPA3e37dtX6atvjjemP767eNWpE4SZi/kuLlw1a+/jtTOvQmp+2mXJK27Bm6/feOdHZOLR52h9Tl45bfnLMjP+d
u2C6Wjfm/tm2axYcSf+jtH/WZmP59/O7LiyVaLp0t1yfuWXFLp/m0KqGU+eUfdZ1w6PFixzW/KVbrg+7+8tj2Zj6jktn2w34cOhvfV5p1zR929dFT6hefHd5
u67v2X679/a5tGptdJt7dCiMG5m7OGfKxguXh2V6D268WKievqTm/oWd7i8/n7yu0wbqdG6x/cXWqUV1FfPbdqrXc1jtvd5PL+8ZMmtio+/brd32qE/tthuv
T+7+uOWdS7dKXuiUs191enGP7lef7nU+/4dXlk/+oN3cvsMOPjlSVrB6duf099uvv7aj3ey5xXPkv3XYczSpfcFS+1nXpQWzGUubNcuWT4fb547YR0+/Yf10
2hulCm+vwl+OTli9+OLMwdPvxI8febBZ1tIT2hlgETm2wYf7Giycs6bWJ0CO31y8syi2/H/r5jfss3pESvKjFYZOG775+XjpESC9uzrBVf/3eV2Jj5KyiY++
ef/z5CHDf0nf0XPGZ13l5yaoZu5a0XZloy6yjkO9Kfuyli4Y/OMPh9LvZ/g+6zropiclf6jRVOuj509PL/hE9fvnTaY12aXPsMRfTIFpxYkXxs379uGqHtv7
nJ93cK18xmfxv53ZmmX66Xjp7DrvHP/pkzS4Od9hUO2edVPB+F8suPDET/SV1M0zkg+vPbt6/YHmLV5et+x75mkYa25JT3nk6jr+05+Kvn+pZvtZaXc8E9su
WZ+9clb7F8bULM7PO/J+i6b3b7977KdzLwCiw0+21XnjDlkeN1w3bktHb37hm/dK8o6cX7j00coPD5z66vDx0uytPeA5iZhpdYyTpr48rHocNbPndzv7lM7L
qN6h9QTvL/+a+9VZ6Y2TtVd+2HD7ks5/pH/74OtlG25snGRXNV1wGRq5yVO/2/yUZHfjT7t171BoGknm3V34Qv/rd/XTH5+0NSXGXT2S2SvLcn1Dtb2Kb75t
9DA95fQiyfjFH4FlTcm8Q/eeubi58/T1MXeuztlXPKDRw7KRZ47ePdW8/a57J5u372gvG1nDmdm5mqpvhvzuw2qmjHnaJq51MSNfLijc6pja4bo3v+WDvcXn
a+fMvbexoPP9nmVrn+u8Iedoo5GllzrHn41/dn7bxHrThv588dnvfn3tn7/F/7R32qbrPX6/HD+27q/fnMrI/XjmzLl35rSo7yr5Z2f3C4+blX5jfTxv4SNF
11hLam/lwOXrV+xJmzmjU9sn2k8akL/p1oqvTsvrPVg7rXOuZfHGax1/Wd/2yNzDCQs6Xvrd1+LC6de+K80u+/basfubenz1iTr1ATR8MzLefWpF48wi5Z1D
FsUq+f3hrtNNri+7/X3+U6decu4cfP7E41a3O72RuUNlcX6w5c79GwvMEyxH3m1Qb1Pna1NO72fKvL+f3tJ8+V5z3G6YWpAOjn2o+9nwIKlWatHH9TvRnUpq
ntv6VMnWp6ifa7gezf/y1svzOw42f50/7fJxYnjO3p2XSpY8dej9o/Nulplve5htBb77y/vuvNvvSlbTzP39D+/vmQlM78DsS47HOzvqy46dWBe7mVm59t1l
o1fGdDu/btd7d3vXP7uvKG36xA/+Ve+dLtevm2/O0pc0zRn6wPVV3plfy39Lyi7suaQrteqpV8+v+9eQgc+k/k/nYsL71sAmOZNfAj6g+s/klmkPXnzp2rV3
tV1XLIL57nW5Pd13LBfupI8BMN2hBI3GUtJ4v3TwoPoLgH5O7TYjqam3LL97fPftfUouDExjBnwAU81zt/yjLzAP/a61+aLxp6kDpf/qFt9ze5/iCwOPug6s
+Qp6qTfLHpsa60+2zW+wYEB+6qzGg9vVHVlj1NAzX6xe1qXu0BokdJums59nVP8j2+OxFazKWl3AnHx88dXsL7IO3HpmzqmDP5cPokv7xh7MN/3yuev4Lxdp
G3Cgzc9N7Hz1xO09j/JMLWZ0kD6ySt6ZX33UpleZGOCtL8JjeCWz7rRRHNs9+3ZWdamS9MSMsw5wdl9xef3EvYnlhflHagyKH9SybssDIGLY8CTwVmA1bYzv
XmT0vfX23PImA7+c1ZDZPbTmrKH5O/eUxyxTHZkkOTHsh9Tec4f23vfWvFbA1U6Rdi05XmdKHePUhRZCciVNWTvzyTM7+xRNNv9RtPjbhPnkyyAEsn1e4xUj
CKIVQ7093e7E7Xtub2ldq83Ehp6DTS7Cxf7o2nVmXT1bXzWz4dJR1bsNferplmdu15nTrLBB+zU204rWXz++mTf4zubXDuyNabJ7dr1p+x9bn2h5plFG9UOx
75ZZFh+Y+GrcypxviJ6/d5vUcPveZzHOgTrk4ZhxdbbZLG9Yvt7ezLGz0LjgXRpEbc+dbLzZfvq1WvZq55z6qVPRzsKbSZNi72VX2+pe2uDYr0dzrq09+WHf
vHtfFDe+FZN7748Hxs8a3uv9h5sps+wHhjJ3Qq03WpXFFNnutL0/tvatO0kb9m3JO9uL+MeSmK79s3qoXHuWvye3Lhl+bW9b39i9isQtl9Nq7232yegnCmO2
kmWnt3bd8Gb3c/0IV1nHe4V9jtdl+n7S84m9Cf0GfCKn9Q86z9HlqI5ty/GeKz/dAkTGLXZvS7+TRFLa5Wu8I7NO6M0bBoxXgBj+tqXs6uKdk8/VSr05esDh
tVbL68P0tusTrr83e/Z9PdyV32MyeST319Qtir3x1KZNcuvin9/u3f/LCe1X0sNSD6aMTrEUjp0yteWvB3tNWXdg1qjaloxd39YccmrygNn1Sp3bjm+ZAbfo
HzqP7l8EpmXI1QbN7c83SJ21/UR5PfeV8WPOdOrRvuuYP8aNOrPTt2lvfHZeT/ew2P5wKVO+pf7N9USBveW5Lzt1jR19qajo6Aar0tTwBMywtNXeG684Pf3A
+X1XFo46ptd817PHimFXmry4tfhw2pR9cWD1NPJKGvAvwxJqjFSVtWiypaSkX8EzdRRL6i8oTKz3x4RHJf1Ofdza9O6X1yRt+ttHNnjQbM3zkzacnzrr9Q2Z
Zav7btryzymTZg3sYrtw+v5NYviTruQvXz1WOOC5tglLnxs6ddrQ6duH/9Hj+ylLrs623vpiwYJ7pnfrz/7prePzf3z0xokjjy+cXKw2zbk+tv3Kdi+M6L5h
1Ydf751PrGn044c7NBMHpt7v0ePq6fWXdqxdu6hx+seG3otOjps+qPf1A/84+8OFWXvP75h0xn31+KHOPyXpBq3y1FRXdw5rPnnynMun7q9afOKx59U9Pzys
2fX9FYsafdot79Dw6t6mb+UXtbt8sPePPTPT1Z+/b9okf0fS+qOVaY8vWEqvOUoHZt/+6ae3wdL6kDfW8PLvP9Y89N2HK7Wmfd8s27HmWJf0yRfeeP442fvj
FoObzIa3AvZ3a7621u60Z/4HX+Ha49t679KutLtZyvr/GF/i0xauTCaqwXP+D2TKb3o80WzkTXj74vQNz7Xsid1GdyvCF0nsB47uPnfmud3FI258Xe10yZKC
Tt/cufhwbaNZuX2fr1swHt4VunJXN6hpT1PGGi2+sAIAF5kXRv24Kj/mpZf7D21b2zzlweJJH41+Al/w2HzqxuEhxWnVfl5ZH9/Q0O/2fNI7Q2F8oixm+9m6
8PKa/UBaWssxN5/YMCMf3gG5MuZxeoq3UI9vP9x8lEXi+2anrt4tHl39bPl+L7odNGDRkU1txsn2FjSeukdfjG8qNG2wZlqr3nOne7WFm+BwN5aCZdyYm49O
dGthud9TW/g0BG4ozSrPnFy+vnWRo5EWfa8a0Kx8g+rnFipvYU18B+jj9RMDV7o8/cbDm0g9F618Mt54e3fTNJgjMcMcCRh6OrpldPnpN5bfrvW8n6vrn9sm
fyv/yDTFk3VzJuJrFzn1UrqPLx0yc7DDexheCwEjWG3r6Nl2qubyhXt3nj28D1+Am5EmbbWowfKGxezlmitLCtaOur6h+Js53xWfKgeTcmpJy0M1VG1Uauhe
/HfzTn1xrtg6uxeQg7o9mu97rriV/4aKxzi+lmKkw+vBN1iOFsfv7s5dvgFz0/aDcYuO/+pN6ohugWTVLy6re3mbauaezb/hqyozHveY2Li1t3Awno7101On
by9uDqXj9yUFu1Y1/mCC4vk5OXvwHaLZR6a2fi6/23L9a3mjf98zeeWyNt8OAaTO7my1EV46WtJybbW+n4xt1qJsCubszZw+nbv0qwMv9mx94dnAParB42tt
vz8GX2nZVHppr1Xiv521/jmqG7qdln5oxz7J+Hlav3CkP+i4s3Bqt3LvB7Da5tIspsW1Uc+znYWi7DrXts1x2aMUxO5dmG/3D3eJXV33pXd61/dzKC3J126i
cl6r5fXrFtjxLDc4UmN6D1amgLhs63z9xdGGZ8FAd66fiDozLHVpx+svFm9rUjjhcAyLCHTti96LusV3P9ex2cgtrFwk1Ysr2fLS+aPT3lYELlYu7PlpTIfT
BB7GjqdTus0sKrfjC3efvfDskulxgHmH01M2NMudBa9DDUh/eZC0xpycHzDT7xVuqNF4lLLunJwd+Era7NT8wd5CF+TXyRuHG70/Qv3PTouUDRrOmohNQ6ON
p7d1WqRLiU3WFi6APX1nVXv55sR06b+8r85cNbfG1LSW+A7UuISBZR+clr30zvQxDu96JxLao3f1+DaedLSx8OKzPXJX1exwOhbfWbzY54e1p8pOfXGh5sfs
bazdnoFN49KV8kFETN0CJ6syR8a0q/bWs127EpIOI5utmPbmns3Hbhzu7G1XLd5Y9Hmtt/YMrh0z5zMoDt2IjyZkjL/y7dj6sMXVj1bsvEKmmlaxFzmbl91N
/7zo4RvKu6O7GPyXZlsOrfnMyh6Q5SWY5SCQf25/vUcHuwZUcVTtnvmvLQdrrOebXa0GhtofSGJJydFyXbOuMRvvtfkCzBk7AcA0bVgH70ttSKvWxRPjl7WL
2UjtHQk/lTcsBlTqQIbdGndz3oWnJxKuIjvk1ctHz+5aNu7TaUrm6e1nh/yAbu11HlR7L+h+R0jlyt130lN6n+VuO94eXT13m9pbOBzMGzCacPVU1qEAXhU1
43TsxaVpGS2t9dQ8XX5u/5PkrJgGnGhuKl1VsPbbJUfPQmM1rsGHK73eD6BeA5EtQKMYXb1kS0yzkQ9Zu3z09eqSt97+qt3E/FU9isoPX0Ua37n8myaf+eS/
tm88J2fXq6dnL0u4Jr81bvHjEVsNGfCiLpRZYGp/eDRk3e5ufjt7aYxnDLTeF7qlnulw8ckJ/a+9hW+7nejY+csaz+4oPsVeTdzqOfRMhzoznu26dus/ZF1O
fas8/FqR4yloh78tXcV8BXvZ9ubj6tNqdXOZHraa+f/n6wZ//1eB9x/sJsorN7pcf1kbEd9/UKmVqiSl8P0HRVJi0t///y//kf8sbpt1uIl2drS6nSNkw02k
myRcjN1OOQk3Q7rclHOEv9hHYBiBngyxkc5M2k5A9rl1hNrh1YsVU3aTTsMrc2VnBtVUipfCigpekcHjdge3SnrcTBgEVD3PPzqn2xppdLA4wug0EQYnGHnI
6BThBycYuNjoFBGGBkeeJzoeXw5tclt02aQzjiDQ31JAJ9NJ5ip1rc1G+MN+q8C3Fv6w32rwrYY/7LdG15oywR/2OwF8a+EP+50IvlXwh/1O0rU2GeAP+63V
tTYmwR/2O1nXGjVn5vqjAIAE+MMBQA8TzfCHA4AuKpPgDwAYGKcJjNNJmmiPS6cFzDMwXsJFj6XtmTq2EED0Ywlk0XTJ3H96xuO20nZKZ2fslB4zETDXQZpM
sKpCb2bsbsJM2mhrrs5DEy7S7iJclJM2y1y5gKc2wkPLCNLhsFIEBsi6AnpZ/UjjYPTZA9SXDaYyGUoypJdsEGNg3IysJ2XNpty0kZT0pzyUrIuTJq2y/qBE
MhjQl/Ea6QIpS15hrIxT0t3GjKb9tII/B+faDAxLhYevt9JQvNy5VnaMbiegTrtpxq5Df5oZp00i17j0DoYFm2kvZcpLsVEmmpTEWZhsyomqSiWk3SSJczC0
HQiTzsiQThcl9YXRHAi00mY3ZerodnqoET5/a4hYXl6Eel6C60xHJ51pcY/woV+s4DJms4tyEwgkrSAZK2UGVOC/QiIQUlEaRsqOlAhRSVDE6gMjQn9ZSTcV
R4CCiARzAwTdjAOwhXEIuwQAFSUAhMnN2Eb48G8hGQwTowStWW6gy6/HKRWgz0CL4HQRpI3x2N06I2k1xmGCECyVxEvwVybpkEr9ioRh7JdUzzhII+3OBXoT
4A1GyZXq3YzHaCFIIxIyJIviSgoFzmxlcogcJ+nQkfbcHAvlpISaGk6KZWwP0N8WCooI+hO1ZCFNTI5EruLJOmlwMVaPmxJjEwuCqsPJsIE0ZmU6AYNM7LDs
oF3SShgypXo8Ah2w3BJAkzZJhBioVKo3QtUUVnZTXjdXnTNhGEEAk+pFrDdppTPtBA0MjUuH5VMPJkiXCCwgZ8OU8AOZMcBqSqeEPslEuxxWMldntlKsqUS8
0SkkwJ1JlCrwT2sccClJMdbozIzR4yKyaRdtsFK+KBRkCgn84WDq8MwOVo4gQSX4kqpTiomsMkhQoXopKtQgp0wRlAP45cqpCauYioqJlwSDTJTL6KQdsFMj
fFheWiPfa8bTmIPEWqdRKPRQIQgs5jqlXMM246SBnqGKLkz4T7ZO24EC0u5IRokDWigb1dFEOrMiDQZHCpXiiZt2W6mg/gi4kRDCjYRKNQBDNy4+QhrD0YF/
s8EVz32EiQalHCrfX4nGhlI91D2gNU4QLQB7ORqsNWhzLpg2oMRAsHAppCmm4wL99RszJwVEls6OYMwcTsZGu6jQkXcCAahPxHoTDBgJCImguyPttI1EDcnV
LgkozSGdJpeEbcZMmijgBniG3wWUg4qTa6WVn4hO8T4BeypPQQIHFG7egkPxCNMmDMwrNxR2LkfgsYC1BIV9H5Bij82ODLUqyBhXij4O/Uf4WFFVwaWIiH9B
zimM48K+JxyfRFYeEVgVshIB3s7jdIHusCEj5yJZ38/3d7DrAgcv1A4RFWDdG+60NuDv2I5phU5PxX3yzAUvhuBHDUGhwp+dnUiuku8VE6tGnHYCzjNmwp3r
oHx/1TxWTupJu5GycrZaLNIJyCIXImiq5Fsq1x9+s2b0n8Yk3ixX0cq4KI4b/LiEwKsJjl8CPMT7wOpcUIZZ7bGD8FwcAQUr4kVsJBGpsthqRJ0QK5PAf6VV
HCq7/go/1gg9wuNV/IfG+qeGipv8Syc2QjEXJlZ2Yv/cYP/Sqf23jjbSYCMoPo+sYO0fZrxSfagtDB00XlKExYGrd71gPR6WA9yCTqUIhJvob77lxKmu8A48
wsoT5emkISvxSDwP8djcOl8Z5K9hPBgcsrKOObyv1on7XCXwuf7RQZ8rY9tCfAhxwlVdvItJxV+1jhVbV9Eu0hDIJLB8tjNgKWm1MjmUqWLUdCgfJzoWVBKa
okDpXH9+IVi2EiLpVA7tANPGNmyggIRQPm62W7XyCwdYFXOrJbBYDp0fPdI9tHhnVQz9XeE0QITesJomzMahhcfrcWopbxkfJi0XNg0QoU2o/9EbJCK3yFE2
k1YXt0B3UjYwhaaw/A5lLA2trCDbxnZFFaFpyusgwbxx7ZBmoKL8Zti55KU2YDJD0k4CDAxns8JMNDsdqBQ7zPDdQAkUvz4EZV0UgVyisgIj4XPR7ARDYSGA
LGII3/S5CMxZmKuRKxLguPRBrQdlddhkTyC5I6QjlUrwUhdVI5Rh0ALNSaUcjzEe6jFrl3GB6OyBRbH4kiU8g8Il0hUVqsJLmiv+xCSEGjEwEn+uITxh1ipz
UxnITrDOiaCygcS68HZCxcRMTAF8kSc/MOs4sS4Nnj3aDrgFPHGEmRNRbz6b+Dk6YBYoAqyEAwIcrXM4KcrLvVehB4KJCurCv4NnQOr/q50WZ6YGZnaDkl4h
ewoJvD0FlavK3eTMeahxDZIfwCpVhTxH8K4at88i4Y0QwzBzsBEjcmUgxJTysIaJYXkxFp8nkdUM1fZLRw5lyKLdhMcFsFyUlTK6cVYnGBCFHppQHkND3bSs
ygTQ/oI/pUmYPE42twnCzQDYTdtgTsnssePUHUW6EFEeipm2WoGVMVE6LiVayVFhoD89yJrdQAN20kbp/DXRUuVPtsD6grBNoPI/2YbHEaEBj+NPUgchuj0C
fVicl5JF5ZqdoMAlEXLPp4iNqDfiGiHlhyRuJgoFnoIHkZEQkhDjJ95XNA3/5c62q2hnPY5oPRU3R5Xp6ethe5pbCbZC4fgv91WUq+yBCxvpxbu7ukQFNMLi
BywEJyJsjIG2UsKDEXpewkNYjnMdYnE8PvkR5SgUossbmwhx5OAjZ6aEBxJwZ/AGLugRmMtItFXs4BT68NFshQ6BiJCv2smLsOxgMz1gwsG0xlH27DgXaQaS
4KRIAi3eOAyZBDncyp4cCdswzENFaBUWV6DJcKdfwotVVLGsxDEgQeLfymUr/YkvlMbXB52w0AlyX4Kdh6CMGtBKj9FIuVyIFGU0m9DpNj8Qk2ttMJuNpmRe
ASLVWqHQkipKD8M3M4M7ozBrUX8whK1uMlFJZhMHZesmJ6lN8KQdiBbsMLxgx2I0K/hAloLZQFEGJa8AEzEZkxIVsF+U08k4ORIKRIIFcQTMlIJS+sG4OpUI
c1qV5H74fRfank053f7FAW+OQCshc9RarVaHnxvpv2szKHynIguOOqLgVK53kZiRSeDDda2VZvgThU1sAo+tolHAnwhMDJJvhUIJhENEvhUKtUlpDJHvhGSz
mkzkyzfou0kZIt/KZJVaTQnlO0GbnIh0iS/fSlBZISbf8JiooAATMauN5gStQL5VJkWiIilEvjUmwAltkHybzckUqfzzkiS6lxA9GU+I7cNHOQL213Q2XFo4
SAijd5zFq/QZI7gz3ZEVLm69VsXaFZuMgNiLDkqoAMLp4OtAFUcK9aCKw0RVKzZGVitFB8jTT+Ho/CpaxaGxClrF0XG1KzbAgOkQHaPQiAiHybcjVRwpsiRV
HCeuW7FRcrZNdIx8KyccYcDQSfPkbD+sDImOv8BDsw6g8AR78oV3lo2VcQAWniXFEP9WnyL8RkO41kQTttEOkanCHCIDazR/Oy4HDX/7KjSCkINwem6rhjuy
HdJ/Axlmx0ypDD6SCxnJbthqYjmWavkjUsIhwSNMpFMCdA0m9igJbyAifIUdJNTy5Fj/HploH9lzPkYLbTXxk1YU3BQlYLu8uNrJuOGmuRzuWZqozMCmVJxS
kxgrFaVvd1sw9TiVVKwBpUgDakXlqavFqIvQTqwCbY0IbXmyCPHkKhBPECOuFSGuVFWBeqIY9SQx6glVoJ4kRj1RjLq2CtS1YtQTRKirlFWgnixGXSNGXVMF
6kqFGHm1GPmkqpBXipFXiepSVciL6aq4qorrKj89JjjFC9NjYnc5Akd63YwfQRmCAJZw4WgD484nLlqXR1u8cRHi0L4KCPOpyJUJgfyaw0mZKaeLcFImj5Ey
ETYGsk8szSa6u9ApXibmRII2Sl6ibQ7G6SbtvJ2CoII8wexSTnF/Kbbjq3LJeBtUYtdZQhxf2LtKMnxOQdiVKPuvIlMiSjQFCCTllDicDAgR3DTl8qW4PA44
fJckLi6O2yWy5DoslB3v40rZS2Z2xg0zoegEqttJ23QGK2PMglvtjBPUBZM2FnIJnlig7dDl8uvhUMmZaYgzOxmbBEy0xCnJlBhAdakvXsZuxcnYkw8E4c4h
/P0nvPhgGh+UGwoay4GwgoFa7DaeAJorCh0rhLqyqJzg+ggWVJuNRvBVPnTOC8OtFJJCITL/rLOgAAzBmBWCzjuRjE478aEEd+kiBJ8grQ4LiXPICIxzi+LE
+GViJAXlwYSdUM1EKiF4pPbCVeSVildHRTjqDW2RzWjiaJC9xissYm+64DxTUJl4g+zp99D5NVg9QZ03oFSqHSxUhXB4hscJbJQQCqNZfAhGALZ4KFYggzkD
k2ZCGKf6Qhkg3XDPNKi6i3LQpBBkAvrPDTpcgdgc8YuDBYJfhtY5wprcZq4ACvduQxnGHnpC38HOVOEKgfsvceDcSEi5aMtim8VoPzyoFKwXcHXQM3i7TMl2
HJ12CZUDDA+4Uh6QnVno9flgLAcCTBHLF1zgt3+UF5hrkX5AcHA3ICy0FxAq7ASEiPVBCIc7ZDodXKnBmf/bZv9ts/+22X/b7L9t9v91m53HLQLQzoUPrEcZ
t0xnYVxuYMPx/TyArmv1CmOjjZJBlJWmzK1kEvYbvoYh6TdYCABf8PA8TO+xJGyMnYGPc8DfLjAkSiYZ3KMf+CAGUZkeK+mUSfpRdisDfjF20gh+v8LYgbaS
LkC4L21gJxCWMrgtD1haOCX9qRzw6acKmkMSD7gJ7DG3mQeLoG2WqxKclA3h2N0kjdakNp1KEwy0mXQqbTDQmqlTq4KBXqtOnRgMVAGoJgRVDaEhVBMBNInF
hcliwuvSyZMSBAB4JDNwa5q9Qt9eAtCkHBIYhlwrqOayiVUDHIA1tbyqBqi+Sl5NCBCtC6sq/fUAP5RypYrfpjVTtF4Sqghx/ZXBqJVyQV2vNVJdXlUVqsuv
qhKtq0IVA/XUqJ6QSWrxmphLSgGbNKC6SthlTZjasLKK7TIvYGC36tCjAMICmPXw2NCFV2GBi7LRBsZqgseMgooQOAl7OTb2INz44oZcoUpAvWRDGBYOucgD
uuweOIPqJD6Q7SLgGw8IU/VeygSgiYgCTrYjSfXPPwtDk4MhfFcCFEohUTu86H/cXR3owtFZTdoOvbTO6DHQRsJAjQV6HSfXyCQKmUSukmGRw8acQjkkHfxH
ogzJ48NGKTPpsbIWjg46NapMcImjBJ8gjdgTrj7/1aEq20aOGDRgAorsrQPOdEr9RhpqJ0yQoMSILHDHRuyVFnb3XYGvnIk8ncSP16tOwgxPEOETw9Dyoo20
KpODT35x3odNPmF7BqIRgjTBC204XnGTBhyiaIIfldCHMlJk0oKehJKIvAklacU93QQmjX0XStJK+DIUnFz/s1DgAz8UJeG9DyVpFfJCVCseaREIfifKT5lf
UcoOjoJRIuS62w345hIdZhCODCs3SwFUoHFMFIlGKJafin92SAdhAaxHx4/YeBPploN0gognz+LfGVTohW+DsHIBrzCzJx0d3jzSYHDq0GtCccPxiyJSoSCY
KCPDarTHDurDyZeYGLebMumjIeRZlDKLSmZRyywamSVBZkn0BR4gEHuyhHtWhQx61iRcj/5T5WHgeQaZy+1k7Jk+/iCgq6CceUYQHsuyDCaZi7Q5ZA5gNcLr
SbA9kv31oVvFJJvXsT8n3gFCEWSc9zoFZctzAZiVJzBaRWyeywNY7nH44OIOmAQrga7W6qCVhnLHo5CUECswVAqRR2EANe64KiGHTjwP0kYb0HL45YbXU31o
8uFBADukIjiVEKRaAGglHSC+4/7I06G0PLpSC9fOrKbBO65xNNqtkUp93CMf6JFCh5PJdIIlcbgRgh7agBnP9XH3f9FjdvBqcR5jlXmsMhtl9/iCXrjLo22Z
Mld2piybNlGMzEjas4G0kB4TzchwN2SUzUCZZIxhNPAqwW3baJPJSvlvHKN9B0QSkfMFTmcjR8HyG40GOycZbXd43DLssmSMww2PFjhkkK/w/C2aYqE5CJFK
QamIsHHlVgBAW194BcKBhbMVWOMFzjlwqQ6UyRCecgjrc//v9xuLG3u7iHbFDbcBXaSBdxwhGw61ZATcPWLnQ8yGVYoA/AMMzse9OoN3odjXOeEt/nB8ZDe1
WHz2CVSADKTNSFlQT3ibmLwNM7S15d80g8duSCd82kTHxhoOMpdtg9smY1eCoC030EcXCDuxuYGXCoQNYr6C0BF6VRQS8FtmS9Ha10Z740CAbCUNMrixhv6R
hiHHr8BkoSpsE/hmP9wplPDcOQhE8/x6AuwC7CynnYBD3NBdYOBGC89D+USYgixBoI4JxvckkCAQjlNANq0eygficn9gZ7Vgt4dtAOfxhPVRVbCacvvNETuJ
6GmgMLiEmaasJpf/WBY/thUnzkkUsjzh8YhcMFRMvcJVgF9yWypZxwTEqnI1LMAHV7ZjtN0DJqhylVxAAMCMVrYlK/AXVaoJRMJEU7ao1WCqzG4Ck+OgjVnA
QgFvCiQYmACfYC3BuksQ/NDAQ4EVC//5CSS+fIfiD1vhEUP2PKEMfwFNodzcB/DyNtoN4lqeLmD0cAZJDJEbCu0/W8Fh8x1eAA949Qh4wy3Ap1L2EfyAgIV1
9NjdtBXEDMC6A/Pq16ygoxLxPpHzkdzJSC4Lzy+D8Ye0kjYs3iekJGa/eNTFzJeBMeX6QvwV210/WHiYE66xOTjHTxzZ2RjGbYHGArAALPxoEBWZ9Pjog8sb
jOPfMhCsUPm5A5kgccD7knE5A//Lq16d0Uo7WAFE86Xj3i+RcqENF5sJX4zxr4JwJImecDWQVihe/jSDkQETa4d39/UsxAOEgEYnROQZKf4EZkZ7I+k0AYUh
TewLFQis40Hbc34X+Io8YV2kpgT29oG6PGjYugF0dKJXJ8ATPj5AQEH1iT1IIHc5CcZuBfwBnATOGUSMaGsKvUSiz7HQKOFEIlcFucTFM+wGld6/avW/reJ/
iBI/Dx54VCf0+A83kTqsZXlyrsQX+niOHN368wVdApRz6wZf6EpC7gIuOSs3UIK/8+R4h07h858WxgAvB2KjnkBJrr+EM6NyuGJX+PCzrehDyXsimQ0ZpWxJ
RnsV9xoLhqiCL8VxFdCtQYyjiYCjYXEyhicoMmIzRgSoo+070DHuxiELUGfIE1iYOEW1PEHKIWsiYmr8eJEpQnrsC14Kn/+BWTk86QUA7Gsd+FMdclmT3zMp
i+UfbOCUNAuHFTPiUGk7VYYc7mVkSDP4V0ABNnywABUBemPBbPnPkcNPjcL/rVFAQEIAkAAAwBDCPtkJswcsfzOBhyXw65g6ZXtCyZbDmBpMLa+Ui7MBx+Bm
IiTAloNvHfyWqNrjXywKoqH047AEUAuc1geWdYG7uMChYbBGAUfo46EHVoKoLE+skjZCJW2YSoma8JVQmVglbYTuacN1LzkxfCVUlpcnJ2xewFrBoiWMPBFQ
wQA2dPlBFVAUAEjlApUF+sIWYpUPQ0yJ9AZWUVUIHzUOzYkAWYGASiEw2JQADG1F2tBCXKBjvCGEtySo+zZ3oG0xI2ZzB0YX2XABTD5fITJmqs3AY1DIZeRg
KgZgEiqCrMbICRVCxhNlDZCOYHQIRNkKTGF0XA1G5Y8bYeOBm60eGjpyEDcjpXZTNgfadsYWwgXcFYhr3XEQG23hyyRA8uF9aPAL3TLnojnwLVMh/ZHKJEqz
Uyr1Z38gZWANUUxoJW3QwXAhWgCoU/njNhjBs8dSuYWrnxYPJ9Q/85pAEYVIK+yLiqEtWcDvsVCFrcKsVaAV9iQv8BsQ7hPmtuRw+eoTPHMrR2wVMgH3VBCg
Qy/uXwCLLorlONzCezXc0Q0fH6hjgSCogJswKqhcvNcAQsUY7rqGPqIThMFSU0ejpo5KTR2gpolIShOFkIYjE7lH0frj701iRDKJUcgkcmS0Ecloo5DRcmSS
I5JJjkImmSOjVESko1REIQQQOErKyJSU0Sgp/ZRUkSmpolFScZRQjBOaPEYRh9wCbEtkuZZCJCTSFZBYCxDXqPJoIaLQwpQSfVFlyQIEKaqkWICYRJUDCxSC
6JNsgTMcfQYBmjoKmhqjReGEErNCGYUXSswMVZQhqPAQVFGYpsJcU0ehpsbU1FEESI0lKCEKWgJGQ26Xn8UBMFO2xRcQWvAFgUiqBaIMo0g0OPRH1AFidE0F
0DUB9ERFdPREhR+dW8vgbhMqbiUTTAOXSwiJCi9oUI4YKAAvVxxeCTAyEN+o2EiEWXRlBdCVAXRVBdBVAXRNBdA1AfSECqAnBNArwBhlgDOqCnBGFeAMFKCo
6Fo/OhROfkqfFdAcIrL9hrzKAWa1PefekxJiISSat4c40V0Daj+yU0MjBliRHZZKibEid0uF+6WK7NUR03KgvYgYG+HeayL3XoN7nxgZKxFjIZuC8bBJyQGR
uZuF4M1jmD/HESGbAeNBEL7Qh2L9zoGH7XiLV9y+4HiklMPUKHiIEcaEsTOGazRGC2so2IU7AASK/WYlI1ZoVUKftOJMCqqJxiHcTOaKrJkRhmLN9JOwmSLg
2Ux+PJctAp4r0KWILMQchKkDAmsxm6fkgFoeMMLyGeEmR8VN9uMqFf+vvStrbuRG0vPsX8GRwtOqbpKqixRFWgp7PXbEPu0xOw8bXQpHkSxKnOY1LKolmaP9
7YtMHJWoAuogpR63R+wINQlkfkigUDjzqCTGwRTjhXgYaQVOdXjkECaqHkamO47TecobH3Pwt2h9otHMHmxHHIoVTE06ypwSEqRnYY3GaRlSn2CbTH7y48uC
2QrWUenh+lg/91vhUu3Qcmmx1qo9HVU1ZRRa8IpHLG7aLcIvDW5Mib9qidzcppgErM9dqr6Z2UOLwmkmo+WXFR1xYJ+/u+jyS2e+BRcX0Hyjizom02TCwBZE
4YTfD4h0STVPJ0USlsgkVVdtvIj8fXUXDyu264cUDiX4uYZKGsJ7oEZCeRiayoNP2/mH3xbHHm4bzzYoa1jOGpaw9spZeyWs0UdOFGVnM5Egj87gVDQCHjaQ
wlBa82xHlAbcDQv0ekeViOw1itxlJfai7iFl7mSRvW6hTOwy0Ueg/AX+FCCxA0FOS56escGPlWMOTZXld7bJ52SbJmY6mSvoWSF5OpYkMvktF8/HW0GeIHJz
eTwHVUpkl+9wB4R7LVEEmJCkGHRCJ6RxKHSyZDXVaNhvfhtACuOxLPKFSSK8Q8jRZHHbnruaOMWwGJKAwvB8CiKjbIyT3UOSrPb5qBt4hyhzM3JRqjlGR0bG
y7YHn8sotcpoiQr0NoarOwhr5oofcFgBv0vOyIHOQ6L86TjmlCN4CsIvofIlTTmYr8CCEqpA0IQlNKGgKStNltUvoekLmosSmgtBw6Z1mRwBVcTjNsgBxspP
wlVyoEcmkni9qyWDyxW4TrM9vyfWljK/vD2f4Hq0lBJPUJPFDN9c/rrAT95b8e3FXPo6Zfm53qxwaAJB2m3vVxM2cHItBnWQniwW8w1bMZru7wtn+kqbQhyd
2wme+M4o+y22R5CQTrbrxUKuxPckaZzcxZ/nqKiCeXDTCUrpU7CU2ZviyWaGNE5GzLY4m8foZl8IyJeR4HpZz/e98CIcBP3wghKyrYu9XFLmcpqjI09cEMOG
afNIeNg2pgZPqPEU2sHA8yHPk5a13SNUYzoHZeDpNdeMIb65nD2xOzDpKpFsvGOX2qs0gysBKL1WJdiOPtc8QuEBWxENXYGT7jVrdbXSpqmOrqUCNhWCmQ3A
jdl9wr6jFasDoVt2SBhVCV7lOkCcsgg13ivbIlS2qIMlSA1gWfscCudrcMGxcAGBU70Ke1QdKCQsVnMap3fJdF/0fcAzRoa0rE5aJzS8PIpSKBHrpJrysqRE
1cm90Ucmy8gQN9s56rIZKEVWRsuEXsxMlJhB6NgQMY7L6qVTEE7uhXRvd16a0RL9Q50eleQZ2S0b4KNTCHZ5OY1uisqJIotQJl5oo4QspMwy2/rP6PyiV0MD
sqFqZp0y7OqapNzWRa+gtIngYNIdnQcGXGFS2rs8RGY7rF1cYmTutIJSeQeuWd7J4bKaIGvKOnDNsooXwNIpVOe/7YBip40O8jjVNEnZ8mwCqojt3O/o3LP2
PkJ2SPerLMXeSLTklmd+oMv7XcLfJfwWnfdcW0WQ4JAqlCDbheelmZSdCWT/1YTtHyJs3yzsZr3J+cLWR3qezTuZGPbb5Ht07lurqWaJ5hUtRbdXVZYI0aJM
leU2DjipmUVWBLzCYlqz0Mqp7VZOWlZKni1o+WzVJt/L3lA1uTVvxFJ0eyPKEm1vpTa7GicGJBMep8vqJkgOqVspur1uskRj3cTZjNQhLzmfgaOVcjIfqYIK
qgCpwgqqEKmqBONy9Suo4IxiA5dCuo1e4ZwCaEhjlGu58hOnzWPWKuX0vqCuXYAvCwjq0QeCunYBgSwgrEcfcuqa6AK7X48aH9GT1hdLVXC56E/kmZpVejdP
+iMtw/QkqF+L3OfEQS3igBPXE0SI0a9FjC0HCv+SWFhMbHakcUw6x0BAm8audywaZkfqaicOOGlYgzTkpNFHL/wMV+uUA5JY7pa0wrZC64YRX9YivuTEnleL
GnVugNyvR479YkwaoFRnOuTUfk1yX9IPatIPOH30MVl9jiwxp/BgOAdXEqFKAPJLM7y/Ksc2oOOFGdxdtUrKgYIW5JUp0RDvcdrLOrTw9PEwV1xhEHNfeX/B
/UxBgECSieEWu9IXFPHQIA5IRIaj+V9QhyfCzVFbJ9Y8OzlSsMAGHzSBD2zw6NzHiA859QsouPBSJSxuzfiL2/roOTdfCjtdmrHTZX3snNsygh2dCz9UTQrJ
ubCSaLan2OQh2p7hY2rBThtgpwXszEMXmB5QB6We7v+IkoIXE51Ybxbp58TecIIiAwW3YWWQkF8GiPkZHLomK8PbiUiJVkBO8NzFRgc3EfuCp1biTIt4T3NG
NWgELvfQVgeZU1ZhCyqBTh9UOZ/mmKaKSqBLJ3J18CVtVQmKDpWKiPe5ve4NV/RpjcTJOxcxEqkREe2SDZbKPH+zZVhPJJsnPHfhRydePaE9e3ZthzQymW0M
2dT2qQNufR7W22kHfw5VIkOBO0R+fS+UI4q3ihoVKx7fXI1OJqo6yQ3i3nb0KqZBMKLObM/3+bM2apcuWcS5u+nAXTiNUgdde+vRGye1lFwsFI90bOT5TMkk
jnJsbMVsxSguAsw3AJTEil3Ilox/v2fNYGPLZ6q5SZ7S2BhNBIpZXDDYWAvZilHcQJivHvgLwY8X9sZDDm7PtrtjoLd3+5xDMeyuQ0rx3FXO1MzEKptQStfM
IWfJp/Mb7HgCizvaACLF2umE7x22s8pi86rEXpba7WXJfZLcz5IvSPIFSe6RZIIyIOSDLNlzXeIQqCu8Xi7ERKkcU3vu5rHl9difDjjCzBQlia/mtnSPGUPw
V7j3bvWBIazBMCLeSRQtdQDutFu5dOKqm2YW/WoXcovJIkXVP13m6y88gLq1qg7UPlTd+/qqzhaBxar71VV3p7+ZmmC+ty/4g9cBUADQ+nXxH1eKZvX8YBYD
r6MdJ5fJm4D6nfpttYK4dgvdfd5rPjy2ftPz4grMmjd5oeFOgdaVrDIsbvQNyw7hXWeve81XzaIlZ159iJKB7vV3b3YqTxLOMr/AqpSC/3r1ns8cp+j7nqKJ
tYwmBOOZzRc7FT5Y+P7XVNUz1/9asvT8ryUqLz5aaub3X0vmbv91tXjh4F9PBP/+WgqpBKrQ8zrsfw9VyVwvk5hcHRGD6om/AO38NUqbqk60NTdQ7fyChKei
Djj4Q/2UtGV1p3Nca2zXy1zSZyaznrJbt8Wc3s4GoyyqV1vZVrR5E4om4w+orZwACP/KHZGe/y1M8ttSYRn9AICnpac2rH8hS3ddNCpxXK1aHPxqt3WHp3Y2
xxmZ/GVnj0+k2AElhaM9XDC9ggcRkfaLbsoeuSL7qirJn6SlZjzzq6oPDueW6mDeV1Qb2Nqb6sHSv6Ja8MjGv+3B8itqTjGsG9tT5H1FteEjprEyX+WAmrNS
zFWpav79iiqKR/mmOnJDQ8mFpwt6/CUVQLYQ4iIlfH6Rz7fw+YyPxOLYZ4GdRDTzLM+pbmFKrfYU5OZC311gxKZiEpqKJJOd7mzpPoWDY+7+GRnzCc9dsLJh
UkXDgXCHB1a0LGE4wJ+EAD1KqWz8RXM1Zj/P29dy0RUbaALdJds1DVfOY5SogVLsUIAKB1a16cSU3drhWll41FgG47m9aXIrmcXJJMXjSQyw1fe/Fapem/Wu
WjSg0qEwhYu2vV/hiWIWWwsWr2C5s0uGIlN5sbuDBewQ/zp7cNYtnMt20bVndD6FYLI8v8XTOviD50RDXdXaKdW1PgReU0lzXljj7TUEOkxJ7gBJskNTh56a
GpDQsa0ZCrOioWZPD1pEjsWgvuiIDjx/HWbqbhIVXZoxUeP0jAdP5r7ZsBtfZQ7abhxVjxgMdqMCcUSooxv2j0NHQ3pj5RiurAxCgXUmlSldrHdXkAgXMpPt
HD3YW0QC2qhAzCWC1Gh4cNMf3vJfvI6ZQaFjsSgsiORwbOku+Wq3vU9uZPGYxUoXmRHmsuKGBq/CjtGt8AuVl11oOG1rdz4EWXZXUgC9MrGV1aF1wdARq92V
mLfzZYrsSOarUjkIGxXAKaZTy3cl+A2lMm0SNp8oX9f/h79VC0RD4T5itQbtoMX6gY3G0ocESWuCaGknsT6B7jjMdMRbw6FKr9REN0McimC5+tQkqrwGrcZr
BAfu7CPqb9Li4d7imRKY7zoXFqZSt1MXqnSxbnCtkcoa2kS6CljTPrfBW3TSOYSM3mgP6PLS6lS8XKLVYin7FXRdshrT3mQs3Xr3S2KYCKy8goEpzolVFQHD
6EXK0zoPq7eXTha003NYTY0MvtkFhLiFAiXvShTufN3mfhd1egWqcNdeE9FVfJkVdyVrbSvvHPTj4nhoadiN9tkZ9AJeCWKzbbOotpqX58xpa/E8dxcxCAH+
o4fwVZRN/Dm7kkYKigFkCa3NoLuuoPWYzDusLl93w6jEFSh4RruQDreOPM82vXC6xoYwTQqy72VE4cYLzmIJ/S9Vlf4RVemXVkUzW/R75fU5xkSycZE17SX9
Xln1cNQtr5SwQCRMyuLusuL5HmrV16ioGiZ+l6WPWGmAFd9JlQV2veV1JeaAB9e2VnElBw1KBKMpMSlHKK7RoajCIFG9qxKGq/jn1cMEVvEl12d2ilFYIhQh
DGsDgaC01gRXlfabYCO6YYKRaIjJdlJ39R3Pk2S5W3xCdMaIvv1daDOAavLkPo2Gv7L2GeL3LCiJq3JRZ8UX+QdoIvm/I00k2iQYujPfKsXYWhqPKLjYmrRB
wIPJyCJseXuXNLI5j7euklFeAHDHS1TIercFcknE3uBJIoaXdBjzGWpfWopMFEqp0AQyBCp0IAxVzaOWy37bEdEaaP+VacV+nFErdzby8Skmw9k2fYYZBDZh
kOM+4NUIfm+vRq6J9BWOa22wl1pbHS9D3cWWYdo1FV7sZG0rHTicqNVCh8TsO6bUA+L75YuTu1bDe1O5f317r2wtWexdPLtdxVR86A2ewkt3xdrCvXK/5Kc3
h7YK58a/4PdOHlsb7ivUGbc5HGLZIXrGajhM75oOyzMOemgOtzvikoDf7aAhUzwR1zpD6p/Xm22Fq9z87RFhunEsrnkZt/CkS8uENS0r9C6ZfGLi3qg5WZ69
k4KAVFLeOOWOx8qLIJvMXlkJL7zFfRWZauyFTccBeKnHT3kj1TP0ay6UAu5lhDqHCmfqFHpQ9DG61m4IUWAYNvn90g12JXATi6DXtOtolNB7Sv2eGkvjV1ni
VeSFET/BhSI18hvH6kfYXhYvg4ckMMMzWBqmoApKOo+2glmcTlfhknNnG3Lt8+aqsjhQVTkNXWUaCwXJ1tVdi5DV7lfp51u8XOYObjgkS3OauLopYvkHYPkW
rKApkLl6YVMY8KcB18gy9rYaqsly+CMl4LffpnFaN27VQU0rdRPsy28ZXkaOI7YNiB59FGvP6GoT3yZibtCP5Lgcgg7Jbmqf5dkKUfb6JvCXNeG3iUCO6ExC
kPM6MY3Kh6V0NPIm1Xww0B+YvSMKVLtq0fCus3ksVVbaZ5Gn6+DxGaQckU4jJkQZNZPLZ8aTNDd61LEquAdjdTMwamimrSHzsz8foO2zfsXgLMGFr/Yrl05t
sFYWyDz/6sQ9yfvmdi0gwirNgqHbjLr80Om3shs01qdwcbucFut18FWuf8BVLl87GIXN390aZT30Ntc/5DZXF7Zib2JaoJfvSmqs/s2gVVpHVmCLzpCxlErl
oVwpi3XKC5EBg9b3Ow0YCW5IfKHkcb7LenKmtJxT2adK/F2vl9IzGjQVgD+OESgBAz03NWayBb4ysblf7dqeGUKusdvCbYuJCKxzOsv1NGmj2qG9aZTyf8Dm
NEPb5OwBAos9QJDai5jFU2z6jr0AaPcO8c1gg/p1zd4SgLrslWPhDdWwe9mzY6VsxuVy7dbiBSzHpFqw2vRUDg0DUF3gx2GnATIOF/WhGyCzEax+WxhF5ocz
9vFovWo0FAk4qV1RQCrX5bCB2eRqNppxOPPdcx666hLailw+ROaha4yO602yomPjfKUBslxtYITDv3+FkVE2i7mrYas07GwZoNKFqI1J/TmbYY3qCkX8Cs0F
M7aaG3r63MAhczNDzzIz9FIbPM4L81XHho19zj4rSBicExiMPiUUcKwzgsThAyADAlsmw4RQQKyaD8zA+emgBNYyG5hxC5NBKXB93NxUUNoKurhKp38Rj5OF
6qzpUrcIwNybV1FdLgiS3CarbNkJXi9zsiDBzau51DTuMuwmEHL+XKh3hGw8zHYVx0R9cZsLKLZzEquulKYN3sFxavIyC4PaCsmV4yVdZsFsa92v3UnTanfX
wQ2rDyY1u443VCn4MM4yGxu7s+eOpzSKV+tdK14sWvFq2jrLgvoOwDTW2WMQ4scFHPt44b4yYHkFaEhA02UEB5mAsOKhzOQ94P1yNfTOO96zolMn9FhXrGZ0
5oMvY/2GJMtmraDdjsAdUy246L24KfFMkNfvHRnMWKkfZdXzfVG9OfjUwF/6/WbToLCmMkKtjPA1ypCPCdoKVONz+vCYjMHdgxph7zFgObKI2NxgS3126X5+
iNrhoBibm2VjLs/UeKtDcGe01eG1M9rqENtAe0RsX509KGcPKtgrgtgOjgtiS2P1QrmlIWSBQIZqpGEbtYilPAYkoayObooVrhHNE+jqBjkE2nrRKZCyUSAG
4ChxU66yQ5sX6rCJG+rQ4IdaFRF99AIMHJmV42FQOaBQrgx4eGXpygB/GQeCgRhsprwjKJs9bqwHySKKpszgWiWQwcdl7WoBko94i3T2xm+Rzt44yDaw1+s/
nNJzK0g9N6OtCuaCcQyWU7X+fpW1tsJ/HV/phv7VF5PZ4hb6Sz8UvcXStKERQy5UYJECG5z5ZK8s9vjvZ8xbLng4VzGXYUwCriuEuTifsWdWOZ/hYwOWB3Aw
WyqwpKRjtz/b/gKDs21gZvktll9ktA/63lFDvkdHfCi0dMQHgvrjONahRuRmoKsXhQgpG4X5ERwN4vYAR8lorrJfL/CEKuI1o0MY3qXLPn+XosBvgQy4T4s+
QlOxtYUbfRt98KPupVy0ZXE9eu63rQ8tH7OY/JL/ruO75ZsG3yXkDx2/X/pG+X1CzddufunijQfS1Tn6pRx9jeOI+aII0SuH6NWAKBsG+keu/fra2k+WvekM
Kl7LAaF+xenp+Xv1kFrEr0TrDJ/j9ZUv1irR92we0z1PlI5oBnqu2Cci0lDNPRmSxsDzBZUGaUvI2ge+rD3MpRiiSq3J8NezyDKu13iWpocLs2rpRIUUfKri
7K87JpoqHapK+3Liyq1QRc4xu+NisXLVEn3f08GbLknh4Gv7SZ29YfRjOKgQXeLTfHW1Starm9Z7pyxasgC55QnReeBaQcx3FAKooS7bEcXaFdi4KK2gqLpm
NoDnQhRNt3s2YV7FdPzFpKi2KzeZGeSLFw/kwDY4pjccL0Nl1zA0gGyBSoOs0CrNa9uKvbKANTVCQ3vnqWs44Nkf6JcycvhnSFzDBMKzNm6V1q/1qX8ZpeQv
IOTh/VMO+8J6iSHF2xTMe6U5E09ge3+24IAokmX7B89zRuWbewwvmUO+A9iD2IIKtsDIhscUgpGfUORpxGmFV+O0woNuyBamf/plvkS9fGwnOJprsQRyPDfS
1HYpx3r8N3DKOkGHj8AkEtjeYYiJglwq/heN0Fosy2x/RhnTO9ZjPnVcpObrXUyBOwdFB0Zo0Rnbky7iNI3eR1fRO6xR9I5BOKqCAYAA7RmnfH+Fycpkxrb7
L+8e8LyaShIeJElYIUl4gCT9gyTpV0jSF5JEH4r+G7WdDz5ReOof8j4h5Y6HX62pjtGVqrXYq8advkqoF25VSCa58Dp5s8tgdjWi4nKMGBUO8s7ZYTyMnTcX
7Uf4xjYv6kWD29bT8ess4g8u9aBFu3hprtnrqi6xr99r1yWUQLN9kAZxcGZaNIOrPkU9/CRFlxkmJyUzzlRK6G667axXiydCKJMovfXKqaZywpQf6sE2XBRM
lPm16/31dMqHQk3n4JqQk5t+RuwU1RGy2hXPeHKGgsXHUm2FIod0I75UwJLjKLZooQypiAXDKG/fY5/0i0nCNTDqnpLJ0rfrRZLZ+rCctkxDw0tOvNx1No9V
h2nXyKegbtr/RFlaXBZku9G0dUAbqt4zw+Y84hzyS7Twb0q88kaXrx5OAcqz13Vc6frLxKZiYEp+cxRMySqmnJye+HVscFmWKbBzZvuS+7p0ya04+WIZiY9c
GBvVMD90lVvvogrnBybHjVBii7q9OlprYK9sXDPEOH3/yTSB11ssGAFe2yXhoYUe5pzQWBpxDnj5Wr4IDy+4llfCWlU9xrHg8/P3cmXfMtk87NMnNmI/Dk/e
n4zmq7tkO2cv2yxepAn7yda88YL1/sV9MnTTEiR5LVUbjZtIlCCKdbYd0M6rbCwaSLMqwcuZf9RG9fKQXGUd/B/Wr5ZmhnBs0dxHokL5Ll7dLpLrqgc/TW7N
cGjUkKGt7pfjZHv9j+8YIfTD+LYS2yInsRXI4BfJ6patcuuDu1XgTy8KDoZpDZ8tsTs84tECyss9WWW/+MIPNmcP+OJN/2KPFa+AZ/FEKK/M4uV88TT8cb2c
T1r/nSzmyYy7cZDeHGEg4yny/jZ9iDeaq4fQdUfpdjK83y7OuucTgOpsEYptNnZs3cAIOhyp+8CWWb4DIcPi3dkJ/jpxRver+YSNaB1Wydtk+NcPvtu5+Kn9
1w8/uJ2ff2b/e4EHf3t+x+sF8O3nHzrez//Gvvk/9uHvn3/Avz+yvwErLHA9/BawbyF+G+BfpHK9oMP+hPz7AL6L9B/h+0/43ff5f4juBj7LCQL+/RK+c46Q
g/wA5foe52H/8/96r9LYF1WNffEv2tjD7XoNsdKEjnG3D6qzIxpSeXg6myWX0/6IRjEYnnquP/DHLBH8mAHNLJ71xE8z4Wa9wRVuRitSLOTCmxkjv4h7lyOT
Cenw1I/dqQtYmXvq0+kkGScxTTOXwL16n86CpD+NR0UrxOFpOO77fUAXK+8MurjyynDJFdDwNB74gTsZqfhWw1N33B/3XZbyEG8h2Njw9GLag9GgI4yLhqdJ
MJmNpyNxRzw8HcSxezkbcdd8DGFyEV/4I+WpBlJYT+plKZpgSTLrz2imrI03CSc9gqPK92Y9rzeAjDsIRHQ6mIaxj5WQkdWwVwST8UjFVoOUqR+D1Co0HKES
weEIVRbxbXgaTL1ZMB5lMd9Y28d+P7zI6EiFWAcKk+Q5f3e3Bx0b8BrNGmmSpvzHsDXKJcP14FCM8CO+IE/ZhnyZDCEn1/fZSzIJprm+n/QSd+arvu8n/kXP
M/V9Raj6vn/BXskLS9/PyGXfT+KLWTy29H2P9Xwv1/fDXjC5cK19X5Ug+n5wGbh9z9j3x5NxOI1J31fQhr6vcLW+P5tdhvGA9v2BO/XGWt9PBpPpgPb9MAzG
fdL3L/z+ZdxXff/Cn/RQLNX3vbHXD3xb35eC5fu+qnm+7weBP8bhRvT9rMCs7wdjxnxJ+344Cy76F3rf9wP2gvm077O6+diEtO+HE3/Wm2p9P+j5k75r7Pu8
Qs9d6PGdeLtrdccQUH2BU9sppo7X0ydnxG9ZAGs6mc3ET2l01e3DgU2G8fdyDPa+TS+nFRi3eYxbuJTLQPqzQUEQLw8y4SBCapqzETlcFprzpHISL9RyEok2
nbnjkOakIie+uGR5NGcqctyJe+ld0pwFz0H33eWtG24eZRKckk3iDTfroWhLA5q5nQcWNJr4t/V8VSzjwVAGr3GuDJu8Yohdr1boRChO2WbpRluWEY9lKVts
Q3gh7YwOD8uLMDdST+VJxXxTt5doNz4Muj6a8RhFaNVCFFToK0REZZIOuPwuLnTEIaD4xY9NxF5gRKYBt+UKU9+hO4LzvG6ADMroYsRlFskqwC8/RHjhGhTO
lnInfwZgAUNjFe4f7uZsXwSnkclws+UPPtNO2SazZJuyNfL0HnzRL9dcwRh/Ovv37eE4gVGpLXz8Gv0suN4y/eN8Cedq8Wo3Kh7k5EkK51KmveH7pjtB0ybw
CJBfDwfhG/Kyulg4nhpz/FqfI/2UPDSRCekbSEQt5mu3HUYsyCMJzer6RZMtYH0m9qgnnxoVI8KX1+4X0i2eGYcfFTctvRMvNndxdsrR4FgGLudzmNQPwPH1
omhNa6fxvmgdM3W+Bm9X5szgpZrlEDEK7hiOFyZzw96wNWhkgPwhW+NTu0J0ldoVg01hGdpLtZMWt+W44azZwXAWEak+jwyXVJ9DxVKqz5IFWmrSgcEjan36
ygPxwqAoYjo14ICAT/XJSTSog5iavvKU9UWHQQoMt+cNRGp8HweKec16b9Lgbu3k5Pn7T8nTbBsvk7SVbuar/W69zxbjvJOeBX244wBV7IyYm8a53yqHyZku
Ib1ra3sOWdyrNWEwPcvRk4Vr26VubwrXTZjtOi186YpAPK6ZV4SozHBaor65fBETzXVUFDYYh/JUkObk2uhxvoMGLTYRubKq00K5W59cA+Xubeztoy6lcq1Q
J93QONmNWUnbyPs8aJpv/vD2eYlP9xyDjXXvdsvFa5UBM3k/DP8gvF/l//f6rie/83Q2Uga9P7TcL9EA92AG22r9qz7/7/745//48X/+9z9/akEPuP7mO/iv
tYjBXVuyOoEEtu9j/y2TXdya3IHJyO7q5H436wxOZPKKDVFXJ5/nyQOcJZy0xNxxdYLr0qtp8nk+EaddbTlr4GBw5bUlFxiAXKEBCMDu5rtFcv1fcADbAncD
353zFK1AcqJCyvyhxWaxdL2KF61pnN6N1/F22mIDYus2ibegRLSEHr9NUQ0Yj3jTLhTJFpafWO7i6mQZr+Yzln7Sutsms6uT7nm82XQfkrHK0MjnEyh/97Rh
Is2XbCFwvlndZryQ3fEu/S6kaowMdZF0duv7yV2Hg+g8A1fykEpzpuV6DFHPmUwdltDBxiFtkDVcjnsHVy189UPIxSk+0PIWvd4vkl0rvXoHp5nv2JzCFn9X
izV7ZH/Zrbesit3bZPfvu2R59o4fksM90DvnH/9InyfxbnK3f56uJ/dLBt6VX35aJPx3vGNi7bp4c5SO5rOz9I9XoiBHcTHU7dNfREz3s3cfUXoi/M07pyvF
fycu4N49f3cuxP+m1RI1Ec9luZ7eYwtt12m6Zov5+aqVbify2f4tPbnWmLOHhFuN9C5Jdjq3elQ4fE7SFFrvXLwscIDP/pvOP7fmU3xmgM9+Ao3IPOcv3NsU
9PZ5+7x93j5vn7fP2+ft8/Z5+7x93j5vn7fP2+ft8/Z5+7x93j5vn7fP2+eFP/8PMTog5gAgCAA=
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
