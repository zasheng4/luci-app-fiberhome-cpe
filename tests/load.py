from pathlib import Path
s=Path('root/usr/libexec/fh-worker.uc').read_text()
print("""
'use strict';
import * as fs from 'fs';
let c={download:'http://test/down',upload:'http://test/up'},dir='/tmp/v3/traffic/';
function checkIP(ip){return false;}
function job(msg){}
function stopped(){return !!fs.stat(dir+'stop');}
""")
print(s[s.index('function shell('):s.index('function bound(')])
print(s[s.index('function speed('):s.index('function snapshot(')].replace("url+='?bytes='","url+='?bytes='"))
print("""
assert(speed('test','download')==8);assert(speed('test','upload')==8);
fs.writefile(dir+'short','1');let caught=false;
try{speed('test','download');}catch(e){caught=true;}
assert(caught);fs.unlink(dir+'short');
fs.writefile(dir+'cancel','1');caught=false;
try{speed('test','upload');}catch(e){caught=true;}
assert(caught&&stopped());print('speed and cancellation OK');
""")
