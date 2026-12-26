'use strict';
import * as fs from 'fs';
import { cursor } from 'uci';
export const dir = '/var/run/fhcell/';
export function read(name) {
	try { return json(fs.readfile(dir + name)); } catch (e) { return null; }
};
export function save(name, obj) {
	let path = dir + name, temp = path + '.new';
	if (!fs.writefile(temp, sprintf('%J', obj)) || !fs.rename(temp, path))
		die('无法写入运行状态');
};
export function validTarget(t) {
	if(type(t)=='object' && t.mode=='list'){
		if(t.incomplete || type(t.cells)!='array'||!length(t.cells)||length(t.cells)>20)return false;
		let seen={};
		for(let x in t.cells){
			if(type(x)!='object'||index(['nr','lte'],x.mode)<0||x.mode!=t.cells[0].mode||!validTarget(x)||x.freq<0||x.freq>875000)return false;
			let id=sprintf('%d-%d',x.freq,x.pci);
			if(seen[id])return false;
			seen[id]=true;
		}
		return true;
	}
	return type(t) == 'object' && (t.mode === 'auto' ||
		(((t.mode === 'nr' && t.pci <= 1007 && t.freq <= 3279165) || (t.mode === 'lte' && t.pci <= 503 && t.freq <= 262143)) && type(t.pci) == 'int' && t.pci >= 0 && t.pci <= 1007 &&
		type(t.freq) == 'int' && t.freq >= 0));
};
function minutes(s) {
	if (type(s) != 'string' || !match(s,/^([01][0-9]|2[0-3]):[0-5][0-9]$/)) die('时间格式应为 HH:MM');
	return int(substr(s,0,2))*60 + int(substr(s,3,2));
};
export const labels={game:"游戏",download:"下载",upload:"上传",stable:"稳定",balance:"均衡",free:"自由"};
export function plan(rules, clock) {
	if (type(rules) != 'array' || length(rules)>32) die('最多允许 32 条规则');
	let now = ((clock.wday+6)%7)*1440 + clock.hour*60 + clock.min;
	let slots = [], active = null, next = null;
	for (let i,r in rules) {
		if (index(keys(labels),r.mode)<0 || type(r.on) != 'bool' || type(r.days) != 'string' ||
			!match(r.days,/^[1-7]{1,7}$/)) die('检查星期和模式');
		let a = minutes(r.start), b = minutes(r.end);
		if (a == b) die('起止时间不能相同');
		if (!r.on) continue;
		for (let day in split(r.days,'')) {
			let start = (int(day)-1)*1440+a, end = start + (b-a+1440)%1440;
			for (let x in slots)
				for (let shift in [-10080,0,10080])
					if (start < x.end+shift && end > x.start+shift)
						die(sprintf('规则 %d 与 %d 时间重叠',x.i+1,i+1));
			push(slots,{start,end,i});
			let delta = (start-now+10080)%10080 || 10080;
			if (!next || delta < next.delta) next = {delta,i};
			if ((now-start+10080)%10080 < end-start) active = i;
		}
	}
	return {active,next};
};
export function checkMac(m) {
	return type(m)=='string' && !!match(m,/^([0-9a-f]{2}:){5}[0-9a-f]{2}$/);
};
export function checkIP(ip) {
	if (type(ip)!='string' || !match(ip,/^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)/)) return false;
	let a=split(ip,'.');
	if (length(a)!=4) return false;
	for(let v in a) if (!match(v,/^(0|[1-9][0-9]{0,2})$/) || int(v)>255) return false;
	return int(a[3])>0 && int(a[3])<255;
};
export function key(t) {
	if(t.mode=='list')return 'list:'+join(',',sort(map(t.cells,x=>key(x))));
	return t.mode=='auto'?'auto':sprintf('%s-%d-%d',t.mode,t.freq,t.pci); };
export function metric(info,i) {
	let f=split(info.EARFCN_NBR||'',','),p=split(info.PCI_NBR||'',','),b=split(info.BAND_NBR||'',',');
	if (!length(p[i]) || !length(f[i])) return null;
	let mode=match(b[i]||'',/^[Nn]/)||(!b[i]&&info.WorkMode=='SA')?'nr':'lte';
	let t={mode,freq:int(f[i]),pci:int(p[i]),band:b[i]};
	return validTarget(t)?t:null;
};
export function deadline(c,span,now){
	if(span=='day'){let d=localtime(now);return now+(24-d.hour)*3600-d.min*60-d.sec;}
	if(span=='next'){
		let clock=localtime(now),next=plan(c.rules,clock).next;
		return c.enabled&&next?now+next.delta*60-clock.sec:0;
	}
	if(index(['1','2','4'],span)>=0)return now+int(span)*3600;
	return 0;
};
export function config(){
	let v=cursor().get_all('fiberhome','main');
	return {power:v.power!='0',ip:v.ip||'192.168.8.1',mac:v.mac||'',user:v.user||'admin',secret:v.secret||'',version:v.revision||'0',
		modes:json(v.groups||'{}'),rules:json(v.slots||'[]'),enabled:v.timed=='1'};
};
export function target(c,m){
	if(m=='free')return {mode:'auto'};
	let t={mode:'list',cells:c.modes[m]};
	if(!labels[m]||!validTarget(t))die('请先配置模式成员');
	return t;
};
export function validate(c){
	if(type(c.modes)!='object'||type(c.enabled)!='bool')die('模式格式错误');
	for(let m,v in c.modes){
		if(!labels[m]||m=='free'||type(v)!='array')die('模式无效');
		if(length(v))target(c,m);
	}
	plan(c.rules,localtime());
	let count=0;
	for(let r in c.rules)if(r.on){target(c,r.mode);count++;}
	if(c.enabled&&!count)die('请先启用时间段');
};
export function audit(source,msg){
	let l=read('logs')||[];
	unshift(l,{ts:time(),source,msg});save('logs',slice(l,0,100));
};
export function disk(name,data){
	let f='/etc/fiberhome-'+name+'.json';
	if(!fs.writefile(f+'.new',sprintf('%J',data))||!fs.rename(f+'.new',f))die('写入存储失败');
};
export function stored(name){
	try{return json(fs.readfile('/etc/fiberhome-'+name+'.json'));}catch(e){return null;}
};
export function rank(rows){
	let best={},scores={};
	for(let i,a in rows){
		if(a.error)continue;
		let v={};
		if(a.loss!=null&&a.jitter!=null&&a.ms!=null){
			v.game=-(10*a.loss+2*a.jitter+a.ms);
			v.stable=-(20*a.loss+2*a.jitter+(a.high-a.low)/4);
			if(a.download>0&&a.upload>0)v.balance=v.game+min(100,a.download*2)+min(50,a.upload);
		}
		for(let k in ['upload','download'])if(a[k]>0)v[k]=a[k];
		for(let k,n in v)if(scores[k]==null||n>scores[k]){scores[k]=n;best[k]=i;}
	}
	return best;
};
