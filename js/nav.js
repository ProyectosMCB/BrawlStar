// Cambiar de pantalla (Inicio / Album / Tienda / Amigos / Perfil)
export function mostrarVista(nombre) {
  document.querySelectorAll('.menu button').forEach((b) => b.classList.toggle('activo', b.dataset.vista === nombre))
  document.querySelectorAll('.vista').forEach((v) => (v.hidden = v.id !== `vista-${nombre}`))
  window.scrollTo({ top: 0 })
  document.dispatchEvent(new CustomEvent('vista', { detail: nombre }))
}

// Dentro de Album: 'hojas' (el album) o 'figuras' (mis cartas)
export function subAlbum(nombre) {
  document.querySelectorAll('#subtabs-album button').forEach((b) => b.classList.toggle('activo', b.dataset.sub === nombre))
  document.getElementById('album').hidden = nombre !== 'hojas'
  document.getElementById('figuras').hidden = nombre !== 'figuras'
}
