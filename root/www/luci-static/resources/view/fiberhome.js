'use strict';
'require view';
'require rpc';
'require poll';
'require ui';

const call=(method,params=[])=>rpc.declare({object:'fiberhome',method,params,reject:true});
const statusCall=call('status'),
	saveCall=call('apply',['data']),send=call('trigger',['action','data']);
const txt=v=>document.createTextNode(String(v??'—'));
const tag=(name,children,cls='')=>E(name,{class:cls},(Array.isArray(children)?children:[children]).map(v=>v instanceof Node?v:txt(v)));
const div=(...v)=>tag('div',v),bar=(...v)=>tag('div',v,'fh-bar'),note=v=>tag('p',v,'fh-note');
const box=(title,...v)=>tag('section',[tag('h3',title),...v],'cbi-section fh-box');
const btn=(s,click,primary=false)=>E('button',{type:'button',class:'btn cbi-button '+(primary?'cbi-button-action':''),click},[txt(s)]);
const input=(type,value,attrs={})=>E('input',{type,value,...attrs});

const check=v=>{const e=input('checkbox','1');e.checked=!!v;return e;};
const select=(items,v)=>{const e=E('select',{},Object.entries(items).map(([value,s])=>E('option',{value},[txt(s)])));e.value=v;return e;};
const field=(s,e)=>tag('label',[tag('small',s),e],'fh-field');
const fmt=(v,n=1)=>v==null?'—':Number(v).toFixed(n);
const date=t=>t?new Date(t*1000).toLocaleString('zh-CN',{timeZone:'Asia/Shanghai',hour12:false}):'—';

const key=t=>!t?'未知':t.mode==='list'?'list:'+t.cells.map(key).sort().join(','):t.mode==='auto'?'auto':[t.mode,t.freq,t.pci].join('-');

const cell=t=>!t||t.mode==='unknown'?'未确认':t.mode==='list'?'列表锁定 · '+t.cells.map(x=>cell(x)).join(' / ')+(t.incomplete?'（列表不完整）':''):t.mode==='auto'?'自动选网':(t.mode==='lte'?'4G':'5G')+' · '+t.freq+' · PCI '+t.pci;
const table=(headers,rows)=>tag('div',E('table',{class:'fh-table'},[
	tag('tr',headers.map(h=>tag('th',h))),
	...rows.map(row=>tag('tr',row.map(v=>tag('td',v))))
]),'fh-scroll');
const names={game:'游戏',download:'下载',upload:'上传',stable:'稳定',balance:'均衡',free:'自由'};
const groups=Object.keys(names).slice(0,-1);
const slim=x=>({mode:x.mode,freq:x.freq,pci:x.pci});
const members=v=>(v||[]).map(t=>'PCI '+t.pci).join('、')||'未配置';
const metrics=[['ms','延迟 ms'],['jitter','抖动 ms'],['loss','丢包 %'],['download','下载 Mbps'],['upload','上传 Mbps']];
return view.extend({
	handleSave:null,handleSaveApply:null,handleReset:null,load:()=>statusCall(),
	render(d){
		const powerBar=div(),content=div(),tabs=bar(),panels=[div(),div(),div(),div()],titles=['首页','模式设置','定时调度','设备设置'];
		const nav=titles.map((t,i)=>btn(t,()=>go(i)));tabs.append(...nav);
		function go(i){panels.forEach((p,j)=>{p.hidden=i!==j;nav[j].classList.toggle('cbi-button-action',i===j);});}
		let busy=false,sortBy='ms',direction=1,expanded=false,focus=null;
		const home=div(),cards=div(),controls=bar(),modeInfo=div(),results=div(),assigned=div(),logs=div(),info=div(),status=div(),overview=div();
		const span=select({next:'下一时段',h1:'1 小时',h2:'2 小时',h4:'4 小时',day:'今天结束',keep:'手动恢复'},'next');
		const until=()=>span.value.replace(/^h/,'');
		const notify=e=>ui.addNotification(null,tag('p',e.message||e),'warning');
		async function refresh(){const n=await statusCall();if(+n.config.version<+d.config.version)return;d=n;draw();}
		async function submit(action,p={},warning=''){
			if(busy||warning&&!window.confirm(warning))return false;
			busy=true;
			try{
				const payload=JSON.stringify({...p,version:d.config.version});
				const res=await(action==='apply'?saveCall(payload):send(action,payload));
				if(!res.ok)throw Error(res.error||'未成功');
				await refresh();ruleVersion=d.config.version;return true;
			}catch(e){notify(e);return false;}finally{busy=false;}
		}
		const ip=input('text',d.config.ip),user=input('text',d.config.user),password=input('password','',{autocomplete:'new-password'});
		const connect=btn('保存并连接',async()=>{
			if(await submit('apply',{kind:'device',ip:ip.value,user:user.value,secret:password.value}))password.value='';
		},true);
		function showLogs(){expanded=true;go(3);draw();logs.scrollIntoView?.({block:'nearest'});}
		panels[3].append(box('连接 CPE',bar(field('管理地址',ip),field('账号',user),field('密码',password),connect)),box('设备信息',info),box('操作日志',logs));
		function switchTo(m){
			if(m!=='free'&&!d.config.modes[m]?.length){focus=m;go(1);draw();return;}
			return submit('switch',{mode:m,span:until()});
		}
		panels[0].append(home,box('切换模式',controls,field('手动选择持续到',span),note('切换小区可能短暂断网。关闭调度时可持续手动使用。')),modeInfo);
		const test=btn('一键测试',()=>submit('survey',{},'将解锁并测试最多 6 个小区，期间会多次断网，每个小区下载 50 MB、上传 50 MB，6 个共 600 MB，另有协议开销。慢速网络可能耗时较长。结束后恢复原锁定并核对当前时段。继续？'),true);
		const stop=btn('停止测试',()=>submit('stop'));
		panels[1].append(box('附近小区',bar(test,stop),results),box('模式成员',assigned));
		async function saveGroups(modes){
			const active=d.active,changed=active&&active!=='free'&&JSON.stringify(modes[active])!==JSON.stringify(d.config.modes[active]);
			if(await submit('apply',{kind:'modes',modes})){
				ui.hideModal();
				if(changed&&modes[active]?.length&&window.confirm('当前模式成员已变更，立即重新应用？可能短暂断网。'))switchTo(active);
			}
		}
		function assign(x){
			const flags={},items=groups.map(m=>{
				const exists=d.config.modes[m]?.some(a=>key(a)===key(x)),best=key(d.report?.rows[d.report.best[m]])===key(x);
				const el=flags[m]=check(exists||best||m===focus);el.disabled=!!exists;
				return field(names[m]+(exists?' · 已添加':best?' · 推荐':''),el);
			});
			ui.showModal('添加 PCI '+x.pci+' 到模式',[bar(...items),bar(btn('取消',()=>ui.hideModal()),btn('确认添加',()=>{
				const modes={...d.config.modes};
				for(const m of groups)if(flags[m].checked&&!flags[m].disabled)modes[m]=[...(modes[m]||[]),slim(x)];
				saveGroups(modes);
			},true))]);
		}
		let useCards=window.matchMedia?.('(max-width: 900px), (pointer: coarse), (max-device-width: 854px)').matches ?? true;
		function report(){
			const r=d.report;
			const lines=[note(focus?'请选择要加入「'+names[focus]+'」的小区。':'每个小区 30 次 Ping · 下载 50 MB + 上传 50 MB')];
			if(r){
				const rows=r.rows.map((x,i)=>({...x,i})).sort((a,b)=>a[sortBy]==null?1:b[sortBy]==null?-1:direction*(a[sortBy]-b[sortBy]));
				const cols=[['pci','PCI'],...metrics],head=cols.map(([k,t])=>btn(t+(sortBy===k?(direction===1?' ↑':' ↓'):''),()=>{direction=sortBy===k?-direction:1;sortBy=k;report();}));
				const best=metrics.map(([k],i)=>{const vals=rows.filter(x=>!x.error&&x[k]!=null).map(x=>x[k]);return i<3?Math.min(...vals):Math.max(...vals);});
				const recommend=x=>groups.filter(m=>r.best[m]===x.i).map(m=>names[m]).join('、');
				function value(x,i,unit=''){
					const v=x[metrics[i][0]],bad=[150,50,5][i]<v;
					return tag('span',v==null?'—':fmt(v,2)+unit,v==null||x.error?'':bad?'fh-bad':v===best[i]?'fh-good':'');
				}
				const picker=select(Object.fromEntries(cols.map(([k,t])=>[k,t.split(' ')[0]])),sortBy);
				picker.onchange=()=>{sortBy=picker.value;direction=['download','upload'].includes(sortBy)?-1:1;report();};
				const mobile=tag('div',[bar(field('排序',picker),btn(direction===1?'升序 ↑':'降序 ↓',()=>{direction*=-1;report();}))],'fh-phone');
				for(const x of rows){
					const item=i=>{
						const [label,unit]=metrics[i][1].split(' ');
						return div(tag('small',label),tag('strong',value(x,i,' '+unit)));
					};
					const detail=tag('details',[tag('summary','信号与延迟范围'),note('最低 '+fmt(x.low)+' ms · 最高 '+fmt(x.high)+' ms'),
						note('RSRP '+fmt(x.rsrp,0)+' dBm · RSRQ '+fmt(x.rsrq,0)+' dB · SINR '+fmt(x.sinr,0)+' dB')]);
					detail.dataset.cell=key(x);
					mobile.append(tag('article',[
						tag('div',[tag('strong','PCI '+x.pci),tag('small',[x.band,'频点 '+x.freq].filter(Boolean).join(' · '))],'fh-pci'),
						tag('div',[0,1,2].map(item),'fh-stats'),tag('div',[3,4].map(item),'fh-stats'),
						...(x.error?[tag('p',x.error,'fh-bad')]:[bar(tag('span',recommend(x)?'推荐 · '+recommend(x):'暂无推荐'),btn('添加到模式',()=>assign(x),true))]),
						...(x.warning?[note(x.warning)]:[]),detail
					],'fh-result'));
				}
				const desktop=tag('div',[table([...head,'推荐场景','操作'],rows.map(x=>[
					x.pci,...metrics.map((_,i)=>value(x,i)),x.error||recommend(x)||'—',x.error?'失败':btn('添加到模式',()=>assign(x))])),
					tag('details',[tag('summary','频点、信号与延迟范围'),table(['PCI','频点','频段','最低 ms','最高 ms','RSRP','RSRQ','SINR','说明'],rows.map(x=>[x.pci,x.freq,x.band,fmt(x.low),fmt(x.high),x.rsrp,x.rsrq,x.sinr,x.error||x.warning||'']))])],'fh-desktop');
				const switchView=bar(...[true,false].map(v=>btn(v?'卡片':'表格',()=>{useCards=v;report();},useCards===v)));
				lines.push(switchView,note(date(r.ts)+(r.mbPerCell?' · 每小区 '+r.mbPerCell+' MB':' · 旧版测试')+' · 已记录 '+r.rows.length+'/'+r.total+' · 绿色为单项最优，红色为超阈值'),useCards?mobile:desktop);
			}else lines.push(note('还没有报告。测试后可按推荐分配小区。'));
			const keep=new Set(Array.from(results.querySelectorAll('details[open]'),e=>e.dataset.cell||'desktop'));
			results.replaceChildren(...lines);
			for(const e of results.querySelectorAll('details'))e.open=keep.has(e.dataset.cell||'desktop');
			assigned.replaceChildren(...groups.map(m=>bar(tag('strong',names[m]),...(d.config.modes[m]||[]).map(x=>btn('PCI '+x.pci+' ×',()=>{
				if(window.confirm('从'+names[m]+'模式移除 PCI '+x.pci+'？'))saveGroups({...d.config.modes,[m]:d.config.modes[m].filter(a=>key(x)!==key(a))});
			})),...(d.config.modes[m]?.length?[]:[note('未配置')]),btn('添加',()=>{focus=m;report();results.scrollIntoView?.();}))));
		}
		let rules=[],ruleVersion=d.config.version;
		const enabled=check(d.config.enabled),editor=div(),axis=div(),week=['一','二','三','四','五','六','日'];
		function readRules(){return rules.map(r=>({on:r.on.checked,start:r.start.value,end:r.end.value,mode:r.mode.value,days:r.days.map((x,i)=>x.checked?i+1:'').join('')}));}
		function timeline(){
			const nodes=week.map((day,j)=>{
				const line=div();line.className='fh-track';
				for(const r of readRules())if(r.on&&r.start&&r.end){
					const minute=s=>+s.slice(0,2)*60+ +s.slice(3),a=minute(r.start),b=minute(r.end);
					const put=(x,y)=>{if(y<=x)return;const e=tag('span',names[r.mode]);e.style.cssText='left:'+x/14.4+'%;width:'+(y-x)/14.4+'%;background:'+['#177f70','#296bad','#8157ac','#a15938','#566979','#717a80'][Object.keys(names).indexOf(r.mode)];e.title=r.start+'–'+r.end+' '+names[r.mode];line.append(e);};
					if(r.days.includes(String(j+1)))put(a,a>b?1440:b);
					if(a>b&&r.days.includes(String((j+6)%7+1)))put(0,b);
				}
				return bar(tag('small','周'+day),line);
			});
			axis.replaceChildren(...nodes);
		}
		function redrawRules(){
			editor.replaceChildren(...rules.map((r,i)=>box('时段 '+(i+1),bar(field('启用',r.on),field('开始',r.start),field('结束',r.end),field('模式',r.mode),btn('删除',()=>{rules.splice(i,1);redrawRules();})),
				bar(...['每天','工作日','周末'].map((s,k)=>btn(s,()=>{r.days.forEach((e,j)=>e.checked=k===0||(k===1?j<5:j>=5));timeline();})),...r.days.map((e,j)=>field(week[j],e))))));
			timeline();
		}
		function add(r={start:'19:00',end:'00:00',mode:'game',on:true,days:'1234567'}){
			rules.push({on:check(r.on),start:input('time',r.start),end:input('time',r.end),mode:select(names,r.mode),days:week.map((_,i)=>check(r.days.includes(String(i+1))))});redrawRules();
		}
		d.config.rules.forEach(add);redrawRules();editor.onchange=timeline;
		panels[2].append(box('每周时间表',overview,field('启用自动调度',enabled),axis,note('横轴为每天 00:00–24:00。跨夜按开始日计算，空档保持当前锁定。'),editor,bar(btn('添加时间段',()=>add()),btn('保存并应用',async()=>{
			if(ruleVersion!==d.config.version)return notify('配置已有更新，请刷新后再编辑');
			if(await submit('apply',{kind:'schedule',enabled:enabled.checked,rules:readRules()}))ruleVersion=d.config.version;
		},true))));
		let stamp='';
		function draw(){
			const on=d.config.power!==false,live=on&&d.running!==false;
			const action=btn(live?'关闭插件':'启动插件',()=>submit('power',{on:!live}),!live);
			action.disabled=!!d.pending;
			powerBar.replaceChildren(bar(tag('strong',live?'插件运行中':on?'服务未运行':'插件已关闭',live?'fh-good':''),action),
				note(live?'关闭将停止连接、采集和调度，保留 CPE 当前锁定。':'不会访问 CPE。启动后核对设备身份，按保留的配置恢复运行。'));
			content.hidden=!live;
			if(!live)return;
			const c=d.config,s=d.state||{},n=s.net||{},m=d.active||s.mode,b=s.info||{},cur=c.enabled&&d.plan.active!=null?c.rules[d.plan.active]:null,next=c.enabled&&d.plan.next?c.rules[d.plan.next.i]:null;
			const match=m==='free'?s.lock?.mode==='auto':m&&s.synced&&key(s.lock)===key({mode:'list',cells:c.modes[m]||[]});
			const stateText=d.pending?(d.job?.msg||'正在读取设备…'):s.error||(!d.hasSecret?'请先连接 CPE':!s.online?'等待设备响应':m&&!match?'配置不一致':match?'已生效':'设备当前锁定尚未关联模式');
			const summary=d.hold?(d.hold.until?'手动接管至 '+date(d.hold.until):'持续手动接管'):cur?'自动调度 · '+cur.start+'–'+cur.end+' '+names[cur.mode]:c.enabled?'调度空档':'调度已关闭';
			const nextText=next?'下一时段 '+next.start+' · '+names[next.mode]+' · '+d.plan.next.delta+' 分钟后':'';
			const issue=!!s.error||(d.paused&&!d.pending)||(m&&!match);
			status.replaceChildren(bar(tag('strong',stateText,issue?'fh-bad':'fh-good'),...(!d.hasSecret?[btn('去连接',()=>go(3))]:[]),...(issue?[btn('查看日志',showLogs)]:[]),...(d.paused&&!d.pending?[btn('核对并恢复',()=>submit('retry',{},'核对设备后恢复控制？'))]:[])));
			const progress=d.job?.msg?.match(/^(\d+)\/(\d+)/);
			if(progress)status.append(E('progress',{max:progress[2],value:+progress[1]-1,'aria-label':'测试进度'}));
			const blocked=d.pending||d.paused||!d.hasSecret;
			test.disabled=blocked;connect.disabled=d.pending;stop.hidden=!d.pending||d.job?.action!=='survey';
			span.options[0].disabled=!next;if(!next&&span.value==='next')span.value='keep';if(next&&!span.dataset.wasScheduled)span.value='next';span.dataset.wasScheduled=next?'yes':'';
			password.placeholder=d.hasSecret?'已保存，留空保留':'CPE 管理密码';
			const buttons=Object.keys(names).map(k=>{
				const empty=k!=='free'&&!c.modes[k]?.length;
				const el=btn(names[k]+(empty?' · 未配置':''),()=>switchTo(k),k===m&&match&&!d.pending);
				el.disabled=blocked&&!empty;return el;
			});
			controls.replaceChildren(...buttons);
			const switchers=[btn('编辑时间表',()=>go(2))];
			if(c.enabled)switchers.push(btn('暂停调度',async()=>{if(await submit('apply',{kind:'schedule',enabled:false,rules:c.rules}))enabled.checked=false;}));
			if(d.hold)switchers.push(btn(c.enabled?'恢复自动调度':'结束接管',()=>submit('resume')));
			if(m&&!match&&c.modes[m]?.length&&!blocked)switchers.push(btn('重新应用',()=>switchTo(m)));
			if(m&&m!=='free'&&!match&&s.lock?.mode==='list'&&!s.lock.incomplete&&!blocked)switchers.push(btn('同步设备配置',()=>saveGroups({...c.modes,[m]:s.lock.cells.map(slim)})));
			home.replaceChildren(box(m?(match?'当前 · ':'待核对 · ')+names[m]+'模式':'当前 · '+cell(s.lock),
				note(summary+'　'+nextText),bar(tag('strong',s.serving?'驻留 PCI '+s.serving.pci:'驻留未知'),note(cell(s.lock)),note([b.WorkMode,b.NR_Band?'N'+b.NR_Band:''].join(' '))),
				tag('div',metrics.slice(0,3).map(([k,t])=>div(tag('small',t),tag('strong',fmt(n[k])))),'fh-vitals'),bar(...switchers)));
			const list=m==='free'?s.neighbors||[]:c.modes[m]||[];
			modeInfo.replaceChildren(box(m==='free'?'当前邻区':(names[m]||'当前')+'模式配置',note(members(list)),table(['PCI','频点',...metrics.map(v=>v[1])],list.map(x=>{
				const row=d.report?.rows.find(a=>key(a)===key(x)&&!a.error);
				return [x.pci,x.freq,...metrics.map(([k])=>fmt(row?.[k]))];
			})),note('表格来自上次测试，— 表示没有数据。'),btn('编辑模式',()=>{focus=m==='free'?null:m;go(1);report();})));
			overview.replaceChildren(note(summary+'　'+nextText));
			const sig=JSON.stringify([c.version,d.report?.ts,d.report?.rows.length,focus]);
			if(stamp!==sig){stamp=sig;report();}
			for(const r of rules)for(const opt of r.mode.options)opt.textContent=names[opt.value]+(opt.value!=='free'&&!c.modes[opt.value]?.length?' · 未配置':'');
			info.replaceChildren(note([s.online?'已连接':'未连接',b.modelName,b.Software_version,b.WorkMode,s.serving?'驻留 PCI '+s.serving.pci:'',cell(s.lock)].filter(Boolean).join(' · ')));
			logs.replaceChildren(table(['时间','来源','操作与结果'],d.logs.slice(0,expanded?100:5).map(l=>[date(l.ts),l.source,l.msg])),btn(expanded?'收起':'展开最近 100 条',()=>{expanded=!expanded;draw();}));
		}
		content.append(tabs,status,...panels);draw();go(d.hasSecret?0:3);poll.add(()=>busy?null:refresh(),4);
		return tag('div',[tag('style',`
.fh3 .fh-bar{display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin:10px 0}
.fh3 .fh-field{display:inline-flex;gap:6px;align-items:center;flex-wrap:wrap;margin:4px}
.fh3 .fh-field small,.fh3 .fh-note{opacity:.82}
.fh3 .fh-box{padding:16px;margin:12px 0;border:1px solid #8999ab48;border-radius:12px}
.fh3 .fh-scroll{overflow:auto}.fh3 td,.fh3 th{white-space:nowrap;padding:8px}
.fh3 .fh-track{flex:1;position:relative;background:#8095a425;height:22px;border-radius:5px;overflow:hidden}
.fh3 .fh-track span{position:absolute;color:white;line-height:22px;white-space:nowrap;overflow:hidden;text-align:center;font-size:12px}
.fh3 .fh-vitals{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;text-align:center;background:#15867010;border-radius:10px;padding:17px 0}
.fh3 .fh-vitals strong{display:block;font-size:1.55em;margin:6px auto}
.fh3 .fh-table{display:table!important;width:100%;border-collapse:collapse}
.fh3 .fh-table tr{display:table-row!important}
.fh3 .fh-table th,.fh3 .fh-table td{display:table-cell!important;text-align:left;border-bottom:1px solid #8195aa44}
.fh3 .fh-phone{display:block}
@media(max-width:900px){.fh3 .fh-box{padding:10px}}
.fh3 .fh-result{margin:12px 0;padding:12px;border:1px solid #8195aa55;border-radius:12px;font-variant-numeric:tabular-nums}
.fh3 .fh-pci,.fh3 .fh-result .fh-bar{display:flex;align-items:center;justify-content:space-between;gap:6px;flex-wrap:wrap}
.fh3 .fh-pci strong{font-size:18px}
.fh3 .fh-stats{display:grid;grid-auto-columns:minmax(0,1fr);grid-auto-flow:column;gap:3px;text-align:center;padding:9px 0}
.fh3 .fh-pci+.fh-stats{margin-top:10px;background:#15867010;border-radius:8px}
.fh3 .fh-stats small{display:block;font-size:12px;opacity:.82}
.fh3 .fh-stats strong{display:block;font-size:clamp(12px,3.4vw,16px);line-height:1.5}
.fh3 .fh-result .fh-bar{margin:2px 0 8px;font-size:13px}
.fh3 .fh-result details{border-top:1px solid #8195aa44;font-size:13px}
.fh3 .fh-result summary{padding:9px 0 0}
.fh3 .fh-phone select{width:7em;max-width:100%}
.fh3 .fh-phone button{min-height:38px}
.fh3 progress{width:100%;accent-color:#158670}
.fh3 button{max-width:100%}.fh3 input[type=text],.fh3 input[type=password]{max-width:100%}
.fh3 .fh-good{color:#119578;font-weight:600}.fh3 .fh-bad{color:#d65838}
.fh3 [hidden]{display:none!important}.fh3 summary{cursor:pointer;padding:8px}
`),tag('h2',['烽火 CPE ',tag('small','v3.1.1-r1')]),powerBar,content],'fh3');
	}
});
