// SOBRES: tarjeta de Inicio (gratis + guardados, con contador) y funcion para abrir desde cualquier parte
import { supabase } from './supabase.js'
import { estado, hoyLima, cargarJugador, cargarInventario } from './estado.js'
import { mostrarResultado } from './popup.js'
import { mostrarVista } from './nav.js'
import { aviso } from './ui.js'

const $ = (id) => document.getElementById(id)
let abriendo = false

export function iniciarSobres() {
  $('btn-gratis').onclick = () => abrirYMostrar('abrir_sobre', { p_pago: 'gratis' }, true)
  $('btn-guardado').onclick = () => abrirYMostrar('abrir_sobre', { p_pago: 'guardado' }, true)
  $('ir-tienda').onclick = () => mostrarVista('tienda')
  document.addEventListener('jugador-listo', pintarSobres)
  setInterval(tick, 1000)
  pintarSobres()
}

// Milisegundos que faltan para la medianoche de Lima (UTC-5, sin horario de verano)
function msHastaMedianoche() {
  const lima = new Date(Date.now() - 5 * 3600 * 1000)
  const sig = Date.UTC(lima.getUTCFullYear(), lima.getUTCMonth(), lima.getUTCDate() + 1)
  return sig - lima.getTime()
}

function hhmmss(ms) {
  const s = Math.max(0, Math.floor(ms / 1000))
  const p = (n) => String(n).padStart(2, '0')
  return `${p(Math.floor(s / 3600))}:${p(Math.floor(s / 60) % 60)}:${p(s % 60)}`
}

function datosSobres() {
  const j = estado.jugador
  const max = Number(estado.config.sobres_gratis_dia ?? 2)
  const usados = j.dia_sobres === hoyLima() ? j.sobres_usados : 0
  return { max, restantes: Math.max(max - usados, 0), guardados: j.sobres_extra ?? 0 }
}

let diaPintado = null

export function pintarSobres() {
  if (!estado.jugador) return
  diaPintado = hoyLima()
  const { max, restantes, guardados } = datosSobres()
  const hay = restantes > 0 || guardados > 0
  $('sobres-con').hidden = !hay
  $('sobres-sin').hidden = hay

  $('btn-gratis').hidden = restantes <= 0
  $('btn-gratis').textContent = `Abrir gratis (${restantes})`
  $('btn-guardado').hidden = guardados <= 0
  $('btn-guardado').textContent = `Abrir guardado (${guardados})`

  const partes = [`Sobres gratis de hoy: ${restantes} de ${max}`]
  if (guardados > 0) partes.push(`Guardados: ${guardados}`)
  if (restantes <= 0) partes.push(`Más gratis en ${hhmmss(msHastaMedianoche())}`)
  $('info-sobres').textContent = partes.join(' · ')
  $('reloj-sobre').textContent = hhmmss(msHastaMedianoche())
}

// cada segundo: mueve la cuenta atras y, si cambio el dia, vuelve a calcular los sobres gratis
function tick() {
  if (!estado.jugador) return
  if (hoyLima() !== diaPintado) return pintarSobres()
  const { restantes } = datosSobres()
  if (restantes <= 0) pintarSobres()
}

// Llama a la base de datos, muestra las cartas y actualiza todo.
// nombre/args: la funcion SQL (abrir_sobre, comprar_lote, comprar_paquete). agitar: sacude el sobre de Inicio.
export async function abrirYMostrar(nombre, args, agitar = false, extra = {}) {
  if (abriendo) return null
  abriendo = true
  const img = agitar ? $('img-sobre') : null
  img?.classList.add('agitar')

  const { data, error } = await supabase.rpc(nombre, args)
  if (agitar) await new Promise((r) => setTimeout(r, 700))
  img?.classList.remove('agitar')

  if (error) {
    aviso(error.message, 'error')
    abriendo = false
    return null
  }

  if (data.cartas?.length) {
    mostrarResultado({
      cartas: data.cartas,
      recursos: { creditos: data.creditos, monedas: data.monedas },
      texto: extra.texto
    })
  }
  await cargarJugador()
  await cargarInventario()
  document.dispatchEvent(new Event('inventario-cambio'))
  abriendo = false
  return data
}