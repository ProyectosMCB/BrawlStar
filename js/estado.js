// Datos compartidos entre pantallas + funciones para cargarlos desde Supabase
import { supabase } from './supabase.js'

export const estado = {
  jugador: null,
  cartas: [],               // catalogo (solo activas)
  inventario: new Map(),    // carta_id -> { cantidad, pegada }
  config: {}
}

// Diferencia entre el reloj del servidor y el del telefono (para que los contadores no se adelanten ni atrasen)
export const reloj = { desfase: 0 }
export const ahora = () => Date.now() + reloj.desfase

export const rutaCarta = (archivo) => `img/cartas/${encodeURIComponent(archivo)}`
const $ = (id) => document.getElementById(id)
export const hoyLima = () => new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' })

export async function cargarConfig() {
  const { data, error } = await supabase.from('configuracion').select('clave, valor')
  if (error) throw error
  estado.config = Object.fromEntries(data.map((f) => [f.clave, f.valor]))
}

export async function cargarCartas() {
  const { data, error } = await supabase.from('cartas').select('*').eq('activa', true).order('id')
  if (error) throw error
  estado.cartas = data
}

export async function cargarJugador() {
  const { data: { user } } = await supabase.auth.getUser()
  const { data, error } = await supabase.from('jugadores').select('*').eq('id', user.id).single()
  if (error) throw error
  estado.jugador = data
  pintarSaldo()
  document.dispatchEvent(new Event('jugador-listo'))
}

export async function cargarInventario() {
  const { data, error } = await supabase.from('inventario').select('carta_id, cantidad, pegada')
  if (error) throw error
  estado.inventario = new Map(data.map((f) => [f.carta_id, f]))
}

export function pintarSaldo() {
  const j = estado.jugador
  $('nombre-jugador').textContent = j.nombre
  $('codigo-jugador').textContent = j.codigo
  $('saldo-creditos').textContent = j.creditos
  $('saldo-monedas').textContent = j.monedas
  $('avatar').textContent = (j.nombre || '?').trim().charAt(0).toUpperCase()
}
