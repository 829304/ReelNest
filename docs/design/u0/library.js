// U0-3 review-only state. Every operation is scoped to this document.
const albums = [
  ['日落航线', '林屿', 'SUNSET ROUTE', '#df562c', '#281936', '落日之前|逆光航行|薄暮|远岸|夜航|抵达'],
  ['蓝色时差', '沈青', 'BLUE HOURS', '#298cb7', '#0d2446', '微蓝|时差|雾灯|潮汐|凌晨四点'],
  ['群山之间', '山野来信', 'IN THE HILLS', '#88a98b', '#173b36', '风口|石径|白桦林|南坡'],
  ['在场', '许澄', 'PRESENCE', '#ba708a', '#40182e', '镜中人|独白|晚风|在场|散场'],
  ['轻轨漫游', '林屿', 'SLOW TRAIN', '#d0a44d', '#493121', '早班车|慢行|转角|终点站'],
  ['静海', '沈青', 'TRANQUIL', '#768fc8', '#202253', '听海|月光湾|回声|归途'],
].map(([name, artist, en, a, b, titles], index) => ({
  name,
  artist,
  en,
  a,
  b,
  index,
  titles: titles.split('|'),
}))
const songs = albums.flatMap((album) =>
  album.titles.map((name, i) => ({ name, album, duration: 174 + ((i * 43 + album.index * 17) % 110) })),
)
const audioDemo = {
  queue: [],
  index: 0,
  seconds: 0,
  running: false,
  drawer: false,
  repeat: false,
  shuffle: false,
}
const currentSong = () => audioDemo.queue[audioDemo.index]
const albumSongs = (i) => songs.filter((t) => t.album.index === i)
const durationLabel = (t) => Math.floor(t / 60) + ':' + String(t % 60).padStart(2, '0')
const cover = (a) =>
  '<span aria-hidden="true" class="record c' +
  a.index +
  '" style="--a:' +
  a.a +
  ';--b:' +
  a.b +
  '"><b>' +
  a.en +
  '</b></span>'
const heading = (title, note = '', right = '') =>
  '<section class="pagehead row"><div><h2>' +
  title +
  '</h2>' +
  (note ? '<p>' + note + '</p>' : '') +
  '</div>' +
  right +
  '</section>'
const groupTabs = (labels, active, action) =>
  '<div class="segment">' +
  labels.map((k) => txt(k, action + ':' + k, k === active ? 'on' : '')).join('') +
  '</div>'
function albumTile(a) {
  return btn(
    '',
    'album:' + a.index,
    cover(a) + '<strong>' + a.name + '</strong><small>' + a.artist + '</small>',
    a.name,
    'album-tile',
  )
}
function musicShelf() {
  return (
    '<section><div class="row"><h2>音乐</h2>' +
    txt('查看全部 ›', 'library:' + homeScope.key + '/music') +
    '</div>' +
    shelf(albums.map(albumTile).join(''), false) +
    '</section>'
  )
}
function musicResults(term) {
  if (!term || state === '空库' || (library() && library().key !== 'music')) return { length: 0, html: '' }
  const list = songs.filter((t) =>
    [t.name, t.album.name, t.album.artist, t.album.en].some((v) => v.toLowerCase().includes(term)),
  )
  return {
    length: list.length,
    html: list.length ? '<section><h2>音乐</h2>' + songRows(list) + '</section>' : '',
  }
}
function songRows(list, queued = false) {
  return (
    '<div class="songs">' +
    list
      .map((song, i) => {
        const active = queued ? i === audioDemo.index : song === currentSong()
        const key = songs.indexOf(song)
        return (
          '<div class="song ' +
          (active ? 'current' : '') +
          '">' +
          btn(
            '',
            queued ? 'queuePick:' + i : 'track:' + key,
            cover(song.album) +
              '<span>' +
              song.name +
              '<small>' +
              song.album.artist +
              ' · ' +
              song.album.name +
              '</small></span><time>' +
              durationLabel(song.duration) +
              '</time>',
            song.name,
          ) +
          (queued
            ? btn('x', 'removeSong:' + i, '', '移出队列')
            : btn('plus', 'enqueue:' + key, '', '加入播放队列')) +
          '</div>'
        )
      })
      .join('') +
    '</div>'
  )
}
function featureAlbum() {
  const a = albums[0]
  return (
    '<div class="featured-album">' +
    cover(a) +
    '<div><div class="eyebrow">精选专辑</div><h2>' +
    a.name +
    '</h2><p>' +
    a.artist +
    '　·　6 首歌曲</p><div class="flex">' +
    btn('play', 'track:0', '播放全部', '播放全部', 'primary') +
    txt('查看专辑', 'album:0', 'glass') +
    '</div></div></div>'
  )
}
let musicTab = '专辑'
function musicPage() {
  const a = albums[id] || albums[0]
  if (page === '专辑' || page === '艺术家') {
    const artist = page === '艺术家'
    const list = artist ? songs.filter((t) => t.album.artist === a.artist) : albumSongs(id)
    return (
      '<section class="album-detail" style="--tint:' +
      a.a +
      '"><div>' +
      cover(a) +
      '<h2>' +
      (artist ? a.artist : a.name) +
      '</h2>' +
      (artist ? '' : txt(a.artist, 'artist:' + id)) +
      '<p>' +
      list.length +
      ' 首歌曲 · ' +
      Math.round(list.reduce((n, t) => n + t.duration, 0) / 60) +
      ' 分钟</p>' +
      btn('play', 'track:' + songs.indexOf(list[0]), '播放全部', '播放全部', 'primary') +
      '</div><div><h2>曲目</h2>' +
      songRows(list) +
      '</div></section>'
    )
  }
  if (page === '正在播放') {
    const t = currentSong()
    if (!t)
      return heading('播放队列已清空', '从音乐库选择一首歌曲。', txt('返回音乐库', 'library:emby1/music'))
    return (
      '<section class="now-playing" style="--tint:' +
      t.album.a +
      '"><div>' +
      cover(t.album) +
      '<h2>' +
      t.name +
      '</h2><p>' +
      t.album.artist +
      ' · ' +
      t.album.name +
      '</p><div class="flex">' +
      transport() +
      '</div></div><div><div class="row"><h2>播放队列</h2>' +
      txt('歌词', 'lyrics') +
      '</div>' +
      songRows(audioDemo.queue, true) +
      '</div></section>'
    )
  }
  let content =
    featureAlbum() + '<h2>全部专辑</h2><div class="album-grid">' + albums.map(albumTile).join('') + '</div>'
  if (musicTab === '歌曲') content = songRows(songs)
  if (musicTab === '艺术家')
    content =
      '<div class="album-grid artists">' +
      albums
        .filter((a, i) => albums.findIndex((b) => b.artist === a.artist) === i)
        .map((a) => btn('', 'artist:' + a.index, cover(a) + a.artist, a.artist, 'album-tile'))
        .join('') +
      '</div>'
  if (musicTab === '播放列表') content = '<h2>夜间漫游</h2>' + songRows(playlist)
  return (
    heading(
      '音乐',
      albums.length + ' 张专辑　·　' + songs.length + ' 首歌曲',
      groupTabs(['专辑', '艺术家', '歌曲', '播放列表'], musicTab, 'musicTab'),
    ) +
    '<section>' +
    content +
    '</section>'
  )
}
const playlist = [songs[0], songs[8], songs[14], songs[21]]
function transport() {
  const m = audioDemo
  return (
    btn('shuffle', 'shuffle', '', '随机播放', m.shuffle ? 'on' : '') +
    btn('skip-back', 'skip:-1', '', '上一首') +
    btn(m.running ? 'pause' : 'play', 'pauseMusic', '', m.running ? '暂停' : '播放', 'primary') +
    btn('skip-forward', 'skip:1', '', '下一首') +
    btn('repeat', 'repeat', '', '循环播放', m.repeat ? 'on' : '')
  )
}
function updateDock() {
  const m = audioDemo,
    t = currentSong()
  const show = !!t && page !== '播放'
  document.body.classList.toggle('docked', show)
  $('#dock').innerHTML = show
    ? '<div class="mini-player">' +
      btn(
        '',
        'now',
        cover(t.album) + '<span>' + t.name + '<small>' + t.album.artist + '</small></span>',
        '正在播放',
        'now-link',
      ) +
      '<div class="flex">' +
      transport() +
      '</div><time>' +
      durationLabel(m.seconds) +
      '</time><input type="range" aria-label="音乐进度" min="0" max="' +
      t.duration +
      '" value="' +
      m.seconds +
      '"><time>' +
      durationLabel(t.duration) +
      '</time>' +
      btn('list-music', 'queue', '', '播放队列', m.drawer ? 'on' : '') +
      '</div>' +
      (m.drawer
        ? '<div class="up-next"><div class="row"><h2>播放队列</h2>' +
          btn('x', 'queue', '', '关闭队列') +
          '</div>' +
          songRows(m.queue, true) +
          '</div>'
        : '')
    : ''
}
function playIndex(i, running = true) {
  const m = audioDemo
  m.index = (i + m.queue.length) % m.queue.length
  m.seconds = 0
  m.running = running
}
function advance(n) {
  const m = audioDemo
  if (!m.queue.length) return
  const offset =
    m.shuffle && n > 0 && m.queue.length > 1 ? 1 + Math.floor(Math.random() * (m.queue.length - 1)) : n
  playIndex(m.index + offset)
}
setInterval(() => {
  const m = audioDemo,
    t = currentSong()
  if (!m.running || !t) return
  if (++m.seconds >= t.duration) {
    if (!m.repeat && !m.shuffle && m.index === m.queue.length - 1) m.running = false
    else advance(1)
    if (['正在播放', '音乐', '艺术家', '专辑'].includes(page)) render()
    else updateDock()
  } else if ($('#dock time')) {
    $('#dock time').textContent = durationLabel(m.seconds)
    $('#dock input').value = m.seconds
  }
}, 1000)
document.addEventListener('input', (e) => {
  if (e.target.matches('#dock input')) {
    audioDemo.seconds = Number(e.target.value)
    $('#dock time').textContent = durationLabel(audioDemo.seconds)
  }
})
function musicAction(a, v) {
  const n = Number(v),
    m = audioDemo
  switch (a) {
    case 'musicTab':
      musicTab = v
      render()
      return true
    case 'artist':
    case 'album':
      go(
        a === 'artist' ? '艺术家' : '专辑',
        n,
        page === '首页' ? homeScope.key + '/music' : scope || 'emby1/music',
      )
      return true
    case 'track': {
      const t = songs[n]
      m.queue =
        page === '艺术家'
          ? songs.filter((s) => s.album.artist === t.album.artist)
          : page === '音乐' && musicTab === '播放列表'
            ? playlist.slice()
            : page === '音乐' && musicTab === '歌曲'
              ? songs.slice()
              : albumSongs(t.album.index)
      playIndex(m.queue.indexOf(t))
      break
    }
    case 'enqueue':
      m.queue.push(songs[n])
      notifySample('已加入播放队列')
      break
    case 'now':
      m.drawer = false
      go('正在播放', 0, '')
      return true
    case 'lyrics':
      showPanel('歌词', '<p>暂无歌词。可将同名 .lrc 或 .txt 文件放在歌曲旁边。</p>')
      return true
    case 'pauseMusic':
      m.running = !m.running
      break
    case 'skip':
      advance(n)
      break
    case 'repeat':
    case 'shuffle':
      m[a] = !m[a]
      break
    case 'queue':
      m.drawer = !m.drawer
      break
    case 'queuePick':
      playIndex(n)
      break
    case 'removeSong':
      m.queue.splice(n, 1)
      if (n < m.index) m.index--
      else if (n === m.index) m.seconds = 0
      if (m.index >= m.queue.length) m.index = 0
      if (!m.queue.length) {
        m.running = false
        m.drawer = false
      }
      break
    default:
      return false
  }
  if (['音乐', '正在播放', '专辑', '艺术家'].includes(page)) render()
  else updateDock()
  return true
}

const manual = [
  { name: '周末放映室', ids: [0, 3, 9] },
  { name: '午夜场', ids: [1, 7, 10] },
]
const smart = () => [
  { name: '高分精选', rule: '评分 ≥ 8.6', ids: items.filter((i) => i % 4 < 2) },
  { name: '尚未观看', rule: '未看且没有播放进度', ids: items.filter((i) => !progress[i] && !watched.has(i)) },
]
const sourceOf = (i) => sources.find((s) => s.libs.some((l) => l.ids.includes(i)))
function libraryScreen() {
  if (page === '首页' && state === '正常' && !homeScope.ids.length)
    return '<section>' + featureAlbum() + '</section>' + musicShelf()
  if (['音乐', '专辑', '艺术家', '正在播放'].includes(page)) return musicPage()
  if (['任务中心', '下载管理', '片库健康'].includes(page)) return managementPage()
  if (page === '我的合集' || page === '智能合集') {
    const groups = page === '我的合集' ? manual : smart()
    return (
      heading(page, groups.length + ' 个合集') +
      '<section class="sets">' +
      groups
        .map((g, i) =>
          btn(
            '',
            'set:' + i,
            art(g.ids[0], 'wide') +
              '<strong>' +
              g.name +
              '</strong><small>' +
              (g.rule || '手动整理') +
              '　·　' +
              g.ids.length +
              ' 部</small>',
            g.name,
          ),
        )
        .join('') +
      '</section>'
    )
  }
  const set = (page === '手动合集' ? manual : page === '规则合集' ? smart() : [])[id]
  if (set) return heading(set.name, set.rule || '我的合集') + posterList(set.ids)
  if (page === '最近') {
    return (
      heading('最近播放', '按播放时间排列', txt('清除记录', 'clearHistory')) +
      (played.length
        ? ['今天', '昨天', '更早']
            .map((day, i) => {
              const list = played.slice(i * 2, i * 2 + 2)
              return list.length
                ? '<section><h2>' +
                    day +
                    '</h2><div class="history-list">' +
                    list
                      .map((k) =>
                        btn(
                          '',
                          'play:' + k,
                          art(
                            k,
                            'wide',
                            '<span class="progress"><i style="width:' + progress[k] + '%"></i></span>',
                          ) +
                            '<span>' +
                            names[k] +
                            '<small>' +
                            sourceOf(k).name +
                            ' · ' +
                            meta(k) +
                            '</small></span><small>' +
                            progress[k] +
                            '%</small>' +
                            icon('play'),
                          names[k],
                        ),
                      )
                      .join('') +
                    '</div></section>'
                : ''
            })
            .join('')
        : emptyList('还没有播放记录'))
    )
  }
  if (page === '收藏' || page === '想看') {
    const list = [...(page === '收藏' ? likes : bookmarks)]
    return heading(page, list.length + ' 部 · 右键点击海报可管理条目') + posterList(list)
  }
}
function posterList(list) {
  return list.length
    ? '<section class="grid">' + list.map((i) => card(i, false, sourceOf(i).name)).join('') + '</section>'
    : emptyList('这里还没有影片')
}
function emptyList(text) {
  return (
    '<section class="empty-stage">' +
    icon('layers') +
    '<h2>' +
    text +
    '</h2>' +
    txt('浏览首页', 'go:首页') +
    '</section>'
  )
}
const jobs = [
  { name: '同步电影与剧集', src: 'Emby 1', status: '运行中', pct: 63 },
  { name: '补充影视资料', src: '本地媒体库', status: '失败', pct: 41 },
  { name: '更新片库索引', src: 'Emby 2', status: '已完成', pct: 100 },
  { name: '星环之外', src: 'Emby 1', status: '运行中', pct: 47, video: 0 },
  { name: '东京夜雨 · 第 3 集', src: 'Emby 1', status: '已暂停', pct: 68, video: 1 },
  { name: '极速荒原', src: 'Emby 2', status: '失败', pct: 23, video: 5 },
  { name: '风吹过海岸', src: 'Emby 1', status: '已完成', pct: 100, video: 3 },
]
const jobTimers = new Map()
let jobFilter = '全部'
function runJob(n) {
  const job = jobs[n]
  clearInterval(jobTimers.get(n))
  job.status = '运行中'
  const timer = setInterval(() => {
    if (job.status !== '运行中' || job.pct >= 100) {
      clearInterval(timer)
      jobTimers.delete(n)
      return
    }
    job.pct = Math.min(100, job.pct + 7)
    if (job.pct === 100) job.status = '已完成'
    if (['下载管理', '任务中心'].includes(page)) refreshJobs()
  }, 600)
  jobTimers.set(n, timer)
}
function jobLine(j) {
  const n = jobs.indexOf(j),
    done = j.status === '已完成',
    failed = j.status === '失败'
  const controls = done
    ? j.video != null
      ? btn('play', 'play:' + j.video, '播放')
      : ''
    : txt(j.status === '运行中' ? '暂停' : failed ? '重试' : '继续', 'job:' + n) +
      btn('x', 'cancelJob:' + n, '', '取消任务')
  return (
    '<div class="job">' +
    (j.video != null
      ? art(j.video, 'wide')
      : icon(failed ? 'circle-alert' : done ? 'circle-check' : 'rotate-cw')) +
    '<div><strong>' +
    j.name +
    '</strong><small>' +
    j.src +
    (failed ? ' · 网络中断，请检查连接' : '') +
    '</small></div><div class="meter"><small class="' +
    (failed ? 'warning' : '') +
    '">' +
    j.status +
    '　' +
    j.pct +
    '%</small><progress max="100" value="' +
    j.pct +
    '"></progress></div><div class="job-buttons">' +
    controls +
    '</div></div>'
  )
}
function jobList() {
  const list = jobs.filter(
    (j) =>
      !j.removed &&
      (j.video != null) === (page === '下载管理') &&
      (jobFilter === '全部' || jobFilter === j.status),
  )
  return list.map(jobLine).join('') || '<p class="sub">没有符合条件的任务</p>'
}
function refreshJobs() {
  if ($('.jobs')) $('.jobs').innerHTML = jobList()
}
const issues = [
  {
    name: '缺失影视资料',
    detail: '雪线之上 · 未匹配剧集资料',
    action: '订正资料',
    command: 'correct:2',
    icon: 'scan-search',
  },
  {
    name: '重复版本',
    detail: '星环之外 · 发现两个本地版本',
    action: '对比版本',
    command: 'compare',
    icon: 'layers',
  },
  {
    name: '失效索引',
    detail: '旧日列车.mkv · 文件已移走',
    action: '清理索引',
    command: 'clean',
    icon: 'file-warning',
  },
  {
    name: '目录不可用',
    detail: '旅行硬盘 · 暂时离线，已保留索引',
    action: '重新挂载',
    command: 'mount',
    icon: 'hard-drive',
  },
]
const corrected = new Set()
function healthPanel() {
  const active = issues.filter((i) => !i.fixed)
  return (
    '<div class="health-banner"><div>' +
    icon('scan-search') +
    '<h2>' +
    active.length +
    ' 项待处理</h2><p>最近检测 · 刚刚　 /　 ' +
    items.length +
    ' 部影视</p></div>' +
    txt('重新检测', 'checkHealth', 'glass') +
    '</div>' +
    '<div class="jobs">' +
    issues
      .map(
        (i) =>
          '<div class="issue">' +
          icon(i.fixed ? 'circle-check' : i.icon) +
          '<div><strong>' +
          i.name +
          '</strong><small>' +
          (i.fixed ? '已处理' : i.detail) +
          '</small></div>' +
          (i.fixed ? (i === issues[0] ? txt('撤销订正', 'undo:2') : '') : txt(i.action, i.command)) +
          '</div>',
      )
      .join('') +
    '</div>'
  )
}
function managementPage() {
  const tabs = groupTabs(['任务中心', '下载管理', '片库健康'], page, 'work')
  return (
    heading(page, page === '片库健康' ? '检查资料、版本和文件状态' : '在这里查看进度和处理失败项', tabs) +
    '<section>' +
    (page === '片库健康'
      ? healthPanel()
      : '<div class="job-filters">' +
        ['全部', '运行中', '已暂停', '失败', '已完成']
          .map((k) => txt(k, 'jobFilter:' + k, jobFilter === k ? 'on' : ''))
          .join('') +
        '</div><div class="jobs">' +
        jobList() +
        '</div>') +
    '</section>'
  )
}
let noticeTimer
function notifySample(message) {
  const node = $('#notice')
  node.textContent = message
  clearTimeout(noticeTimer)
  noticeTimer = setTimeout(() => (node.textContent = ''), 2600)
}
function showPanel(title, content, confirm, label = '确认', danger = false) {
  sheet(
    '<div class="wizard review-panel"><h2>' +
      title +
      '</h2>' +
      content +
      '<div class="actions"><div class="spacer"></div>' +
      txt(confirm ? '取消' : '关闭', 'dismiss') +
      (confirm ? txt(label, confirm, danger ? 'danger' : 'primary') : '') +
      '</div></div>',
  )
  $('#sheet').setAttribute('aria-label', title)
}
function contextMenu(article, x, y) {
  const [action, key] = article.dataset.a.split(':'),
    i = Number(key)
  if (!['play', 'detail'].includes(action)) return
  const entries = [
    ['播放', 'play:' + i],
    ['查看详情', 'detail:' + i],
    [likes.has(i) ? '取消收藏' : '加入收藏', 'favorite:' + i],
    [bookmarks.has(i) ? '移出想看' : '加入想看', 'watch:' + i],
    ['加入合集', 'collect:' + i],
    ['订正资料', 'correct:' + i],
  ]
  if (corrected.has(i)) entries.push(['撤销订正', 'undo:' + i])
  if (page === '手动合集') entries.push(['移出合集', 'uncollect:' + i])
  menu(article, entries)
  const popup = $('#popup')
  popup.style.left = Math.max(6, Math.min(innerWidth - popup.offsetWidth - 8, x)) + 'px'
  popup.style.top = Math.max(6, Math.min(innerHeight - popup.offsetHeight - 8, y)) + 'px'
  popup.querySelector('button').focus()
}
document.addEventListener('contextmenu', (e) => {
  const article = e.target.closest('article[data-a]')
  if (!article || mode || !article.matches('[data-a^="play:"],[data-a^="detail:"]')) return
  e.preventDefault()
  contextMenu(article, e.clientX, e.clientY)
})
function libraryKey(e) {
  if (e.key === 'Escape' && audioDemo.drawer && $('#popup').hidden) {
    audioDemo.drawer = false
    updateDock()
    return true
  }
  if ((e.key === 'ContextMenu' || (e.shiftKey && e.key === 'F10')) && e.target.matches('article')) {
    e.preventDefault()
    const r = e.target.getBoundingClientRect()
    contextMenu(e.target, r.left + 16, r.top + 16)
    return true
  }
  if (!$('#popup').hidden && ['ArrowDown', 'ArrowUp'].includes(e.key)) {
    e.preventDefault()
    const options = [...$('#popup').querySelectorAll('button')]
    options[
      (options.indexOf(document.activeElement) + (e.key === 'ArrowDown' ? 1 : -1) + options.length) %
        options.length
    ].focus()
    return true
  }
  return false
}
function correction(i) {
  const title = originalTitles.get(i) || names[i]
  showPanel(
    '订正影视资料',
    '<p>选择与「' +
      names[i] +
      '」匹配的资料。以下为离线示例。</p><input class="match-query" aria-label="搜索 TMDB 样例" placeholder="搜索片名或年份"><p id="no-match" hidden>没有匹配资料，请换个关键词。</p><div class="matches">' +
      [0, 1]
        .map(
          (k) =>
            '<label><input type="radio" name="match" value="' +
            k +
            '" ' +
            (!k ? 'checked' : '') +
            '>' +
            art(i, 'poster') +
            '<span>' +
            title +
            (k ? ' · 特别篇' : '') +
            '<small>' +
            (2025 - (i % 5) - k) +
            '　·　' +
            genres[i] +
            '　·　' +
            (series(i) ? '剧集' : '电影') +
            '</small></span></label>',
        )
        .join('') +
      '</div>',
    'apply:' + i,
    '应用资料',
  )
  const field = $('.match-query')
  field.value = title
  field.oninput = () => {
    const query = field.value.trim().toLowerCase()
    const rows = [...document.querySelectorAll('.matches label')]
    for (const row of rows)
      row.hidden = !row.textContent.toLowerCase().includes(query) && !english[i].toLowerCase().includes(query)
    const first = rows.find((row) => !row.hidden)
    $('#no-match').hidden = !!first
    $('#sheet .primary').disabled = !first
    if (first && !$('.matches label:not([hidden]) input:checked')) first.querySelector('input').checked = true
  }
}
const originalTitles = new Map()
function libraryAction(el) {
  const [a, v] = el.dataset.a.split(':'),
    n = Number(v)
  if (musicAction(a, v)) return true
  const d = $('#sheet')
  const finish = (message) => {
    d.close()
    render()
    notifySample(message)
  }
  switch (a) {
    case 'set':
      go(page === '我的合集' ? '手动合集' : '规则合集', n, '')
      break
    case 'favorite':
    case 'watch': {
      const set = a === 'favorite' ? likes : bookmarks
      if (set.has(n)) set.delete(n)
      else set.add(n)
      render()
      break
    }
    case 'collect':
      showPanel(
        '加入合集',
        '<div class="group">' + manual.map((g, i) => txt(g.name, 'addTo:' + i + '-' + n)).join('') + '</div>',
      )
      break
    case 'addTo': {
      const [key, i] = v.split('-').map(Number),
        g = manual[key]
      if (!g.ids.includes(i)) g.ids.push(i)
      finish('已加入「' + g.name + '」')
      break
    }
    case 'uncollect':
      manual[id].ids = manual[id].ids.filter((i) => i !== n)
      render()
      break
    case 'clearHistory':
      showPanel(
        '清除播放记录？',
        '<p>清除这 ' + played.length + ' 部影片的模拟播放记录和续播位置。收藏与影片会保留。</p>',
        'cleared',
        '清除记录',
        true,
      )
      break
    case 'cleared':
      played.length = 0
      progress.fill(0)
      finish('已清除示例播放记录')
      break
    case 'work':
      jobFilter = '全部'
      go(v, 0, '')
      break
    case 'jobFilter':
      jobFilter = v
      render()
      break
    case 'job':
      if (jobs[n].status === '运行中') jobs[n].status = '已暂停'
      else runJob(n)
      refreshJobs()
      break
    case 'cancelJob':
      showPanel(
        '取消任务？',
        '<p>将停止「' + jobs[n].name + '」。不会删除原始媒体文件。</p>',
        'cancelled:' + n,
        '取消任务',
        true,
      )
      break
    case 'cancelled':
      jobs[n].removed = true
      clearInterval(jobTimers.get(n))
      jobTimers.delete(n)
      finish('任务已取消')
      break
    case 'checkHealth':
      notifySample('检测完成，已更新示例状态')
      break
    case 'clean':
      showPanel(
        '清理失效索引？',
        '<p>只移除已确认失效的 ReelNest 索引。保留磁盘文件，以及离线、未确认的条目。</p>',
        'resolve:2',
        '仅移除索引',
        true,
      )
      break
    case 'compare':
      showPanel(
        '对比重复版本',
        '<p>星环之外 · 选择保留的版本</p><div class="group"><label><input type="radio" name="keep" value="4K" checked>4K HDR　·　23.6 GB</label><label><input type="radio" name="keep" value="1080p">1080p　·　8.2 GB</label></div>',
        'keep',
        '下一步',
      )
      break
    case 'keep':
      showPanel(
        '保留 ' + $('input[name=keep]:checked').value + ' 版本？',
        '<p>移除另一版本的索引和关联的播放记录、评级、手动合集归属。这些记录无法通过重新扫描恢复。磁盘文件保留。</p>',
        'resolve:1',
        '保留并移除其余',
        true,
      )
      break
    case 'mount':
      showPanel(
        '重新挂载旅行硬盘',
        '<p>当前目录不可用，暂不清理索引。模拟恢复访问后可重新检测。</p>',
        'resolve:3',
        '模拟恢复',
      )
      break
    case 'resolve':
      issues[n].fixed = true
      finish('已更新模拟检查结果')
      break
    case 'correct':
      correction(n)
      break
    case 'apply': {
      const option = $('input[name=match]:checked').value
      if (!originalTitles.has(n)) originalTitles.set(n, names[n])
      names[n] = originalTitles.get(n) + (option === '1' ? ' · 特别篇' : '')
      corrected.add(n)
      if (n === 2) issues[0].fixed = true
      finish('已应用示例资料，可撤销')
      break
    }
    case 'undo':
      names[n] = originalTitles.get(n)
      corrected.delete(n)
      if (n === 2) issues[0].fixed = false
      render()
      notifySample('已撤销订正')
      break
    default:
      return false
  }
  $('#popup').hidden = true
  return true
}
