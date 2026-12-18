import fs from 'node:fs/promises';
import path from 'node:path';
import { inflateRawSync } from 'node:zlib';

const root = process.cwd();
const out = path.join(root, 'store-data');
await fs.mkdir(path.join(out, 'images'), { recursive: true });
const base = 'https://huggingface.co/datasets/doevent/perfume/resolve/main/';
async function get(url, options) {
  const r = await fetch(url, { ...options, signal: AbortSignal.timeout(120000) });
  if (!r.ok) throw new Error(`${r.status}: ${url}`);
  return r;
}
let data;
try { data = JSON.parse(await fs.readFile(path.join(out, 'source.json'), 'utf8')); }
catch {
  data = await (await get(base + 'perfumes.json')).json();
  await fs.writeFile(path.join(out, 'source.json'), JSON.stringify(data));
}
console.log('Source records', data.length, 'Example', JSON.stringify(data[0]));
const preferred = ['Dior', 'Chanel', 'Guerlain', 'Hermès', 'Hermes', 'Yves Saint Laurent', 'Prada', 'Versace', 'Giorgio Armani', 'Armani', 'Dolce & Gabbana', 'Burberry', 'Givenchy', 'Gucci', 'Tom Ford', 'Montblanc', 'Calvin Klein', 'Bvlgari', 'Valentino', 'Lancôme', 'Lancome', 'Jean Paul Gaultier', 'Issey Miyake', 'Azzaro', 'Narciso Rodriguez', 'Lalique', 'Davidoff', 'Mugler', 'Thierry Mugler', 'Jo Malone', 'Maison Margiela', 'Ralph Lauren', 'Chloé', 'Chloe', 'Carolina Herrera', 'Hugo Boss', 'Boss', 'Lacoste', 'Jimmy Choo', 'Marc Jacobs', 'Elie Saab', 'Nina Ricci', 'Kenzo', 'Paco Rabanne', 'Rabanne', 'Cacharel', 'Clinique', 'Moschino', 'Salvatore Ferragamo'];
const groups = [
  { slug: 'woody-perfumes', name: 'Woody perfumes', ar: 'عطور خشبية', match: /woody/i, notes: 'خشب الصندل والأرز والفيتيفر', en: 'Woods, cedar and vetiver' },
  { slug: 'floral-perfumes', name: 'Floral perfumes', ar: 'عطور زهرية', match: /floral/i, notes: 'الورد والياسمين والزهور', en: 'Rose, jasmine and blossoms' },
  { slug: 'fresh-perfumes', name: 'Fresh perfumes', ar: 'عطور منعشة', match: /fresh|citrus|water|green|aromatic/i, notes: 'الحمضيات والروائح المنعشة', en: 'Citrus, green and aromatic scents' },
  { slug: 'amber-perfumes', name: 'Amber & oriental perfumes', ar: 'عطور شرقية وعنبرية', match: /amber|oriental/i, notes: 'العنبر والتوابل والروائح الدافئة', en: 'Amber, spices and warm scents' }
];
const clean = s => String(s ?? '').replace(/\s+/g, ' ').trim();
const score = r => {
  const i = preferred.findIndex(b => clean(r.brand).toLowerCase() === b.toLowerCase());
  return (i < 0 ? 1000 : i) + (/sport|intense|absolu|edition|summer|night|extreme|collector/i.test(r.name_perfume) ? 50 : 0);
};
const used = new Set(); const selected = [];
for (const [gi, group] of groups.entries()) {
  const candidates = data.filter(r => clean(r.name_perfume) && r.image_name && group.match.test(r.family) && score(r) < 1000)
    .sort((a,b) => score(a)-score(b));
  const brandCounts = new Map();
  for (const r of candidates) {
    const identity = `${clean(r.brand)} ${clean(r.name_perfume)}`;
    if (used.has(identity.toLowerCase()) || (brandCounts.get(r.brand) ?? 0) >= 2) continue;
    used.add(identity.toLowerCase()); brandCounts.set(r.brand, (brandCounts.get(r.brand) ?? 0)+1);
    const index = selected.length;
    let notes = r.ingredients;
    if (typeof notes === 'string') { try { notes = JSON.parse(notes.replace(/'/g, '"')); } catch { notes = notes.split(/[,;|]/); } }
    if (!Array.isArray(notes)) notes = [];
    notes = notes.map(clean).filter(Boolean).slice(0, 8);
    selected.push({ sku: `NAFAS-${String(index+1).padStart(3,'0')}`, name: identity, brand: clean(r.brand), perfume: clean(r.name_perfume), category: group.slug, categoryIndex: gi, gender: clean(r.gender), family: clean(r.family), subfamily: clean(r.subfamily), notes, year: clean(r.years), price: 39 + ((index * 17 + gi * 7) % 105), sourceImage: r.image_name, image: `images/nafas-${index+1}.jpg`, source: 'https://huggingface.co/datasets/doevent/perfume', sourceRecord: identity, descriptionEn: `Explore ${identity}, a ${clean(r.fragrances || r.family).toLowerCase()} fragrance.${notes.length ? ` The source lists notes of ${notes.join(', ')}.` : ''}`, descriptionAr: `اكتشف ${identity} ضمن مجموعة ${group.ar}. ${notes.length ? `النوتات العطرية الواردة في المصدر: ${notes.join('، ')}.` : ''}` });
    if (selected.filter(p => p.category === group.slug).length === 15) break;
  }
  if (selected.filter(p => p.category === group.slug).length !== 15) throw new Error('Not enough products: ' + group.slug);
}
// Read just the ZIP central directory and the selected entries using HTTP ranges.
const zipUrl = base + 'images.zip';
async function range(start,end) {
  const r = await get(zipUrl + `?range=${start}-${end}`, { headers: { Range: `bytes=${start}-${end}` } });
  if (r.status !== 206) throw new Error('Server did not honor ZIP range request');
  return Buffer.from(await r.arrayBuffer());
}
const zipSize = 875465236;
const tail = await range(zipSize-65536,zipSize-1);
let eocd = tail.length-22;
while (eocd >= 0 && tail.readUInt32LE(eocd) !== 0x06054b50) eocd--;
if (eocd < 0) throw new Error('ZIP directory not found');
const directorySize = tail.readUInt32LE(eocd+12), directoryOffset = tail.readUInt32LE(eocd+16);
const dir = await range(directoryOffset,directoryOffset+directorySize-1);
const entries = new Map();
for(let p=0;p+46<=dir.length && dir.readUInt32LE(p)===0x02014b50;) {
  const nameLen=dir.readUInt16LE(p+28), extra=dir.readUInt16LE(p+30), comment=dir.readUInt16LE(p+32);
  const name=dir.subarray(p+46,p+46+nameLen).toString();
  entries.set(path.basename(name),{offset:dir.readUInt32LE(p+42),size:dir.readUInt32LE(p+20),method:dir.readUInt16LE(p+10)});
  p+=46+nameLen+extra+comment;
}
for (const [i,p] of selected.entries()) {
  const dest=path.join(out,p.image);
  try { if ((await fs.stat(dest)).size > 100) continue; } catch {}
  const e=entries.get(p.sourceImage); if(!e) throw new Error('Missing image '+p.sourceImage);
  const header=await range(e.offset,e.offset+29);
  const offset=e.offset+30+header.readUInt16LE(26)+header.readUInt16LE(28);
  const compressed=await range(offset,offset+e.size-1);
  const bytes=e.method===0 ? compressed : inflateRawSync(compressed);
  await fs.writeFile(dest,bytes);
  console.log(`Image ${i+1}/60: ${p.name}`);
}
await fs.writeFile(path.join(out,'catalog.json'),JSON.stringify({categories:groups.map(({match,...g})=>g),products:selected},null,2));
await fs.writeFile(path.join(out,'SOURCES.md'),`# Catalog provenance\n\nDataset: https://huggingface.co/datasets/doevent/perfume\nPublisher: Max Skobeev (DoEvent), May 2024 snapshot. Dataset card declares MIT: https://huggingface.co/datasets/doevent/perfume/blob/main/README.md\n\nOnly 60 image entries were downloaded from the dataset ZIP. Each product in catalog.json records the original source filename and record identity. Product names and fragrance data refer to real products; descriptions are short original catalog summaries. No source marketing descriptions or reviews are reproduced. Notes are reproduced as structured factual metadata. Sizes are not claimed where the dataset does not establish a variant. Prices and stock are demonstration data, not verified retail offers.\n\nThe dataset publisher's MIT label is not independent verification of third-party brand photography rights. This is a local educational project; public commercial reuse requires rights verification or replacement of photography with authorized assets. NAFAS does not claim affiliation with the brands.\n`);
console.log('Catalog ready:',selected.length);
