const $ = selector => document.querySelector(selector)
const params = new URLSearchParams(location.hash.slice(1))
const activities = ['Walking', 'Running', 'Cycling', 'Travel']
const currentYear = new Date().getFullYear()
const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i
const board = params.get('board')
const invite = params.get('invite')
const key = 'moves-board-' + board
const copy = params.has('monthly')
const today = new Date()
const thisMonth = today.getUTCFullYear()*100 + today.getUTCMonth()+1
// Avoid sending a desktop or Android browser to an unavailable iOS URL scheme.
$('#open').hidden = !(/iP(hone|ad|od)/.test(navigator.userAgent) ||
  (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1))
const globe = new Image()
globe.src = './earth.jpg'
let unit = params.get('unit') === 'mi' ? 'mi' : 'km'
let sharedURL = location.href
let data, timeout

function toast(text) {
  $('#message').textContent = text
  clearTimeout(timeout)
  timeout = setTimeout(() => $('#message').textContent = '', 5200)
}
function fail(text) {
  for (const section of document.querySelectorAll('section')) section.hidden = true
  $('#reason').textContent = text
  $('#failure').hidden = false
}
function distance(tenths, digits = 1) {
  return (tenths / (unit === 'mi' ? 16.09344 : 10)).toLocaleString('en-US', {
    minimumFractionDigits: digits, maximumFractionDigits: digits
  }) + ' ' + unit
}
function chooseUnits(value) {
  unit = value
  for (const u of ['mi', 'km']) $('#' + u).setAttribute('aria-pressed', unit === u)
  if (!$('#make').hidden) {
    const field = $('#maker').elements.total
    const was = $('.unit').textContent
    if (was !== unit && field.value) field.value = (+field.value * (unit === 'mi' ? 1/1.609344 : 1.609344)).toFixed(1)
    if (was !== unit && maker.highlight.value === 'best' && maker.extra.value)
      maker.extra.value = (+maker.extra.value * (unit === 'mi' ? 1/1.609344 : 1.609344)).toFixed(1)
    $('.unit').textContent = unit
    setExtras()
    updateDraft()
  }
  if (data) {
    const field = $('#entry').elements.distance
    const was = $('#entryUnit').textContent
    if (was !== unit && field.value) field.value = (+field.value * (unit === 'mi' ? 1/1.609344 : 1.609344)).toFixed(1)
    $('#entryUnit').textContent = unit
    showBoard()
    if (copy) sharedURL = copyURL(data.rows)
  }
  if (!$('#card').hidden) paint()
}
for (const u of ['mi', 'km']) $('#' + u).onclick = () => chooseUnits(u)

for (const button of document.querySelectorAll('.share')) button.onclick = async () => {
  try {
    if (navigator.share) await navigator.share({title:document.title, url:sharedURL})
    else {
      await navigator.clipboard.writeText(sharedURL)
      toast('Link copied')
    }
  } catch (error) {
    if (error.name !== 'AbortError') prompt('Copy this link', sharedURL)
  }
}

// Draw the preview and the saved PNG from the same pixels. Re-share only displayed fields.
const [activity, raw, start, end] = (params.get('card') ?? '').split('.')
const total = Number(raw)
const looks = ['Orbit','Atlas','Track']
let look = looks.includes(params.get('look')) ? params.get('look') : 'Orbit'
const stat = /^(days|streak|time|best)\.(\d{1,9})$/.exec(params.get('stat'))
const requestedMonth = Number(params.get('month'))
const month = Math.floor(requestedMonth/100) === Number(end) && Number.isInteger(requestedMonth) &&
  requestedMonth%100 >= 1 && requestedMonth%100 <= 12 ? requestedMonth : 0
for (const button of document.querySelectorAll('#styles button')) {
  button.onclick = () => {look = button.textContent; paint()}
}
function paint() {
  for (const button of document.querySelectorAll('#styles button'))
    button.setAttribute('aria-pressed',button.textContent===look)
  $('#story').textContent = look==='Track' ? 'Marathon equivalent' : 'Around Earth'
  draw($('#card canvas'), {activity,total,start,end,look,month,stat})
  const link = new URL('./',location.href)
  link.hash = 'card=' + [activity,raw,month ? end : start,end].join('.') + '&unit=' + unit
  if (look !== 'Orbit') link.hash += '&look=' + look
  if (stat) link.hash += '&stat=' + stat[0]
  if (month) link.hash += '&month=' + month
  sharedURL = link.href
}
function draw(canvas, {activity,total,start,end,look,month,stat}) {
  const ctx = canvas.getContext('2d')
  const tau = Math.PI * 2, top = -Math.PI / 2
  const lap = 400750 // 40,075.017 km, at the card's 100 m precision
  const laps = Math.floor(total / lap), progress = (total % lap) / lap
  const percent = progress === 0 && laps ? '100%' : progress > 0 && progress < .0005 ? '<0.1%' :
    Math.min(99.9,progress*100).toFixed(1) + '%'
  const line = laps === 0 ? 'of the way around Earth' :
    progress === 0 ? (laps === 1 ? '1 lap around Earth' : laps + ' laps around Earth') : 'of lap ' + (laps + 1) + ' around Earth'
  const years = month ? new Date(end,month%100-1,1).toLocaleString('en-US',{month:'short',year:'numeric'}) :
    Number(start) ? (start === end ? start : start + ' – ' + end) : 'All time'
  const compact = value => distance(value,value >= 10000 && value%10 === 0 && unit === 'km' ? 0 : 1)
  const left = compact(total), count=total*100/42195
  const decimal = count < 10 ? 2 : 1
  const marathonText = count > 0 && count < .005 ? '<0.01' : count.toLocaleString('en-US',
    {minimumFractionDigits:decimal,maximumFractionDigits:decimal})
  let right = compact(lap - total % lap), footer = laps ? 'To lap ' + (laps + 1) : 'To the first lap'
  if (look === 'Track') {
    right = distance(Math.round((1+Math.floor(count)-count)*421.95))
    footer = 'To the next one'
  }
  if (stat) {
    const n = Number(stat[2])
    switch (stat[1]) {
      case 'days': right = n.toLocaleString('en-US'); footer = 'Active days'; break
      case 'streak': right = n.toLocaleString('en-US') + (n===1?' day':' days'); footer = 'Longest streak'; break
      case 'best': right = distance(n); footer = 'Best day'; break
      case 'time':
        right = n<60 ? n+' min' : Math.floor(n/60).toLocaleString('en-US')+' h '+n%60+' m'
        footer = 'Time moving'
    }
  }
  const comparison = look==='Track' ? marathonText+' marathon distances' : percent+' '+line
  canvas.setAttribute('aria-label',activity+' · '+years+'. '+left+', '+comparison+'. '+footer+' '+right+'.')
  $('#detail').textContent = look==='Track' ? 'One marathon is 42.195 km.' : 'One lap along the equator is '+distance(lap,0)+'.'
  if (stat && ['days','streak'].includes(stat[1])) $('#detail').textContent += ' Active days include at least 500 m of this activity.'
  ctx.save()
  ctx.scale(3,3)
  const sky = ctx.createRadialGradient(180,125,15,200,145,303)
  sky.addColorStop(0,'#155175')
  sky.addColorStop(1,'#071327')
  ctx.fillStyle = sky
  ctx.fillRect(0,0,400,500)
  for (let i=1;i<=64;i++) {
    ctx.fillStyle = 'rgba(223,245,255,' + (.12 + i%5*.07) + ')'
    ctx.beginPath()
    ctx.arc((i*137.7)%400,52+(i*i*17.9)%250,.45+i%3*.17,0,tau)
    ctx.fill()
  }
  function text(content,x,y,size,weight=650,color='#fff',align='center',max=360) {
    ctx.font = weight + ' ' + size + 'px ui-rounded, "SF Pro Rounded", system-ui, sans-serif'
    ctx.textAlign = align
    ctx.fillStyle = color
    ctx.fillText(content,x,y,max)
  }
  const ink='#0f2e36', teal='#05664f'
  function planet(x,y,size) {
    ctx.save()
    ctx.beginPath()
    ctx.arc(x,y,size/2,0,tau)
    ctx.clip()
    ctx.drawImage(globe,x-size/2,y-size/2,size,size)
    ctx.restore()
  }
  if (look === 'Atlas') {
    ctx.fillStyle='#fffbea'
    ctx.fillRect(0,0,400,500)
    ctx.lineWidth=1
    ctx.strokeStyle='#05664f29'
    for (let i=0;i<5;i++) {
      ctx.beginPath()
      ctx.arc(351,345,166+14*i,0,tau)
      ctx.stroke()
    }
    planet(351,345,306)
    text('Moves',25,39,20,780,ink,'left')
    text(years,375,38,16,650,ink,'right')
    text(activity.toUpperCase(),25,100,15,700,teal,'left')
    text(left,25,156,56,810,ink,'left',350)
    text(percent,25,271,40,820,teal,'left',160)
    if (line.length > 18) {
      const split = line.lastIndexOf(' around')
      text(line.slice(0,split),25,296,16,650,ink,'left',155)
      text(line.slice(split+1),25,316,16,650,ink,'left',155)
    } else text(line,25,296,16,650,ink,'left',155)
    text(right,25,440,22,740,ink,'left',160)
    text(footer,25,466,15,520,ink,'left',160)
  } else if (look === 'Track') {
    ctx.fillStyle='#ffd14a'
    ctx.fillRect(0,0,400,500)
    text('MOVES',25,39,19,850,ink,'left')
    text(activity.toUpperCase(),375,38,15,700,ink,'right')
    ctx.save()
    ctx.transform(1,0,-.14,1,20,0)
    text(marathonText,25,136,83,900,ink,'left',345)
    ctx.restore()
    text('marathon distances',25,176,24,730,ink,'left',340)
    ctx.save()
    ctx.translate(153,303)
    ctx.rotate(-9*Math.PI/180)
    ctx.lineWidth=5
    ctx.strokeStyle=ink
    for (let i=0;i<5;i++) {
      const w=448-i*21, h=175-i*21
      ctx.beginPath()
      ctx.roundRect(-w/2,-h/2,w,h,h/2)
      ctx.stroke()
    }
    planet(136,0,77)
    ctx.fillStyle=ink
    for (let i=0;i<3;i++) ctx.fillRect(41.5+i*14,45,5,42)
    ctx.restore()
    text(left,24,450,22,740,ink,'left',170)
    text(years,24,475,15,520,ink,'left')
    text(right,376,450,22,740,ink,'right',170)
    text(footer,376,475,15,520,ink,'right')
  } else {
    const mint='#94ffd1', gray='#c0cede'
    text('Moves',25,39,20,780,'#fff','left')
    text(activity,375,38,16,650,mint,'right')
    ctx.save()
    ctx.translate(200,180)
    ctx.lineCap = 'round'
    for (let i=0;i<60;i++) {
      ctx.rotate(tau/60)
      ctx.strokeStyle = i%5 ? '#7097a980' : '#a6cddd'
      ctx.lineWidth = i%5 ? 1 : 1.5
      ctx.beginPath()
      ctx.moveTo(0,-120)
      ctx.lineTo(0,i%5 ? -122 : -125)
      ctx.stroke()
    }
    ctx.beginPath()
    ctx.arc(0,0,110,0,tau)
    ctx.strokeStyle = '#ffffff2e'
    ctx.lineWidth = 7
    ctx.stroke()
    if (total) {
      const angle=top+(progress||1)*tau
      ctx.beginPath()
      ctx.arc(0,0,110,top,angle)
      ctx.strokeStyle = mint
      ctx.stroke()
      ctx.beginPath()
      ctx.arc(110*Math.cos(angle),110*Math.sin(angle),6,0,tau)
      ctx.fillStyle = '#fff'
      ctx.shadowColor = mint
      ctx.shadowBlur = 19
      ctx.fill()
    }
    ctx.beginPath()
    ctx.arc(0,0,94,0,tau)
    ctx.clip()
    ctx.drawImage(globe,-94,-94,188,188)
    ctx.restore()
    text(percent,200,360,54,820,mint)
    text(line,200,389,18)
    ctx.fillStyle = '#ffffff2e'
    ctx.fillRect(24,412,352,1)
    text(left,24,450,22,740,'#fff','left',170)
    text(years,24,475,15,520,gray,'left')
    text(right,376,450,22,740,'#fff','right',170)
    text(footer,376,475,15,520,gray,'right')
  }
  ctx.restore()

}
$('#save').onclick = () => {
  const anchor = document.createElement('a')
  anchor.download = 'Moves-' + activity + '.png'
  anchor.href = $('#card canvas').toDataURL()
  anchor.click()
}
const maker = $('#maker').elements
function setExtras() {
  const group = !maker.alias.disabled
  const year = ['year','since'].includes(maker.range.value)
  const highlight = maker.highlight.value
  const best = highlight === 'best'
  $('#yearLabel').hidden = !year
  $('#yearText').textContent = maker.range.value === 'since' ? 'Starting year' : 'Year'
  maker.start.disabled = group || !year
  $('#statLabel').hidden = !highlight
  $('#statText').textContent = ({best:'Longest distance in a day (' + unit + ')',
    days:'Number of days',streak:'Days in a row',time:'Minutes moving'})[highlight] || ''
  $('#dayHint').hidden = !['days','streak'].includes(highlight)
  maker.extra.disabled = group || !highlight
  maker.extra.inputMode = best ? 'decimal' : 'numeric'
  maker.extra.step = best ? '0.1' : '1'
  maker.extra.max = best ? 10000000 : 999999999
}
maker.range.onchange = setExtras
maker.highlight.onchange = () => {
  maker.extra.value = ''
  setExtras()
}
function changeMode(group) {
  if (group === !maker.alias.disabled) return
  $('#solo').setAttribute('aria-pressed', !group)
  $('#friends').setAttribute('aria-pressed', group)
  $('#makerTitle').textContent = group ? 'Monthly leaderboard' : 'Distance cards'
  $('#makerHint').textContent = group ? 'Start a board and send it to friends to add their distances.' :
    'Turn your distance into Earth laps or marathons.'
  $('#alias').hidden = !group
  $('#extras').hidden = group
  $('#design').hidden = group
  $('#distanceLabel').textContent = group ? 'This month’s distance' : 'Total distance'
  const f = $('#maker').elements
  f.alias.disabled = !group
  setExtras()
  f.total.max = group ? 100000 : 10000000
  f.total.value = ''
  updateDraft()
  $('#preview').textContent = group ? 'Preview leaderboard' : 'Preview card'
}
$('#solo').onclick = () => changeMode(false)
$('#friends').onclick = () => changeMode(true)
$('#maker').onsubmit = event => {
  event.preventDefault()
  const f = event.target.elements
  const amount = Math.round(Number(f.total.value) * (unit === 'mi' ? 16.09344 : 10))
  if (!f.alias.disabled) {
    const name = f.alias.value.trim().normalize()
    if (!validEntry(name,amount)) return toast('Check your nickname and distance.')
    location.hash = new URL(copyURL([{name,tenthsKm:amount}],thisMonth,f.activity.value)).hash
    return
  }
  const {start,end,look,month,stat} = draftCard(amount)
  const card = new URLSearchParams({card:[f.activity.value,amount,start,end].join('.'),unit,look})
  if (month) card.set('month',month)
  if (stat) {
    if (stat[1] === 'best' && stat[2] > amount) return toast('Your best day can’t exceed the total distance.')
    card.set('stat',stat[0])
  }
  location.hash = card.toString()
}
function draftCard(total) {
  const f = maker
  const range = f.range.value
  const end = range === 'year' && f.start.validity.valid ? +f.start.value : currentYear
  const start = range === 'month' ? currentYear : !f.start.disabled && f.start.validity.valid ? +f.start.value : 0
  const month = range === 'month' ? currentYear * 100 + today.getMonth() + 1 : 0
  const key = f.highlight.value
  const extra = key === 'best' ? Math.round(+f.extra.value * (unit === 'mi' ? 16.09344 : 10)) : +f.extra.value
  const stat = key && f.extra.validity.valid ? [key+'.'+extra,key,extra] : null
  return {activity:f.activity.value,total,start,end,month,stat,look:f.look.value}
}
const wide = matchMedia('(min-width:821px)')
function updateDraft() {
  const draft = $('#draft')
  draft.hidden = !wide.matches || !maker.alias.disabled || !maker.total.validity.valid || !globe.naturalWidth
  if (!draft.hidden) draw(draft,draftCard(Math.round(+maker.total.value * (unit === 'mi' ? 16.09344 : 10))))
}
$('#maker').oninput = updateDraft
$('#maker').onchange = updateDraft
wide.onchange = updateDraft
globe.addEventListener('load',updateDraft)
addEventListener('hashchange', () => location.reload())

function node(tag, content, cls) {
  const el = document.createElement(tag)
  el.textContent = content
  if (cls) el.className = cls
  return el
}
function showBoard() {
  const {activity, month, rows, canPost} = data
  document.title = 'Moves · ' + activity + ' leaderboard'
  $('#period').textContent = new Date(Math.floor(month/100),month%100-1,1).toLocaleString('en-US',{month:'long',year:'numeric'})
  $('#title').textContent = activity + ' leaderboard'
  $('#summary').textContent = distance(rows.reduce((sum,r)=>sum+r.tenthsKm,0)) + ' together'
  $('ol').replaceChildren()
  let rank = 0
  rows.forEach((row,i) => {
    if (rows[i-1]?.tenthsKm !== row.tenthsKm) rank = i+1
    const item = node('li','',row.mine?'mine':'')
    if (rank === 1) item.classList.add('top')
    const label = node('span',row.name,'name')
    if (row.mine) label.append(node('small','You'))
    item.append(node('span',rank,'rank'),node('span',Array.from(row.name)[0].toUpperCase(),'face'),label,node('b',distance(row.tenthsKm)))
    $('ol').append(item)
  })
  $('#empty').hidden = !!rows.length
  $('#invited').hidden = !canPost
  $('#board').hidden = false
  const mine = rows.find(r=>r.mine)
  $('#remove').hidden = !mine
  if (copy) return
  $('#call').textContent = mine ? 'Your distance' : 'Join this month'
  $('#post').textContent = mine ? 'Update my distance' : 'Post my distance'
}
function resetForm() {
  const form = $('#entry').elements
  const mine = data.rows.find(r => r.mine)
  $('#entryUnit').textContent = unit
  form.nickname.value = mine?.name ?? ''
  form.distance.value = mine ? (mine.tenthsKm / (unit === 'mi' ? 16.09344 : 10)).toFixed(1) : ''
}
let busy = false
async function request(action, extra = {}) {
  if (busy) return
  busy = true
  try {
    const headers = {'Content-Type':'application/json'}
    let token
    try {
      token = localStorage.getItem(key)
      if (action === 'post' && !token) {
        token = crypto.randomUUID()
        localStorage.setItem(key, token)
      }
    } catch {
      if (action !== 'view') return toast('Allow site storage to manage your score here.')
    }
    if (token) headers.Authorization = 'Bearer ' + token
    const response = await fetch('./api/boards/' + action, {
      method:'POST', headers, body:JSON.stringify({board,invite,...extra}), credentials:'omit',redirect:'error'
    })
    if (response.status === 404) return fail('This leaderboard has closed or expired.')
    if (response.status === 409) return toast('Refresh the month or try a different nickname.')
    if (response.status === 400) return toast('Use a nickname of up to 24 letters or numbers.')
    if (!response.ok) throw Error()
    const prev = data
    data = await response.json()
    showBoard()
    if (!prev || prev.month !== data.month || action !== 'view') resetForm()
    if (action !== 'view') $('#invited details').open = false
    if (action === 'remove') toast('Score removed')
    if (action === 'post') toast('Distance shared')
  } catch {
    if (data) toast('Couldn’t reach Moves. Try again.')
    else fail('Check your connection and reload to try again.')
  } finally {
    busy = false
  }
}
$('#entry').onsubmit = event => {
  event.preventDefault()
  const f = event.target.elements
  const name = f.nickname.value.trim().normalize()
  const tenthsKm = Math.round(+f.distance.value * ($('#entryUnit').textContent === 'mi' ? 16.09344 : 10))
  if (copy) return addToCopy(name,tenthsKm)
  request('post',{name,month:data.month,activity:data.activity,tenthsKm})
}
$('#refresh').onclick = () => request('view')
$('#remove').onclick = () => request('remove')

// A static monthly board is a snapshot. Creating a new copy never posts a score.
function validEntry(name,n) {
  return name && name === name.trim() && name.length <= 24 && !/[\p{Cc}\p{Cf}]/u.test(name) &&
    Number.isInteger(n) && n >= 0 && n <= 1000000
}
// Build links only from visible rows. Discard unrelated fragment fields.
function copyURL(rows, month = data.month, mode = data.activity) {
  const next = new URLSearchParams({monthly:month,mode})
  for (const row of rows) next.append('score',row.tenthsKm+'.'+row.name)
  if (unit === 'mi') next.append('unit',unit)
  return new URL('./#' + next.toString().replaceAll('+','%20'), location.href).href
}
function showCopy() {
  const activity = params.get('mode'), month = Number(params.get('monthly'))
  const rows = []
  for (const score of params.getAll('score')) {
    const i = score.indexOf('.'), name = score.slice(i+1), tenthsKm = Number(score.slice(0,i))
    if (i <= 0 || !validEntry(name,tenthsKm) || rows.some(r=>r.name.toLowerCase()===name.toLowerCase()))
      return fail('Ask the sender for the full link.')
    rows.push({name,tenthsKm})
  }
  if (!activities.includes(activity) || !Number.isInteger(month) || month<200001 || month>299912 ||
      month%100<1 || month%100>12 || !rows.length) return fail('Ask the sender for the full link.')
  data = {activity,month,rows:rows.sort((a,b)=>b.tenthsKm-a.tenthsKm),canPost:month===thisMonth}
  sharedURL = copyURL(data.rows)
  showBoard()
  resetForm()
  $('#call').textContent = 'Compare with friends'
  if (month !== thisMonth) $('#reset').textContent = 'This month has ended'
  $('#refresh').hidden = true
  $('#forward').classList.add('primary')
  if (month === thisMonth) $('#reset').textContent = 'Monthly snapshot · New scores make a new copy'
  $('#explanation').textContent = 'Add your total and send the updated link back to your friends.'
  $('#editHelp').textContent = 'Use the same nickname to replace a score in this copy.'
  $('#access').textContent = 'Anyone with the link can see the names and totals and forward a copy.'
  $('#post').textContent = 'Preview updated board'
  $('#open').href = 'moves://distance/' + new URL(sharedURL).hash
}
function addToCopy(name,tenthsKm) {
  if (!validEntry(name,tenthsKm)) return toast('Check your nickname and distance.')
  const rows = data.rows.filter(r=>r.name.toLowerCase()!==name.toLowerCase())
  rows.push({name,tenthsKm})
  rows.sort((a,b)=>b.tenthsKm-a.tenthsKm)
  const next = new URL(copyURL(rows))
  if (next.hash.length>8193) return toast('This group is too large for one link.')
  history.pushState(null,'',next.hash)
  sharedURL = location.href
  data.rows = rows
  showBoard()
  $('#open').href = 'moves://distance/' + new URL(sharedURL).hash
  $('#post').textContent = 'Preview updated board'
  $('#invited details').open = false
  $('#call').textContent = 'Your updated copy'
  $('#explanation').textContent = 'Send the new link to share the updated standings.'
  $('#forward').textContent = 'Share updated board'
  $('#forward').focus()
  $('#forward').scrollIntoView({block:'nearest'})
}

chooseUnits(unit)
if (copy && location.hash.length <= 8193) showCopy()
else if (board && uuid.test(board) && (!invite || uuid.test(invite))) {
  sharedURL = new URL('./#board=' + board,location.href).href
  $('#open').href = 'moves://distance/' + board + (invite ? '?invite=' + invite : '')
  await request('view')
} else if (activities.includes(activity) && /^\d{1,9}$/.test(raw) &&
  /^(0|\d{4})$/.test(start) && /^\d{4}$/.test(end) && +start <= +end && +end <= currentYear+1) {
  try {
    await globe.decode()
    $('#card').hidden = false
    paint()
  } catch { fail('Reload to try again.') }
} else if (location.hash) fail('Ask the sender for the full link.')
else {
  $('#maker').elements.start.max = currentYear
  $('#make').hidden = false
  chooseUnits(unit)
}
