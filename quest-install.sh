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
VERSION=16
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
VER=5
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
$ver = 5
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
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
98u13XeO3WuH8VuNfkxf9cZLfR+MOPyaCzZ+VpE/6tyP8ksaHmtqO/ytR1/87KtEw8A1f1VHXBV9Svnj9DVlF4787UNvjBp1+ZwTcmUr3tz1nj8e9fHy115/
6w9vL8151vf/8Gjfebte+Oich1d7mi4IjXtxbvhs76M77XOsv/9X+Yn9bV1n7HDiVvd8/sOFqfoPEp/fdEn/O7/95/B9H/jd8JFXTXj7tlXdm+745m/vvxTs
2mncsbvMfHXgnofGlt22dGFZ1bGj1309s2lD+dRZd/Se2H5W5yE7j93uH7dfedMWY8vWbXroqCmR7q027jz6H9eT6ev4YWUn7XVm72/+dMtup3+/87jIsH/O
On3Y3Auvuezo2ILaZ/fqvGd885+vPe+DLTfFX714xcYXPy1c/Fr10bvH1tywdtiO9fGe/rKbvijesvWjPxs78byNXaMzo0aMivZeMeY3l/+4S3rDa5P/ceH4
r/d599NF+/uuu+bXz6VfvajpL3e+Nvm4dVO+Sh09/dv9t1j+1Y+ryl6q2n1R+QX3qYvLbjil9o2Tfn7K9Nfe/XG7jasO//6lh959ZumPP3z5+NHrD+o/7t36
a8f3PBHVbn85ftudT01+Krv/mlGe23544LyPPnnjqXt33DXxgvb9qjt2euvweSun/Hh+zzaLv322v+uLv//+zZcqXtn0w5Kv3tlwR3fTrz7bdvzYdw7/dtn6
a8YVvz3r+zc/Wl/VvtODI+ubI19v8fZyNXT4ffv19Nz11dhr5k750Lf9lBkTlh1Xvs3Di8v3ya67Ystfb3/UvBPuqfX7xk6+feUWL8Vu6/59frsty7e6UL3x
mL7q4olrL534xw071t78u/3r31v5fCy/acEeR4y45Ka716/5oWzH097fYrvfvnZS76Yxty0/bMcdWq84d/t7rp641y+32W/1z/xfZU5c/d17O9/24Ovxudce
e9BOqz9/+b6K6o23/fOfX5+3/5GZPW4/c78lC+NzH7lg+S/V65TMaYeEP/GPaVpZ3z5vyYzKq57f57sLbl3wxaVXfNM9+sA/rtv2n8+OG/NhsSX18IGXvvGX
RXdf99js13asOH1D88vXxW8IzfxMD14zzZ88fsJ1E2+/4vGOPVp7Ppu19oiXz8vsvfuvmuYEL3zl5oZ95j9f/c6bpzS8clr1k+tq9xwo//zeH99T16/YddGF
h+xZe/A/Dp3StdOKo/oSu6bWXjO+bd7Pb93Uc3bluCmvrh439uXGxsd6D7x3uj7nT6lhqZGPrziq8+l7Nq5/ZV7TslPCfYfuH1qz7+lX9mcSo329iXOPnD2v
8tcLFs257swD/zz6xjsyK4ddqb9Ssc8e2nWzoqObm5tCd1/4aUPZq7sd+vC2b+9+4QVb3/jkN88t+/vzt8e3PvLY8z/SN5572BO/uP/GfPKkD9cec60S/PjZ
6x5e/qw3evT1y0f6v6nedERs5upbzrjXc+gdZ769++WfPzLz8luqz5l48lYNlxzX9+3Nz79w5OjQKeuum7pm8YxMQ/eZtz3re3uvo27aL1wcf9eEK047JP7j
kc8uyH6zZdff/n7O+ffmX67+fvbqib8/4Dc7nTmya/WL255w2PzhX160dLegZ96KnuaB405r9AZXftj73CvRdbdMv2DF6rqTPn34l2Oee+iMtXVzyrZNTFoz
/i+rPn7qhw/H3dYXCF513KRTZz9z9knVezcuPnfS9fF1K946+/a3zj3zrXNuij9/08wNq+Zd6/+oN9x47x92Dh3S+kF62ZaXH3RTzelbtn15+x4jfvnMkxNu
mT4w++M7txnY8EDZqJMjlWN+NrFylxMf2GIX5YQHdthFOVF9fumxD597xtr7D2iY2HP1tr4nbz3Dl8q0P1147oC31t+ydeT0zo69/rLunHuWDIuu2Ofl7yac
9/ifal7vePM5726te35zx3sr73rz8k8ab1lz/z6PP7/pyuMvbb604uLbv/q0atmChbmqryZV9R0+8fCP/N/OPOPm70cfs+XG6sLx780f+OCZ1xcu33H1q2fV
z9r5mN6T973zwfxtpyvX1D983Dvl3y19dPWbrxRPeezzS1ZlXg8su+jRp3//5iXbaYVFH1bt/EL9we+Pfnbj2NFvrhyz02WNp2w7cs1rh83ftf6ujx956aYv
D37s/Pf9xYu7n9jnmYVrz1l0f/KuoxrXdX/3h1t3e/KvI7aLrVlZc/WV5Xcf7D1v2RbFG8uvnhY7af85CeXYgP/54GsHDN9QvmzsqEdmnz7u6tXPPjTcp5//
7MGLr0odcdBlh1554gdTtx5/fWLxdoljvvn+peELfQcEutc/MunPp17zRON+X+7UdfOkT7yRw5vHbChedcMRd3e/Hv7skO6axWvfXbLpjd0mtt04+877L84/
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
SAgA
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
