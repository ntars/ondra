// 离线问题：已有事实和事件都正确时，补充少量语义标注能否找对回忆？
// 标注取自实验样本，不注册插件、不保存第二份正文，也不改召回服务的冷却与权重。
import {planEvent} from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/event-query.js'
import {asksEventFollowUp, queryGramsOf, searchBigram} from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/lexical.js'
import {clipText, redactSensitive} from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/history-window.js'
import {RENDER_SUFFIX} from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/inject.js'

const source = row => row?.searchSources?.eventSource
const roles = ['peer','from','to','object','place','topic']
const empty = status => ({status,items:[]})
const chronology = (a,b) => a.at - b.at || a.ordinal - b.ordinal
const limit = 6
const segmenter = new Intl.Segmenter('zh-Hans',{granularity:'word'})

// 仅凭共同背景不能换掉问句中的人或动作。去掉已匹配的线索，再核对余下实词。
// 只在分词边界忽略连接词，避免删掉“和好”中的“和”。无法解释的新措辞宁可漏选。
function supported(query, clues, entries) {
  let rest = query
  for (const word of [...clues].sort((a,b)=>b.length-a.length)) rest = rest.replaceAll(word,' ')
  const content = [...segmenter.segment(rest)].map(({segment})=>
    /^(和|与|跟|同|时|当时|期间|之后|以后|之前|为了|因为|[那这]件事)$/u.test(segment) ? ' ' : segment).join('')
    .split(/\s+/u).filter(phrase=>!asksEventFollowUp(phrase)).join(' ')
  return queryGramsOf(content).every(gram=>entries.some(e=>e.view.body.includes(gram)))
}

// 关系回顾的跨度大于事件查找。仅当完整问法能确定对方是这个人时，才展开“我和对方”。
// 只检查名字出现过会把“某人的家人”、更长的名字、另两个人之间的关系一起带进来。
function directlyAboutPeer(query, name) {
  const parts = query.trim().split(name)
  if (parts.length !== 2) return false
  const [before,after] = parts
  const subject = /(?:^|我[与跟和同]|说|提到|提起|谈起|关于|记得)$/u
  const predicate = /^(?:$|[，。！？,.!?]|[跟与和同]我|的?(?:关系|相处|交往|交情|感情|近况|经历)|怎么|如何|怎样|现在|以前|最近|后来|上次|之前|呢|吗)/u
  return subject.test(before.trimEnd()) && predicate.test(after.trimStart())
}

// 只接受样本给定的对象引用。两个同名的人可以有不同的引用，不能由名字生成身份。
// 位置必须指向本版正文中、且能在本条用户引文中逐字找到的片段。
function bind(mark, snapshot) {
  const {byId,groups} = snapshot
  const row = byId.get(mark.id)
  const anchor = byId.get(mark.alsoIn ?? mark.id)
  const group = groups.get(anchor?.id)
  const primary = groups.get(mark.id)
  if (!row || !primary?.id || primary.ambiguous || !group?.id || group.ambiguous || row.subject !== anchor.subject ||
      (mark.alsoIn && (!['step','milestone'].includes(mark.stage) || groups.get(row.id) === group))) return
  const kind = mark.kind ?? 'report'
  if (!['report','feeling','guess'].includes(kind)) return
  const spans = []
  for (const role of ['focus','context','cause',...roles]) {
    if (mark[role] === undefined) continue
    const node = roles.includes(role)
    if (node && !Array.isArray(mark[role])) return
    const [key,word] = node ? mark[role] : [undefined,mark[role]]
    if (typeof word !== 'string' || !word.trim()) return
    if (node && (typeof key !== 'symbol' || /^(他|她|它|那个人|对方)$/u.test(word))) return
    const start = row.text.indexOf(word)
    if (start < 0) return
    spans.push({role,key,start,end:start+word.length})
  }
  // 不拿不同原话里的只言片语拼成一个动作。
  if (!row.evidence.some(e=>e.source === 'USER' &&
    spans.every(s=>e.quote.includes(row.text.slice(s.start,s.end))))) return
  return {id:row.id,version:source(row).version,anchor:anchor.id,anchorVersion:source(anchor).version,
    primaryId:primary.id,groupId:group.id,stage:mark.alsoIn ? mark.stage : undefined,kind,spans,
    change:kind === 'report' && mark.change === true && !!mark.peer}
}

function snapshotOf(service, caller, at, ids) {
  const directory = service.graph?.events
  if (!service.available || !directory || !service.graph.available ||
      !caller?.sessionId || !caller.personaId || service.core.ownerKey !== caller.personaId) return
  const corpus = service.loadCorpus(undefined,at,caller)
  if (corpus.truncated) return
  const byId = new Map(), views = new Map()
  for (const row of corpus.records) {
    if (!ids.has(row.id) || source(row)?.sessionId !== caller.sessionId || row.scope !== 'private' ||
        row.ownerKey !== caller.personaId || row.subject !== 'user') continue
    const view = service.displayOf(row,at)
    if (view.render === 'T' || view.origin.role !== 'user') continue
    const text = clipText(redactSensitive(view.rendered))
    const suffix = RENDER_SUFFIX[view.render]
    const body = suffix && text.endsWith(suffix) ? text.slice(0,-suffix.length) : text
    byId.set(row.id,row)
    views.set(row.id,{text,body,render:view.render})
  }
  const groups = directory.index([...byId.values()],service.settings.graphMinWeight)
  return {byId,groups,views}
}

// 一处标注已经看不清，就不能再借那处标注匹配人名、选择路径或提示角色。
function project(link, snapshot) {
  const {byId,groups,views} = snapshot
  const row = byId.get(link.id)
  const group = groups.get(link.anchor)
  if (source(row)?.version !== link.version || source(byId.get(link.anchor))?.version !== link.anchorVersion ||
      groups.get(link.id)?.id !== link.primaryId || group?.id !== link.groupId || group.ambiguous) return
  const view = views.get(link.id)
  const labels = {}
  for (const {start,end,role,key} of link.spans) {
    const word = row.text.slice(start,end)
    if (view.body.slice(start,end) !== word) return
    labels[role] = {word,key}
  }
  const item = link.stage ? {row,stage:link.stage,at:source(row).at,ordinal:0}
    : group.items.find(item=>item.row.id === link.id)
  if (!item || item.stage === 'past') return
  return {link,group,item,labels,view}
}

// 关系反复变化时优先成对保留起因和结果，避免最近几次倾诉挤掉早期经历。
function milestones(entries) {
  const episodes = new Map()
  for (const entry of entries) {
    if (!episodes.has(entry.group)) episodes.set(entry.group,[])
    episodes.get(entry.group).push(entry)
  }
  const chosen = new Set([entries[0],entries.at(-1)])
  const groups = [...episodes.values()]
  for (const group of [groups[0],...groups.slice(1).reverse()]) {
    const pair = [group[0],group.findLast(e=>e.link.change) ?? group.at(-1)]
    if (new Set([...chosen,...pair]).size <= limit) pair.forEach(e=>chosen.add(e))
  }
  const latest = [...entries].reverse()
  for (const entry of [...latest.filter(e=>e.link.change),...latest]) {
    if (chosen.size >= limit) break
    chosen.add(entry)
  }
  return entries.filter(e=>chosen.has(e))
}

function result(entries, basis) {
  if (!entries.length) return empty('unknown')
  const unique = [...new Map(entries.map(e=>[e.link.id,e])).values()]
  const shown = unique.length <= limit ? unique : milestones(unique)
  return {status:'found',basis,omitted:unique.length-shown.length,
    items:shown.map(({link,view,item,labels})=>({
      id:link.id,kind:link.kind,text:view.text,render:view.render,
      ...(basis === 'event' ? {stage:item.stage} : {}),
      ...(basis === 'action' ? {roles:Object.fromEntries(roles.filter(r=>labels[r]).map(r=>[r,labels[r].word]))} : {}),
    }))}
}

// 一个问题里可以既有背景也有动作。“比赛时吵架”需要能解释两个线索的那一件事。
// 不按事件大小、关联权重或新鲜度打破同分。选定事件后仍由原有 planEvent 选段。
function eventView(entries, query, matches, directory, lexical, terms) {
  const events = new Map(), clues = new Set()
  for (const entry of entries) {
    if (entry.link.kind !== 'report') continue
    const {group,labels} = entry
    if (!events.has(group)) events.set(group,{members:[],terms:new Set(),direct:[]})
    const candidate = events.get(group)
    candidate.members.push(entry)
    for (const role of ['focus','context','peer','topic','place','object','cause']) {
      if (!matches(entry,labels[role])) continue
      const word = labels[role].word
      candidate.terms.add(word)
      clues.add(word)
      // 只提到事由或主题也能找那件事。背景和在场者仅用于消歧。
      if (['focus','topic','cause'].includes(role)) candidate.direct.push(entry.item.row)
    }
  }
  const found = [...events.values()].filter(e=>e.direct.length && e.terms.size === clues.size &&
    supported(query,clues,e.members))
  if (found.length !== 1) return empty(found.length > 1 ? 'ambiguous' : 'unknown')
  const [{members,direct}] = found
  const items = members.map(entry=>entry.item).sort(chronology)
  // 新增的插曲只能补经过。沿用原目录判定的有效结论，不在这里另算一遍。
  const original = members[0].group
  const group = {id:original.id,items,start:items[0],latest:items.at(-1),
    state:items.includes(original.state) ? original.state : undefined,
    result:items.includes(original.result) ? original.result : undefined}
  const eventGroups = new Map(items.map(item=>[item.row.id,group]))
  const plan = planEvent({directory,corpus:{eventGroups},direct,query,lexical,terms,cues:[]})
  const picked = members.filter(e=>plan?.selected?.has(e.link.id)).sort((a,b)=>chronology(a.item,b.item))
  return result(picked,'event')
}

// 两条时间线各自确定最近的一次变化。没有发生时间或同一时刻存在不同说法时不猜。
// 只保留对标注的引用。后续撤回使这条引用失效，不能从剩余记录中重新选出旧结论。
function latestBy(links, initial, timeOf) {
  const latest = new Map()
  for (const link of links) {
    if (!link.change) continue
    const key = link.spans.find(s=>s.role === 'peer').key
    const at = timeOf(initial.byId.get(link.id))
    const old = latest.get(key)
    if (!Number.isFinite(at)) latest.set(key,{at:Infinity})
    else if (!old || old.at < at) latest.set(key,{at,link})
    else if (old.at === at && old.link?.id !== link.id) latest.set(key,{at})
  }
  return latest
}

export function observeNetwork(service, owner, proposals) {
  const caller = {...owner}
  const ids = new Set(proposals.flatMap(mark=>[mark.id,mark.alsoIn].filter(Boolean)))
  const initial = snapshotOf(service,caller,service.now(),ids)
  const links = initial ? proposals.map(mark=>bind(mark,initial)).filter(Boolean) : []
  const reported = latestBy(links,initial,row=>source(row).at)
  const happened = latestBy(links,initial,row=>row.happenedAt)
  // 实验显式给定问题类型，未模拟聊天模型理解意图或认人。每次读都重新过权限与版本。
  return function read(query, {intent='event',asOf,at=service.now(),caller:who=caller}={}) {
    if (who?.personaId !== caller.personaId || who?.sessionId !== caller.sessionId ||
        (asOf !== undefined && intent !== 'history')) return empty('unknown')
    const snapshot = snapshotOf(service,caller,at,ids)
    if (!snapshot) return empty('unknown')
    let entries = links.map(link=>project(link,snapshot)).filter(Boolean)
    const terms = queryGramsOf(query)
    const lexical = service.lookupIndex({records:[...snapshot.byId.values()]},terms,at)
    const hits = new Set(searchBigram(lexical,terms,service.settings.bm25K1,service.settings.bm25B).map(h=>h.id))
    const matches = (entry,slot) => slot && hits.has(entry.link.id) && query.includes(slot.word)
    const named = new Map()
    for (const entry of entries) for (const role of roles) {
      const label = entry.labels[role]
      if (!matches(entry,label)) continue
      if (named.has(label.word) && named.get(label.word) !== label.key) return empty('ambiguous')
      named.set(label.word,label.key)
    }
    if (intent === 'event') return eventView(entries,query,matches,service.graph.events,lexical,terms)
    if (!named.size) return empty('unknown')
    const keys = new Set(named.values())
    if (intent === 'action') {
      const actions = entries.filter(entry=>entry.link.kind === 'report' && entry.labels.from && entry.labels.to &&
        [...keys].every(key=>roles.some(r=>entry.labels[r]?.key === key)) && supported(query,named.keys(),[entry]))
      return result(actions,'action')
    }
    if (keys.size !== 1) return empty('ambiguous')
    const [key] = keys
    entries = entries.filter(e=>e.labels.peer?.key === key)
    if (intent === 'cause') {
      // 只查同一条已明确标注的因果陈述。相邻事件、猜测及图谱边都不能补原因。
      const causes = entries.filter(e=>e.link.kind === 'report' && e.labels.cause && matches(e,e.labels.focus) &&
        (matches(e,e.labels.cause) || /原因|为什么|怎么会/u.test(query)) &&
        supported(query,[...named.keys(),e.labels.focus.word,e.labels.cause.word,'原因'],[e]))
      return causes.length > 1 ? empty('ambiguous') : result(causes,'reportedCause')
    }
    if (named.size !== 1 || !directlyAboutPeer(query,named.keys().next().value)) return empty('unknown')
    if (intent === 'recent') return result(entries.filter(e=>e.link === reported.get(key)?.link),'lastReported')
    if (intent === 'latest') {
      const last = happened.get(key)
      return last?.at <= at ? result(entries.filter(e=>e.link === last.link),'lastKnown') : empty('unknown')
    }
    if (intent !== 'history') return empty('unknown')
    const dated = entries.every(e=>Number.isFinite(e.item.row.happenedAt))
    if (asOf !== undefined && (!dated || !Number.isFinite(asOf))) return empty('unknown')
    if (dated) {
      entries = entries.filter(e=>asOf === undefined || e.item.row.happenedAt <= asOf)
        .sort((a,b)=>a.item.row.happenedAt-b.item.row.happenedAt || chronology(a.item,b.item))
    } else entries.sort((a,b)=>chronology(a.item,b.item))
    return result(entries,dated ? 'happened' : 'reported')
  }
}
