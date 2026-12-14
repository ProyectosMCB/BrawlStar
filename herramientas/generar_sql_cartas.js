// Lee las imagenes de img/cartas y crea el SQL para agregarlas a la tabla "cartas".
// Uso (en la carpeta del proyecto):   node herramientas/generar_sql_cartas.js
// Resultado: database/09_cartas_nuevas.sql  -> se pega en Supabase > SQL Editor > Run.
// Se puede ejecutar cuantas veces quieras: las cartas que ya existen NO se duplican; si ya estaban,
// se les corrige rareza/archivo (por ejemplo .png -> .webp) y se activan, pero su nombre no se toca.
//
// Nombre de cada archivo:  NUMERO_CODIGO_nombre.webp      ejemplo: 20_EC_piper.webp
// Codigos: IN inicial | EP especial | SE superespecial | EC epico | MI mitico | LE legendario
//          UT ultra | LM limitada | CP personalizada (113-127, figuras de evento)
const fs = require('fs')
const path = require('path')

const RAREZAS = {
  IN: 'inicial', EP: 'especial', SE: 'superespecial', EC: 'epico', MI: 'mitico',
  LE: 'legendario', UT: 'ultra', LM: 'limitada', CP: 'personalizada'
}
// Rango de numeros que corresponde a cada rareza (para avisarte si algo no cuadra)
const RANGOS = {
  inicial: [1, 1], especial: [2, 9], superespecial: [10, 19], epico: [20, 49], mitico: [50, 94],
  legendario: [95, 109], ultra: [110, 111], limitada: [112, 112], personalizada: [113, 127]
}

const carpeta = path.join(__dirname, '..', 'img', 'cartas')
const salida = path.join(__dirname, '..', 'database', '09_cartas_nuevas.sql')

// Nombres que no salen bien solo con el nombre del archivo
const NOMBRES_ESPECIALES = { dinamike: 'Dynamike', 'señor_p': 'Señor P', 'larry_y_lawrie': 'Larry y Lawrie' }

// "elPrimo" -> "El Primo", "8-bit" -> "8-Bit", "buzzLightyear" -> "Buzz Lightyear"
function nombreBonito(crudo) {
  if (NOMBRES_ESPECIALES[crudo.normalize('NFC')]) return NOMBRES_ESPECIALES[crudo.normalize('NFC')]
  return crudo
    .replace(/([a-z])([A-Z])/g, '$1 $2')
    .replace(/_/g, ' ')
    .split(' ')
    .map((p) => p.split('-').map((x) => x.charAt(0).toUpperCase() + x.slice(1)).join('-'))
    .join(' ')
}

// normalize('NFC'): en Mac los nombres con ñ pueden venir "descompuestos" y no coincidirian con la web
const archivos = fs.readdirSync(carpeta).map((f) => f.normalize('NFC')).filter((f) => /\.(webp|png|jpg|jpeg)$/i.test(f))
const filas = []
const vistos = new Map()
const avisos = []

for (const archivo of archivos) {
  const m = archivo.match(/^(\d+)_([A-Za-z]{2})_(.+)\.(webp|png|jpg|jpeg)$/)
  if (!m) { avisos.push(`NOMBRE RARO (se salta): ${archivo}  -> debe ser NUMERO_CODIGO_nombre.webp`); continue }
  const id = Number(m[1])
  const codigo = m[2].toUpperCase()
  const rareza = RAREZAS[codigo]
  if (!rareza) { avisos.push(`CODIGO DESCONOCIDO "${m[2]}" (se salta): ${archivo}`); continue }
  const [min, max] = RANGOS[rareza]
  if (id < min || id > max) avisos.push(`OJO: ${archivo} -> el numero ${id} no esta en el rango de ${rareza} (${min}-${max})`)
  if (vistos.has(id)) { avisos.push(`NUMERO REPETIDO ${id}: ${vistos.get(id)} y ${archivo} (se usa el primero)`); continue }
  vistos.set(id, archivo)
  const q = (t) => `'${t.replace(/'/g, "''")}'`
  filas.push({ id, sql: `  (${id}, ${q(rareza)}, ${q(nombreBonito(m[3]))}, ${q(archivo)})` })
}

filas.sort((a, b) => a.id - b.id)

const sql = [
  '-- Cartas generadas desde img/cartas (ejecutar en Supabase > SQL Editor > Run).',
  '-- Se pueden ejecutar varias veces: no duplica nada; corrige archivo/rareza y activa las cartas.',
  'insert into public.cartas (id, rareza, nombre, archivo) values',
  filas.map((f) => f.sql).join(',\n'),
  'on conflict (id) do update set',
  '  rareza  = excluded.rareza,',
  '  archivo = excluded.archivo,',
  '  activa  = true;',
  '',
  '-- Comprobacion: debe salir cada rareza con todas sus cartas activas',
  '-- (inicial 1, especial 8, superespecial 10, epico 30, mitico 45, legendario 15, ultra 2, limitada 1)',
  'select rareza, count(*) as cartas, count(*) filter (where activa) as activas',
  '  from public.cartas group by rareza',
  "  order by array_position(array['inicial','especial','superespecial','epico','mitico','legendario','ultra','limitada','personalizada'], rareza);",
  ''
].join('\n')

fs.writeFileSync(salida, sql, 'utf8')
console.log(`Listo: ${filas.length} cartas -> ${path.relative(process.cwd(), salida)}`)
avisos.forEach((a) => console.log('  ' + a))
console.log('Revisa los nombres del SQL antes de pegarlo (los que no salgan bien se corrigen en NOMBRES_ESPECIALES).')
