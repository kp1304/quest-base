#!/usr/bin/env bash
# Builds quest-install.sh from src/ and web/. Needs Node 22; the server itself does not.
# For a release, raise VERSION, and helper/VERSION together with the number inside both helpers
# when they changed. Then push all files at once.
set -e
cd "$(dirname "$0")"
V=$(cat ../VERSION)
(cd ../web; [ -d node_modules ] || npm ci; npm run build)
python3 - <<'P'
import re,hashlib,base64
h=open('../web/dist/index.html').read()
c=' '.join("'sha256-"+base64.b64encode(hashlib.sha256(x.encode()).digest()).decode()+"'" for x in re.findall(r'<script>(.*?)</script>',h,re.S))
p='quest-base/system/apache.conf';s=open(p).read()
s=re.sub(r"script-src [^;]*;","script-src 'self' "+c+";",s);open(p,'w').write(s)
P
mkdir -p quest-base/helper; cp ../helper/* quest-base/helper/; cp ../README.md quest-base/
{
  sed "s/^VERSION=__VERSION__/VERSION=$V/" inst-head.sh
  for f in README.md public/lib.php public/api.php public/passkey.php public/day.php public/ai.php public/sorter.php public/news.php public/newsfind.php public/videos.php public/nextcloud.php public/contacts.php public/calendar.php public/drives.php public/clouds.php public/files.php public/grab.php public/oauth.php public/push.php public/agent.php helper/quest-helper.sh helper/quest-helper.ps1 system/apache.conf system/php-fpm.conf system/quest-php.service system/quest-web.service system/update.sh system/quest-update.service system/quest-update.timer system/video.py system/tools.sh system/quest-video.socket system/quest-video@.service system/quest-tools.service system/quest-tools.timer system/standby.sh system/check.php system/quest-share.service system/quest-share.timer system/quest-standby.service system/quest-standby.timer system/remind.php system/quest-remind.service system/quest-remind.timer; do
    printf '\ncat > "$dir/%s" <<'"'QUEST_FILE_END'"'\n' $f; cat quest-base/$f; [ -z "$(tail -c1 quest-base/$f)" ] || echo; echo QUEST_FILE_END
  done
  # The website itself, built from web/: the page, its script, styles, font and icons.
  printf '\nbase64 -d <<QUEST_FILE_END | tar -xzm --no-same-owner -C "$dir/public"\n'
  tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -C ../web/dist -cf - . | gzip -9n | base64 -w 120
  echo QUEST_FILE_END
  cat inst-tail.sh
} > quest-install.sh
bash -n quest-install.sh
mv quest-install.sh ../
rm -rf quest-base/helper quest-base/README.md
