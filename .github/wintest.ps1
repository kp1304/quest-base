$ErrorActionPreference='Continue'; $fails=0
function Check($n,$ok){ if($ok){"PASS $n"}else{"FAIL $n"; $script:fails++} }
if(-not (Get-Service sshd -ErrorAction SilentlyContinue)){ Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0 | Out-Null }
Start-Service sshd; "PS $($PSVersionTable.PSVersion)"; whoami
$env:PATH="$env:SystemRoot\System32\OpenSSH;$env:PATH"
$pw='Aa1!'+[guid]::NewGuid().ToString('N').Substring(0,9)
New-LocalUser plain -Password (ConvertTo-SecureString $pw -AsPlainText -Force) | Out-Null; Add-LocalGroupMember Users plain -ErrorAction SilentlyContinue
$cred=New-Object pscredential 'plain',(ConvertTo-SecureString $pw -AsPlainText -Force)
Start-Process cmd '/c exit' -Credential $cred -WorkingDirectory C:\ -LoadUserProfile -Wait
$pdir='C:\Users\plain\.ssh'; New-Item -ItemType Directory -Force $pdir | Out-Null
$adm="$env:ProgramData\ssh\administrators_authorized_keys"; $pl="$pdir\authorized_keys"; $enc=New-Object Text.UTF8Encoding $false
function Reset($pub){
  foreach($f in $adm,$pl){ if(Test-Path $f){ Remove-Item $f -Force } }
  [IO.File]::WriteAllText($adm,"# list`r`nno-pty $pub`r`nssh-ed25519 AAAAother someone`r`n",$enc)
  icacls $adm /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null; icacls $adm /setowner Administrators | Out-Null
  [IO.File]::WriteAllText($pl,"$pub",$enc)
  icacls $pl /inheritance:r /grant 'plain:F' /grant 'SYSTEM:F' /grant 'Administrators:F' | Out-Null; icacls $pl /setowner plain | Out-Null
}
function Verify($t,$old,$new,$acl){
  $a=[IO.File]::ReadAllText($adm); $p=[IO.File]::ReadAllText($pl)
  Check "$t admin list has new, not old, limits kept" ($a.Contains("no-pty $new") -and -not $a.Contains($old))
  Check "$t admin list keeps the rest and line ends" ($a.StartsWith("# list`r`n") -and $a.EndsWith("ssh-ed25519 AAAAother someone`r`n"))
  Check "$t user list has new, not old" ($p.Contains($new) -and -not $p.Contains($old))
  Check "$t owner and rights unchanged" (((Get-Acl $adm).Sddl+(Get-Acl $pl).Sddl) -eq $acl)
  Check "$t no leftovers" (-not (Test-Path "$adm.quest") -and -not (Test-Path "$pl.quest"))
}
function Body($f){ (([IO.File]::ReadAllText($f)) -split ' ')[0..1] -join ' ' }
$me=$env:USERNAME; $h="$env:USERPROFILE\.ssh"; New-Item -ItemType Directory -Force $h | Out-Null
$dir="$env:LOCALAPPDATA\QuestHelper"
$cfg="Host winadmin`n  HostName 127.0.0.1`n  User $me`n  StrictHostKeyChecking accept-new`nHost winplain`n  HostName 127.0.0.1`n  User plain`n  StrictHostKeyChecking accept-new`n"
$bash='C:\Program Files\Git\bin\bash.exe'
foreach($sh in 'cmd','powershell'){
  if($sh -eq 'powershell'){ New-ItemProperty 'HKLM:\SOFTWARE\OpenSSH' DefaultShell -Value "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Force | Out-Null }
  else { Remove-ItemProperty 'HKLM:\SOFTWARE\OpenSSH' DefaultShell -ErrorAction SilentlyContinue }
  Restart-Service sshd
  # 1. the Windows helper
  Remove-Item $h -Recurse -Force; New-Item -ItemType Directory $h | Out-Null; Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
  cmd /c "ssh-keygen -q -t ed25519 -N `"`" -C me -f `"$h\id_ed25519`""
  [IO.File]::WriteAllText("$h\config",$cfg,$enc)
  Reset ([IO.File]::ReadAllText("$h\id_ed25519.pub").Trim()); $acl=(Get-Acl $adm).Sddl+(Get-Acl $pl).Sddl
  foreach($x in 'winadmin','winplain'){ ssh -o BatchMode=yes $x "echo hello $x" }
  $old=Body "$h\id_ed25519.pub"
  'y' | powershell -ExecutionPolicy Bypass -File helper\quest-helper.ps1 ssh-renew
  Verify "ps1/$sh" $old (Body "$h\id_ed25519.pub") $acl
  # 2. the Linux and Mac helper, in Git's bash
  $m="C:\qhome-$sh"; New-Item -ItemType Directory "$m\.ssh" | Out-Null
  cmd /c "ssh-keygen -q -t ed25519 -N `"`" -C me -f `"$m\.ssh\id_ed25519`""; [IO.File]::WriteAllText("$m\.ssh\config",$cfg,$enc)
  Reset ([IO.File]::ReadAllText("$m\.ssh\id_ed25519.pub").Trim()); $acl=(Get-Acl $adm).Sddl+(Get-Acl $pl).Sddl; $old=Body "$m\.ssh\id_ed25519.pub"
  $u="/c/qhome-$sh"
  & $bash -c "export HOME=$u; export PATH=/usr/bin:`$PATH; F='-F $u/.ssh/config -o UserKnownHostsFile=$u/.ssh/known_hosts'; ssh `$F -i $u/.ssh/id_ed25519 -o BatchMode=yes winadmin echo a; ssh `$F -i $u/.ssh/id_ed25519 -o BatchMode=yes winplain echo b; echo y | bash helper/quest-helper.sh ssh renew"
  Verify "sh/$sh" $old (Body "$m\.ssh\id_ed25519.pub") $acl
}
# 3. a list that cannot be written: nothing may be lost
Set-ItemProperty $adm IsReadOnly $true; Set-ItemProperty $pl IsReadOnly $true; $was=[IO.File]::ReadAllText($adm); $k=[IO.File]::ReadAllText("$m\.ssh\id_ed25519")
& $bash -c "export HOME=$u; export PATH=/usr/bin:`$PATH; rm -f $u/.ssh/id_ed25519.old; echo y | bash helper/quest-helper.sh ssh renew"
Check 'a read-only list stays as it was, and so does the key' ([IO.File]::ReadAllText($adm) -eq $was -and [IO.File]::ReadAllText("$m\.ssh\id_ed25519") -eq $k)
"$fails failed"; exit $fails
