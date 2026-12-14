// MINIJUEGO: CALCULO RAPIDO. 8 operaciones (sumas, restas y multiplicaciones), 4 opciones y 8 segundos para cada una.
import { el } from '../ui.js'
import { barajar, entre } from './util.js'

const PREGUNTAS = 8
const SEGUNDOS = 8

function generar(i) {
  let texto, res
  if (i < 2) {
    const a = entre(10, 60), b = entre(10, 40)
    texto = `${a} + ${b}`; res = a + b
  } else if (i < 4) {
    const a = entre(30, 99), b = entre(10, a - 5)
    texto = `${a} − ${b}`; res = a - b
  } else if (i < 6) {
    const a = entre(3, 9), b = entre(3, 12)
    texto = `${a} × ${b}`; res = a * b
  } else if (i === 6) {
    const a = entre(20, 60), b = entre(10, 40), c = entre(5, 30)
    texto = `${a} + ${b} − ${c}`; res = a + b - c
  } else {
    const a = entre(3, 9), b = entre(3, 9), c = entre(2, 20)
    texto = `${a} × ${b} + ${c}`; res = a * b + c
  }
  const opciones = new Set([res])
  while (opciones.size < 4) {
    const d = res + entre(-10, 10)
    if (d >= 0) opciones.add(d)
  }
  return { texto, res, opciones: barajar([...opciones]) }
}

export async function jugar(zona, ctx) {
  let aciertos = 0
  const barra = el('div', 'juego-barra')
  const lblPreg = el('span')
  const lblAciertos = el('span')
  barra.append(lblPreg, lblAciertos)
  const pista = el('div', 'atr-tiempo')
  const relleno = el('div', 'atr-tiempo-relleno')
  pista.appendChild(relleno)
  const cuerpo = el('div', 'calc-cuerpo')
  zona.append(barra, pista, cuerpo)

  for (let i = 0; i < PREGUNTAS; i++) {
    lblPreg.textContent = `Operación ${i + 1} de ${PREGUNTAS}`
    lblAciertos.textContent = `Correctas: ${aciertos}`
    const q = generar(i)
    const bien = await pregunta(cuerpo, relleno, q, ctx)
    ctx.vivo()
    if (bien) aciertos++
  }
  lblAciertos.textContent = `Correctas: ${aciertos}`
  return { puntaje: aciertos * (100 / PREGUNTAS), texto: `${aciertos} de ${PREGUNTAS} correctas` }
}

function pregunta(cuerpo, relleno, q, ctx) {
  return new Promise((resolve) => {
    cuerpo.replaceChildren()
    cuerpo.appendChild(el('div', 'calc-texto', `${q.texto} = ?`))
    const lista = el('div', 'calc-opciones')
    const botones = []
    let cerrada = false

    const cerrar = async (elegido) => {
      if (cerrada || ctx.abortado) return
      cerrada = true
      clearTimeout(limite)
      relleno.style.transition = 'none'
      botones.forEach((b) => {
        b.disabled = true
        if (Number(b.dataset.valor) === q.res) b.classList.add('bien')
        else if (b === elegido) b.classList.add('mal')
      })
      await ctx.esperar(elegido ? 700 : 1100)
      resolve(Boolean(elegido) && Number(elegido.dataset.valor) === q.res)
    }

    for (const v of q.opciones) {
      const b = el('button', 'secundario opcion-juego', String(v))
      b.type = 'button'
      b.dataset.valor = String(v)
      b.onclick = () => cerrar(b)
      botones.push(b)
      lista.appendChild(b)
    }
    cuerpo.appendChild(lista)

    // barra de tiempo de esta operacion
    relleno.style.transition = 'none'
    relleno.style.width = '100%'
    void relleno.offsetWidth
    relleno.style.transition = `width ${SEGUNDOS}s linear`
    relleno.style.width = '0%'
    const limite = setTimeout(() => cerrar(null), SEGUNDOS * 1000)
  })
}
