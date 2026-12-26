'use strict';
import * as fs from 'fs';
import {config,plan,deadline,target,validate,key,checkIP,validTarget,metric,stored,disk,read,save,dir,audit,labels,rank} from 'fhpolicy';
let c={...config(),firmware:'RP0204',recover:90,settle:60,download:'https://speed.cloudflare.com/__down',upload:'https://speed.cloudflare.com/__up'};
let id='main',q=read('request'),action=q?.action,old=read('state'),state={online:false},source='设备连接';
function shell(cmd) {
	let p=fs.popen(cmd,'r'), result=p.read('all');
	return p.close()==0 ? result : '';
}
function bound() {
	if(!checkIP(c.ip))die('管理地址无效');
	let route=shell('ip route get '+c.ip);
	if (index(route,c.ip+' dev eth0 ')!=0 || !c.mac) die('上游链路不匹配，已暂停');
	system('ping -I eth0 -c 1 -W 1 '+c.ip+' >/dev/null 2>&1');
	let mac=match(shell('ip neigh show '+c.ip+' dev eth0'),/lladdr ([a-f0-9:]+) /);
	if (!mac || mac[1]!=c.mac) die('CPE 离线或 MAC 不匹配');
}
function http(path,ref,obj) {
	let base='http://'+c.ip, file=dir+'body';
	let cmd="curl -q -fs --noproxy '*' --interface eth0 --max-time 4 -e "+base+'/'+ref+
		" -b "+dir+"cookies -c "+dir+"cookies ";
	if (obj) {
		if (!fs.writefile(file,sprintf('%J',obj))) die('临时文件不可用');
		cmd+="-H 'Content-Type: application/json; charset=UTF-8' --data-binary @"+file+" ";
	}
	let raw=shell(cmd+"'"+base+"/api/tmp/"+path+"'");
	fs.unlink(file);
	try {
		let d=json(raw);
		if (type(d)=='object') return d;
	} catch(e) {}
	die('CPE 未返回有效数据');
}
function post(m,data) {
	let sid=http('FHNCAPIS?ajaxmethod=get_refresh_sessionid','html/content.html').sessionid;
	if (!sid) die('无法获取会话');
	return http('FHTOOLAPIS',m=='app_do_login'?'login.html':'main.html',
		{ajaxmethod:m,dataObj:data,sessionid:sid});
}
function base() {
	let d=http('FHTOOLAPIS?ajaxmethod=app_get_base_info','html/content.html');
	if (d.timeout!=null) {
		if (!c.secret) die('会话过期，请设置 CPE 管理账户和密码');
		if (read('blocked')) die('已停止登录，请检查账户后保存配置');
		bound();
		save('blocked',true);
		let res=post('app_do_login',{username:c.user,password:c.secret});
		if (''+res.login_result!='0') die('登录未成功，请检查账户或其他管理员会话，已停止重试');
		d=http('FHTOOLAPIS?ajaxmethod=app_get_base_info','html/content.html');
		if (!d.modelName) die('登录后无法读取，已停止重试');
		fs.unlink(dir+'blocked');
	}
	if (d.modelName!='LG6121F' || d.Software_version!=c.firmware) die('型号或固件不匹配，已停止控制');
	let fields=['modelName','Software_version','NR_Band','DlBandWidth','WorkMode','PCI_NBR',
		'EARFCN_NBR','RSRP_NBR','RSRQ_NBR','SINR_NBR','BAND_NBR'];
	state.info={};
	for (let k in fields) state.info[k]=d[k];
	state.online=true;
}
function locked() {
	// RP0204 has separate switches for the list and the legacy single-cell lock.
	let list;
	try { list=post('app_get_cell_list',null); }
	catch(err) { return {mode:'unknown'}; }
	if(list.enable=='1'){
		let cells=[];
		if(type(list.lock_cell)=='array') for(let row in list.lock_cell){
			if(type(row)!='object'||(row.act!='1'&&row.act!='2')||
				!match(''+row.arfcn,/^[0-9]+$/)||!match(''+row.pci,/^[0-9]+$/))continue;
			let t={mode:row.act=='2'?'nr':'lte',freq:int(row.arfcn),pci:int(row.pci)};
			if(validTarget(t))push(cells,t);
		}
		return {mode:'list',cells,incomplete:!length(cells)||length(cells)!=length(list.lock_cell)};
	}
	if(list.enable!='0')return {mode:'unknown'};
	let d;
	try { d=post('app_get_lockcell',null); }
	catch(err) { return {mode:'unknown'}; }
	if(d.LockCellEnable=='0')return {mode:'auto'};
	if(d.LockCellEnable!='1'||(d.LockAct!='2'&&d.LockAct!='1')||
		!match(''+d.LockPci,/^[0-9]+$/)||!match(''+d.LockArfcn,/^[0-9]+$/))return {mode:'unknown'};
	let t={mode:d.LockAct=='1'?'lte':'nr',freq:int(d.LockArfcn),pci:int(d.LockPci)};
	return validTarget(t)?t:{mode:'unknown'};
}
function same(a,b) {
	return validTarget(a)&&validTarget(b)&&key(a)==key(b);
}
function resident(t) {
	return t.mode=='auto'||(t.mode=='list'?length(filter(t.cells,x=>same(state.serving,x)))>0:same(t,state.serving));
}
function write(t,manage) {
	bound();
	let cur=locked();
	if(!validTarget(cur)||!validTarget(t))die('锁定状态不完整，停止写入');
	if(!same(cur,state.lock))die('锁定配置发生变化，请重新读取');
	if((cur.mode=='list'||t.mode=='list')&&!manage)die('保留原列表锁定');
	if(t.mode=='list'){
		if(cur.mode!='list'&&cur.mode!='auto')die('请先解除单小区锁定');
		post('app_set_cell_list',{enable:'1',lock_cell:map(t.cells,x=>({
			act:x.mode=='lte'?'1':'2',arfcn:''+x.freq,pci:''+x.pci
		}))});
		return;
	}
	if(cur.mode=='list'){
		if(t.mode!='auto')die('请使用仅含一个成员的列表规则');
		post('app_set_cell_list',{enable:'0',lock_cell:[]});
		return;
	}
	let on=t.mode!='auto',act=on?t.mode:cur.mode;
	post('app_set_lockcell',{LockCellEnable:on?'1':'0', LockAct:act=='lte'?'1':'2',
		LockArfcn:on?''+t.freq:'0', LockPci:on?''+t.pci:''});
}
function internet() {
	return system('ping -I eth0 -c 1 -W 2 223.5.5.5 >/dev/null 2>&1 || ping -I eth0 -c 1 -W 2 119.29.29.29 >/dev/null 2>&1')==0;
}
function job(msg) {save('job',{ts:time(),msg,action});}
function stopped() {return !!read('stop');}
function readCells(){
	let seen=read('scan'+id)||{}, result=[], b=state.info;
	for(let i,v in split(b.PCI_NBR||'',',')){
		let t=metric(b,i);
		if(!t) continue;
		let a={...t,ts:time(),rsrp:int(split(b.RSRP_NBR||'',',')[i]),rsrq:int(split(b.RSRQ_NBR||'',',')[i]),sinr:int(split(b.SINR_NBR||'',',')[i])};
		push(result,a);seen[key(t)]=a;
	}
	for(let k,s in seen) if(time()-s.ts>604800) delete seen[k];
	if(length(seen)>128) {
		let ordered=sort(keys(seen),(a,b)=>seen[b].ts-seen[a].ts);
		for(let k in slice(ordered,128)) delete seen[k];
	}
	save('scan'+id,seen);
	state.serving=result[0];
	return result;
}
function pingStats() {
	let values=[],sent=0,probe=null;
	for(let host in ['223.5.5.5','119.29.29.29']){
		let p=fs.popen('ping -I eth0 -c 3 -W 1 '+host+' 2>/dev/null','r');
		for(let line in split(p.read('all'),'\n')){
			let count=match(line,/^([0-9]+) packets transmitted/);
			if(count){sent=int(count[1]);probe=host;}
			let m=match(line,/time[=<]([0-9.]+)/);
			if(m) push(values,+m[1]);
		}
		p.close();
		if(length(values)) break;
	}
	let n=length(values);
	return {sent,lost:max(0,sent-n),probe,ms:n?int((values[0]+(values[1]||0)+(values[2]||0))/n):null,
		loss:(3-n)*100.0/3,jitter:n>1?int(max(...values)-min(...values)):null};
}
function confirmTarget(t,e) {
	// RP0204 can answer for several seconds before the modem reconnects.
	let start=time(),done=false,streak=0,firstUp=0;
	let window=max(12,c.recover,c.settle);
	while(time()-start<window) {
		sleep(3000);
		if(stopped()&&!e.restoring) die('用户中止');
		try {
			bound();base();state.lock=locked();readCells();
			let ok=same(state.lock,t)&&resident(t);
			if(ok&&!e.resident) e.resident=time();
			if(!ok && time()-start>=c.settle) break;
			let online=internet();
			if(!online&&!e.offline) e.offline=time();
			if(online&&ok){
				if(!streak)firstUp=time();
				streak++;
				if(streak>=3 && time()-start>=12){
					e.restored=time();e.outage=e.offline?firstUp-e.offline:0;e.after=state.serving;done=true;break;
				}
			}else streak=0;
			if(time()-start>=c.recover&&!online)break;
		} catch(err) {streak=0;e.detail=err.message;}
	}
	if(!done) die(e.resident?'网络恢复超时':'目标驻留未确认');
}
function revertList(previous,target) {
	bound();base();state.lock=locked();
	if(!same(state.lock,previous)){
		if(!same(state.lock,target)&&state.lock.mode!='auto'){
			// A partial application may contain a subset of the requested cells.
			if(target.mode!='list'||state.lock.mode!='list'||!validTarget(state.lock)||
				length(filter(state.lock.cells,x=>!length(filter(target.cells,y=>same(x,y))))))die('回读到其他列表，请在原厂页面核对');
		}
		write(previous,true);
	}
	confirmTarget(previous,{restoring:true});
}
function speed(title,k) {
	let resolve='';
	if(index(c.download,'https://speed.cloudflare.com/')==0 || index(c.upload,'https://speed.cloudflare.com/')==0) {
		let answer=shell('nslookup speed.cloudflare.com '+c.ip+' 2>/dev/null');
		let ips=[];
		for(let line in split(answer,'\n')){
			let m=match(line,/^Address: +([0-9]+[.][0-9]+[.][0-9]+[.][0-9]+)$/);
			if(m && !checkIP(m[1]) && !match(m[1],/^198[.](18|19)[.]/))push(ips,m[1]);
		}
		if(length(ips))resolve=' --resolve speed.cloudflare.com:443:'+join(',',ips);
	}
	let part=10000000, count=5, elapsed=0.0;
	let url=c[k],cmd="curl -q --noproxy '*' --interface eth0 -fs --connect-timeout 10 --max-time 240 --speed-limit 1024 --speed-time 25 -o /dev/null --max-filesize "+part+resolve;
	if(k=='download')url+='?bytes='+part;
	else cmd='head -c '+part+' /dev/zero | '+cmd+" -H 'Content-Type: application/octet-stream' --data-binary @-";
	// Keep uploads bounded and cancel even when a slow transfer is in progress.
	cmd+=" -w '%{http_code} %{size_"+k+"} %{time_total}' '"+url+"' & pid=$!; "+
		"(while kill -0 $pid 2>/dev/null; do if test -f "+dir+"stop; then kill $pid 2>/dev/null; exit; fi; sleep 1; done) >/dev/null 2>&1 & "+
		"watch=$!; wait $pid; rc=$?; kill $watch 2>/dev/null; exit $rc";
	for(let i=0;i<count;i++){
		if(stopped())die('用户中止');
		job(title+(k=='download'?' · 下载 ':' · 上传 ')+(i+1)+'/5 · 每段 10 MB');
		let result=split(trim(shell(cmd)),' ');
		if(stopped())die('用户中止');
		if(length(result)!=3||!match(result[0],/^2[0-9][0-9]$/)||int(result[1])!=part||!(+result[2]>0))die('传输不完整');
		elapsed+=+result[2];
	}
	return int(part*count*8.0/elapsed/10000)/100.0;
}
function snapshot(){
	bound();base();state.lock=locked();state.neighbors=readCells();
	if(!validTarget(state.lock))die('未能确认锁定状态，停止控制');
}
function change(t,restoring){
	let previous=state.lock;
	if(!validTarget(previous)||!validTarget(t))die('锁定信息不完整');
	if(same(t,previous)&&resident(t))return;
	if(stopped()&&!restoring)die('已停止');
	if(previous.mode!='auto'&&previous.mode!='list')die('请先在原厂页面解除旧式单锁');
	if(t.mode=='list'&&!restoring){
		if(post('app_get_lockband',null).lockBandEnable!='0')die('请先解除频段锁定');
		if(t.cells[0].mode=='nr'?state.info.WorkMode!='SA':index(['LTE','4G'],state.info.WorkMode)<0)die('当前网络制式与目标不符');
	}
	if(config().version!=c.version)die('配置已变更');
	save('paused',true);
	try{
		write(t,true);confirmTarget(t,{restoring});fs.unlink(dir+'paused');
	}catch(e){
		let msg=e.message;
		try{job('正在回退');revertList(previous,t);fs.unlink(dir+'paused');msg+='，已恢复 '+key(previous);}
		catch(ex){msg+='，回退未确认，控制已暂停';}
		die(msg);
	}
}
function probe(){
	let p=fs.popen('ping -I eth0 -c 30 -W 2 223.5.5.5 2>/dev/null','r'),v=[],sum=0,j=0;
	for(let line in split(p.read('all'),'\n')){
		let m=match(line,/time[=<]([0-9.]+)/);
		if(!m)continue;
		let x=+m[1];if(length(v))j+=max(x-v[-1],v[-1]-x);
		sum+=x;push(v,x);
	}
	p.close();let n=length(v);
	return {ms:n?sum/n:null,low:n?min(...v):null,high:n?max(...v):null,jitter:n>1?j/(n-1):null,loss:(30-n)*100.0/30};
}
function candidates(list,current){
	let seen={},out=[];
	for(let x in list)if(validTarget(x)&&x.mode==current?.mode&&x.freq<=875000)seen[key(x)]=x;
	if(current)seen[key(current)]=current;
	let score=x=>same(x,current)?10000:(x.sinr??-50)*2+(x.rsrp??-150);
	for(let k in keys(seen))push(out,seen[k]);
	return slice(sort(out,(a,b)=>score(b)-score(a)),0,6);
}
function survey(){
	let before=state.lock,rows=[],start=time(),found=[...state.neighbors],why='';
	audit(source,'开始测试，原锁定 '+key(before));
	if(before.mode!='auto'&&before.mode!='list')die('请先解除旧式单锁');
	if(post('app_get_lockband',null).lockBandEnable!='0')die('请先解除频段锁定');
	disk('restore',{before,mac:c.mac});
	try{
		job('正在解锁并发现小区');change({mode:'auto'},false);
		for(let i=0;i<3;i++){if(stopped())die('已停止');sleep(2000);snapshot();for(let x in state.neighbors)push(found,x);}
		let pool=candidates(found,state.serving);
		if(!length(pool))die('未发现候选小区');
		for(let i,x in pool){
			if(stopped())die('已停止');
			let t={mode:'list',cells:[{mode:x.mode,freq:x.freq,pci:x.pci}]},a={...x,ts:time()},title=(i+1)+'/'+length(pool)+' · PCI '+x.pci;
			try{
				job(title+' · 驻留验证');change(t,false);
				job(title+' · 延迟、抖动和丢包');
				a={...state.serving,...probe()};
				for(let k in ['download','upload']){
					if(stopped())die('已停止');
					try{a[k]=speed(title,k);}catch(e){if(stopped())die('已停止');a.warning='部分测速失败';}
				}
				snapshot();
				if(!same(t,state.lock)||!resident(t))die('驻留发生变化');
			}catch(e){a.error=e.message;}
			push(rows,a);disk('report',{start,ts:time(),mbPerCell:100,rows,total:length(pool),best:rank(rows)});
			audit(source,title+' · '+(a.error||a.warning||'完成'));
			if(read('paused')||stopped()||!state.online)die(a.error||'已停止');
		}
	}catch(e){why=e.message;}
	if(read('paused'))die(why||'请检查设备');
	job('恢复测试前锁定');snapshot();change(before,true);fs.unlink('/etc/fiberhome-restore.json');
	audit(source,(why||'测试结束')+'，已恢复 '+key(before));
}
function activate(m){
	let t=target(c,m);job('切换至'+labels[m]+'模式');
	change(t,false);
	save('active',m);audit(source,labels[m]+'模式已确认 · '+key(t)+' · 驻留 PCI '+(state.serving?.pci??'未知'));
}
function run(){
	validate(c);
	if(q&&(time()-q.ts>60||q.version!==c.version))die('请求过期');
	snapshot();
	if(action=='device')audit(source,'登录成功 · '+state.info.modelName);
	if(action=='retry'){fs.unlink(dir+'paused');fs.unlink(dir+'slot');}
	if(read('paused'))die('控制已暂停，请检查日志后重试');
	let recovery=stored('restore');
	if(recovery){
		if(recovery.mac!=c.mac)die('恢复记录与设备不匹配');
		change(recovery.before,true);fs.unlink('/etc/fiberhome-restore.json');audit('异常恢复','已恢复中断前的锁定');
	}
	if(action=='survey'){source='一键测试';survey();if(stopped())return;}
	if(action=='switch'){
		source='手动操作';activate(q.t.mode);
		save('hold',{mode:q.t.mode,until:deadline(c,q.t.span||'next',time())});
	}
	let now=time(),clock=localtime(now),h=read('hold');
	if(action=='resume'||(h?.until&&now>=h.until)){
		fs.unlink(dir+'hold');fs.unlink(dir+'slot');h=null;audit('定时调度','已结束手动接管');
	}
	if(c.enabled&&!h&&clock.year>=2026){
		let idx=plan(c.rules,clock).active;
		if(idx==null)fs.unlink(dir+'slot');
		else{
			let slot=''+idx+'-'+(now+plan(c.rules,clock).next.delta*60-clock.sec);
			if(read('slot')!=slot){
				source='定时调度';
				try{activate(c.rules[idx].mode);save('slot',slot);}
				catch(e){save('paused',true);die(e.message);}
			}
		}
	}
	snapshot();state.net=pingStats();
	let m=read('active');
	if(!m&&state.lock.mode=='list'){
		let matches=filter(keys(c.modes),k=>length(c.modes[k])&&same(target(c,k),state.lock));
		if(length(matches)==1){m=matches[0];save('active',m);}
	}
	if(!m&&state.lock.mode=='auto')m='free';
	state.mode=m;
	state.synced=m&&(m=='free'||length(c.modes[m]))?same(target(c,m),state.lock)&&resident(state.lock):false;
	if(m&&!state.synced&&old?.synced)audit('设备连接','配置与实际锁定不一致');
}
if((c.secret&&!read('blocked'))||q){
	save('busy',true);fs.unlink(dir+'request');
	try{run();}catch(e){state.error=e.message;if(q||old?.error!=e.message)audit(source,e.message);}
	state.ts=time();save('state',state);
	for(let f in ['job','stop'])fs.unlink(dir+f);
}
