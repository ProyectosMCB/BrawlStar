// MINIJUEGO: ATRAPA SOBRES. Durante 20 segundos aparecen sobres (y bombas) en 9 huecos. Toca los sobres, evita las bombas.
// Puntos = sobres - 2 por cada bomba. 20 puntos o mas = 100.
import { el } from '../ui.js'
import { entre } from './util.js'

const DURACION = 20000
const META = 20
const PROB_BOMBA = 0.2

export function jugar(zona, ctx) {
  return new Promise((resolve) => {
    let sobres = 0
    let bombas = 0
    let terminado = false
    const t0 = Date.now()

    const barra = el('div', 'juego-barra')
    const lblTiempo = el('span', '', '20 s')
    const lblCuenta = el('span', '', 'Sobres: 0 · Bombas: 0')
    barra.append(lblTiempo, lblCuenta)
    const pista = el('div', 'atr-tiempo')
    const relleno = el('div', 'atr-tiempo-relleno')
    pista.appendChild(relleno)
    const rejilla = el('div', 'atr-grid')
    zona.append(barra, pista, rejilla, el('small', 'nota', '¡Toca los sobres! Cada bomba te quita 2.'))

    const huecos = Array.from({ length: 9 }, () => {
      const nodo = el('div', 'atr-hueco')
      rejilla.appendChild(nodo)
      return { nodo, ocupado: false }
    })

    const reloj = setInterval(() => {
      if (ctx.abortado || terminado) return clearInterval(reloj)
      const resta = Math.max(0, DURACION - (Date.now() - t0))
      lblTiempo.textContent = `${Math.ceil(resta / 1000)} s`
      relleno.style.width = `${(resta / DURACION) * 100}%`
    }, 100)

    const pintar = () => { lblCuenta.textContent = `Sobres: ${sobres} · Bombas: ${bombas}` }

    function aparecer() {
      if (ctx.abortado || terminado) return
      const trans = Date.now() - t0
      if (trans >= DURACION) return fin()
      const avance = trans / DURACION                        // 0 -> 1: cada vez mas rapido
      const libres = huecos.filter((h) => !h.ocupado)
      if (libres.length) {
        const h = libres[entre(0, libres.length - 1)]
        h.ocupado = true
        const esBomba = Math.random() < PROB_BOMBA
        const bicho = el('div', `atr-bicho ${esBomba ? 'bomba' : 'sobre'}`)
        if (esBomba) {
          bicho.textContent = '💣'
        } else {
          const img = el('img'); img.src = 'img/ui/sobre.webp'; img.alt = 'Sobre'; img.draggable = false
          img.onerror = () => { img.remove(); bicho.textContent = '📦' }
          bicho.appendChild(img)
        }
        h.nodo.appendChild(bicho)
        let tocado = false
        const quitar = () => { bicho.remove(); h.ocupado = false }
        bicho.onpointerdown = (e) => {
          e.preventDefault()
          if (tocado || terminado) return
          tocado = true
          if (esBomba) { bombas++; bicho.classList.add('boom') } else { sobres++; bicho.classList.add('ok') }
          pintar()
          setTimeout(quitar, 250)
        }
        setTimeout(() => { if (!tocado) quitar() }, 1000 - 300 * avance)
      }
      setTimeout(aparecer, 800 - 300 * avance)
    }

    function fin() {
      terminado = true
      clearInterval(reloj)
      lblTiempo.textContent = '0 s'
      relleno.style.width = '0%'
      const puntos = sobres - 2 * bombas
      const puntaje = Math.max(0, Math.min(100, (puntos * 100) / META))
      setTimeout(() => {
        if (!ctx.abortado) resolve({ puntaje, texto: `${sobres} sobres · ${bombas} bomba${bombas === 1 ? '' : 's'}` })
      }, 800)
    }

    aparecer()
  })
}
