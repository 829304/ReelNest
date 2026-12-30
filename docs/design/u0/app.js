const $=s=>document.querySelector(s)
const names=['星环之外','东京夜雨','雪线之上','风吹过海岸','山河剑影','极速荒原','深蓝回响','巴黎来信','秘境寻踪','海边的列车','午夜蓝调','灯塔尽头']
const english=['Beyond the Rings','Tokyo Rain','Above the Snowline','The Coast','Crimson Peaks','Dust & Speed','Echoes of Blue','Letters from Paris','Lost Valley','Seaside Express','Midnight Blues','The Last Light']
const genres=['科幻','悬疑','纪录片','剧情','武侠','动作','纪录片','剧情','冒险','动画','音乐','悬疑']
const intro=['一段来自土星环深处的求救信号，竟带着她十二年前失踪的声音。为了找到答案，她驾驶最后一艘探测船驶向未知。','连续七夜的暴雨冲刷着东京。一名失踪的摄影师，留下了十二张指向同一处街口的底片。','两名登山者沿着旧日足迹穿过冰川，在雪线之上寻找最后一座无人抵达的山峰。','久别故乡的她回到海边，在一封未寄出的信里，读到了母亲年轻时的秘密。']
const series=i=>[1,2,6,11].includes(i)
const meta=i=>series(i)?'2 季 · 8 集':(2025-i%5)+' · '+genres[i]
const items=names.map((_,i)=>i), featured=[0,1,2,3], recent=[4,6,5,7,9,8,10,11]
const played=[...featured,5,11]
const added=[...recent,...featured]
const progress=[36,62,19,80,0,45,0,0,0,0,0,23]
const bookmarks=new Set([3,5,9]), likes=new Set([1,6]), selected=new Set()
let page='首页',id=0,mode=false,scope='',filter='全部类型',query='',reverse=false,ep=3,playing=false,seconds=2610,speed=1,lang='简体中文',audio='原声',version='4K',back=[],forward=[],state='正常',posterSize=155
const icon=n=>icons[n]
const btn=(n,a,label='',hint=label,cls='')=>'<button class="'+cls+'" data-a="'+a+'" title="'+hint+'" aria-label="'+hint+'">'+(n?icon(n):'')+label+'</button>'
const txt=(s,a,c='')=>btn('',a,s,s,c)
function art(i,kind='wide',inside='',hero=false){
 const x=i%4,y=Math.floor(i/4)
 const src=hero&&i===0?'<img alt="" src="orbit.png">':'<img alt="" src="films.png" class="tile" style="--col:'+x+';--row:'+y+';--x:'+(-101*x-.5)+'%;--y:'+(-101*y-.5)+'%;--px:'+(-228.5*x-64)+'%;--wy:'+(-120.66*y-10)+'%">'
 return '<div class="art '+kind+'">'+(state==='缺图'&&i===1?'<div style="position:absolute;inset:35% 0;text-align:center;color:white">东京夜雨</div>':src)+inside+'</div>'
}
const expanded=new Set()
const expansionKey='reelnest.u0.sources'
try{for(const key of JSON.parse(localStorage.getItem(expansionKey)||'[]'))expanded.add(key)}catch{}
function saveExpansion(){
 try{localStorage.setItem(expansionKey,JSON.stringify([...expanded]))}catch{}
}
const narrow=matchMedia('(max-width:1050px)')
const isCompact=()=>narrow.matches||document.body.classList.contains('fold')
function sourceMenu(src){
 const open=expanded.has(src.key)
 const logo=sourceLogo(src)
 const offline=state==='离线'&&homeScope.key===src.key
 const children=src.libs.map(lib=>{
  const key=src.key+'/'+lib.key
  return btn(lib.icon,'library:'+key,'<span>'+lib.name+'</span>',lib.name,scope===key?'on':'')
 }).join('')
 return '<div class="branch"><button class="source" data-a="source:'+src.key+'" title="'+src.name+'" aria-label="'+src.name+'" aria-expanded="'+open+'" aria-controls="libs-'+src.key+'">'+
  logo+'<span>'+src.name+'</span>'+(offline?'<small class="offline">离线</small>':'')+icon('chevron-right')+'</button>'+
  '<div class="libraries" id="libs-'+src.key+'" '+(open?'':'hidden')+'>'+children+'</div></div>'
}
function sidebar(){
 const aside=$('aside'),top=$('.side-scroll')?.scrollTop||0
 const group=links=>links.map(([k,n])=>btn(n,'go:'+k,'<span>'+k+'</span>',k,page===k?'on':'')).join('')
 aside.innerHTML='<div class="lights"></div><div class="brand"><img alt="" src="../../../apps/client/assets/branding/reelnest_logo.png"><span>ReelNest</span></div>'+
  '<div class="side-scroll">'+group([['首页','house'],['最近','history'],['收藏','heart'],['想看','bookmark']])+
  '<small>媒体库</small>'+(state==='空库'?btn('plus','add','<span>添加媒体源</span>','添加媒体源'):sources.map(sourceMenu).join(''))+
  '<small>合集</small>'+group([['我的合集','layers'],['智能合集','sparkles']])+
  '</div><footer>'+group([['来源管理','server'],['任务中心','list-checks'],['设置','settings']])+'</footer>'
 $('.side-scroll').scrollTop=top
}
function bar(over=false){
 return '<header class="'+(over?'over':'')+'">'+btn('panel-left','fold','','切换侧栏')+btn('chevron-left','back','','后退')+btn('chevron-right','forward','','前进')+trail()+'<div class="spacer"></div><label class="search">'+icon('search')+'<input type="search" placeholder="'+(library()?'搜索当前库…':'搜索影片、剧集…')+'" aria-label="'+(library()?'搜索当前库':'全局搜索')+'"><kbd>⌘ K</kbd></label>'+btn(document.body.classList.contains('light')?'moon':'sun','theme','','切换深浅色')+btn('ellipsis','review','','样稿与状态')+'</header>'
}
const tints=['#904d1c','#105168','#435d7a','#75623e','#95381d','#914622','#0b5870','#70503f','#635f38','#34768c','#75381c','#583656']
function hero(detail=false){
 const i=id
 return '<div style="--tint:'+tints[i]+'" class="hero '+(detail?'detail':'')+'">'+art(i,'wide','',true)+(detail?art(i,'poster cover'):'')+'<div class="copy"><div class="eyebrow">'+english[i]+'</div><h1>'+txt(names[i],'detail:'+i)+'</h1><div class="stats"><b>★ '+(8.9-i%4*.3).toFixed(1)+'</b>'+(2025-i%5)+'<span>'+genres[i]+'</span><span>'+(series(i)?'2 季 · 8 集':'2 小时 01 分')+'</span><span class="tag">'+version+'</span><span class="tag">HDR</span></div><p>'+(intro[i]||'探索这部作品的故事、演职人员与可用媒体版本。')+'</p><div class="buttons">'+btn('play','play:'+i,progress[i]?'继续播放':'立即播放','播放','primary')+btn(bookmarks.has(i)?'check':'plus','mark','','想看','glass')+btn('heart','like','','收藏','glass '+(likes.has(i)?'liked':''))+btn('ellipsis','more','','更多','glass')+'</div></div>'+(detail?'':'<div class="dots">'+homeSlides().map(j=>btn('', 'slide:'+j, '<i class="'+(i===j?'current':'')+'"></i>', names[j])).join('')+'</div>')+'</div>'
}
const watched=new Set([4,8,10])
function card(i,wide=false,origin=""){
 let info=wide?['剩余 1 小时 17 分钟','第 1 季 第 3 集 · 霓虹','第 1 季 第 2 集 · 冰川','剩余 24 分钟',null,'剩余 1 小时 07 分钟',null,null,null,null,null,'第 1 季 第 1 集'][i]:meta(i)+(origin?' · '+origin:'')
 const remaining=Math.ceil(durationFor(i)*(1-(progress[i]||0)/100)/60)
 let ov='<span class="play">'+icon(mode?'check':'play')+(wide?'<small>剩余 '+remaining+' 分钟</small>':'')+'</span>'
 if(progress[i])ov+='<span class="progress" aria-label="已播放 '+progress[i]+'%"><i style="width:'+progress[i]+'%"></i></span>'
 if(!wide){
  ov+='<span class="badge">★ '+(8.9-i%4*.3).toFixed(1)+'</span>'
  if(!progress[i])ov+=watched.has(i)?'<span class="seen" title="已看">'+icon('check')+'</span>':'<span class="unseen" title="未看"></span>'
 }
 return '<article tabindex="0" role="button" class="'+(selected.has(i)?'picked':'')+'" data-a="'+(mode?'pick':wide?'play':'detail')+':'+i+'">'+art(i,wide?'wide':'poster',ov)+'<h3>'+(state==='长标题'&&i===0?'星环之外：在遥远的行星边界之上寻找十二年前的信号':names[i])+'</h3><div class="sub">'+info+'</div></article>'
}
const sources=[
 {key:'emby1',name:'Emby 1',icon:'server',libs:[
  {key:'films',name:'电影',icon:'clapperboard',ids:[0,3,4,7,10]},
  {key:'series',name:'剧集',icon:'tv',ids:[1,6]},
  {key:'animation',name:'动画电影',icon:'clapperboard',ids:[9]},
  {key:'music',name:'音乐',icon:'music',ids:[]}]},
 {key:'emby2',name:'Emby 2',icon:'server',libs:[
  {key:'films',name:'电影',icon:'clapperboard',ids:[5,8]},
  {key:'series',name:'剧集',icon:'tv',ids:[11]}]},
 {key:'local',name:'本地媒体库',icon:'layers',libs:[
  {key:'videos',name:'本地视频',icon:'layers',ids:[2]}]}
]
const source=()=>sources.find(s=>s.key===scope.split('/')[0])
const library=()=>source()?.libs.find(l=>l.key===scope.split('/')[1])
const homeOptions=sources.map(src=>({
 ...src,ids:src.libs.flatMap(lib=>lib.ids)
}))
let homeScope=homeOptions[0]
const homeSlides=()=>!homeScope.ids.length?[0]:featured.some(i=>homeScope.ids.includes(i))?
 featured.filter(i=>homeScope.ids.includes(i)):homeScope.ids
function allowed(i){
 if(page==='首页')return homeScope.ids.includes(i)
 const ids=library()?.ids??homeOptions.find(o=>o.key===scope)?.ids
 return !ids||ids.includes(i)
}
function trail(){
 if(state==='空库')return ''
 if(page==='首页')return btn('','homeMenu',homeScope.name+icon('chevron-down'),'切换首页媒体源','scope')
 return source()?'<span class="trail">'+source().name+(library()?icon('chevron-right')+library().name:'')+'</span>':''
}
function rail(title,list,wide=false,action='go:全部影片'){
 const visible=list.filter(allowed)
 if(!visible.length)return ''
 const more=btn('',action,'查看全部'+icon('chevron-right'),'查看全部')
 const cards=visible.map(i=>card(i,wide)).join('')
 const content=page==='首页'?shelf(cards,wide):'<div class="grid">'+cards+'</div>'
 return '<section><div class="row"><h2>'+title+'</h2>'+more+'</div>'+content+'</section>'
}
function shelf(cards,wide){
 return '<div class="strip">'+btn('chevron-left','shift:-1','','向左翻页','previous')+
  '<div class="shelf '+(wide?'wide-row':'')+'">'+cards+'</div>'+btn('chevron-right','shift:1','','向右翻页','next')+'</div>'
}
function syncArrows(row){
 row.previousElementSibling.hidden=row.scrollLeft<=4
 row.nextElementSibling.hidden=row.scrollLeft+row.clientWidth>=row.scrollWidth-4
}
function measureRows(){document.querySelectorAll('.shelf').forEach(syncArrows)}
window.addEventListener('resize',measureRows)
document.addEventListener('scroll',e=>{
 if(e.target===document)document.body.classList.toggle('scrolled',scrollY>12)
 else if(e.target.matches('.shelf'))syncArrows(e.target)
},true)
function homeRows(){
 return rail('最近播放',played,true,'go:最近播放')+
  rail('最近添加',added,false,'go:最近添加')+
  homeScope.libs.map(lib=>lib.key==='music'?musicShelf():rail(lib.name,lib.ids,false,'library:'+homeScope.key+'/'+lib.key)).join('')
}
let season=1
function cast(){
 const people=['林遥','周澄','陈屿','杨晴','许川','顾宁']
 return '<section><div class="row"><h2>演职人员</h2></div><div class="cast">'+people.map((name,i)=>
  '<div><div class="portrait" style="background-position:'+i%3*50+'% '+Math.floor(i/3)*100+'%"></div><h3>'+name+'</h3><span class="sub">'+(i===0?'导演':i<3?'主演':'演员')+'</span></div>'
 ).join('')+'</div></section>'
}
function detail(){
 const titles=season===2?['归来','交错','追寻','回声']:id===1?['雨夜','暗房','霓虹','目击者']:id===2?['出发','冰川','风暴','山巅']:id===6?['潮汐','珊瑚','洋流','深潜']:['海雾','来客','旧信','暗礁']
 const current=id===1?3:id===2?2:0
 const episodes=titles.map((title,i)=>{
  const active=season===1&&i+1===current
  const bar=active?'<span class="progress"><i style="width:'+progress[id]+'%"></i></span>':''
  return '<article tabindex="0" role="button" data-a="episode:'+(i+1)+'">'+art(id,'wide','<span class="play">'+icon('play')+'</span>'+bar)+'<h3>第 '+(i+1)+' 集 · '+title+'</h3><div class="sub">'+(active?'继续观看 · '+progress[id]+'%':'45 分钟')+'</div></article>'
 }).join('')
 return hero(true)+'<section><div class="row"><h2>'+(series(id)?btn('','season','第 '+season+' 季'+icon('chevron-down'),'选择季','season'):'影片信息')+'</h2>'+txt('媒体版本 · '+version,'quality')+'</div>'+(series(id)?shelf(episodes,true):'<div class="info">媒体来源　'+(source()||sources.find(s=>s.libs.some(l=>l.ids.includes(id)))).name+'　　　视频　HEVC · HDR10　　　音频　Dolby Atmos</div>')+'</section>'+cast()+rail('更多推荐',recent.filter(i=>i!==id))
}
function browse(){
 const playbackHistory=page==='最近播放'
 const entries=playbackHistory?played:page==='最近添加'?added:page==='库内容'?library().ids:items
 let list=entries.filter(i=>allowed(i)&&(!query||(english[i]+names[i]).toLowerCase().includes(query.toLowerCase()))&&(filter==='全部类型'||genres[i]===filter))
 if(page==='最近')list=list.filter(i=>i<4)
 if(page==='想看'||page==='收藏')list=list.filter(i=>(page==='想看'?bookmarks:likes).has(i))
 if(reverse)list.reverse()
 return '<section><div class="row"><h2>'+(page==='库内容'?library().name:page)+'　<span class="sub">'+list.length+' 部</span></h2>'+txt(mode?'完成':'选择','select')+'</div><div class="tools">'+txt(filter+' ⌄','genre')+btn('arrow-down-up','sort',playbackHistory?(reverse?'最早播放':'最近播放'):(reverse?'最早添加':'最近添加'))+(mode?txt('加入想看 ('+selected.size+')','batch'):'')+'<div class="spacer"></div>'+icon('grid-2x2')+'<input aria-label="海报尺寸" type="range" min="135" max="240" value="'+posterSize+'"></div><div class="grid" style="grid-template-columns:repeat(auto-fill,minmax('+posterSize+'px,1fr))">'+list.map(i=>card(i)).join('')+'</div>'+(!list.length?'<div class="blank">没有匹配的影片</div>':'')+'</section>'
}
const clock=s=>new Date(s*1000).toISOString().slice(11,19)
const duration=()=>series(id)?2700:7260
function player(){
 return '<div class="screen">'+art(id,'wide','',true)+'<header>'+btn('arrow-left','back','','退出播放')+'<h2>'+names[id]+'</h2>　'+(series(id)?'第 '+season+' 季 · 第 '+ep+' 集':'')+'<div class="spacer"></div>'+btn('ellipsis','more','','更多')+'</header><div class="controls glass"><div class="flex"><time>'+clock(seconds)+'</time><input aria-label="进度" type="range" max="'+duration()+'" value="'+seconds+'">'+clock(duration())+'</div><div class="row">'+btn('volume-2','sound','','音量')+txt(speed+'×','speed')+'<div class="spacer"></div>'+btn('rotate-ccw','rew','','后退 10 秒')+btn(playing?'pause':'play','toggle','','播放暂停','mainplay')+btn('rotate-cw','ff','','前进 10 秒')+'<div class="spacer"></div>'+txt(version,'quality')+btn('captions','sub','','字幕')+btn('audio-lines','audio','','音轨')+btn('list-video','episodes','','选集与队列')+btn('maximize','full','','全屏')+'</div></div></div>'
}
function render(){
 if(page==='播放')audioDemo.running=false
 const scroll=scrollY
 $('#popup').hidden=true
 sidebar()
 const full=page==='播放',home=page==='首页',empty=home&&['空库','加载','错误'].includes(state)
 $('aside').hidden=full
 $('main').innerHTML=full?player():bar(!empty&&(home&&homeScope.ids.length>0||page==='详情'))+'<div id="content">'+(screenContent()??(empty?'<div class="blank"><h2>'+({'空库':'尚未添加媒体','加载':'正在整理媒体库…','错误':'无法连接服务器'})[state]+'</h2>'+txt(state==='错误'?'重试':'返回样本','reset','primary')+'</div>':home?hero()+(state==='离线'?'<section>'+homeScope.name+' 已离线，显示上次同步内容。'+txt('重新连接','reset')+'</section>':'')+homeRows():page==='详情'?detail():browse()))+'</div>'
 if(!full)$('.search input').value=query
 updateDock()
 measureRows()
 scrollTo(0,scroll)
}
function snap(){
 const shelves=[...document.querySelectorAll('.shelf')]
 const focused=document.activeElement
 return {page,id,scope,query,filter,reverse,season,ep,scroll:scrollY,
  offsets:shelves.map(row=>row.scrollLeft),
  shelf:shelves.indexOf(focused.closest('.shelf')),card:focused.dataset.a}
}
function restore(obj){
 $('#notice').textContent=''
 audioDemo.drawer=false
 document.body.classList.remove('reveal')
 const previous=scope
 ;({page,id,scope,query,filter,reverse,season,ep}=obj)
 if(page==='首页'&&!homeSlides().includes(id))id=homeSlides()[0]
 if(previous!==scope&&library()){expanded.add(source().key);saveExpansion()}
 mode=false;selected.clear();render();scrollTo(0,obj.scroll)
 const rows=document.querySelectorAll('.shelf')
 obj.offsets?.forEach((x,i)=>{if(rows[i])rows[i].scrollLeft=x})
 rows[obj.shelf]?.querySelector('[data-a="'+obj.card+'"]')?.focus({preventScroll:true})
}
function go(p,i=id,target=page==='首页'?homeScope.key:scope,nextSeason=1){back.push(snap());forward=[];restore({page:p,id:i,scope:target,season:nextSeason,ep,query:'',filter:'全部类型',reverse:false,scroll:0})}
function menu(el,options){
 const pop=$('#popup'),r=el.getBoundingClientRect()
 const drawer=el.dataset.a==='episodes'
 pop.classList.toggle('media-menu',['sub','audio','quality','speed','season'].includes(el.dataset.a))
 pop.classList.toggle('drawer',drawer)
 pop.innerHTML=options.map(([l,a])=>txt(l,a)).join('')
 if(drawer)pop.innerHTML='<div class="row"><h2>'+(series(id)?'第 '+season+' 季':'播放队列')+'</h2>'+txt('关闭','close')+'</div>'+pop.innerHTML
 pop.hidden=false
 if(drawer){pop.style.left='auto';pop.style.top='0';return}
 pop.style.left=Math.max(8,Math.min(innerWidth-pop.offsetWidth-10,r.left))+'px'
 pop.style.top=(r.bottom+pop.offsetHeight+10<innerHeight?r.bottom+6:Math.max(8,r.top-pop.offsetHeight-6))+'px'
}
const choices=(str,a)=>str.split('|').map(l=>[l,a+':'+l])
document.onclick=e=>{
 const el=e.target.closest('[data-a]')
 if(!e.target.closest('aside')&&el?.dataset.a!=='fold')document.body.classList.remove('reveal')
 if(!el){
  if(!$('#popup').hidden)$('#popup').hidden=true
  else if(page==='播放'&&!e.target.closest('.controls,header'))$('.screen').classList.toggle('hide')
  return
 }
 if(libraryAction(el)||screenAction(el))return
 let [a,v]=el.dataset.a.split(':'),n=Number(v)
 if(a==='homeMenu'){
  const pop=$('#popup')
  if(!pop.hidden&&pop.querySelector('[data-a^="homeSet:"]')){pop.hidden=true;return}
  menu(el,homeOptions.map(o=>[(o===homeScope?'✓  ':'')+o.name,'homeSet:'+o.key]))
  pop.querySelector('[data-a="homeSet:'+homeScope.key+'"]').focus()
  return
 }
 if(a==='homeSet'){
  homeScope=homeOptions.find(o=>o.key===v)
  id=homeSlides()[0]
  render()
  $('.scope').focus()
  return
 }
 const menus={
  season:[['第 1 季','seasonSet:1'],['第 2 季','seasonSet:2']],
  review:choices('首次启动|正常|长标题|缺图|加载|空库|离线|错误','state'),
  genre:choices(['全部类型',...new Set(genres)].join('|'),'filter'),
  more:[['影片详情','detail:'+id],['订正资料','correct:'+id],...(corrected.has(id)?[['撤销订正','undo:'+id]]:[]),['加入合集','collect:'+id],['从头播放','restart'],[likes.has(id)?'取消收藏':'加入收藏','like']],
  sub:choices('简体中文|English|关闭字幕','subSet'),
  audio:choices('原声|国语','audioSet'),
  quality:choices('4K|1080p|720p','qualitySet'),
  speed:choices('0.5|1|1.25|1.5|2','speedSet'),
  episodes:series(id)?Array.from({length:4},(_,j)=>[(ep===j+1?'▶  ':'')+'第 '+(j+1)+' 集','episode:'+(j+1)]):(library()?.ids||homeOptions.find(o=>o.key===scope)?.ids||featured).map(j=>[names[j],'play:'+j]),
  sound:[['静音','mute'],['恢复音量','unmute']]
 }
 if(menus[a])return menu(el,menus[a].map(([l,k])=>[([lang,audio,version,scope,filter,'第 '+season+' 季'].includes(l)||k==='speedSet:'+speed)?'✓ '+l:l,k]))
 $('#popup').hidden=true
 if(a==='close')return
 if(a==='shift'){
  const row=el.parentElement.querySelector('.shelf')
  row.scrollBy({left:n*(row.clientWidth+17),behavior:matchMedia('(prefers-reduced-motion:reduce)').matches?'instant':'smooth'})
  return
 }
 if(a==='source'){
  const reveal=isCompact()&&!document.body.classList.contains('reveal')
  if(reveal)document.body.classList.add('reveal')
  if(!reveal&&expanded.has(v))expanded.delete(v)
  else expanded.add(v)
  saveExpansion()
  el.setAttribute('aria-expanded',expanded.has(v))
  document.getElementById('libs-'+v).hidden=!expanded.has(v)
  return
 }
 if(a==='library')return go(v.endsWith('/music')?'音乐':'库内容',id,v)
 if(a==='go'){
  if(v==='任务中心')jobFilter='全部'
  if(state!=='离线'||v!=='来源管理')state='正常'
  if(el.closest('aside'))return go(v,v==='首页'?homeSlides()[0]:0,'')
  return go(v,v==='首页'?featured.find(allowed):id)
 }
 if(a==='back'){if(back.length){forward.push(snap());restore(back.pop())}else go('首页',0);return}
 if(a==='forward'){if(forward.length){back.push(snap());restore(forward.pop())}return}
 if(a==='detail')return page==='详情'&&n===id?undefined:go('详情',n)
 if(['play','episode','restart'].includes(a)){
  if(a==='episode')ep=n
  if(a==='play'||a==='restart'){ep=a==='restart'?1:n===1?3:n===2?2:1}
  const dest=a==='play'?n:id
  seconds=a==='play'?Math.round(durationFor(dest)*(progress[dest]||0)/100):0
  playing=false
  audioDemo.running=false
  if(page!=='播放')return go('播放',dest, page==='首页'?homeScope.key:scope, a==='episode'?season:1)
  if(a!=='episode')season=1
  id=dest
 }
 if(a==='toggle')playing=!playing
 if(a==='rew'||a==='ff')seconds=Math.min(duration(),Math.max(0,seconds+(a==='rew'?-10:10)))
 if(a==='seasonSet')season=n
 if(a==='speedSet')speed=n
 if(a==='subSet')lang=v
 if(a==='audioSet')audio=v
 if(a==='qualitySet')version=v
 if(a==='mute'||a==='unmute')return menu($('.controls button'),[[a==='mute'?'已静音':'音量已恢复','close']])
 if(a==='full')return document.fullscreenElement?document.exitFullscreen():document.documentElement.requestFullscreen()
 if(a==='theme')prefs.界面外观=document.body.classList.toggle('light')?'浅色':'深色'
 if(a==='fold'){
  if(narrow.matches)document.body.classList.toggle('reveal')
  else{document.body.classList.remove('reveal');document.body.classList.toggle('fold')}
  measureRows()
  return
 }
 if(a==='slide')id=n
 if(a==='state'||a==='reset'){state=v||'正常';return go('首页',0,'')}
 if(a==='filter')filter=v
 if(a==='sort')reverse=!reverse
 if(a==='select'){mode=!mode;selected.clear()}
 if(a==='batch'){selected.forEach(j=>bookmarks.add(j));mode=false;selected.clear()}
 if(['pick','mark','like'].includes(a)){
  let set=a==='pick'?selected:a==='like'?likes:bookmarks,k=a==='pick'?n:id
  if(set.has(k))set.delete(k);else set.add(k)
 }
 render()
}
function durationFor(i){return series(i)?2700:7260}
document.oninput=e=>{
 if(e.isComposing)return
 if(e.target.closest('dialog,.preferences,#dock,.now-playing'))return
 if(e.target.type==='search'){
  const pos=e.target.selectionStart
  if(page!=='搜索')go('搜索',id,library()?scope:'')
  query=e.target.value
  $('.search input').value=query
  $('.search input').focus()
  $('.search input').setSelectionRange(pos,pos)
  $('#content').innerHTML=searchResults()
  measureRows()
  scrollTo(0,0)
 }else if(page==='播放'){seconds=Number(e.target.value);$('time').textContent=clock(seconds)}
 else{posterSize=e.target.value;$('.grid').style.gridTemplateColumns='repeat(auto-fill,minmax('+posterSize+'px,1fr))'}
}
document.oncompositionend=e=>{
 if(e.target.type==='search')document.oninput(e)
}
document.onkeydown=e=>{
 if(e.isComposing)return
 if($('#sheet').open)return
 if(libraryKey(e))return
 if(e.key==='Escape'&&document.body.classList.contains('reveal')){document.body.classList.remove('reveal');return}
 if(e.key==='Escape'){if(!$('#popup').hidden)$('#popup').hidden=true;else $('[data-a=back]').click()}
 if(e.target.matches('article')){
  if(['Enter',' '].includes(e.key)){e.preventDefault();e.target.click();return}
  if(e.target.closest('.shelf')&&['ArrowRight','ArrowLeft'].includes(e.key)){
   e.preventDefault()
   const next=e.key==='ArrowRight'?e.target.nextElementSibling:e.target.previousElementSibling
   next?.focus({preventScroll:true})
   next?.scrollIntoView({block:'nearest',inline:'nearest'})
  }
 }
 if(e.key===' '&&page==='播放'&&!e.target.closest('button,input')){e.preventDefault();$('[data-a=toggle]').click()}
 if((e.metaKey||e.ctrlKey)&&e.key==='k'&&$('.search input')){e.preventDefault();$('.search input').focus()}
}
setInterval(()=>{if(playing&&page==='播放'){
 seconds=Math.min(seconds+speed,duration())
 $('.controls input').value=seconds;$('time').textContent=clock(seconds)
 if(seconds===duration()){playing=false;render()}
}},1000)
render()
