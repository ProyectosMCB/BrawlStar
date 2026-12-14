// PROGRESO: misiones (diarias y semanales), racha, logros y datos del perfil.
// Inicio muestra una tira de racha y las misiones de hoy (desplegable); Perfil tiene todo completo.
import { supabase } from './supabase.js'
import { estado, cargarJugador } from './estado.js'
import { el, monto, aviso, copiar, textoPremio, premioNodo, cuentaAtras } from './ui.js'
import { TOTAL } from './album.js'
import { pendientesEvento } from './evento.js'
import { mostrarVista } from './nav.js'

const $ = (id) => document.getElementById(id)

let misiones = { diarias: [], semanales: [] }
let racha = null
let logros = { logros: [], stats: {} }
let sub = 'misiones'            // pestana abierta en Perfil
let error = null
let ocupado = false

export function iniciarProgreso() {
  document.addEventListener('vista', (e) => { if (e.detail === 'inicio' || e.detail === 'perfil') cargar() })
  // cuando pasa algo (sobre abierto, carta pegada, venta...) las misiones pueden haber avanzado
  let t = null
  document.addEventListener('inventario-cambio', () => { clearTimeout(t); t = setTimeout(cargar, 400) })
  // cuando el evento cambia (empieza, se reclama algo) solo hay que redibujar los globitos
  document.addEventListener('evento-cambio', render)
  setInterval(() => { if (!document.hidden) cargar() }, 60000)
  setInterval(tickRelojes, 1000)
  cargar()
}

async function cargar() {
  const [m, r, l] = await Promise.all([supabase.rpc('ver_misiones'), supabase.rpc('ver_racha'), supabase.rpc('ver_logros')])
  const fallo = m.error || r.error || l.error
  error = fallo ? fallo.message : null
  if (!fallo) { misiones = m.data; racha = r.data; logros = l.data }
  render()
}

// ---------- reclamar ----------
async function reclamar(nombre, args, mensaje) {
  if (ocupado) return
  ocupado = true
  const { data, error: e } = await supabase.rpc(nombre, args)
  ocupado = false
  if (e) { aviso(e.message, 'error'); return }
  const premio = nombre === 'reclamar_racha' ? data.premio : data
  aviso(`${mensaje} ${textoPremio(premio)}`, 'ok')
  await cargarJugador()          // actualiza saldos y sobres guardados
  await cargar()
}

// ---------- conteo de cosas por reclamar (globitos del menu) ----------
function pendientes() {
  const lista = (l) => l.filter((m) => !m.reclamada && m.progreso >= m.meta).length
  const nDia = lista(misiones.diarias)
  const nSem = lista(misiones.semanales)
  const nRacha = racha && !racha.reclamado_hoy ? 1 : 0
  const nLogros = logros.logros.filter((x) => !x.reclamado && x.progreso >= x.meta).length
  return {
    dia: nDia + nRacha + pendientesEvento(),  // globito de Inicio (incluye el evento del dia 30)
    total: nDia + nSem + nRacha + nLogros,    // globito de Perfil
    misiones: nDia + nSem, racha: nRacha, logros: nLogros   // globito de cada pestana del Perfil
  }
}

function globito(id, n) {
  const b = $(id)
  if (!b) return
  b.textContent = n > 99 ? '99+' : String(n)
  b.hidden = n === 0
}

// ---------- piezas ----------
function barra(valor, meta) {
  const b = el('div', 'barra-mision')
  const r = el('div', 'barra-mision-relleno')
  r.style.width = `${Math.min(100, (valor / meta) * 100)}%`
  b.appendChild(r)
  return b
}

function filaMision(m) {
  const lista = m.progreso >= m.meta
  const f = el('div', 'mision' + (m.reclamada ? ' hecha' : lista ? ' lista' : ''))
  const cuerpo = el('div', 'mision-cuerpo')
  const cab = el('div', 'mision-cab')
  cab.append(el('strong', '', m.titulo), el('small', '', `${Math.min(m.progreso, m.meta)}/${m.meta}`))
  cuerpo.append(cab, barra(m.progreso, m.meta), premioNodo(m.premio))
  f.appendChild(cuerpo)
  if (m.reclamada) {
    f.appendChild(el('span', 'sello ok', '✓'))
  } else {
    const b = el('button', 'chico' + (lista ? ' exito' : ''), 'Reclamar')
    b.disabled = !lista
    b.onclick = () => reclamar('reclamar_mision', { p_id: m.id }, '¡Misión cumplida!')
    f.appendChild(b)
  }
  return f
}

function listaMisiones(titulo, lista, reinicia, idReloj) {
  const p = el('section', 'panel')
  const h = el('h2', '', titulo)
  if (reinicia) {
    const c = el('span', 'contador'); c.id = idReloj; c.dataset.hasta = reinicia
    h.appendChild(c)
  }
  p.appendChild(h)
  if (!lista.length) p.appendChild(el('p', 'vacio', 'Cargando...'))
  lista.forEach((m) => p.appendChild(filaMision(m)))
  return p
}

function tickRelojes() {
  document.querySelectorAll('[data-hasta]').forEach((n) => { n.textContent = cuentaAtras(n.dataset.hasta) })
}

// ---------- racha ----------
function bloqueRacha(compacto) {
  const r = racha
  const p = el('section', 'panel racha')
  const cab = el('div', 'racha-cab')
  const num = el('div', 'racha-num')
  num.append(el('span', 'llama', '🔥'), el('b', '', String(r.racha)), el('small', '', r.racha === 1 ? 'día' : 'días'))
  const der = el('div', 'racha-der')
  const b = el('button', r.reclamado_hoy ? '' : 'exito', r.reclamado_hoy ? 'Reclamada hoy ✓' : 'Reclamar racha')
  b.disabled = r.reclamado_hoy
  b.onclick = () => reclamar('reclamar_racha', {}, '¡Racha!')
  der.appendChild(b)
  cab.append(num, der)
  p.appendChild(cab)

  if (r.usara_protector) p.appendChild(el('small', 'aviso-chico ok', '🛡️ Faltaste ayer: se usará un protector para salvar tu racha.'))

  // los 7 dias del ciclo
  const hecho = r.reclamado_hoy ? (r.dia_siguiente === 1 && r.racha > 0 ? 7 : r.dia_siguiente - 1) : r.dia_siguiente - 1
  const pista = el('div', 'racha-dias')
  r.premios.forEach((pr, i) => {
    const dia = i + 1
    const cls = dia <= hecho ? 'hecho' : (!r.reclamado_hoy && dia === r.dia_siguiente ? 'hoy' : '')
    const d = el('div', `racha-dia ${cls}`)
    d.append(el('small', '', `Día ${dia}`), premioNodo(pr), el('span', 'tilde', dia <= hecho ? '✓' : ''))
    pista.appendChild(d)
  })
  p.appendChild(pista)

  if (!compacto) {
    const t = el('p', 'nota')
    t.textContent = `Mejor racha: ${r.maxima} · Protectores: ${r.protectores}. Si faltas un día sin protector, la racha vuelve a 1. `
    t.appendChild(el('a', 'enlace', 'Comprar protector')).onclick = () => mostrarVista('tienda')
    p.appendChild(t)
    if (!r.reclamado_hoy) return p
    const reloj = el('b'); reloj.dataset.hasta = r.reinicia
    const c = el('small', 'nota'); c.append('Tu siguiente premio en ', reloj)
    p.appendChild(c)
  }
  return p
}

// ---------- Inicio: tira de racha y misiones de hoy (desplegable) ----------
let misionesInicioAbiertas = false

function tiraRacha() {
  const r = racha
  const t = el('div', 'racha-tira' + (r.reclamado_hoy ? '' : ' pendiente'))
  const info = el('div', 'racha-tira-info')
  info.append(el('span', 'llama', '🔥'), el('b', '', `${r.racha} ${r.racha === 1 ? 'día' : 'días'}`), el('small', '', 'de racha'))
  info.onclick = () => { sub = 'racha'; mostrarVista('perfil') }
  const b = el('button', 'chico' + (r.reclamado_hoy ? ' secundario' : ' exito'), r.reclamado_hoy ? 'Hoy ✓' : 'Reclamar')
  b.disabled = r.reclamado_hoy
  b.onclick = () => reclamar('reclamar_racha', {}, '¡Racha!')
  t.append(info, b)
  return t
}

function misionesDesplegable() {
  const lista = misiones.diarias
  const d = el('details', 'panel desplegable')
  d.open = misionesInicioAbiertas
  d.addEventListener('toggle', () => { misionesInicioAbiertas = d.open })

  const listas = lista.filter((m) => !m.reclamada && m.progreso >= m.meta).length
  const hechas = lista.filter((m) => m.reclamada).length
  const sm = el('summary')
  sm.append(el('span', 'resumen-titulo', 'Misiones de hoy'), el('small', '', `${hechas}/${lista.length}`))
  if (listas) sm.appendChild(el('i', 'badge', String(listas)))
  const reloj = el('span', 'contador'); reloj.dataset.hasta = misiones.reinicia_diaria
  sm.appendChild(reloj)
  d.appendChild(sm)
  lista.forEach((m) => d.appendChild(filaMision(m)))
  return d
}

// ---------- logros ----------
function tarjetaLogro(l) {
  const lista = l.progreso >= l.meta
  const t = el('div', 'logro' + (l.reclamado ? ' hecho' : lista ? ' lista' : ''))
  t.appendChild(el('div', 'logro-emoji', l.emoji))
  const c = el('div', 'logro-cuerpo')
  c.append(el('strong', '', l.titulo), el('small', '', l.descripcion), barra(l.progreso, l.meta))
  const pie = el('div', 'logro-pie')
  pie.append(el('small', '', `${Math.min(l.progreso, l.meta)}/${l.meta}`), premioNodo(l.premio))
  c.appendChild(pie)
  t.appendChild(c)
  if (l.reclamado) t.appendChild(el('span', 'sello ok', '✓'))
  else {
    const b = el('button', 'chico' + (lista ? ' exito' : ''), 'Reclamar')
    b.disabled = !lista
    b.onclick = () => reclamar('reclamar_logro', { p_clave: l.clave }, `¡${l.titulo}!`)
    t.appendChild(b)
  }
  return t
}

// ---------- datos y estadisticas ----------
function datos() {
  const j = estado.jugador
  const s = logros.stats
  const cont = el('div')

  const p = el('section', 'panel')
  p.appendChild(el('h2', '', 'Mi perfil'))
  const quien = el('div', 'persona sin-borde')
  const info = el('div', 'persona-info')
  info.append(el('strong', '', j.nombre), el('small', '', `ID ${j.codigo}`))
  const acc = el('div', 'persona-acciones')
  const bc = el('button', 'chico secundario', 'Copiar ID')
  bc.onclick = async () => aviso((await copiar(j.codigo)) ? 'ID copiado' : 'No se pudo copiar', 'ok')
  acc.appendChild(bc)
  quien.append(el('div', 'avatar', (j.nombre || '?').trim().charAt(0).toUpperCase()), info, acc)
  p.appendChild(quien)

  const form = el('form', 'agregar')
  const inp = el('input'); inp.maxLength = 20; inp.placeholder = 'Nuevo nombre (máx. 20)'; inp.autocomplete = 'off'
  inp.style.textTransform = 'none'; inp.style.letterSpacing = 'normal'
  const env = el('button', 'chico', 'Cambiar'); env.type = 'submit'
  form.append(inp, env)
  form.onsubmit = async (e) => {
    e.preventDefault()
    const nombre = inp.value.trim()
    if (!nombre) return
    const { error: er } = await supabase.from('jugadores').update({ nombre }).eq('id', j.id)
    if (er) return aviso(er.message, 'error')
    aviso('Nombre cambiado', 'ok')
    await cargarJugador()
    render()
  }
  p.appendChild(form)
  cont.appendChild(p)

  const e = el('section', 'panel')
  e.appendChild(el('h2', '', 'Estadísticas'))
  const g = el('div', 'stats')
  const items = [
    ['Cartas pegadas', `${s.pegadas ?? 0} / ${TOTAL}`], ['Cartas distintas', s.distintas ?? 0], ['Repetidas', s.repetidas ?? 0],
    ['Hojas completas', s.hojas ?? 0], ['Sobres abiertos', s.sobres ?? 0], ['Intercambios', s.intercambios ?? 0],
    ['Amigos', s.amigos ?? 0], ['Mejor racha', `${s.racha_max ?? 0} días`],
    ['Jugando desde', s.desde ? new Date(s.desde).toLocaleDateString('es-PE', { day: 'numeric', month: 'short', year: 'numeric' }) : '-']
  ]
  for (const [k, v] of items) {
    const c = el('div', 'stat'); c.append(el('b', '', String(v)), el('small', '', k)); g.appendChild(c)
  }
  e.appendChild(g)
  cont.appendChild(e)
  return cont
}

// ---------- dibujo ----------
export function render() {
  if (!estado.jugador) return
  const pend = pendientes()
  globito('badge-inicio', pend.dia)
  globito('badge-perfil', pend.total)

  // INICIO (resumen)
  const ir = $('inicio-racha'), im = $('inicio-misiones')
  ir.innerHTML = ''; im.innerHTML = ''
  if (error) { ir.appendChild(el('p', 'vacio', 'No se pudo cargar tu progreso: ' + error)) }
  else if (racha) {
    ir.appendChild(tiraRacha())
    im.appendChild(misionesDesplegable())
  }

  // PERFIL
  const cont = $('perfil')
  cont.innerHTML = ''
  const tabs = el('div', 'subtabs cuatro')
  const defs = [['misiones', 'Misiones'], ['racha', 'Racha'], ['logros', 'Logros'], ['datos', 'Datos']]
  for (const [clave, texto] of defs) {
    const b = el('button', clave === sub ? 'activo' : '', texto)
    const n = pend[clave] ?? 0          // cosas por reclamar en esa pestana
    if (n) b.appendChild(el('i', 'badge', String(n)))
    b.onclick = () => { sub = clave; render() }
    tabs.appendChild(b)
  }
  cont.appendChild(tabs)
  if (error) return cont.appendChild(el('p', 'vacio', 'No se pudo cargar tu progreso: ' + error))
  if (!racha) return cont.appendChild(el('p', 'vacio', 'Cargando...'))

  if (sub === 'misiones') {
    cont.appendChild(listaMisiones('Misiones diarias', misiones.diarias, misiones.reinicia_diaria, 'reloj-diarias'))
    cont.appendChild(listaMisiones('Misiones semanales', misiones.semanales, misiones.reinicia_semanal, 'reloj-semanales'))
  } else if (sub === 'racha') {
    cont.appendChild(bloqueRacha(false))
  } else if (sub === 'logros') {
    const orden = (l) => (l.reclamado ? 2 : l.progreso >= l.meta ? 0 : 1)
    const lista = [...logros.logros].sort((a, b) => orden(a) - orden(b))
    const hechos = logros.logros.filter((l) => l.reclamado).length
    const p = el('section', 'panel')
    p.appendChild(el('h2', '', `Logros ${hechos}/${logros.logros.length}`))
    lista.forEach((l) => p.appendChild(tarjetaLogro(l)))
    cont.appendChild(p)
  } else {
    cont.appendChild(datos())
  }
  tickRelojes()
}
