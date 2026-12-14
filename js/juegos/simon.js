// MINIJUEGO: SIMON. Se encienden colores en orden y hay que repetirlos. Cada ronda se suma un color. Maximo 8 rondas.
// Si fallas, termina y cobras por las rondas que completaste.
import { el } from '../ui.js'
import { entre } from './util.js'

const COLORES = ['rojo', 'azul', 'verde', 'amarillo']
const MAX = 8

export async function jugar(zona, ctx) {
  const barra = el('div', 'juego-barra')
  const lblRonda = el('span')
  const lblDone = el('span')
  barra.append(lblRonda, lblDone)
  const msg = el('p', 'sig-msg')
  const tablero = el('div', 'simon-tablero')
  const pads = COLORES.map((c) => {
    const p = el('div', `simon-pad ${c}`)
    p.setAttribute('role', 'button')
    tablero.appendChild(p)
    return p
  })
  zona.append(barra, msg, tablero)

  let pendiente = null
  pads.forEach((p, i) => {
    p.onpointerdown = (e) => {
      e.preventDefault()
      if (!pendiente) return                 // mientras se muestra la secuencia no se puede tocar
      encender(p, 220)
      const f = pendiente; pendiente = null
      f(i)
    }
  })
  const esperarToque = () => new Promise((r) => { pendiente = r })
  async function encender(p, ms) {
    p.classList.add('encendido')
    await ctx.esperar(ms)
    p.classList.remove('encendido')
  }

  const secuencia = [entre(0, 3)]
  let completadas = 0
  lblDone.textContent = 'Completadas: 0'
  await ctx.esperar(700); ctx.vivo()

  for (let r = 1; r <= MAX; r++) {
    secuencia.push(entre(0, 3))               // ronda 1 = 2 colores, ronda 8 = 9 colores
    lblRonda.textContent = `Ronda ${r} de ${MAX}`
    msg.textContent = 'Mira la secuencia...'
    await ctx.esperar(600); ctx.vivo()
    for (const i of secuencia) {
      await encender(pads[i], 480); ctx.vivo()
      await ctx.esperar(200); ctx.vivo()
    }
    msg.textContent = '¡Tu turno!'
    let bien = true
    for (const i of secuencia) {
      const toque = await esperarToque()
      ctx.vivo()
      if (toque !== i) { bien = false; break }
    }
    if (!bien) {
      msg.textContent = '¡Fallaste!'
      tablero.classList.add('error')
      await ctx.esperar(1000); ctx.vivo()
      break
    }
    completadas++
    lblDone.textContent = `Completadas: ${completadas}`
    msg.textContent = '¡Bien!'
    await ctx.esperar(550); ctx.vivo()
  }
  return { puntaje: (completadas / MAX) * 100, texto: `${completadas} de ${MAX} rondas` }
}
