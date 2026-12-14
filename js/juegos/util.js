// Utilidades compartidas por los minijuegos

// Mezcla una lista (devuelve una copia nueva, no toca la original)
export function barajar(lista) {
  const a = [...lista]
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]]
  }
  return a
}

// Numero entero al azar entre a y b (incluidos)
export const entre = (a, b) => a + Math.floor(Math.random() * (b - a + 1))
