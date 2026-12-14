// MINIJUEGO: MEMORIA. 12 cartas boca abajo (6 parejas). Menos intentos = mas puntaje.
// Cada juego exporta jugar(zona, ctx) y devuelve { puntaje (0-100), texto }.
import { el } from '../ui.js'
import { rutaCarta } from '../estado.js'
import { barajar } from './util.js'

const PAREJAS = 6

export function jugar(zona, ctx) {
  const elegidas = barajar(ctx.cartas).slice(0, PAREJAS)
  const mazo = barajar([...elegidas, ...elegidas])

  return new Promise((resolve) => {
    let intentos = 0
    let aciertos = 0
    let abiertas = []
    let bloqueado = false
    const t0 = Date.now()

    const barra = el('div', 'juego-barra')
    const lblIntentos = el('span', '', 'Intentos: 0')
    const lblTiempo = el('span', '', '0 s')
    barra.append(lblIntentos, lblTiempo)

    const rejilla = el('div', 'mem-grid')
    zona.append(barra, rejilla, el('small', 'nota', 'Encuentra las 6 parejas con el menor número de intentos.'))

    const reloj = setInterval(() => {
      if (ctx.abortado) return clearInterval(reloj)
      lblTiempo.textContent = `${Math.floor((Date.now() - t0) / 1000)} s`
    }, 500)

    function terminar() {
      clearInterval(reloj)
      const segundos = Math.round((Date.now() - t0) / 1000)
      // 6 intentos = perfecto (100). Cada intento de mas resta 6. Terminar siempre da al menos 20.
      const puntaje = Math.max(20, 100 - (intentos - PAREJAS) * 6)
      setTimeout(() => {
        if (!ctx.abortado) resolve({ puntaje, texto: `${intentos} intentos · ${segundos} s` })
      }, 700)
    }

    for (const carta of mazo) {
      const celda = el('div', 'mem-carta')
      celda.setAttribute('role', 'button')
      const interior = el('div', 'mem-int')

      const atras = el('div', 'mem-cara mem-atras')
      const imgAtras = el('img'); imgAtras.src = 'img/ui/reverso.webp'; imgAtras.alt = ''; imgAtras.draggable = false
      atras.appendChild(imgAtras)

      const frente = el('div', 'mem-cara mem-frente')
      frente.dataset.rareza = carta.rareza
      const imgFrente = el('img'); imgFrente.src = rutaCarta(carta.archivo); imgFrente.alt = carta.nombre; imgFrente.draggable = false
      frente.appendChild(imgFrente)

      interior.append(atras, frente)
      celda.appendChild(interior)

      celda.onclick = () => {
        if (bloqueado || ctx.abortado) return
        if (celda.classList.contains('volteada') || celda.classList.contains('acertada')) return
        celda.classList.add('volteada')
        abiertas.push({ celda, id: carta.id })
        if (abiertas.length < 2) return

        intentos++
        lblIntentos.textContent = `Intentos: ${intentos}`
        const [a, b] = abiertas
        abiertas = []
        if (a.id === b.id) {
          a.celda.classList.add('acertada'); b.celda.classList.add('acertada')
          aciertos++
          if (aciertos === PAREJAS) terminar()
        } else {
          bloqueado = true
          setTimeout(() => {
            a.celda.classList.remove('volteada'); b.celda.classList.remove('volteada')
            bloqueado = false
          }, 800)
        }
      }
      rejilla.appendChild(celda)
    }
  })
}
