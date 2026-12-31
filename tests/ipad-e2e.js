// 本物の QEMU と Chrome で、画面が届くことと、指・キーの動きが VM に届くことを確かめる
// APP=<Linux 用にビルドした macos27-ipad> node tests/ipad-e2e.js
const {spawn}=require("child_process"),fs=require("fs"),os=require("os"),path=require("path"),puppeteer=require("puppeteer-core");
const sleep=t=>new Promise(r=>setTimeout(r,t));const d=fs.mkdtempSync(os.tmpdir()+"/e2e-");const kids=[];let bad=0,n=0;
const check=(w,ok,x="")=>{n++;if(!ok)bad++;console.log((ok?"ok   ":"FAIL ")+w+(ok?"":"  "+x))};
const PORT=27127,sock=d+"/q.sock",trace=d+"/trace";
const run=(c,a,o={})=>{const p=spawn(c,a,{stdio:["ignore",fs.openSync(d+"/"+path.basename(c)+".log","a"),fs.openSync(d+"/"+path.basename(c)+".log","a")],...o});kids.push(p);return p};
const events=()=>fs.existsSync(trace)?fs.readFileSync(trace,"utf8").split("\n").filter(l=>/input_event_(key_q|btn|abs)/.test(l)).map(l=>l.replace(/^.*input_event_/,"").replace(/con \S+,? ?/,"")):[];
let mark=0;const since=()=>{const e=events(),r=e.slice(mark);mark=e.length;return r};
(async()=>{
 const qemu=()=>run("qemu-system-x86_64",["-accel","tcg","-m","128","-display","none","-vga","none","-device","virtio-vga,id=gfx","-device","qemu-xhci","-device","usb-kbd","-device","usb-tablet","-nic","user,model=virtio-net-pci","-qmp",`unix:${sock},server=on,wait=off`,"-trace","input_event_*","-D",trace,"-boot","n"]);
 let vm=qemu();
 run(process.env.APP,["-qmp",sock,"-dir",d+"/state","-port",""+PORT]);
 await sleep(1200);
 const key=JSON.parse(fs.readFileSync(d+"/state/state.json")),url=`http://127.0.0.1:${PORT}/?k=${key.IPad}`;
 const st=async(p,o)=>(await fetch(`http://127.0.0.1:${PORT}${p}`,o)).status;
 check("鍵なしは 403",await st("/")===403&&await st("/?k=x")===403&&await st("/ws")===403&&await st("/m/x/next")===404&&await st("/app.webmanifest")===403);
 check("PC のページは他の名前では開けない",await st("/pc")===200&&(await fetch(`http://localhost:${PORT}/pc`)).status===403&&await st("/pc/new",{method:"POST"})===403);
 const b=await puppeteer.launch({executablePath:"/usr/bin/google-chrome",args:["--no-sandbox"],headless:true});
 const pc=await b.newPage();await pc.setViewport({width:900,height:640});await pc.goto(`http://127.0.0.1:${PORT}/pc`);
 const p=await b.newPage();await p.setViewport({width:1180,height:820,hasTouch:true,isMobile:true,deviceScaleFactor:1});
 const errs=[];p.on("pageerror",e=>errs.push(e.message));await p.goto(url);await sleep(2500);
 const pic=()=>p.evaluate(()=>{const d=cv.getContext("2d").getImageData(0,0,cv.width,cv.height).data;let s=0,h=0;for(let i=0;i<d.length;i+=4){if(d[i]>90)s++;h=(h*31+(d[i]>90)*i)|0}return{w:cv.width,h:cv.height,s,hash:h}});
 const a=await pic();check("VM の画面が届く",a.s>300,JSON.stringify(a));
 // iPad に出た絵と、QEMU の本当の画面を比べる
 const box=await p.evaluate(()=>{const r=cv.getBoundingClientRect();return[r.left,r.top,r.width,r.height]});
 const at=(x,y)=>({x:box[0]+x*box[2],y:box[1]+y*box[3]});
 const c=await p.createCDPSession();const T=(type,pts)=>c.send("Input.dispatchTouchEvent",{type,touchPoints:pts.map((q,i)=>({...q,id:i}))});
 since();
 await T("touchStart",[at(.25,.5)]);await sleep(60);await T("touchEnd",[]);await sleep(400);
 let e=since(),s=e.join("|");check("タップは左クリック",/button left, down 1/.test(s)&&/button left, down 0/.test(s),s);
 check("狙った場所を押す",/axis x, value 0x1fff\|abs axis y, value 0x3fff\|btn button left, down 1/.test(s),s);
 await T("touchStart",[at(.5,.5)]);await sleep(600);await T("touchEnd",[]);await sleep(300);s=since().join("|");check("長押しは右クリック",/button right, down 1/.test(s)&&/button right, down 0/.test(s)&&!/left/.test(s),s);
 await T("touchStart",[at(.5,.6)]);for(let i=1;i<=8;i++){await T("touchMove",[at(.5,.6-i*.03)]);await sleep(16)}await T("touchEnd",[]);await sleep(300);s=since().join("|");check("なぞるとスクロール (上へ = wheel-up)",/wheel-up/.test(s)&&!/wheel-down|left|right/.test(s),s);
 await T("touchStart",[at(.3,.3)]);await sleep(550);for(let i=1;i<=8;i++){await T("touchMove",[at(.3+i*.03,.3)]);await sleep(16)}await T("touchEnd",[]);await sleep(300);e=since();s=e.join("|");
 const dn=e.findIndex(x=>/left, down 1/.test(x)),up=e.findIndex(x=>/left, down 0/.test(x));check("長押しして動かすとドラッグ",dn>=0&&up>dn+4,s);
 await T("touchStart",[at(.4,.5),at(.6,.5)]);for(let i=1;i<=6;i++){await T("touchMove",[at(.4-i*.02,.5),at(.6+i*.02,.5)]);await sleep(16)}await T("touchEnd",[]);await sleep(200);
 check("2本指で拡大。VM には何も送らない",await p.evaluate(()=>zoom>1.4)&&since().length===0);await p.evaluate(()=>{zoom=1;place()});
 await p.click("#mode");await T("touchStart",[at(.5,.5)]);for(let i=1;i<=8;i++){await T("touchMove",[at(.5+i*.02,.5)]);await sleep(16)}await T("touchEnd",[]);await sleep(300);s=since().join("|");check("トラックパッドは矢印だけ動く",/abs/.test(s)&&!/btn/.test(s),s);
 await T("touchStart",[at(.4,.5),at(.45,.5)]);await sleep(50);await T("touchEnd",[]);await sleep(300);s=since().join("|");check("2本指タップは右クリック",/right, down 1/.test(s)&&/right, down 0/.test(s),s);await p.click("#mode");
 // キー
 await p.keyboard.down("Shift");await p.keyboard.press("KeyA");await p.keyboard.up("Shift");await sleep(200);s=since().join("|");check("つないだキーボード",/shift, down 1\|.*a, down 1\|.*a, down 0\|.*shift, down 0/.test(s),s);
 await p.click("[data-mod=meta_l]");await p.click("[data-mod=shift]");await p.keyboard.press("KeyZ");await sleep(300);s=since().join("|");check("⌘⇧ ボタン + キー",/meta_l, down 1.*shift, down 1.*z, down 1.*z, down 0.*shift, down 0.*meta_l, down 0/.test(s),s);
 await p.keyboard.press("KeyZ");await sleep(200);s=since().join("|");check("⌘ は1回だけ",!/meta/.test(s)&&/ z, down 1/.test(s),s);
 await p.click("#kbd");await p.evaluate(()=>{type.value="\u200bHi!";type.dispatchEvent(new InputEvent("input"))});await sleep(400);s=since().join("|");check("画面のキーボードの文字",/shift, down 1.*h, down 1.*i, down 1.*shift, down 1.*1, down 1/.test(s),s);
 await p.evaluate(()=>{type.value="";type.dispatchEvent(new InputEvent("input"))});await sleep(200);s=since().join("|");check("画面のキーボードの消す",/backspace, down 1/.test(s),s);
 await p.evaluate(()=>{type.value="\u200b日本語";type.dispatchEvent(new InputEvent("input"))});await sleep(400);
 check("補助なしの日本語は、入れ方を出して何も打たない",since().length===0&&await p.evaluate(()=>!$("macPanel").hidden&&/curl/.test($("line").textContent)));
 await p.screenshot({path:"shot-mac.png"});
 // 補助のふり
 const M=`http://127.0.0.1:${PORT}/m/${key.Mac}`;let poll=fetch(M+"/next");await sleep(400);
 check("補助が来たら案内を閉じる",await p.evaluate(()=>$("macPanel").hidden&&mac));
 await p.evaluate(()=>tx({t:"text",s:"日本語"}));let r=await poll;check("日本語は補助へ",r.headers.get("x-do")==="paste"&&await r.text()==="日本語");
 await fetch(M+"/pasted",{method:"POST"});await sleep(300);s=since().join("|");check("そのあと ⌘V",/meta_l, down 1.* v, down 1/.test(s),s);
 poll=fetch(M+"/next");await p.evaluate(()=>tx({t:"copy"}));r=await poll;await fetch(M+"/clip",{method:"POST",body:"macの文字"});await sleep(300);
 check("macOS の文字が iPad へ",r.headers.get("x-do")==="send"&&await p.evaluate(()=>$("box").value==="macの文字"));await p.evaluate(()=>closePanels());
 // 切れたら離す
 await p.keyboard.down("ShiftLeft");await sleep(200);await p.goto("about:blank");await sleep(500);s=since().join("|");check("切れたら押したキーを離す",/shift, down 1.*shift, down 0/.test(s),s);
 // 長い文字が落ちない (16個の行列)
 await p.goto(url);await sleep(800);await p.evaluate(()=>tx({t:"text",s:"abcdefghij".repeat(6)}));await sleep(2500);e=since().filter(x=>/key_qcode.*down 1/.test(x));check("60文字が全部届く",e.length===60,e.length);
 await p.screenshot({path:"shot-app.png"});await p.click("#help");await p.screenshot({path:"/tmp/ipad/shot-help.png"});await pc.bringToFront();await sleep(2300);await pc.screenshot({path:"/tmp/ipad/shot-pc.png"});
 // VM が消えて戻る
 await p.bringToFront();vm.kill("SIGKILL");await sleep(2500);check("VM が止まったと出る",await p.evaluate(()=>vm==="off"&&!$("note").hidden));
 fs.rmSync(sock,{force:true});qemu();await sleep(4000);check("戻ったら映る",await p.evaluate(()=>vm==="running"&&$("note").hidden));
 check("ディスクに画像を残さない",(await (async()=>{let seen=0;for(let i=0;i<40;i++){if(fs.existsSync(d+"/state/frame.ppm"))seen++;await sleep(20)}return seen<20})()));
 await fetch(`http://127.0.0.1:${PORT}/pc/new`,{method:"POST",headers:{"X-PC":"1"}});await sleep(300);check("作り直すと古い鍵は使えない",(await fetch(url)).status===403);
 check("ページのエラーなし",!errs.length,errs.join());
 await b.close();
})().catch(e=>{bad++;console.log("FAIL",e)}).finally(()=>{for(const k of kids)k.kill("SIGKILL");console.log(`${n-bad}/${n}  ${d}`);process.exit(bad?1:0)});
