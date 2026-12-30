// U0-3 offline previews. No file access, authentication or network requests.
const onboarding=[
 ['欢迎使用 ReelNest','你的电影、剧集和动漫，从此有一个家。','媒体资料保存在你的设备和已连接的服务器上。',0],
 ['先把收藏接进来','本地文件夹、网络设备和媒体服务器。','连接 Emby、Jellyfin 或 Plex，也可以从本地目录开始。',2],
 ['让海报墙完整起来','封面、简介、评分与演职人员。','在设置中配置 TMDB 后，即可匹配影视资料。',3],
 ['想怎么看，就怎么看','字幕、音轨、画质与倍速，随时调整。','从上次停下的地方继续，或直接选择下一集。',1],
 ['可以开始了','添加第一个媒体源，浏览你的收藏。','稍后也可以从侧栏的来源管理进入。',0]
]
const kinds=['Emby','Jellyfin','Plex','本地文件夹','网络位置']
const prefs={界面外观:'深色'}
let category='外观',draft,step=0,focusedSource='emby1'
const syncing=new Map()
const sourceLogo=s=>{
 const brand=(s.kind||s.name.split(' ')[0]).toLowerCase()
 return ['emby','plex'].includes(brand)?'<img alt="" src="../../../apps/client/assets/brands/'+brand+'.png">':icon(s.icon)
}
function screenContent(){
 const extra=libraryScreen()
 if(extra!==undefined)return extra
 if(page==='来源管理')return management()
 if(page==='设置')return preferences()
 if(page==='搜索')return searchResults()
 if(page==='首页'&&state==='空库')return '<section class="empty-stage">'+icon('layers')+'<h2>添加你的第一份收藏</h2><p>连接媒体服务器，或选择存放影片的文件夹。</p>'+btn('plus','add','添加媒体源','添加媒体源','primary')+txt('返回样本','reset')+'</section>'
}
function searchResults(){
 const term=query.trim().toLowerCase()
 const matches=items.filter(i=>state!=='空库'&&allowed(i)&&[names[i],english[i],genres[i],series(i)?'剧集':'电影'].some(x=>x.toLowerCase().includes(term)))
 const tracks=musicResults(term)
 const title=library()?source().name+' · '+library().name:'全局搜索'
 const groups=['电影','剧集'].map((name,k)=>{
  const ids=matches.filter(i=>series(i)===Boolean(k))
  return ids.length?'<section><div class="row"><h2>'+name+'</h2><small>'+ids.length+' 部</small></div>'+shelf(ids.map(i=>card(i,false,(source()||sources.find(s=>s.libs.some(l=>l.ids.includes(i)))).name)).join(''),false)+'</section>':''
 }).join('')
 return '<section class="pagehead"><h2>'+title+'</h2><p>'+(term?(matches.length+tracks.length)+' 个结果':'输入片名、类型或英文名')+'</p></section>'+
  (!term?'<section class="suggestions">'+['电影','剧集','科幻','东京'].map(s=>txt(s,'example:'+s)).join('')+'</section>':
  (groups+tracks.html)||'<section class="empty-stage">'+icon('search')+'<h2>没有匹配的影片</h2><p>换个关键词，或检查当前搜索范围。</p>'+txt('清空搜索','example:')+'</section>')
}
function management(){
 const src=sources.find(s=>s.key===focusedSource)||sources[0]
 const busy=syncing.has(src.key)
 const offline=state==='离线'&&homeScope.key===src.key
 const list=sources.map(s=>btn('','manage:'+s.key,sourceLogo(s)+'<span>'+s.name+'<small>'+s.libs.length+' 个媒体库</small></span>'+icon('chevron-right'),s.name,s===src?'on':'')).join('')
 return '<section class="pagehead row"><div><h2>来源管理</h2><p>'+sources.length+' 个媒体源</p></div>'+btn('plus','add','添加媒体源','添加媒体源','primary')+'</section>'+
 '<section class="split"><nav class="subnav">'+list+'</nav><div class="source-detail"><div class="source-banner">'+art(src.libs[0].ids[0]??10,'wide','',true)+
 '<div><h2>'+src.name+'</h2><span>'+(offline?'离线':busy?'正在同步…':'已连接')+'　·　'+src.libs.length+' 个媒体库</span></div>'+
 txt(offline?'重新连接':busy?'取消同步':'立即同步',offline?'reconnect':'sync:'+src.key,'glass')+'</div>'+
 (busy?'<progress aria-label="同步中"></progress>':'')+'<h3>媒体库</h3><div class="group">'+src.libs.map(lib=>btn(lib.icon,'library:'+src.key+'/'+lib.key,lib.name+'<small>'+(lib.key==='music'?albums.length+' 张专辑':lib.ids.length+' 部')+'</small>'+icon('chevron-right'),lib.name)).join('')+'</div>'+
 '<h3>连接信息</h3><div class="group"><div>类型<small>'+(src.kind||(src.key==='local'?'本地文件夹':'Emby'))+'</small></div><div>位置<small>'+(src.path||(src.key==='local'?'影片 / 本地视频':src.key+'.example.invalid'))+'</small></div></div></div></section>'
}
const categories={
 '通用':['house',['首次启动引导','重新查看']],
 '外观':['sun',['界面外观','跟随系统','浅色','深色']],
 '播放':['play',['播放结束时标记已看',true],['播放方式','内置播放器','外部播放器']],
 '字幕':['captions',['字幕大小','小','中','大'],['在线字幕',false]],
 '音频':['audio-lines',['音乐输出设备','系统默认','内置扬声器']],
 '媒体库':['layers',['自动扫描',true],['优先使用本地封面',true],['来源管理','打开']],
 '元数据':['sparkles',['自动匹配 TMDB',false],['Trakt 同步',false]],
 '网络与缓存':['server',['缓存占用','328 MB']],
 '隐私与安全':['bookmark',['保险库','未解锁']],
 '备份与恢复':['history',['最近一次本地备份','暂无备份']],
 '关于':['settings',['ReelNest','桌面版 · 设计预览']]
}
function setting([name,...options]){
 let field
 const value=prefs[name]??options[0]
 if(name==='首次启动引导'||name==='来源管理')field=txt(value,name==='来源管理'?'go:来源管理':'welcome:0')
 else if(typeof value==='boolean')field='<button role="switch" aria-label="'+name+'" aria-checked="'+value+'" data-a="switch:'+name+'"></button>'
 else if(options.length>1)field='<div class="segment">'+options.map(o=>txt(o,'pref:'+o,value===o?'on':'')).join('')+'</div>'
 else field='<small>'+value+'</small>'
 return '<div data-field="'+name+'">'+name+field+'</div>'
}
function preferences(){
 const nav=Object.entries(categories).map(([k,[symbol]])=>btn(symbol,'category:'+k,k,k,category===k?'on':'')).join('')
 const preview=category==='外观'?'<div class="previews">'+['浅色','深色'].map(k=>btn('','pref:'+k,'<div class="mini">'+art(0,'wide','',true)+'<i></i></div>'+k,k,'preview '+(k==='浅色'?'day ':'')+(prefs.界面外观===k?'chosen':''))).join('')+'</div>':''
 return '<section class="pagehead"><h2>设置</h2></section><section class="split preferences"><nav class="subnav">'+nav+'</nav><div><h2>'+category+'</h2>'+preview+'<div class="group">'+categories[category].slice(1).map(setting).join('')+'</div><p class="sub">预览中的选择仅在本次体验中有效。</p></div></section>'
}
function sheet(html,style=''){
 const d=$('#sheet')
 d.className=style
 d.setAttribute('aria-label',style==='welcome'?'首次启动引导':'添加媒体源')
 d.innerHTML=html
 if(!d.open)d.showModal()
 const active=d.querySelector('.primary')||d.querySelector('button')
 active?.focus()
}
function welcome(i){
 const [title,tagline,note,picture]=onboarding[i]
 const last=i===onboarding.length-1
 sheet(art(picture,'wide','',true)+'<div class="welcome-copy"><div class="eyebrow">REELNEST　/　0'+(i+1)+'</div><h2>'+title+'</h2><p>'+tagline+'</p><small>'+note+'</small><div class="actions">'+
 (i?txt('上一步','welcome:'+(i-1)):'')+'<div class="spacer"></div>'+txt(last?'开始使用':'跳过','empty')+
 txt(last?'现在添加媒体源':'下一步',last?'add':'welcome:'+(i+1),'primary')+'</div></div>','welcome')
}
function wizard(){
 const local=kinds.indexOf(draft.kind)>=3
 const parts=['选择来源',local?'目录授权':'连接服务器',local?'扫描策略':'选择媒体库','同步结果']
 const title=parts[step]
 const cancel=txt('取消','dismiss')
 const next=txt(step===2?(local?'添加并扫描':'添加并同步'):'下一步','next','primary')
 let body=''
 if(!step)body='<div class="kinds">'+kinds.map(k=>btn('','kind:'+k,sourceLogo({kind:k,icon:kinds.indexOf(k)>=3?'layers':'server'})+k+(draft.kind===k?icon('check'):''),k,draft.kind===k?'on':'')).join('')+'</div>'
 if(step===1)body='<div class="group"><div>来源名称<small>'+draft.name+'</small></div><div>'+(local?'目录':'服务器地址')+'<small>'+draft.path+'</small></div><div>'+(local?'访问权限':'账号')+'<small>'+(local?'只读':'demo')+'</small></div></div>'+
 (draft.failed?'<p role="alert">连接中断，请重试。</p>':txt(local?'模拟授权失败':'模拟连接失败','fail'))
 if(step===2&&local)body='<div class="group">'+draft.policies.map(([name,on],i)=>'<label><input type="checkbox" data-policy="'+i+'" '+(on?'checked':'')+'>'+name+'</label>').join('')+'</div>'
 if(step===2&&!local)body='<div class="group">'+draft.libs.map((l,i)=>'<label><input type="checkbox" data-index="'+i+'" '+(l.checked?'checked':'')+'>'+l.name+'</label>').join('')+'</div>'
 if(step===3)body='<div class="done">'+icon('check')+'<h2>'+draft.name+' 已就绪</h2><p>已同步 '+draft.libs.filter(l=>l.checked).length+' 个媒体库</p></div>'
 sheet('<div class="wizard"><div class="sub">添加媒体源　/　'+(step+1)+' / 4 步</div><h2>'+title+'</h2><div class="steps">'+parts.map((_,i)=>'<i class="'+(i<=step?'filled':'')+'"></i>').join('')+'</div>'+body+
 '<p class="sub">离线样例 · 不访问服务器或本机文件</p><div class="actions">'+(step===3?'<div class="spacer"></div>'+txt('查看来源','finish','primary'):cancel+'<div class="spacer"></div>'+(step?txt('上一步','prev'):'')+(draft.failed?txt('重试','retry','primary'):next))+'</div></div>')
 if(step===2&&!local)$('#sheet .primary').disabled=!draft.libs.some(l=>l.checked)
}
function chooseKind(kind){
 const local=kinds.indexOf(kind)>=3
 const name=kind+' '+(1+sources.filter(s=>s.name.startsWith(kind)).length)
 const key='sample'+sources.length
 draft={kind,name,key,icon:local?'layers':'server',path:local?(kind==='网络位置'?'/Volumes/NAS/Movies':'影片 / Movies'):'https://'+key+'.example.invalid',
  libs:(local?sources[2]:sources[0]).libs.map(l=>({...l,checked:true})),failed:false,
  policies:[['自动扫描',true],['参与健康检查',true],['自动拉取元数据',false]]}
}
function screenAction(el){
 const [a,v]=el.dataset.a.split(':')
 const d=$('#sheet')
 if((a==='state'&&v==='首次启动')||a==='welcome'){
  $('#popup').hidden=true
  welcome(a==='welcome'?Number(v):0)
 }else if(a==='empty'){
  d.close()
  state='空库';go('首页',0,'')
 }else if(a==='add'){
  chooseKind('Emby');step=0;wizard()
 }else if(a==='kind'){
  chooseKind(v);wizard()
 }else if(a==='dismiss'){
  d.close()
 }else if(a==='next'||a==='prev'){
  if(a==='next'&&step===2&&!draft.libs.some(l=>l.checked))return true
  step+=a==='next'?1:-1
  draft.failed=false
  wizard()
 }else if(a==='retry'||a==='fail'){
  draft.failed=a==='fail';wizard()
 }else if(a==='finish'){
  const libs=draft.libs.filter(l=>l.checked)
  const sample={...draft,libs}
  sources.push(sample)
  homeOptions.push({...sample,ids:libs.flatMap(l=>l.ids)})
  focusedSource=sample.key
  if(state==='空库')homeScope=homeOptions.at(-1)
  state='正常';d.close();go('来源管理',0,'')
 }else if(a==='manage'){
  focusedSource=v;render()
 }else if(a==='reconnect'){
  state='正常';render()
 }else if(a==='sync'){
  if(syncing.has(v)){clearTimeout(syncing.get(v));syncing.delete(v)}
  else{
   syncing.set(v,setTimeout(()=>{syncing.delete(v);if(page==='来源管理'&&focusedSource===v)render()},3500))
  }
  render()
 }else if(a==='category'){
  category=v;render()
 }else if(a==='switch'||a==='pref'){
  const field=a==='switch'?v:el.closest('[data-field]')?.dataset.field||'界面外观'
  prefs[field]=a==='switch'?el.getAttribute('aria-checked')!=='true':v
  if(field==='界面外观')document.body.classList.toggle('light',v==='浅色'||v==='跟随系统'&&matchMedia('(prefers-color-scheme:light)').matches)
  render()
 }else if(a==='example'){
  query=v;render();$('.search input').focus()
 }else return false
 return true
}
document.addEventListener('change',e=>{
 if(e.target.matches('#sheet [data-policy]'))draft.policies[e.target.dataset.policy][1]=e.target.checked
 if(e.target.matches('#sheet [data-index]')){
  draft.libs[e.target.dataset.index].checked=e.target.checked
  $('#sheet .primary').disabled=!draft.libs.some(l=>l.checked)
 }
})
document.getElementById('sheet').addEventListener('close',e=>{
 if(!e.target.open)e.target.replaceChildren()
})
