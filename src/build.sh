#!/usr/bin/env bash
# Builds quest-install.sh from src/. For a release, raise VERSION, and helper/VERSION
# together with the number inside both helpers when they changed. Then push all files at once.
set -e
cd "$(dirname "$0")"
mkdir -p quest-base/helper; cp ../helper/* quest-base/helper/; cp ../README.md quest-base/; cp ../VERSION .
V=$(cat VERSION); sed "s/__VERSION__/$V/" index.html > quest-base/public/index.html
python3 - <<'P'
import re,hashlib,base64
h=open('quest-base/public/index.html').read()
c=' '.join("'sha256-"+base64.b64encode(hashlib.sha256(x.encode()).digest()).decode()+"'" for x in re.findall(r'<script>(.*?)</script>',h,re.S))
p='quest-base/system/apache.conf';s=open(p).read()
s=re.sub(r"script-src [^;]*;","script-src "+c+";",s);open(p,'w').write(s)
P
{ sed "s/^VERSION=__VERSION__/VERSION=$V/" inst-head.sh; for f in README.md public/lib.php public/api.php public/passkey.php public/agent.php helper/quest-helper.sh helper/quest-helper.ps1 public/index.html public/app.webmanifest system/apache.conf system/php-fpm.conf system/quest-php.service system/quest-web.service system/update.sh system/quest-update.service system/quest-update.timer; do printf '\ncat > "$dir/%s" <<'"'QUEST_FILE_END'"'\n' $f; cat quest-base/$f; [ -z "$(tail -c1 quest-base/$f)" ] || echo; echo QUEST_FILE_END; done; for f in 180 192 512; do printf '\nbase64 -d > "$dir/public/icon-%s.png" <<QUEST_FILE_END\n' $f; base64 -w 100 quest-base/public/icon-$f.png; echo QUEST_FILE_END; done; cat inst-tail.sh; } > quest-install.sh; bash -n quest-install.sh
mv quest-install.sh ../
rm -rf quest-base/helper quest-base/README.md quest-base/public/index.html VERSION
