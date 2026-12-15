// DUELOS con tu pareja: 3 juegos por turnos (Conecta 4, Memoria en pareja y Dados) con apuesta de monedas y creditos.
// Todo lo decide el servidor (database/17_duelos.sql): esta pantalla solo muestra el tablero y manda la jugada.
// Vive dentro de Enamorado > Duelos. Mientras esta abierta pregunta al servidor cada 2-5 segundos.
import { supabase } from './supabase.js'
import { estado, rutaCarta, cargarJugador, reloj, ahora } from './estado.js'
import { el, ico, aviso, monto, cuentaAtras } from './ui.js'

const JUEGOS = {
  conecta4: { emoji: '🔴', nombre: 'Conecta 4', desc: () => 'Junta 4 fichas en línea antes que tu pareja.' },
  memoria:  { emoji: '🧠', nombre: 'Memoria en pareja', desc: () => '8 parejas de cartas. Si aciertas sigues jugando; gana quien junte más.' },
  dados:    { emoji: '🎲', nombre: 'Dados', desc: (cfg) => `Tira y acumula puntos. Si sale un 1 los pierdes. Gana quien llegue a ${cfg?.meta_dados ?? 50}.` },
  naval:    { emoji: '🚢', nombre: 'Batalla naval', desc: () => 'Coloca tu flota en secreto y hunde los barcos de tu pareja antes que ella hunda los tuyos.' }
}
const N = 7                            // Batalla naval: tablero de 7x7
const FLOTA = [4, 3, 3, 2]             // largos de los 4 barcos
const LETRAS = 'ABCDEFG'
const coord = (i) => `${LETRAS[i % N]}${Math.floor(i / N) + 1}`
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
let memoVivo = null                    // tablero de Memoria que se actualiza en sitio (para que las cartas se volteen con animacion)
let barraActual = null                 // barra de turno de la partida que se esta dibujando
let col = null                         // Batalla naval: colocacion de la flota en curso
let mira = -1                          // Batalla naval: casilla elegida para disparar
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
  if (a.estado === 'jugando') {
    if (a.tipo === 'naval' && a.pub?.fase === 'colocar') return a.pub.listo[a.yo - 1] ? 0 : 1
    return a.turno_mio ? 1 : 0
  }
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
  // Memoria: las cartas se actualizan en sitio (si se redibujara todo, las cartas no se verian voltear).
  // Esto va ANTES de vaciar la pantalla.
  const a0 = datos?.actual
  if (!fallo && a0 && a0.tipo === 'memoria' && memoVivo && memoVivo.id === a0.id && raiz.contains(memoVivo.caja)) {
    if (a0.estado === 'jugando') { actualizarMemoria(a0); return }
    if (a0.estado === 'terminado') {
      if (!memoVivo.cerrando) {
        actualizarMemoria(a0)
        memoVivo.cerrando = true
        setTimeout(() => { memoVivo = null; if (datos?.actual?.id === a0.id) pintar() }, 1600)   // se alcanza a ver la ultima carta
      }
      return
    }
  }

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
  memoVivo = null
  const fin = a.estado !== 'jugando'
  const p = el('section', 'panel duelo-partida')
  p.dataset.id = a.id
  p.dataset.tipo = a.tipo
  if (fin) p.appendChild(banner(a))
  if (a.estado === 'cancelado') {
    p.appendChild(boton('Volver', '', async () => { if (await llamar('visto_duelo', { p_id: a.id })) await cargar() }))
    raiz.appendChild(p)
    return
  }

  p.appendChild(cabJuego(a))
  barraActual = null
  if (!fin) {
    const colocando = a.tipo === 'naval' && a.pub.fase === 'colocar'
    const listo = colocando && a.pub.listo[a.yo - 1]
    const miTurno = colocando ? !listo : a.turno_mio
    const t = el('div', 'duelo-turno' + (miTurno ? ' mio' : ''))
    const txt = el('strong', '', colocando ? (listo ? `Esperando a que ${nombreP} coloque su flota` : '¡Coloca tu flota!') : (a.turno_mio ? '¡Es tu turno!' : `Turno de ${nombreP}`))
    const r = el('span', 'duelo-reloj')
    r.dataset.hasta = a.turno_vence
    r.textContent = cuentaAtras(a.turno_vence)
    t.append(txt, r)
    p.appendChild(t)
    barraActual = { el: t, txt, reloj: r }
  }

  const puede = !fin && a.turno_mio
  const tablero = a.tipo === 'conecta4' ? tableroConecta4(a, puede)
    : a.tipo === 'memoria' ? tableroMemoria(a, puede)
    : a.tipo === 'naval' ? tableroNaval(a, puede, fin)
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

async function jugada(a, valor, datos) {
  const r = await llamar('mover_duelo', { p_id: a.id, p_a: valor ?? null, p_datos: datos ?? null })
  if (r) { await cargar(); if (r.estado === 'terminado') await cargarJugador() }
  return r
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
// Mismo marcado y estilos que la Memoria de un jugador (mem-carta / mem-int / mem-cara) y las cartas se actualizan
// en sitio: al tocar una carta se voltea al instante y cuando llega la respuesta del servidor aparece la imagen.
function ponerFrente(frente, id) {
  frente.replaceChildren()
  const carta = estado.cartas.find((x) => x.id === id)
  if (carta) {
    const img = el('img'); img.src = rutaCarta(carta.archivo); img.alt = carta.nombre; img.draggable = false
    frente.appendChild(img)
  } else {
    frente.classList.add('sin-imagen')
    frente.textContent = `#${id}`
  }
}

function tableroMemoria(a, puede) {
  const caja = el('div', 'mem-caja')
  const marcador = el('div', 'mem-marcador')
  const yo = el('span', 'yo'); const otro = el('span', 'otro')
  marcador.append(yo, otro)
  caja.appendChild(marcador)

  const grid = el('div', 'mem-grid duelo-mem')
  const celdas = []
  for (let i = 0; i < 16; i++) {
    const celda = el('div', 'mem-carta')
    celda.setAttribute('role', 'button')
    const interior = el('div', 'mem-int')
    const atras = el('div', 'mem-cara mem-atras')
    const rev = el('img'); rev.src = 'img/ui/reverso.webp'; rev.alt = ''; rev.draggable = false
    rev.onerror = () => { rev.remove(); atras.textContent = '❓' }
    atras.appendChild(rev)
    const frente = el('div', 'mem-cara mem-frente')
    interior.append(atras, frente)
    celda.appendChild(interior)
    celda._frente = frente
    celda.onclick = () => tocarCarta(i, celda)
    grid.appendChild(celda)
    celdas.push(celda)
  }
  caja.appendChild(grid)
  const nota = el('small', 'nota')
  caja.appendChild(nota)

  memoVivo = { id: a.id, caja, celdas, yo, otro, nota, turno: barraActual, cerrando: false }
  actualizarMemoria(a)
  return caja
}

function actualizarMemoria(a) {
  const m = memoVivo
  const pub = a.pub
  const fin = a.estado !== 'jugando'
  const puede = !fin && a.turno_mio
  if (m.turno) {
    m.turno.el.className = 'duelo-turno' + (puede ? ' mio' : '')
    m.turno.txt.textContent = puede ? '¡Es tu turno!' : `Turno de ${nombreP}`
    m.turno.reloj.dataset.hasta = a.turno_vence ?? ''
    m.turno.el.style.display = fin ? 'none' : ''
  }
  m.yo.textContent = `Tú: ${pub.pts[a.yo - 1]}`
  m.otro.textContent = `${nombreP}: ${pub.pts[2 - a.yo]}`
  const mal = new Set(pub.mal ?? [])
  m.celdas.forEach((c, i) => {
    const id = pub.v[i]
    const dueno = pub.d[i]
    c.classList.toggle('volteada', !!id)
    c.classList.toggle('acertada', !!dueno)
    c.classList.toggle('mia', !!dueno && dueno === a.yo)
    c.classList.toggle('suya', !!dueno && dueno !== a.yo)
    c.classList.toggle('mal', mal.has(i))
    c.classList.toggle('tocable', puede && !id && !dueno)
    c.classList.remove('pendiente')
    if (id && c.dataset.carta !== String(id)) { ponerFrente(c._frente, id); c.dataset.carta = String(id) }
  })
  m.nota.textContent = fin ? '' : puede ? (pub.p1 >= 0 ? 'Ahora busca su pareja.' : 'Voltea una carta.') : `${nombreP} está jugando...`
}

async function tocarCarta(i, celda) {
  const a = datos?.actual
  if (!a || a.tipo !== 'memoria' || a.estado !== 'jugando' || !a.turno_mio || ocupado) return
  if (celda.classList.contains('volteada') || celda.classList.contains('acertada')) return
  celda.classList.add('volteada', 'pendiente')                  // se voltea al instante; la imagen llega con la respuesta
  const r = await llamar('mover_duelo', { p_id: a.id, p_a: i, p_datos: null })
  if (!r) { celda.classList.remove('volteada', 'pendiente'); return }
  await cargar()
  if (r.estado === 'terminado') cargarJugador()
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

// ----- BATALLA NAVAL -----
function celdasDe(n) {
  const out = []
  for (let k = 0; k < n.n; k++) out.push(n.h ? n.r * N + n.c + k : (n.r + k) * N + n.c)
  return out
}

function cabe(naves, r, c, h, n) {
  if (r < 0 || c < 0 || r >= N || c >= N || (h && c + n > N) || (!h && r + n > N)) return false
  const nueva = celdasDe({ r, c, h, n })
  const ocupadas = new Set(naves.filter(Boolean).flatMap(celdasDe))
  return nueva.every((x) => !ocupadas.has(x))
}

function flotaAleatoria() {
  for (let intento = 0; intento < 50; intento++) {
    const naves = []
    let ok = true
    for (const n of FLOTA) {
      let puesta = false
      for (let t = 0; t < 200 && !puesta; t++) {
        const h = Math.random() < 0.5
        const r = Math.floor(Math.random() * N)
        const c = Math.floor(Math.random() * N)
        if (cabe(naves, r, c, h, n)) { naves.push({ r, c, h, n }); puesta = true }
      }
      if (!puesta) { ok = false; break }
    }
    if (ok) return naves
  }
  return FLOTA.map((n, k) => ({ r: k * 2, c: 0, h: true, n }))
}

// Dibuja un tablero de 7x7. barcos: casillas con barco propio; revelar: flota rival (solo al final); tiros: 0 nada, 1 agua, 2 tocado, 3 hundido
function mapaNaval({ barcos, revelar, tiros, ult, alTocar, elegida }) {
  const g = el('div', 'naval')
  for (let i = 0; i < N * N; i++) {
    const t = tiros ? tiros[i] : 0
    let clase = 'naval-celda'
    let txt = ''
    if (barcos && barcos[i] > 0) clase += ' barco'
    else if (revelar && revelar[i] > 0 && t < 2) clase += ' barco-rev'
    if (t === 1) { clase += ' fallo'; txt = '•' }
    else if (t === 2) { clase += ' tocado'; txt = '💥' }
    else if (t === 3) { clase += ' hundido'; txt = '🔥' }
    if (i === ult) clase += ' ult'
    if (i === elegida) clase += ' mira'
    const puedeTocar = alTocar && t === 0
    if (puedeTocar) clase += ' tocable'
    const c = el('div', clase, txt)
    if (puedeTocar) c.onclick = () => alTocar(i, c)
    g.appendChild(c)
  }
  return g
}

function tableroNaval(a, puede, fin) {
  return a.estado === 'jugando' && a.pub.fase === 'colocar' ? navalColocar(a) : navalBatalla(a, puede, fin)
}

function navalColocar(a) {
  const caja = el('div', 'naval-caja')
  if (a.pub.listo[a.yo - 1]) {
    caja.appendChild(el('small', 'nota', `Tu flota está lista. Esperando a que ${nombreP} coloque la suya...`))
    caja.appendChild(el('p', 'naval-tit', 'Tu flota'))
    caja.appendChild(mapaNaval({ barcos: a.mio }))
    return caja
  }
  if (!col || col.id !== a.id) col = { id: a.id, naves: [null, null, null, null], sel: 0, h: true }
  const zona = el('div', 'naval-zona')
  caja.appendChild(zona)

  const dibujar = () => {
    zona.replaceChildren()
    const todas = col.naves.every(Boolean)
    zona.appendChild(el('small', 'nota', todas
      ? 'Flota completa. Toca un barco para moverlo o pulsa ¡Listo!.'
      : 'Elige un barco, gira si quieres, y toca el tablero donde va su proa. Toca un barco colocado para quitarlo.'))

    const bandeja = el('div', 'naval-bandeja')
    FLOTA.forEach((n, k) => {
      const b = el('button', 'chico secundario' + (col.sel === k ? ' sel' : '') + (col.naves[k] ? ' puesto' : ''), `${col.naves[k] ? '✓ ' : ''}Barco de ${n}`)
      b.onclick = () => { if (col.naves[k]) col.naves[k] = null; col.sel = k; dibujar() }
      bandeja.appendChild(b)
    })
    zona.appendChild(bandeja)

    const giro = el('button', 'chico secundario', col.h ? '↔ Horizontal' : '↕ Vertical')
    giro.onclick = () => { col.h = !col.h; dibujar() }

    const grid = Array(N * N).fill(0)
    col.naves.forEach((n, k) => { if (n) celdasDe(n).forEach((x) => { grid[x] = k + 1 }) })
    const mapa = mapaNaval({ barcos: grid, alTocar: null })
    mapa.querySelectorAll('.naval-celda').forEach((c, i) => {
      c.classList.add('tocable')
      c.onclick = () => {
        if (grid[i]) { col.sel = grid[i] - 1; col.naves[grid[i] - 1] = null; dibujar(); return }
        if (col.sel < 0 || col.sel > 3 || col.naves[col.sel]) col.sel = col.naves.findIndex((x) => !x)
        if (col.sel < 0) return
        const n = FLOTA[col.sel]
        const r = Math.floor(i / N), cc = i % N
        if (!cabe(col.naves, r, cc, col.h, n)) { aviso('Ese barco no cabe ahí', 'error'); return }
        col.naves[col.sel] = { r, c: cc, h: col.h, n }
        col.sel = col.naves.findIndex((x) => !x)
        dibujar()
      }
    })
    zona.append(giro, mapa)

    const bs = el('div', 'botones')
    const azar = el('button', 'chico secundario', 'Aleatorio 🎲')
    azar.onclick = () => { col.naves = flotaAleatoria(); col.sel = -1; dibujar() }
    const limpiar = el('button', 'chico secundario', 'Limpiar')
    limpiar.onclick = () => { col.naves = [null, null, null, null]; col.sel = 0; dibujar() }
    const listo = el('button', 'chico exito', '¡Listo!')
    listo.disabled = !todas
    listo.onclick = async () => {
      if (!col.naves.every(Boolean)) return
      const flota = col.naves.map(({ r, c, h, n }) => ({ r, c, h, n }))
      const r = await jugada(a, null, flota)
      if (r) col = null
    }
    bs.append(azar, limpiar, listo)
    zona.appendChild(bs)
  }
  dibujar()
  return caja
}

function navalBatalla(a, puede, fin) {
  const pub = a.pub
  const caja = el('div', 'naval-caja')
  const misTiros = a.yo === 1 ? pub.tiros_a : pub.tiros_b        // mis disparos al mar de mi pareja
  const susTiros = a.yo === 1 ? pub.tiros_b : pub.tiros_a        // sus disparos a mi flota
  caja.appendChild(el('small', 'naval-resumen', `Tus barcos: ${pub.flota[a.yo - 1]}/4 · Barcos de ${nombreP}: ${pub.flota[2 - a.yo]}/4`))

  if (pub.ult >= 0) {
    const res = ['', '¡Agua!', '¡Tocado! 💥', '¡Hundido! 🔥'][pub.ult_res]
    const txt = pub.ult_quien === a.yo ? `Disparaste a ${coord(pub.ult)}: ${res}` : `${nombreP} disparó a ${coord(pub.ult)}: ${res}`
    caja.appendChild(el('p', 'naval-ultimo', txt))
  }

  caja.appendChild(el('p', 'naval-tit', `Mar de ${nombreP}`))
  let boton_ = null
  const elegir = (i, celda) => {
    caja.querySelectorAll('.naval-celda.mira').forEach((x) => x.classList.remove('mira'))
    celda.classList.add('mira')
    mira = i
    boton_.disabled = false
    boton_.textContent = `¡Fuego en ${coord(i)}! 💥`
  }
  const mapaEnemigo = mapaNaval({
    revelar: fin ? a.rival_flota : null, tiros: misTiros,
    ult: pub.ult_quien === a.yo ? pub.ult : -1, alTocar: puede ? elegir : null, elegida: puede ? mira : -1
  })
  caja.appendChild(mapaEnemigo)

  if (!fin) {
    boton_ = el('button', 'exito grande', puede ? 'Toca una casilla del mar' : `Turno de ${nombreP}`)
    boton_.disabled = true
    if (puede && mira >= 0 && misTiros[mira] === 0) { boton_.disabled = false; boton_.textContent = `¡Fuego en ${coord(mira)}! 💥` } else mira = -1
    boton_.onclick = async () => {
      if (mira < 0) return
      const m = mira
      mira = -1
      boton_.disabled = true
      await jugada(a, m)
    }
    caja.appendChild(boton_)
  }

  caja.appendChild(el('p', 'naval-tit', 'Tu flota'))
  caja.appendChild(mapaNaval({ barcos: a.mio, tiros: susTiros, ult: pub.ult_quien && pub.ult_quien !== a.yo ? pub.ult : -1 }))
  return caja
}
