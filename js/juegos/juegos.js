// MINIJUEGOS (se ven en Inicio): Memoria, Reflejos, Sigue la carta, Simón, Atrapa sobres y Cálculo rápido.
// Cada uno tiene 20 oportunidades por dia (hora de Lima). El SERVIDOR cuenta las oportunidades y paga:
//   ver_minijuegos()                   -> cuantas oportunidades quedan hoy
//   iniciar_minijuego(juego)           -> gasta 1 oportunidad y devuelve el id de la partida
//   terminar_minijuego(partida, pts)   -> paga las monedas segun el puntaje (0-100)
// Para agregar un minijuego nuevo: crea js/juegos/nombre.js (exporta jugar), agregalo en JUEGOS y ORDEN
// y en la configuracion de Supabase (clave "minijuegos").
import { supabase } from '../supabase.js'
import { estado, hoyLima, cargarJugador } from '../estado.js'
import { el, monto, aviso } from '../ui.js'
import * as memoria from './memoria.js'
import * as reflejos from './reflejos.js'
import * as sigue from './sigue.js'
import * as simon from './simon.js'
import * as atrapa from './atrapa.js'
import * as calculo from './calculo.js'

const $ = (id) => document.getElementById(id)
const ABORTADO = Symbol('abortado')

const JUEGOS = {
  memoria:  { emoji: '🧠', nombre: 'Memoria',        modulo: memoria,  reglas: 'Encuentra las 6 parejas de cartas con el menor número de intentos.' },
  reflejos: { emoji: '⚡', nombre: 'Reflejos',       modulo: reflejos, reglas: 'Toca cuando la pantalla se ponga verde. Son 5 rondas. ¡Si te adelantas, pierdes la ronda!' },
  sigue:    { emoji: '🃏', nombre: 'Sigue la carta', modulo: sigue,    reglas: 'Memoriza dónde está la carta, mira cómo se mezclan y tócala. Son 5 rondas, cada vez más rápidas.' },
  simon:    { emoji: '🌈', nombre: 'Simón',          modulo: simon,    reglas: 'Mira la secuencia de colores y repítela. Cada ronda se suma un color. Máximo 8 rondas; si fallas, cobras por las que completaste.' },
  atrapa:   { emoji: '📦', nombre: 'Atrapa sobres',  modulo: atrapa,   reglas: 'Durante 20 segundos, toca los sobres que aparecen. ¡Cada bomba 💣 te quita 2!' },
  calculo:  { emoji: '🔢', nombre: 'Cálculo rápido', modulo: calculo,  reglas: 'Resuelve 8 operaciones. Tienes 8 segundos para cada una.' }
}
const ORDEN = ['memoria', 'reflejos', 'sigue', 'simon', 'atrapa', 'calculo']

let datos = null        // respuesta de ver_minijuegos
let fallo = null
let sesion = null       // partida en curso { ctx }
let ocupado = false

export function iniciarJuegos() {
  document.addEventListener('vista', (e) => { if (e.detail === 'inicio') cargarEstado() })
  // si cambia el dia (medianoche de Lima) se renuevan las oportunidades
  setInterval(() => {
    if (!sesion && datos && datos.dia !== hoyLima()) cargarEstado()
  }, 30000)
  pintarLista()
  cargarEstado()
}

async function cargarEstado() {
  const { data, error } = await supabase.rpc('ver_minijuegos')
  if (error) {
    fallo = /ver_minijuegos/.test(error.message) || error.code === 'PGRST202'
      ? 'Los minijuegos todavía no están activados (falta ejecutar database/12_minijuegos.sql en Supabase).'
      : error.message
    datos = null
  } else {
    fallo = null
    datos = data
  }
  pintarLista()
}

const info = (id) => datos?.juegos?.find((j) => j.juego === id) ?? null

function pintarLista() {
  const cont = $('lista-juegos')
  if (!cont) return
  cont.replaceChildren()
  for (const id of ORDEN) {
    const def = JUEGOS[id]
    const i = info(id)
    const b = el('button', 'juego')
    b.type = 'button'
    let linea = 'Cargando...'
    if (i) linea = i.restantes > 0 ? `Quedan ${i.restantes} de ${i.limite}` : 'Vuelve mañana'
    else if (fallo) linea = 'No disponible'
    b.append(el('span', 'juego-emoji', def.emoji), el('b', '', def.nombre), el('small', '', linea))
    if (i && i.restantes <= 0) b.classList.add('agotado')
    b.disabled = !i
    b.onclick = () => abrir(id)
    cont.appendChild(b)
  }
  const nota = $('nota-juegos')
  if (nota) {
    nota.textContent = fallo ?? (datos ? `${datos.limite} oportunidades por juego cada día. Ganas monedas según tu puntaje, y 1 o 2 créditos si juegas bien (créditos de hoy: ${datos.creditos_hoy ?? 0} / ${datos.creditos_tope ?? 30}).` : '')
    nota.classList.toggle('error', Boolean(fallo))
  }
}

// ---------- ventana ----------
function caja() { return $('juego-caja') }
function limpiar() { const c = caja(); c.replaceChildren(); return c }
function cerrar() {
  $('juego-modal').hidden = true
  sesion = null
  cargarEstado()
}

function abrir(id) {
  if (!info(id)) return
  $('juego-modal').hidden = false
  mostrarIntro(id)
}

function mostrarIntro(id) {
  const def = JUEGOS[id]
  const i = info(id)
  const c = limpiar()
  c.append(el('div', 'juego-grande', def.emoji), el('h3', '', def.nombre), el('p', '', def.reglas))

  const datosLinea = el('p', 'juego-datos')
  datosLinea.append(`Hoy te quedan ${i.restantes} de ${i.limite} · Premio: hasta `, monto(i.max_monedas, 'monedas'), ' y ', monto(i.max_creditos ?? 2, 'creditos'))
  c.appendChild(datosLinea)
  if (i.restantes > 0) c.appendChild(el('small', 'nota', 'La oportunidad se gasta al empezar. Si sales a mitad, la pierdes.'))
  else c.appendChild(el('small', 'nota', 'Ya usaste todas tus oportunidades de hoy. Se renuevan a medianoche (hora de Lima).'))

  const botones = el('div', 'botones')
  const jugar = el('button', 'exito', 'Jugar')
  jugar.disabled = i.restantes <= 0
  jugar.onclick = () => empezar(id)
  const salir = el('button', 'secundario', 'Cerrar')
  salir.onclick = cerrar
  botones.append(jugar, salir)
  c.appendChild(botones)
}

async function empezar(id) {
  if (ocupado) return
  ocupado = true
  const { data, error } = await supabase.rpc('iniciar_minijuego', { p_juego: id })
  ocupado = false
  if (error) {
    aviso(error.message, 'error')
    await cargarEstado()
    if (info(id)) mostrarIntro(id); else cerrar()
    return
  }

  // refleja al instante la oportunidad gastada
  const i = info(id)
  if (i) { i.usadas = data.usadas; i.restantes = data.restantes }
  pintarLista()

  const def = JUEGOS[id]
  const ctx = {
    abortado: false,
    cartas: estado.cartas.filter((x) => x.id <= 112),   // solo las 112 cartas base (sin figuras de evento)
    vivo() { if (this.abortado) throw ABORTADO },
    esperar: (ms) => new Promise((r) => setTimeout(r, ms))
  }
  sesion = { ctx }

  const c = limpiar()
  const cab = el('div', 'juego-cab')
  cab.append(el('strong', '', `${def.emoji} ${def.nombre}`))
  const x = el('button', 'chico secundario juego-x', '✕')
  x.type = 'button'
  x.title = 'Salir'
  x.onclick = () => {
    if (c.querySelector('.juego-confirma')) return
    // aviso dentro de la misma pagina (en vez del cuadro del navegador)
    const velo = el('div', 'juego-confirma')
    const caja2 = el('div', 'juego-confirma-caja')
    const seguir = el('button', 'exito', 'Seguir jugando')
    seguir.onclick = () => velo.remove()
    const salir = el('button', 'secundario', 'Salir')
    salir.onclick = () => { ctx.abortado = true; cerrar() }
    caja2.append(el('h3', '', '¿Salir del juego?'), el('p', '', 'Perderás esta oportunidad.'), el('div', 'botones'))
    caja2.lastChild.append(seguir, salir)
    velo.appendChild(caja2)
    c.appendChild(velo)
  }
  cab.appendChild(x)
  const zona = el('div', 'juego-zona')
  c.append(cab, zona)

  let res
  try {
    res = await def.modulo.jugar(zona, ctx)
  } catch (e) {
    if (e !== ABORTADO) { console.error(e); aviso('Algo falló en el juego', 'error'); cerrar() }
    return
  }
  if (ctx.abortado) return
  sesion = null
  await terminar(id, data.partida, res)
}

async function terminar(id, partida, res) {
  const c = limpiar()
  c.appendChild(el('p', '', 'Guardando tu resultado...'))
  const { data, error } = await supabase.rpc('terminar_minijuego', { p_partida: partida, p_puntaje: Math.round(res.puntaje) })
  if (error) {
    aviso(error.message, 'error')
    cerrar()
    return
  }
  await cargarJugador()                                       // actualiza el saldo de monedas
  document.dispatchEvent(new Event('inventario-cambio'))      // las misiones de "Juega N minijuegos" avanzan
  await cargarEstado()
  mostrarFin(id, data, res)
}

function mostrarFin(id, r, res) {
  const def = JUEGOS[id]
  const c = limpiar()
  const pts = r.puntaje
  const [emoji, titulo] = r.muy_rapido ? ['🤔', 'Partida demasiado rápida'] :
    pts >= 80 ? ['🏆', '¡Increíble!'] : pts >= 50 ? ['🎉', '¡Muy bien!'] : pts > 0 ? ['👍', '¡Buen intento!'] : ['😅', '¡Casi!']
  c.append(el('div', 'juego-grande', emoji), el('h3', '', titulo))
  c.appendChild(el('p', '', r.muy_rapido ? 'Esta partida no cuenta para el premio.' : `${def.nombre}: ${res.texto}`))
  c.appendChild(el('div', 'juego-puntaje', `${pts} / 100`))

  const gan = el('p', 'juego-datos')
  gan.append('Ganaste ', monto(r.monedas, 'monedas'))
  if (r.creditos > 0) gan.append(' y ', monto(r.creditos, 'creditos'))
  c.appendChild(gan)
  if (r.tope_creditos) c.appendChild(el('small', 'nota', 'Llegaste al tope de créditos de hoy; sigues ganando monedas.'))
  c.appendChild(el('small', 'nota', r.restantes > 0
    ? `Te quedan ${r.restantes} de ${r.limite} oportunidades hoy.`
    : 'Ya no te quedan oportunidades hoy. Vuelven a medianoche (hora de Lima).'))

  const botones = el('div', 'botones')
  const otra = el('button', 'exito', r.restantes > 0 ? `Jugar otra vez (${r.restantes})` : 'Sin oportunidades')
  otra.disabled = r.restantes <= 0
  otra.onclick = () => empezar(id)
  const salir = el('button', 'secundario', 'Cerrar')
  salir.onclick = cerrar
  botones.append(otra, salir)
  c.appendChild(botones)
}