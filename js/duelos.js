// DUELOS con tu pareja: 3 juegos por turnos (Conecta 4, Memoria en pareja y Dados) con apuesta de monedas y creditos.
// Todo lo decide el servidor (database/17_duelos.sql): esta pantalla solo muestra el tablero y manda la jugada.
// Vive dentro de Enamorado > Duelos. Mientras esta abierta pregunta al servidor cada 2-5 segundos.
import { supabase } from './supabase.js'
import { estado, rutaCarta, cargarJugador, reloj, ahora } from './estado.js'
import { el, ico, aviso, monto, cuentaAtras } from './ui.js'

const JUEGOS = {
  conecta4: { emoji: '🔴', nombre: 'Conecta 4', desc: () => 'Junta 4 fichas en línea antes que tu pareja.' },
  memoria:  { emoji: '🧠', nombre: 'Memoria en pareja', desc: () => '8 parejas de cartas. Si aciertas sigues jugando; gana quien junte más.' },
  dados:    { emoji: '🎲', nombre: 'Dados', desc: (cfg) => `Tira y acumula puntos. Si sale un 1 los pierdes. Gana quien llegue a ${cfg?.meta_dados ?? 50}.` }
}
const CARAS = ['⚀', '⚁', '⚂', '⚃', '⚄', '⚅']

const raiz = el('div', 'duelos')       // se mantiene vivo aunque la pantalla de Enamorado se redibuje
let datos = null                       // ultima respuesta de ver_duelos
let fallo = null
let activo = false                     // la pestaña Duelos esta a la vista
let nombreP = 'tu pareja'
let ocupado = false
let cargando = false
let otraVez = false
let firma = ''
let claveEstado = ''
let elegido = null                     // juego elegido para retar
let apuesta = { monedas: 0, creditos: 0 }
let vencidoPedido = ''
let ultimoV = { id: 0, v: [] }         // para animar solo las cartas recien volteadas
let n = 0

export function iniciarDuelos() {
  setInterval(tick, 1000)
  cargar()
}

// La pestaña Duelos se muestra / se oculta (la llama amigos.js)
export function duelosVisible(v) {
  const antes = activo
  activo = v
  if (v && !antes) cargar()
}

export function renderDuelos(cont, nombrePareja) {
  const nuevo = nombrePareja || 'tu pareja'
  const cambio = nuevo !== nombreP
  nombreP = nuevo
  cont.appendChild(raiz)
  if (cambio || !raiz.childNodes.length) pintar()    // si cambia el apodo se redibuja; si no, se deja el tablero como esta
}

// Cuantas cosas esperan tu atencion (globito): reto recibido, tu turno o un resultado sin ver
export function pendientesDuelos() {
  const a = datos?.actual
  if (!a) return 0
  if (a.estado === 'pendiente') return a.soy_retador ? 0 : 1
  if (a.estado === 'jugando') return a.turno_mio ? 1 : 0
  return 1
}

// ---------- comunicacion ----------
async function cargar() {
  if (cargando) { otraVez = true; return }
  cargando = true
  const { data, error } = await supabase.rpc('ver_duelos')
  cargando = false
  if (error) { fallo = error.message; datos = null } else {
    fallo = null
    datos = data
    reloj.desfase = new Date(data.ahora) - Date.now()
  }
  const a = datos?.actual
  const nueva = JSON.stringify([fallo, !!datos?.pareja, a ? [a.id, a.estado, a.version, a.turno_mio, a.motivo] : null])
  if (nueva !== firma) {
    firma = nueva
    const clave = a ? `${a.id}:${a.estado}` : ''
    if (clave !== claveEstado) { claveEstado = clave; cargarJugador() }   // la apuesta o el premio cambian el saldo
    pintar()
    document.dispatchEvent(new Event('duelos-cambio'))
  }
  if (otraVez) { otraVez = false; cargar() }
}

async function llamar(nombre, args) {
  if (ocupado) return null
  ocupado = true
  const { data, error } = await supabase.rpc(nombre, args)
  ocupado = false
  if (error) { aviso(error.message, 'error'); return null }
  return data ?? true
}

function tick() {
  n++
  raiz.querySelectorAll('[data-hasta]').forEach((x) => { x.textContent = cuentaAtras(x.dataset.hasta) })
  if (document.hidden) return
  const a = datos?.actual
  // si el tiempo de un turno se acabo, se pregunta ya al servidor para que lo resuelva
  if (a?.estado === 'jugando' && a.turno_vence && ahora() > new Date(a.turno_vence).getTime() + 500) {
    const k = `${a.id}:${a.version}`
    if (vencidoPedido !== k) { vencidoPedido = k; cargar() }
  }
  const enCurso = a && (a.estado === 'jugando' || a.estado === 'pendiente')
  const cada = activo ? (enCurso ? 2 : 5) : (enCurso ? 8 : 25)
  if (n % cada === 0) cargar()
}

// ---------- piezas ----------
function panel(titulo) {
  const p = el('section', 'panel')
  if (titulo) p.appendChild(el('h2', '', titulo))
  return p
}

function boton(texto, clase, fn) {
  const b = el('button', !clase ? 'chico' : clase.includes('grande') ? clase : `chico ${clase}`, texto)
  b.onclick = async () => { b.disabled = true; try { await fn() } finally { b.disabled = false } }
  return b
}

// Premio / apuesta como "100 🪙 + 5 💎"
function textoMontos(m, c) {
  const s = el('span', 'duelo-montos')
  if (m > 0) s.appendChild(monto(m, 'monedas'))
  if (c > 0) s.appendChild(monto(c, 'creditos'))
  if (m <= 0 && c <= 0) s.append('Sin apuesta')
  return s
}

function cabJuego(a) {
  const j = JUEGOS[a.tipo]
  const c = el('div', 'duelo-cab')
  const t = el('div', 'duelo-cab-txt')
  t.append(el('strong', '', `${j.emoji} ${j.nombre}`))
  const pozo = el('small', '')
  pozo.append('Pozo: ', textoMontos(a.apuesta_monedas * 2, a.apuesta_creditos * 2))
  t.appendChild(pozo)
  c.appendChild(t)
  return c
}

// ---------- dibujo ----------
function pintar() {
  raiz.replaceChildren()
  if (fallo) {
    const p = panel('Duelos')
    p.appendChild(el('p', 'vacio', `No se pudo cargar los duelos: ${fallo}. ¿Ya ejecutaste el script 17 en Supabase?`))
    raiz.appendChild(p)
    return
  }
  if (!datos) { raiz.appendChild(el('p', 'nota', 'Cargando...')); return }
  if (!datos.pareja) {
    const p = panel('Duelos')
    p.appendChild(el('p', 'vacio', 'Para jugar duelos primero tienes que vincularte con tu pareja 💕 (pestaña Pareja).'))
    raiz.appendChild(p)
    return
  }
  const a = datos.actual
  if (!a) pintarLobby()
  else if (a.estado === 'pendiente') pintarReto(a)
  else pintarPartida(a)
}

// ----- lobby: elegir juego y apuesta -----
function stepper(tipo, paso, tope) {
  const fila = el('div', 'duelo-step')
  const nombre = tipo === 'monedas' ? 'Monedas' : 'Créditos'
  const saldo = estado.jugador?.[tipo] ?? 0
  const max = Math.max(0, Math.min(tope, saldo))
  apuesta[tipo] = Math.min(apuesta[tipo], max)
  const valor = el('span', 'duelo-step-valor')
  const pintarValor = () => { valor.replaceChildren(monto(apuesta[tipo], tipo)) }
  pintarValor()
  const menos = el('button', 'chico secundario', '−')
  const mas = el('button', 'chico secundario', '+')
  const maxB = el('button', 'chico secundario', 'Máx')
  menos.onclick = () => { apuesta[tipo] = Math.max(0, apuesta[tipo] - paso); pintarValor() }
  mas.onclick = () => { apuesta[tipo] = Math.min(max, apuesta[tipo] + paso); pintarValor() }
  maxB.onclick = () => { apuesta[tipo] = max; pintarValor() }
  fila.append(el('span', 'duelo-step-nombre', nombre), menos, valor, mas, maxB)
  return fila
}

function pintarLobby() {
  const cfg = datos.config ?? {}
  const p = panel(`Duelos con ${nombreP}`)
  p.appendChild(el('small', 'nota', 'Juegos por turnos para dos. Pueden apostar monedas y créditos: quien gana se lleva todo el pozo.'))
  const lista = el('div', 'duelo-juegos')
  for (const [k, j] of Object.entries(JUEGOS)) {
    const b = el('div', 'duelo-juego' + (elegido === k ? ' elegido' : ''))
    b.append(el('span', 'duelo-emoji', j.emoji), el('strong', '', j.nombre), el('small', '', j.desc(cfg)))
    b.onclick = () => { elegido = k; pintar() }
    lista.appendChild(b)
  }
  p.appendChild(lista)
  raiz.appendChild(p)

  if (elegido) {
    const q = panel(`Retar a ${nombreP}: ${JUEGOS[elegido].nombre}`)
    q.appendChild(el('small', 'nota', 'Tu apuesta (0 = amistoso). Tu pareja pone lo mismo si acepta.'))
    q.append(stepper('monedas', 50, cfg.max_monedas ?? 1000), stepper('creditos', 5, cfg.max_creditos ?? 50))
    const gana = el('p', 'duelo-gana')
    gana.append('Si ganas te llevas: ', textoMontos(apuesta.monedas * 2, apuesta.creditos * 2))
    // el texto del pozo se actualiza con los botones
    q.addEventListener('click', () => {
      gana.replaceChildren('Si ganas te llevas: ', textoMontos(apuesta.monedas * 2, apuesta.creditos * 2))
    })
    q.appendChild(gana)
    q.appendChild(boton(`Retar a ${nombreP}`, 'exito grande', async () => {
      const r = await llamar('retar_duelo', { p_tipo: elegido, p_monedas: apuesta.monedas, p_creditos: apuesta.creditos })
      if (r) { aviso('¡Reto enviado! 🎯', 'ok'); elegido = null; await cargarJugador(); await cargar() }
    }))
    raiz.appendChild(q)
  }

  const b = datos.balance
  const h = datos.historial ?? []
  if (h.length) {
    const q = panel('Tus duelos')
    const neto = el('p', 'duelo-balance')
    neto.append(`Ganados ${b.ganados} · Perdidos ${b.perdidos} · Empates ${b.empates} · Neto: `)
    neto.append(netoNodo(b.neto_monedas, 'monedas'), ' ', netoNodo(b.neto_creditos, 'creditos'))
    q.appendChild(neto)
    for (const x of h) {
      const j = JUEGOS[x.tipo]
      const f = el('div', 'duelo-hist')
      const res = x.gane === null ? '🤝 Empate' : x.gane ? '🏆 Ganaste' : '😢 Perdiste'
      f.append(el('span', '', `${j.emoji} ${j.nombre}`), el('strong', '', res), textoMontos(x.apuesta_monedas, x.apuesta_creditos))
      q.appendChild(f)
    }
    raiz.appendChild(q)
  }
}

function netoNodo(v, tipo) {
  const s = el('span', 'duelo-neto ' + (v > 0 ? 'mas' : v < 0 ? 'menos' : ''))
  s.append(`${v > 0 ? '+' : ''}${v} `)
  s.appendChild(ico(tipo))
  return s
}

// ----- reto pendiente -----
function pintarReto(a) {
  const j = JUEGOS[a.tipo]
  const p = panel(a.soy_retador ? 'Reto enviado' : `¡${nombreP} te reta!`)
  p.appendChild(cabJuego(a))
  const ap = el('p', 'duelo-gana')
  ap.append('Apuesta de cada uno: ', textoMontos(a.apuesta_monedas, a.apuesta_creditos))
  p.appendChild(ap)
  if (a.soy_retador) {
    p.appendChild(el('p', 'duelo-espera', `Esperando a que ${nombreP} acepte ${j.nombre}...`))
    p.appendChild(el('small', 'nota', 'Tu apuesta está guardada. Se te devuelve si cancelas, rechaza o no responde en 30 minutos.'))
    p.appendChild(boton('Cancelar reto', 'secundario', async () => {
      if (await llamar('cancelar_duelo', { p_id: a.id })) { await cargarJugador(); await cargar() }
    }))
  } else {
    const jug = estado.jugador
    const falta = (jug?.monedas ?? 0) < a.apuesta_monedas || (jug?.creditos ?? 0) < a.apuesta_creditos
    if (falta) p.appendChild(el('small', 'nota error', 'No tienes saldo suficiente para aceptar esta apuesta.'))
    const bs = el('div', 'botones')
    const ok = boton('¡Aceptar!', 'exito', async () => {
      if (await llamar('responder_duelo', { p_id: a.id, p_aceptar: true })) { await cargarJugador(); await cargar() }
    })
    ok.disabled = falta
    bs.append(ok, boton('Rechazar', 'secundario', async () => {
      if (await llamar('responder_duelo', { p_id: a.id, p_aceptar: false })) await cargar()
    }))
    p.appendChild(bs)
  }
  raiz.appendChild(p)
}

// ----- partida (en juego o recien terminada) -----
function banner(a) {
  const b = el('div', 'duelo-banner')
  if (a.estado === 'cancelado') {
    b.classList.add('neutro')
    b.append(el('strong', '', a.motivo === 'rechazado' ? `🙅 ${nombreP} rechazó el reto` : '⏰ El reto venció sin respuesta'))
    b.appendChild(el('small', '', 'Tu apuesta fue devuelta.'))
    return b
  }
  const premio = el('small', '')
  if (a.ganador_yo === true) {
    b.classList.add('gane')
    b.appendChild(el('strong', '', '🏆 ¡Ganaste!'))
    if (a.apuesta_monedas || a.apuesta_creditos) premio.append('Te llevas el pozo: ', textoMontos(a.apuesta_monedas * 2, a.apuesta_creditos * 2))
  } else if (a.ganador_yo === false) {
    b.classList.add('perdi')
    b.appendChild(el('strong', '', '😢 Perdiste'))
    if (a.apuesta_monedas || a.apuesta_creditos) premio.append('Perdiste tu apuesta: ', textoMontos(a.apuesta_monedas, a.apuesta_creditos))
  } else {
    b.classList.add('neutro')
    b.appendChild(el('strong', '', '🤝 Empate'))
    premio.append('Cada uno recupera su apuesta.')
  }
  const motivo = a.motivo === 'tiempo'
    ? (a.ganador_yo ? `A ${nombreP} se le acabó el tiempo.` : 'Se te acabó el tiempo de tu turno.')
    : a.motivo === 'rendicion' ? (a.ganador_yo ? `${nombreP} se rindió.` : 'Te rendiste.') : ''
  b.appendChild(premio)
  if (motivo) b.appendChild(el('small', '', motivo))
  return b
}

function pintarPartida(a) {
  const fin = a.estado !== 'jugando'
  const p = el('section', 'panel duelo-partida')
  if (fin) p.appendChild(banner(a))
  if (a.estado === 'cancelado') {
    p.appendChild(boton('Volver', '', async () => { if (await llamar('visto_duelo', { p_id: a.id })) await cargar() }))
    raiz.appendChild(p)
    return
  }

  p.appendChild(cabJuego(a))
  if (!fin) {
    const t = el('div', 'duelo-turno' + (a.turno_mio ? ' mio' : ''))
    t.appendChild(el('strong', '', a.turno_mio ? '¡Es tu turno!' : `Turno de ${nombreP}`))
    const r = el('span', 'duelo-reloj')
    r.dataset.hasta = a.turno_vence
    r.textContent = cuentaAtras(a.turno_vence)
    t.appendChild(r)
    p.appendChild(t)
  }

  const puede = !fin && a.turno_mio
  const tablero = a.tipo === 'conecta4' ? tableroConecta4(a, puede)
    : a.tipo === 'memoria' ? tableroMemoria(a, puede)
    : tableroDados(a, puede)
  p.appendChild(tablero)

  const pie = el('div', 'botones')
  if (!fin) {
    pie.appendChild(boton('Rendirme', 'secundario', async () => {
      if (!confirm(`¿Rendirte? Ganaría ${nombreP} y perderías tu apuesta.`)) return
      if (await llamar('rendirse_duelo', { p_id: a.id })) { await cargarJugador(); await cargar() }
    }))
  } else {
    pie.appendChild(boton('Revancha', 'exito', async () => {
      elegido = a.tipo
      apuesta = { monedas: a.apuesta_monedas, creditos: a.apuesta_creditos }
      if (await llamar('visto_duelo', { p_id: a.id })) await cargar()
    }))
    pie.appendChild(boton('Volver', 'secundario', async () => {
      if (await llamar('visto_duelo', { p_id: a.id })) await cargar()
    }))
  }
  p.appendChild(pie)
  raiz.appendChild(p)
}

async function jugada(a, valor) {
  const r = await llamar('mover_duelo', { p_id: a.id, p_a: valor })
  if (r) { await cargar(); if (r.estado === 'terminado') await cargarJugador() }
}

// ----- CONECTA 4 -----
function tableroConecta4(a, puede) {
  const caja = el('div', 'c4-caja')
  const yo = a.yo === 1 ? '🔴' : '🟡'
  caja.appendChild(el('small', 'c4-info', `Tú eres ${yo} · ${nombreP} es ${a.yo === 1 ? '🟡' : '🔴'}`))
  const tab = el('div', 'c4')
  const pub = a.pub
  const gana = new Set(pub.linea ?? [])
  for (let i = 0; i < 42; i++) {
    const col = i % 7
    const llena = pub.tab[col] !== 0
    const c = el('div', 'c4-celda' + (pub.tab[i] ? ` f${pub.tab[i]}` : '') + (i === pub.ult ? ' ult' : '') + (gana.has(i) ? ' linea' : '') + (puede && !llena ? ' tocable' : ''))
    if (puede && !llena) c.onclick = () => jugada(a, col)
    tab.appendChild(c)
  }
  caja.appendChild(tab)
  return caja
}

// ----- MEMORIA EN PAREJA -----
function tableroMemoria(a, puede) {
  const caja = el('div', 'mem-caja')
  const pub = a.pub
  const yo = pub.pts[a.yo - 1]
  const otro = pub.pts[2 - a.yo]
  const marcador = el('div', 'mem-marcador')
  marcador.append(el('span', 'yo', `Tú: ${yo}`), el('span', 'otro', `${nombreP}: ${otro}`))
  caja.appendChild(marcador)

  const abiertasAntes = ultimoV.id === a.id ? ultimoV.v : []
  const mal = new Set(pub.mal ?? [])
  const grid = el('div', 'mem')
  for (let i = 0; i < 16; i++) {
    const id = pub.v[i]
    const dueno = pub.d[i]
    const nueva = id && !abiertasAntes[i]
    const c = el('div', 'mem-carta' + (id ? ' abierta' : '') + (nueva ? ' nueva' : '') + (dueno ? ` ganada ${dueno === a.yo ? 'mia' : 'suya'}` : '') + (mal.has(i) ? ' mal' : '') + (puede && !id && !dueno ? ' tocable' : ''))
    const dentro = el('div', 'mem-in')
    const dorso = el('div', 'mem-cara dorso')
    const rev = el('img'); rev.src = 'img/ui/reverso.webp'; rev.alt = ''; rev.draggable = false
    rev.onerror = () => { rev.remove(); dorso.textContent = '❓' }
    dorso.appendChild(rev)
    const frente = el('div', 'mem-cara frente')
    const carta = id ? estado.cartas.find((x) => x.id === id) : null
    if (carta) {
      const img = el('img'); img.src = rutaCarta(carta.archivo); img.alt = carta.nombre; img.draggable = false
      frente.appendChild(img)
    } else if (id) {
      frente.textContent = `#${id}`
    }
    dentro.append(dorso, frente)
    c.appendChild(dentro)
    if (puede && !id && !dueno) c.onclick = () => jugada(a, i)
    grid.appendChild(c)
  }
  ultimoV = { id: a.id, v: pub.v.slice() }
  caja.appendChild(grid)
  if (puede) caja.appendChild(el('small', 'nota', pub.p1 >= 0 ? 'Ahora busca su pareja.' : 'Voltea una carta.'))
  return caja
}

// ----- DADOS -----
function tableroDados(a, puede) {
  const pub = a.pub
  const caja = el('div', 'dados-caja')
  const barra = (quien, pts, clase) => {
    const f = el('div', `dados-marc ${clase}`)
    f.append(el('span', '', quien), el('b', '', `${pts} / ${pub.meta}`))
    const b = el('div', 'dados-barra')
    const r = el('div', 'dados-relleno')
    r.style.width = `${Math.min(100, (pts / pub.meta) * 100)}%`
    b.appendChild(r)
    f.appendChild(b)
    return f
  }
  caja.append(barra('Tú', pub.tot[a.yo - 1], 'yo'), barra(nombreP, pub.tot[2 - a.yo], 'otro'))

  const dado = el('div', 'dados-dado' + (pub.dado === 1 ? ' uno' : ''), pub.dado > 0 ? CARAS[pub.dado - 1] : '🎲')
  caja.appendChild(dado)

  let txt = ''
  if (pub.quien) {
    const yoTire = pub.quien === a.yo
    const sujeto = (conmigo, conella) => (yoTire ? conmigo : `${nombreP} ${conella}`)
    if (pub.dado === 1) {
      txt = pub.perdido > 0
        ? sujeto(`Sacaste 1 y perdiste ${pub.perdido} puntos del turno.`, `sacó 1 y perdió ${pub.perdido} puntos del turno.`)
        : sujeto('Sacaste 1: pierdes el turno.', 'sacó 1: pierde el turno.')
    } else if (pub.dado > 0 && pub.guardado > 0) txt = sujeto(`Sacaste ${pub.dado} y llegaste a la meta.`, `sacó ${pub.dado} y llegó a la meta.`)
    else if (pub.dado > 0) txt = sujeto(`Sacaste ${pub.dado}.`, `sacó ${pub.dado}.`)
    else if (pub.guardado > 0) txt = sujeto(`Guardaste ${pub.guardado} puntos.`, `guardó ${pub.guardado} puntos.`)
  }
  if (txt) caja.appendChild(el('p', 'dados-txt', txt))
  caja.appendChild(el('p', 'dados-pot', pub.pot > 0 ? `Puntos en juego: ${pub.pot} (si sale 1 se pierden)` : 'Aún no hay puntos en juego este turno.'))

  const bs = el('div', 'botones')
  const tirar = boton('Tirar 🎲', 'grande', () => jugada(a, 1))
  const guardar = boton('Guardar ✋', 'exito grande', () => jugada(a, 2))
  tirar.disabled = !puede
  guardar.disabled = !puede || pub.pot <= 0
  bs.append(tirar, guardar)
  caja.appendChild(bs)
  return caja
}
