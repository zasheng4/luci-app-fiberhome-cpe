const {JSDOM}=require('jsdom'),fs=require('fs'),assert=require('assert');
const w=new JSDOM('',{runScripts:'outside-only',url:'http://localhost/'}).window;
w.eval(fs.readFileSync(process.argv[2],'utf8').replace('window.LuCI=LuCI;', 'window.LuCI=LuCI;window.E=DOM.create.bind(DOM);'));
const data=JSON.parse(fs.readFileSync(process.argv[3]));
let saved,tick,last;
w.confirm=()=>true;
w.view={extend:x=>x};w.poll={add:fn=>tick=fn};w.ui={addNotification:()=>assert.fail(),showModal:(name,els)=>w.document.body.append(...els),hideModal:()=>{}};
w.rpc={declare:({method})=>async (a,b)=>{
 if(method==='trigger'){last=[a,JSON.parse(b)];return {ok:true};}
 if(method==='apply'){saved=JSON.parse(a);return {ok:true};}
 return data;
}};
const app=w.Function(fs.readFileSync('root/www/luci-static/resources/view/fiberhome.js','utf8'))();
const el=app.render(data);
w.document.body.append(el);
const click=title=>Array.from(w.document.querySelectorAll('button')).find(n=>n.textContent===title).click();
const wait=()=>new Promise(r=>setTimeout(r,5));
(async()=>{
data.running=true;data.config.power=true;await tick();click('关闭插件');await wait();assert.equal(last[0],'power');assert.strictEqual(last[1].on,false);data.config.power=false;data.running=false;await tick();click('启动插件');await wait();assert.strictEqual(last[1].on,true);data.config.power=true;data.running=true;await tick();
for(const k of ['首页','模式设置','定时调度','设备设置'])click(k);
click('添加时间段');click('保存并应用');await wait();assert(saved.rules.length===1);
data.hasSecret=true;const x={mode:'nr',freq:633984,pci:185},y={...x,pci:411};
data.config.modes={game:[x],download:[y]};data.config.version='4';
data.state={online:true,synced:true,mode:'game',lock:{mode:'list',cells:[x]},serving:x};data.active='game';
data.report={ts:123,rows:[x,y],total:2,best:{game:0,download:1}};data.pending=false;await tick();
assert(el.textContent.includes('当前 · 游戏模式'));click('下载');await wait();assert(last[1].mode==='download');
data.active='download';data.state.lock.cells=[y];data.state.serving=y;await tick();assert(el.textContent.includes('当前 · 下载模式'));
click('模式设置');click('添加到模式');click('确认添加');await wait();assert(saved.kind==='modes');console.log('UI OK');
})().catch(e=>{console.error(e);process.exitCode=1;});
