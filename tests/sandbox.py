from pathlib import Path
s=Path('root/usr/libexec/fh-worker.uc').read_text()
rpc=Path('root/usr/share/rpcd/ucode/fiberhome').read_text()
def section(a,b):return s[s.index('function '+a+'('):s.index('function '+b+'(')]
print(rpc.replace('return {fiberhome:{','let rpc={fiberhome:{').replace("cursor()","cursor('/tmp/v3/unit/cfg','/tmp/v3/unit/delta')").replace("'/etc/config/fiberhome'","'/tmp/v3/unit/cfg/fiberhome'"))
print("""
let a={mode:'nr',freq:633984,pci:185},b={...a,pci:411};
import {disk,rank,metric,validTarget,deadline} from 'fhpolicy';
disk('report',{rows:[a,b]});
apply(config(),{kind:'modes',modes:{game:[a,b],download:[b]}});
assert(length(config().modes.game)==2);
apply(config(),{kind:'schedule',enabled:true,rules:[{mode:'game',days:'1234567',on:true,start:'19:00',end:'00:00'},{mode:'download',days:'1234567',on:true,start:'00:00',end:'19:00'}]});
assert(config().enabled);
let c={...config(),download:'https://example.org',upload:'https://example.org'},state={},source='模拟',q=null,action='',old=null,id='main',actual={mode:'list',cells:[a,b]},fail=true;
function bound(){}
function base(){state.online=true;state.info={WorkMode:'SA'};}
function locked(){return actual;}
function readCells(){
 let list=actual.cells||map([1,2,3,4,5,6,7,8],i=>({...a,pci:i,rsrp:-100+i,sinr:i}));
 state.serving=list[0];return list;
}
function post(){return {lockBandEnable:'0'};}
function write(t){actual=t;}
function confirmTarget(t,e){state.lock=t;readCells();if(t.cells?.[0]?.pci==8&&fail)die('timeout');}
function revertList(previous,t){actual=previous;state.lock=previous;readCells();}
function speed(title,k){return k=='download'?42:8;}
function probe(){return {ms:20,jitter:5,low:15,high:25,loss:0};}
function pingStats(){return probe();}
""")
print(section('same','write')+section('job','readCells')+section('snapshot','probe')+s[s.index('function candidates('):s.index('if((c.secret')].replace('sleep(2000);','').replace("'/etc/fiberhome-restore.json'","'/tmp/v3/unit/fiberhome-restore.json'"))
print("""
snapshot();survey();let r=stored('report');
assert(length(r.rows)==6&&r.rows[1].error&&r.rows[5].download==42&&same(actual,{mode:'list',cells:[a,b]}));
action='switch';q={ts:time(),version:c.version,t:{mode:'game',span:'1'}};run();assert(read('active')=='game'&&read('hold').until>time());
action='resume';run();assert(!read('hold')&&state.synced);
for(let i=0;i<105;i++)audit('测试','记录');
assert(length(read('logs'))==100);
print('RPC + 6 cells + rollback + report + active/hold + schedule + logs OK\\n');
""")
