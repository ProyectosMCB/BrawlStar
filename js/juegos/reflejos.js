// MINIJUEGO: REFLEJOS. Espera a que la pantalla se ponga verde y toca lo mas rapido que puedas. 5 rondas.
// Tocar antes de tiempo = 0 puntos en esa ronda.
import { el } from '../ui.js'

const RONDAS = 5
const MEJOR_MS = 200   // este tiempo (o menos) vale 100 puntos
const PEOR_MS = 700    // este tiempo (o mas) vale 0 puntos

export async function jugar(zona, ctx) {
  const puntos = []
  const tiempos = []
  let adelantados = 0

  const barra = el('div', 'juego-barra')
  const lblRonda = el('span')
  const lblMejor = el('span')
  barra.append(lblRonda, lblMejor)
  const panel = el('div', 'refl-panel')
  const msg = el('div', 'refl-msg')
  const sub = el('small', 'refl-sub')
  panel.append(msg, sub)
  zona.append(barra, panel)

  for (let r = 1; r <= RONDAS; r++) {
    lblRonda.textContent = `Ronda ${r} de ${RONDAS}`
    lblMejor.textContent = tiempos.length ? `Mejor: ${Math.min(...tiempos)} ms` : ''

    panel.className = 'refl-panel espera'
    msg.textContent = 'Espera...'
    sub.textContent = 'Toca cuando se ponga verde'

    const res = await esperarToque(panel, msg, sub, ctx)
    ctx.vivo()

    if (res.temprano) {
      adelantados++
      puntos.push(0)
      panel.className = 'refl-panel temprano'
      msg.textContent = '¡Muy pronto!'
      sub.textContent = '0 puntos en esta ronda'
    } else {
      tiempos.push(res.ms)
      puntos.push(Math.max(0, Math.min(100, (100 * (PEOR_MS - res.ms)) / (PEOR_MS - MEJOR_MS))))
      panel.className = 'refl-panel listo'
      msg.textContent = `${res.ms} ms`
      sub.textContent = res.ms <= 250 ? '¡Rapidísimo!' : res.ms <= 400 ? '¡Bien!' : 'Puedes más'
    }
    await ctx.esperar(1000)
    ctx.vivo()
  }

  const puntaje = puntos.reduce((a, b) => a + b, 0) / RONDAS
  const promedio = tiempos.length ? Math.round(tiempos.reduce((a, b) => a + b, 0) / tiempos.length) : null
  let texto = promedio ? `Promedio: ${promedio} ms` : 'Sin toques válidos'
  if (adelantados) texto += ` · ${adelantados} adelantado${adelantados > 1 ? 's' : ''}`
  return { puntaje, texto }
}

// Espera un tiempo al azar (1.2 a 3.2 s), se pone verde y mide cuanto tarda el toque
function esperarToque(panel, msg, sub, ctx) {
  return new Promise((resolve) => {
    let estado = 'espera'
    let t0 = 0
    const demora = 1200 + Math.random() * 2000
    const timer = setTimeout(() => {
      if (ctx.abortado) return
      estado = 'ya'
      panel.className = 'refl-panel ya'
      msg.textContent = '¡TOCA!'
      sub.textContent = ''
      t0 = performance.now()
    }, demora)

    panel.onpointerdown = (e) => {
      e.preventDefault()
      if (ctx.abortado) return
      panel.onpointerdown = null
      if (estado === 'espera') {
        clearTimeout(timer)
        resolve({ temprano: true })
      } else {
        resolve({ ms: Math.round(performance.now() - t0) })
      }
    }
  })
}
