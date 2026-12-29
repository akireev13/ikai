#!/bin/bash
out="$PWD/macprobe"; mkdir -p "$out"; exec > "$out/opyt.txt" 2>&1
sw_vers; /bin/zsh --version; ls -l /usr/bin/perl
mk() {
cat > "$1" <<'Z'
#!/bin/zsh
MODE
stop() { kill -$2 -- -$1 2>/dev/null; local child; for child in $(/usr/bin/pgrep -P $1); do stop $child $2; done; kill -$2 $1 2>/dev/null }
cd -- "$1" 2>/dev/null || { print -u2 -r -- "$3 126"; exit 0 }
START
pid=$!
{ cat >/dev/null; stop $pid INT; sleep 5; stop $pid TERM; sleep 5; stop $pid KILL } <&0 &
watch=$!
wait $pid
code=$?
stop $watch KILL
sleep 0.2
if kill -0 -- -$pid 2>/dev/null; then
  stop $pid TERM
  { sleep 2; kill -KILL -- -$pid } </dev/null >/dev/null 2>&1 &!
  print -u2 -r -- "LEFTOVERS"
fi
print -u2 -r -- "$3 $code"
Z
}
mk a.zsh; python3 - <<'P'
t=open('a.zsh').read()
open('monitor.zsh','w').write(t.replace('MODE','setopt monitor').replace('START',"/bin/zsh -l -c 'trap - INT QUIT; '\"$2\" </dev/null &"))
open('perl.zsh','w').write(t.replace('MODE\n','').replace('START',"/usr/bin/perl -e 'setpgrp(0, 0); exec @ARGV' /bin/zsh -l -c 'trap - INT QUIT; '\"$2\" </dev/null &"))
P
cat > drive.py <<'P'
import subprocess,time,sys
def ps(tag):
    return [l for l in subprocess.run(['ps','-axo','pid,ppid,pgid,command'],capture_output=True,text=True).stdout.splitlines() if tag in l and 'drive.py' not in l]
def run(kind,cmd,tag,close=None):
    p=subprocess.Popen(['/bin/zsh',kind,'/tmp',cmd,'TOKEN'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,start_new_session=True)
    t=time.time()
    if close is not None:
        time.sleep(close); print('  до стоп:',ps(tag)); p.stdin.close(); p.stdin=None
    try: o,e=p.communicate(timeout=25) if close is None else (p.stdout.read(),p.stderr.read())
    except subprocess.TimeoutExpired: print('  ВИСИТ'); p.kill(); return
    p.wait(); print('  код',p.returncode,'за %.1f с'%(time.time()-t),repr(o),repr(e)); time.sleep(3); print('  осталось:',ps(tag))
for kind in ('monitor.zsh','perl.zsh'):
    print('=====',kind)
    print('обычная'); run(kind,'echo hi; exit 3','zzz')
    print('фоновая'); run(kind,'sleep 311 & echo hi','sleep 311')
    print('nohup'); run(kind,'nohup sleep 312 >/dev/null 2>&1 & disown; echo hi','sleep 312')
    print('упрямая'); run(kind,'(trap "" TERM INT HUP; sleep 313) & echo hi','sleep 313')
    print('конвейер'); run(kind,'yes | head -2','yes')
    print('стоп'); run(kind,'sleep 314 & sleep 315','sleep 31',close=1.5)
    print('стоп вложенный'); run(kind,'bash -c "sleep 316 & sleep 317"','sleep 31',close=1.5)
P
python3 drive.py
