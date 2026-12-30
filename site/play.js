(function(){
  var $=function(s,r){return Array.prototype.slice.call((r||document).querySelectorAll(s))}, store={get:function(k){try{return localStorage.getItem("oci-"+k)}catch(e){return null}},set:function(k,v){try{localStorage.setItem("oci-"+k,v)}catch(e){}}};
  var pill=document.querySelector(".backpill"), from=null, cur=null;
  var moved={"a-ex":"audit","a-rules":"audit","a-fields":"a-kinds","a-map":"a-kinds","l-ex":"l-kinds","l-fields":"l-kinds","g-ex":"g-kinds","g-use":"g-kinds","g-fields":"g-kinds","v-ex":"v-work","v-fields":"v-how","d-ex":"d-what","d-fields":"d-what","d-b-ex":"d-b-what","d-b-fields":"d-b-what","f-ex":"fusion","f-fields":"fusion","r-fields":"s-check","t-see":"t-when"};
  function show(id,push){
    id=moved[id]||id;
    var el=document.getElementById(id), v=document.getElementById("view-"+id)||(el&&el.closest(".view"))||document.getElementById("view-quick"), name=v.dataset.view;
    if(cur!==name){ $(".view").forEach(function(x){x.hidden=x!==v}); cur=name;
      $(".tabs-main a").forEach(function(a){a.dataset.tab===name?a.setAttribute("aria-current","page"):a.removeAttribute("aria-current")});
      var row=document.querySelector(".tabs-main"), on=row.querySelector("[aria-current]"); if(on)row.scrollLeft+=on.getBoundingClientRect().left-row.getBoundingClientRect().left-row.clientWidth/3;
      document.body.classList.toggle("quickmode",name==="quick"); }
    if(el&&!el.classList.contains("view")){ for(var d=el;d;d=d.parentElement){ if(d.tagName==="DETAILS")d.open=true } var inner=el.querySelector(":scope > details"); if(inner)inner.open=true; var sp=el.closest(".step"); if(sp&&sp.classList.contains("isdone"))sp.classList.add("peek"); el.scrollIntoView(); }
    else window.scrollTo(0,0);
    pill.hidden=!(from&&name!=="quick");
  }
  function go(){ show(decodeURIComponent(location.hash.slice(1))||"quick") }
  document.addEventListener("click",function(e){
    var a=e.target.closest('a[href^="#"]'); 
    var set=e.target.closest("[data-set]"); if(set){ var y=set.getBoundingClientRect().top; way(set.dataset.set); if(set.closest(".wsw"))window.scrollBy(0,set.getBoundingClientRect().top-y) }
    if(a){ if(cur==="quick"){ var at=a.closest(".qs,.part"); from=at?at.id:null; if(from)pill.href="#"+from }
      document.querySelector(".jump").open=false; if(a.getAttribute("href")===location.hash){e.preventDefault();go()} }
    if(!e.target.closest(".jump")) document.querySelector(".jump").open=false;
    var c=e.target.closest(".copy"); if(c){ var t=c.parentElement.querySelector("code").textContent; navigator.clipboard.writeText(t).then(function(){c.textContent="Copied";setTimeout(function(){c.textContent="Copy"},1400)}) }
    var hd=e.target.closest(".step.isdone .sh h4"); if(hd) hd.closest(".step").classList.toggle("peek");
    var z=e.target.closest(".zoom"); if(z){ var b=document.getElementById("lightbox"); b.querySelector("img").src=z.querySelector("img").src; b.querySelector("img").alt=z.querySelector("img").alt; b.showModal() }
    if(e.target.closest("#lightbox")) document.getElementById("lightbox").close();
    var q=e.target.closest('[data-act="qs-all"]'); if(q){ var ds=$(".qs details"), o=ds.some(function(d){return !d.open}); ds.forEach(function(d){d.open=o}); q.textContent=o?"Close all steps":"Open all steps" }
  });
  function way(w){ store.set("way",w); $("[data-way]").forEach(function(x){x.hidden=x.dataset.way.split(" ").indexOf(w)<0}); $("button[data-set]").forEach(function(b){b.setAttribute("aria-pressed",b.dataset.set===w)}) }
  // Outside the quick start each group of ways starts with a small switch, so that nobody sees one way without knowing the others exist.
  (function(){ var seen=[]; $("[data-way]").forEach(function(x){ var box=x.closest(".altway,.step,.part"), prev=x.previousElementSibling; if(!box||x.closest("#view-quick")||(prev&&prev.matches("[data-way]"))||seen.indexOf(box)>=0)return; seen.push(box);
    var d=document.createElement("div"); d.className="wsw"; d.setAttribute("role","group"); d.setAttribute("aria-label","Way of running the setup"); [["guided","Guided setup"],["form","Form"],["terraform","Terraform"]].forEach(function(w){ var b=document.createElement("button"); b.type="button"; b.dataset.set=w[0]; b.textContent=w[1]; d.append(b) }); x.before(d) }) })();
  var shut=[]; window.addEventListener("beforeprint",function(){ shut=$("details").filter(function(d){return !d.open}); shut.forEach(function(d){d.open=true}) }); window.addEventListener("afterprint",function(){ shut.forEach(function(d){d.open=false}); shut=[] });
  function count(){ var b=$("#view-setup .step input"), n=b.filter(function(x){return x.checked}).length; $("[data-progress]").forEach(function(p){p.textContent=n+" of "+b.length+" steps done"}); $("[data-tick]").forEach(function(a){var c=document.querySelector('[data-step="'+a.dataset.tick+'"]');a.classList.toggle("tk",!!(c&&c.checked))}) }
  $("[data-step]").forEach(function(b){ b.checked=store.get(b.dataset.step)==="1"; var s=b.closest(".step"); s.classList.toggle("isdone",b.checked); b.addEventListener("change",function(){store.set(b.dataset.step,b.checked?"1":"0"); s.classList.toggle("isdone",b.checked); s.classList.remove("peek"); count()}) });
  if("IntersectionObserver" in window){ var io=new IntersectionObserver(function(es){es.forEach(function(x){ if(x.isIntersecting){ var v=x.target.closest(".view"); $(".toc a",v).forEach(function(a){a.classList.toggle("on",a.hash==="#"+x.target.id)}) }})},{rootMargin:"-20% 0px -70% 0px"}); $(".part,.step").forEach(function(p){io.observe(p)}) }
  $(".sw").forEach(function(s){ var g="sw-"+s.dataset.group; function pick(k){ $('.sw[data-group="'+s.dataset.group+'"]').forEach(function(x){ $("[data-choice]",x).forEach(function(c){c.hidden=c.dataset.choice!==k}); $("[data-pick]",x).forEach(function(b){b.setAttribute("aria-pressed",b.dataset.pick===k)}) }) }
    var ks=$("[data-pick]",s).map(function(b){return b.dataset.pick}); s.addEventListener("click",function(e){var b=e.target.closest("[data-pick]"); if(b){store.set(g,b.dataset.pick);pick(b.dataset.pick)}}); pick(ks.indexOf(store.get(g))>=0?store.get(g):ks[0]) });
  $(".finder").forEach(function(f){ var i=f.querySelector("input"), none=f.querySelector(".fnone"); i.addEventListener("input",function(){ var ws=i.value.toLowerCase().split(/\s+/).filter(Boolean), n=0;
    $("tbody tr,.sym",f).forEach(function(r){ var t=(r.textContent+" "+(r.dataset.words||"")).toLowerCase(), ok=ws.every(function(w){return t.indexOf(w)>=0}); r.hidden=!ok; if(ok)n++ });
    $("details.fgroup",f).forEach(function(d){ var any=$("tbody tr",d).some(function(r){return !r.hidden}); d.hidden=!any; if(ws.length&&any)d.open=true }); none.hidden=n>0 }) });
  $(".calc").forEach(function(f){ var K=JSON.parse(f.dataset.cost), put=function(k,t){f.querySelector('[data-out="'+k+'"]').textContent=t}, num=function(v,d){return v.toLocaleString("en-US",{minimumFractionDigits:d,maximumFractionDigits:d})};
    function run(){ var g=Math.max(0,+f.gb.value||0)*(1-Math.min(100,Math.max(0,+f.cut.value||0))/100), r=g*1e9/K.bytes, m=r/K.page/24*K.pace/60, pk=g*1e9/86400/1e6*3, st=g*30*(2*K.io+24*K.hold), kp=Math.max(0,g*30-K.free)*K.store, w=m<5?0:m<20?1:2;
      put("records",r>=1e6?num(r/1e6,1)+" million":num(r,0)); put("minutes",num(m,1)+" min"); put("peak",num(pk,2)+" MB/s"); put("partitions",num(Math.max(1,Math.ceil(pk)),0)); put("keep","$"+num(kp,2)); put("stream","$"+num(st,2));
      put("method",["Read it directly","Filter first, or stream it","Stream it"][w]); put("why",["A run finishes well before the next hour of logs is there.","Direct reading works on a normal day and has little room on a busy one. Drop known traffic with a capture filter and look again.","Direct reading would fall behind in busy hours. Put this one log on a stream and keep reading the others directly."][w]); f.dataset.method=w }
    f.addEventListener("input",run); run() });
  var F=document.getElementById("find"), fi=F.querySelector("input"), fo=F.querySelector("ol"), idx=null;
  function index(){ idx=[]; $(".view").forEach(function(v){ var ch=v.querySelector("h2").textContent; $(".part,.step,.qs,.qgroup[id],.altway[id],.qmore2[id],.ex,.sym[id],tr[id]",v).forEach(function(x){ var h=x.querySelector(x.tagName==="TR"?"b":"h3,h4,.qt,summary"); if(!h)return; var t=h.cloneNode(true); $(".qvia,.qcount",t).forEach(function(s){s.remove()});
      var own=x.cloneNode(true); $(".wsw",own).forEach(function(s){s.remove()}); (x.matches(".part")?$(".step,.qs,.qgroup[id],.altway[id],.qmore2[id],.ex,.sym[id],tr[id]",own):$(".sym[id],tr[id]",own)).forEach(function(s){s.remove()}); $("td,th,p,li,dt,dd,h3,h4,h5,summary,br",own).forEach(function(s){s.after(" ")}); if(!x.id)x.id="x"+idx.length; idx.push({id:x.id,ch:ch,t:t.textContent.trim(),w:h.dataset.words||"",b:own.textContent.replace(/\s+/g," ")}) }) }) }
  function find(){ var q=fi.value.trim().toLowerCase(), ws=q.split(/\s+/).filter(Boolean); fo.textContent=""; if(q.length<2)return; if(!idx)index();
    var hits=idx.map(function(e){ var t=(e.t+" "+e.ch+" "+e.w).toLowerCase(), b=e.b.toLowerCase(), s=0; for(var k=0;k<ws.length;k++){ var a=t.indexOf(ws[k])>=0, c=b.indexOf(ws[k])>=0; if(!a&&!c)return null; s+=a?10:1 } if(b.indexOf(q)>=0)s+=3; return {e:e,s:s} }).filter(Boolean).sort(function(a,b){return b.s-a.s}).slice(0,12);
    F.querySelector(".fhint").textContent=hits.length?(hits.length===12?"The 12 best matches":hits.length+(hits.length===1?" match":" matches")):"Nothing matches. Try one word.";
    hits.forEach(function(h){ var li=document.createElement("li"), a=document.createElement("a"), at=Math.max(0,h.e.b.toLowerCase().indexOf(ws[0])-60), s=document.createElement("small"), p=document.createElement("span"), b=document.createElement("b"); a.href="#"+h.e.id; s.textContent=h.e.ch; b.textContent=h.e.t; p.textContent=(at?"… ":"")+h.e.b.slice(at,at+170)+" …"; a.append(s,b,p); li.append(a); fo.append(li) }) }
  function openFind(){ F.showModal(); fi.select() }
  fi.addEventListener("input",find); fi.addEventListener("keydown",function(e){ if(e.key==="Enter"){e.preventDefault(); var a=fo.querySelector("a"); if(a)a.click()} });
  F.addEventListener("click",function(e){ if(e.target===F||e.target.closest("li a"))F.close() });
  document.addEventListener("click",function(e){ if(e.target.closest('[data-act="find"]'))openFind() });
  document.addEventListener("keydown",function(e){ if((e.key==="/"&&!/INPUT|TEXTAREA|SELECT/.test(e.target.tagName))||(e.key==="k"&&(e.metaKey||e.ctrlKey))){e.preventDefault(); if(!F.open)openFind()} });
  way(["guided","form","terraform"].indexOf(store.get("way"))>=0?store.get("way"):"guided"); count(); window.addEventListener("hashchange",go); go();
})();
